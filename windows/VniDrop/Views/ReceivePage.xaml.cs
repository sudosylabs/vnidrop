using Microsoft.UI.Xaml;
using Microsoft.UI.Xaml.Controls;
using Microsoft.UI.Xaml.Navigation;
using Microsoft.Windows.Storage.Pickers;
using VniDrop.Controls;
using VniDrop.Core;
using VniDrop.Native;
using VniDrop.Platform;
using Windows.ApplicationModel.DataTransfer;

namespace VniDrop.Views;

/// Opens an invitation (Ticket) or follows a receive that is already running (TransferId).
public sealed record ReceiveRequest(string? Ticket, ulong? TransferId = null)
{
    /// <summary>Completes when the page has taken the ticket: its review or error is shown, or the page was left.</summary>
    public TaskCompletionSource<bool> Taken { get; } = new(TaskCreationOptions.RunContinuationsAsynchronously);
}

/// One page for the whole receive: open, review, waiting, receiving, done, ended early (canceled or
/// stopped, which is not an error), or the error with one fix.
public sealed partial class ReceivePage : Page
{
    private enum Step { Open, Review, Waiting, Receiving, Done, Ended, Failed }

    private Step step = Step.Open;
    private string ticket = "";
    private TicketInspection? inspection;
    private ulong? transferId;
    private string folder = "";
    private string? savedFolder;
    private bool inspecting;
    private bool picking;
    private bool receiving;
    private bool stopping;
    private string failure = "";
    private bool unreachable;
    private (DateTime At, double Bytes)? firstSample;
    private ulong? filesFor;
    private ReceiveRequest? request;
    /// The request this page was opened with, so the window can tell its own navigation happened.
    public ReceiveRequest? Request => request;
    /// The step the error banner belongs to; moving to another step closes it.
    private Step? errorStep;

    public ReceivePage()
    {
        InitializeComponent();
        Loaded += (_, _) => { App.Window.Model.Updated += Update; Update(); };
        Unloaded += (_, _) => App.Window.Model.Updated -= Update;
    }

    /// True while bytes may be moving; the window keeps Back off so Stop is the only way out.
    public bool IsReceiving => step is Step.Waiting or Step.Receiving;
    /// <summary>
    /// Whether an invitation opened from outside may replace this page: not while the
    /// person is deciding on one, or while it is being received.
    /// </summary>
    public bool CanTakeInvitation => ExternalInvitationQueue.CanReplacePage(
        step is Step.Open or Step.Done or Step.Ended, picking, inspecting, Error.IsOpen);

    protected override async void OnNavigatedTo(NavigationEventArgs e)
    {
        base.OnNavigatedTo(e);
        request = e.Parameter as ReceiveRequest ?? new(null);
        folder = App.Window.Model.Preferences.ReceiveDirectory;
        if (request.TransferId is { } id)
        {
            transferId = id;
            step = Step.Waiting;
            Update();
            request.Taken.TrySetResult(true);
            return;
        }
        Render();
        if (!string.IsNullOrWhiteSpace(request.Ticket))
        {
            ticket = request.Ticket!;
            await InspectAsync();
        }
        request.Taken.TrySetResult(true);
    }

    protected override void OnNavigatedFrom(NavigationEventArgs e)
    {
        base.OnNavigatedFrom(e);
        // Leaving before the review appeared dismisses the invitation; it is not shown again.
        request?.Taken.TrySetResult(true);
        App.Window.EnableNavigation(true);
    }

    private string Sender =>
        inspection?.metadata.senderName is { Length: > 0 } name ? name : Strings.Get("transfer_nearby_device");

    private void Render()
    {
        Heading.Text = step switch
        {
            Step.Open => Strings.Get("windows_open_invitation_title"),
            Step.Review => inspection?.metadata.senderName is { Length: > 0 } name
                ? Strings.Format("windows_receive_from_title", ("device", name))
                : Strings.Get("receive_review_title"),
            Step.Waiting => Strings.Format("windows_waiting_for", ("device", Sender)),
            Step.Receiving => Strings.Get("windows_receiving_ellipsis"),
            Step.Done => Strings.Format("windows_saved_to", ("folder", FolderName(savedFolder ?? folder))),
            Step.Ended => Item?.Status ?? Strings.Get("status_cancelled"),
            Step.Failed => unreachable
                ? Strings.Format("windows_could_not_connect", ("device", Sender))
                : Strings.Get("notifications_receive_failed_title"),
            _ => throw new ArgumentOutOfRangeException(nameof(step)),
        };
        var summary = inspection is { } shown
            ? Strings.FileSummary(shown.metadata.fileCount, shown.metadata.totalSize)
            : Item is { } item ? item.Summary : "";
        Body.Text = step switch
        {
            Step.Open => Strings.Get("windows_open_invitation_body"),
            Step.Review => Strings.Format("windows_sharing_summary", ("device", Sender), ("summary", summary)),
            Step.Waiting => Strings.Format("windows_waiting_body", ("device", Sender)),
            Step.Receiving => Strings.Format("windows_receiving_from", ("device", Sender)),
            Step.Done => Strings.Format("windows_summary_from", ("summary", summary), ("device", Sender)),
            Step.Ended => summary,
            Step.Failed => failure,
            _ => throw new ArgumentOutOfRangeException(nameof(step)),
        };
        SecondBody.Text = Strings.Get("windows_ask_share_again");
        SecondBody.Visibility = step == Step.Failed && unreachable ? Visibility.Visible : Visibility.Collapsed;
        FailureIcon.Visibility = step == Step.Failed ? Visibility.Visible : Visibility.Collapsed;
        OpenPanel.Visibility = step == Step.Open ? Visibility.Visible : Visibility.Collapsed;
        ReviewPanel.Visibility = step == Step.Review ? Visibility.Visible : Visibility.Collapsed;
        WaitingRing.Visibility = step == Step.Waiting ? Visibility.Visible : Visibility.Collapsed;
        WaitingRing.IsActive = step == Step.Waiting;
        ReceivingPanel.Visibility = step == Step.Receiving ? Visibility.Visible : Visibility.Collapsed;
        Files.Visibility = step == Step.Done ? Visibility.Visible : Visibility.Collapsed;
        if (errorStep is { } raised && !SamePhase(raised, step)) { Error.IsOpen = false; errorStep = null; }
        var busy = inspecting || picking;
        Busy.Visibility = busy ? Visibility.Visible : Visibility.Collapsed;
        Busy.IsActive = busy;
        Destination.Text = folder;
        ToolTipService.SetToolTip(Destination, folder);

        var primary = step switch
        {
            Step.Open => "windows_choose_file",
            Step.Review => "button_receive",
            Step.Done => "windows_show_in_folder",
            Step.Failed when ticket.Length > 0 => "button_retry",
            _ => null,
        };
        PrimaryButton.Visibility = primary is null ? Visibility.Collapsed : Visibility.Visible;
        if (primary is not null) PrimaryButton.Content = Strings.Get(primary);
        PrimaryButton.IsEnabled = !busy && !receiving;
        SecondaryButton.Content = Strings.Get(step switch
        {
            Step.Open or Step.Review => "button_cancel",
            Step.Waiting or Step.Receiving => "macos_action_stop",
            Step.Done or Step.Ended or Step.Failed => "button_close",
            _ => throw new ArgumentOutOfRangeException(nameof(step)),
        });
        SecondaryButton.IsEnabled = !picking && !stopping;
        App.Window.EnableNavigation(!IsReceiving && !busy);
    }

    private ViewModels.TransferItem? Item =>
        transferId is { } id ? App.Window.Model.Incoming.FirstOrDefault(t => t.Transfer.transferId == id) : null;

    private async void Update()
    {
        if (transferId is null || step is Step.Open or Step.Review) return;
        if (Item is not { } item) { Render(); return; }
        // A receive followed from Home has no local call to finish it; its stored status does.
        if (!receiving && step is Step.Waiting or Step.Receiving)
        {
            if (item.LifecycleStatus == InvitationStatus.Done) step = Step.Done;
            else if (item.LifecycleStatus is InvitationStatus.Cancelled or InvitationStatus.Stopped) step = Step.Ended;
            else if (!item.CanStop) { step = Step.Failed; failure = Strings.Get("error_generic"); }
        }
        if (step is Step.Waiting or Step.Receiving)
        {
            var moving = item.ShowProgress && !item.IsIndeterminate;
            step = moving ? Step.Receiving : Step.Waiting;
            if (moving) ShowProgress(item);
        }
        if (step == Step.Done) await LoadFilesAsync(item);
        Render();
    }

    private void ShowProgress(ViewModels.TransferItem item)
    {
        var total = (double)item.Transfer.totalSize;
        var bytes = item.Progress / 100 * total;
        Motion.AnimateProgress(ReceiveProgress, item.Progress);
        BytesText.Text = Strings.Format("saved_devices_transfer_progress", ("verified", Strings.Size((ulong)bytes)), ("total", Strings.Size(item.Transfer.totalSize)));
        var now = DateTime.UtcNow;
        firstSample ??= (now, bytes);
        var (at, start) = firstSample.Value;
        var seconds = (now - at).TotalSeconds;
        var rate = seconds > 1 ? (bytes - start) / seconds : 0;
        TimeLeftText.Text = rate > 0
            ? Strings.Format("mac_time_left", ("time", Duration(TimeSpan.FromSeconds((total - bytes) / rate))))
            : "";
    }

    private static string Duration(TimeSpan left)
    {
        var seconds = Math.Max(1, (int)Math.Ceiling(left.TotalSeconds));
        if (seconds < 60) return Strings.Format("duration_seconds", ("seconds", seconds));
        return seconds % 60 == 0
            ? Strings.Format("duration_minutes", ("minutes", seconds / 60))
            : Strings.Format("duration_minutes_seconds", ("minutes", seconds / 60), ("seconds", seconds % 60));
    }

    private static string FolderName(string path) =>
        Path.GetFileName(path.TrimEnd(Path.DirectorySeparatorChar, Path.AltDirectorySeparatorChar)) is { Length: > 0 } name ? name : path;

    private async Task LoadFilesAsync(ViewModels.TransferItem item)
    {
        if (filesFor == item.Transfer.transferId) return;
        filesFor = item.Transfer.transferId;
        await App.Window.Model.PerformAsync(async () =>
        {
            var artifacts = (await App.Window.Model.Session.RunAsync(c => c.ListReceivedArtifacts()))
                .Where(a => a.transferLocalId == item.Transfer.localId)
                .ToArray();
            Files.Children.Clear();
            foreach (var artifact in artifacts.Take(50))
            {
                var row = new Grid { Style = (Style)Application.Current.Resources["VniDropListRowStyle"] };
                row.ColumnDefinitions.Add(new() { Width = new(20) });
                row.ColumnDefinitions.Add(new() { Width = new(1, GridUnitType.Star) });
                row.ColumnDefinitions.Add(new() { Width = GridLength.Auto });
                row.Children.Add(new FileArtwork { Width = 20, Height = 20, FileName = artifact.relativePath, VerticalAlignment = VerticalAlignment.Center });
                var name = new TextBlock { Text = artifact.relativePath, TextTrimming = TextTrimming.CharacterEllipsis, VerticalAlignment = VerticalAlignment.Center };
                Grid.SetColumn(name, 1);
                row.Children.Add(name);
                var size = new TextBlock { Text = Strings.Size(artifact.logicalSize), Style = (Style)Application.Current.Resources["VniDropCaptionTextStyle"], VerticalAlignment = VerticalAlignment.Center };
                Grid.SetColumn(size, 2);
                row.Children.Add(size);
                Files.Children.Add(row);
            }
            // The folder the transfer was published into: the locator minus its relative path.
            if (artifacts.FirstOrDefault() is { } first)
            {
                var relative = first.relativePath.Replace('/', Path.DirectorySeparatorChar);
                if (first.locator.EndsWith(relative, StringComparison.OrdinalIgnoreCase))
                    savedFolder = first.locator[..^relative.Length].TrimEnd(Path.DirectorySeparatorChar);
            }
        });
    }

    private async Task InspectAsync()
    {
        if (inspecting || receiving) return;
        inspecting = true; Error.IsOpen = false; Render();
        try
        {
            var trimmed = ticket.Trim();
            if (trimmed.Length == 0 || System.Text.Encoding.UTF8.GetByteCount(trimmed) > InvitationDocument.MaximumBytes)
                throw new InvalidDataException("error_invalid_ticket");
            inspection = await App.Window.Model.Session.RunAsync(c => c.InspectTicket(trimmed));
            TransferTitle.Text = inspection.metadata.transferName;
            TransferArtwork.FileName = inspection.metadata.transferName;
            TransferArtwork.FileCount = inspection.metadata.fileCount;
            TransferSize.Text = Strings.Size(inspection.metadata.totalSize);
            step = Step.Review;
        }
        catch (Exception ex) { inspection = null; step = Step.Open; ShowError(ex); }
        finally { inspecting = false; Render(); }
    }

    private async Task ReceiveAsync()
    {
        if (inspection is null || receiving) return;
        receiving = true;
        transferId = inspection.metadata.transferId;
        firstSample = null;
        step = Step.Waiting;
        Render();
        try
        {
            var trimmed = ticket.Trim();
            var name = App.Window.Model.Preferences.Username;
            var directory = folder;
            await App.Window.Model.Session.RunAsync(c => c.Receive(trimmed, directory, name));
            step = Step.Done;
        }
        catch (Exception ex)
        {
            if (stopping) { receiving = false; Leave(); return; }
            failure = Strings.Error(ex);
            unreachable = failure == Strings.Get("error_network");
            step = Step.Failed;
        }
        finally
        {
            receiving = false;
            await App.Window.Model.RefreshAsync(true);
        }
        Update();
    }

    private async void PrimaryClicked(object sender, RoutedEventArgs e)
    {
        switch (step)
        {
            case Step.Open: await ChooseInvitationAsync(); break;
            case Step.Review: await ReceiveAsync(); break;
            case Step.Done:
                try { WindowsFiles.OpenFolder(savedFolder ?? folder); }
                catch (Exception ex) { App.Window.Model.Report(ex); }
                break;
            case Step.Failed:
                filesFor = null;
                await InspectAsync();
                break;
            case Step.Waiting or Step.Receiving or Step.Ended: break;
            default: throw new ArgumentOutOfRangeException(nameof(step));
        }
    }

    private async void SecondaryClicked(object sender, RoutedEventArgs e)
    {
        if (!IsReceiving) { Leave(); return; }
        if (stopping || transferId is not { } id) return;
        stopping = true; Render();
        try { await App.Window.Model.Session.RunAsync(c => c.CancelTransfer(id)); }
        catch (Exception ex) { stopping = false; ShowError(ex); Render(); return; }
        // A receive followed from Home has no local call that ends with the cancel.
        if (!receiving) Leave();
    }

    private void Leave()
    {
        App.Window.EnableNavigation(true);
        if (!App.Window.GoBack()) App.Window.ShowHome();
    }

    private async Task ChooseInvitationAsync()
    {
        if (picking || inspecting) return;
        picking = true; Render();
        try
        {
            if (await WindowsFiles.OpenInvitationAsync() is { } opened) { ticket = opened; picking = false; await InspectAsync(); }
        }
        catch (Exception ex) { ShowError(ex); }
        finally { picking = false; Render(); }
    }

    private async void ChangeFolder(object sender, RoutedEventArgs e)
    {
        try
        {
            var picked = await new FolderPicker(App.Window.AppWindow.Id).PickSingleFolderAsync();
            if (picked is not null) { folder = picked.Path; Render(); }
        }
        catch (Exception ex) { App.Window.Model.Report(ex); }
    }

    private void DragOverInvitation(object sender, DragEventArgs e)
    {
        if (step == Step.Open && !picking && !inspecting && e.DataView.Contains(StandardDataFormats.StorageItems))
            e.AcceptedOperation = DataPackageOperation.Copy;
    }

    private async void DropInvitation(object sender, DragEventArgs e)
    {
        if (step != Step.Open || inspecting || picking) return;
        var deferral = e.GetDeferral();
        picking = true; Render();
        try
        {
            var items = await e.DataView.GetStorageItemsAsync();
            deferral.Complete(); deferral = null;
            if (items.Count == 1) { ticket = await InvitationDocument.ReadAsync(items[0].Path); await InspectAsync(); }
        }
        catch (Exception ex) { ShowError(ex); }
        finally { deferral?.Complete(); picking = false; Render(); }
    }

    /// Waiting and Receiving alternate as bytes start and pause; they are one phase for the banner.
    private static bool SamePhase(Step a, Step b) =>
        a == b || (a is Step.Waiting or Step.Receiving && b is Step.Waiting or Step.Receiving);

    // Rendering keeps the banner while the step it was raised on lasts, so a failed Stop on a
    // running receive stays visible instead of being closed by the next Render.
    private void ShowError(Exception ex) { Error.Message = Strings.Error(ex); Error.IsOpen = true; errorStep = step; }
}
