using Microsoft.UI.Xaml;
using Microsoft.UI.Xaml.Controls;
using Microsoft.UI.Xaml.Media.Imaging;
using Microsoft.UI.Xaml.Navigation;
using QRCoder;
using VniDrop.Core;
using VniDrop.Native;
using VniDrop.Platform;
using VniDrop.Services;
using VniDrop.ViewModels;
using Windows.Storage.Streams;

namespace VniDrop.Views;

/// The invitation page for a send: QR code, Save as file and Share, and receivers decided inline.
public sealed partial class TransferDetailsPage : Page
{
    public TransferItem Item { get; private set; } = null!;
    private TransferDetailsPageActions actions = null!;
    private readonly HashSet<string> deciding = [];
    private string? qrTicket;
    private byte[]? qrPng;
    private string receiversLayout = "";
    private readonly Dictionary<string, TextBlock> receiverCaptions = new(StringComparer.Ordinal);
    private bool actionRunning;

    public TransferDetailsPage()
    {
        InitializeComponent();
        Loaded += (_, _) => { App.Window.Model.Updated += Update; Update(); };
        Unloaded += (_, _) => App.Window.Model.Updated -= Update;
    }

    /// The receivers of this transfer are answered inline, so the window does not also ask in a dialog.
    public ulong TransferId => Item.Transfer.transferId;

    protected override void OnNavigatedTo(NavigationEventArgs e)
    {
        base.OnNavigatedTo(e);
        Item = (TransferItem)e.Parameter;
        actions = new(Item);
        receiversLayout = "";
        Bindings.Update();
    }

    private bool Live => Item.LifecycleStatus is InvitationStatus.Sharing or InvitationStatus.Importing;

    private async void Update()
    {
        var live = Live;
        Heading.Text = live ? Strings.Get("windows_share_invitation_title") : Item.Name;
        Invitation.Visibility = live ? Visibility.Visible : Visibility.Collapsed;
        Summary.Visibility = live ? Visibility.Collapsed : Visibility.Visible;
        ActivityButton.Visibility = live ? Visibility.Collapsed : Visibility.Visible;
        SaveInvitationButton.IsEnabled = ShareButton.IsEnabled = Item.Transfer.ticket is not null && !actionRunning;
        StopButton.Content = Strings.Get(Item.CanStop ? "send_stop_sharing" : "button_delete_transfer");
        StopButton.Visibility = Item.CanStop || Item.CanDelete ? Visibility.Visible : Visibility.Collapsed;
        RenderReceivers();
        if (live && Item.Transfer.ticket is { } ticket && ticket != qrTicket)
        {
            qrTicket = ticket;
            await LoadQrAsync(ticket);
        }
    }

    private async Task LoadQrAsync(string ticket)
    {
        QrProgress.Visibility = Visibility.Visible;
        try
        {
            var bytes = await Task.Run(() => PngByteQRCodeHelper.GetQRCode(ticket, QRCodeGenerator.ECCLevel.L, 6));
            if (ticket != qrTicket) return;
            qrPng = bytes;
            QrImage.Source = await Bitmap(bytes);
        }
        catch
        {
            // The ticket is too long for a QR code; the invitation file still works.
            qrPng = null;
            QrButton.IsEnabled = false;
            ToolTipService.SetToolTip(QrButton, Strings.Get("windows_qr_unavailable"));
        }
        finally { QrProgress.Visibility = Visibility.Collapsed; }
    }

    private static async Task<BitmapImage> Bitmap(byte[] png)
    {
        using var stream = new InMemoryRandomAccessStream();
        using (var writer = new DataWriter(stream.GetOutputStreamAt(0)))
        {
            writer.WriteBytes(png);
            await writer.StoreAsync();
        }
        var bitmap = new BitmapImage();
        await bitmap.SetSourceAsync(stream);
        return bitmap;
    }

    private IEnumerable<InvitationReceiver> Requests() =>
        App.Window.Model.Snapshot?.Requests
            .Where(r => r.Value.transferId == Item.Transfer.transferId)
            .OrderByDescending(r => r.Value.requestedAt) ?? Enumerable.Empty<InvitationReceiver>();

    private void RenderReceivers()
    {
        var requests = Requests().ToArray();
        var samples = App.Window.Model.SenderProgress;
        var rows = requests.Select(entry => (Entry: entry, Progress: ReceiverActivity(entry, samples))).ToArray();
        var layout = string.Join("|", rows.Select(r => $"{r.Entry.Value.id}:{r.Entry.Status}:{r.Progress?.FileName}:{deciding.Contains(r.Entry.Value.id)}"));
        if (layout == receiversLayout) return;
        receiversLayout = layout;
        // A row is rebuilt only when its controls change (status, a decision under way);
        // sending bytes only rewrite its caption, so focus on Allow or Refuse is kept.
        KeyedViews.Synchronize(ReceiverRows.Children, rows,
            row => row.Entry.Value.id,
            view => (view as FrameworkElement)?.Tag as string,
            row => new ContentControl
            {
                Tag = row.Entry.Value.id,
                HorizontalContentAlignment = HorizontalAlignment.Stretch,
                IsTabStop = false,
            },
            (view, row) =>
            {
                var host = (ContentControl)view;
                var shape = $"{row.Entry.Status}:{deciding.Contains(row.Entry.Value.id)}:{row.Progress is null}";
                if (host.Content is Grid { Tag: string current } grid && current == shape
                    && receiverCaptions.TryGetValue(row.Entry.Value.id, out var caption))
                {
                    var text = ReceiverCaption(row.Entry, row.Progress);
                    caption.Text = text;
                    Microsoft.UI.Xaml.Automation.AutomationProperties.SetName(grid, $"{ReceiverName(row.Entry.Value)}, {text}");
                    return;
                }
                var rebuilt = ReceiverRow(row.Entry, row.Progress);
                rebuilt.Tag = shape;
                host.Content = rebuilt;
            });
        NoReceivers.Visibility = rows.Length == 0 ? Visibility.Visible : Visibility.Collapsed;
    }

    private static string ReceiverName(ReceiverRequest receiver) =>
        receiver.receiverName ?? receiver.receiverDeviceName ?? Strings.Get("transfer_nearby_device");

    private static string ReceiverCaption(InvitationReceiver entry, TransferProgress? progress) => entry.Status switch
    {
        ReceiverStatus.Requested => Strings.Get("mac_wants_to_receive"),
        ReceiverStatus.Accepted => progress is { FileName: { } bytes }
            ? Strings.Format("format_separated_pair", ("first", Strings.Get(progress.LabelKey)), ("second", bytes))
            : Strings.Get(progress?.LabelKey ?? "transfer_receiver_accepted"),
        ReceiverStatus.Completed => Strings.Get("status_received"),
        ReceiverStatus.Refused => Strings.Get("transfer_receiver_refused"),
        ReceiverStatus.Expired => Strings.Get("transfer_receiver_expired"),
        ReceiverStatus.Failed => Strings.Get("transfer_receiver_failed"),
        ReceiverStatus.Unknown => Strings.Get("transfer_receiver_unknown"),
        _ => throw new ArgumentOutOfRangeException(nameof(entry)),
    };

    /// <summary>
    /// Activity for an accepted receiver: Sending, with the bytes of the request in flight when there
    /// is one. Never a fraction; only the durable status says the receiver has the files.
    /// </summary>
    internal static TransferProgress? ReceiverActivity(InvitationReceiver entry, IReadOnlyList<SenderProgress> samples) =>
        entry.Status != ReceiverStatus.Accepted ? null : new(null, "progress_sending",
            TransferPresentation.SenderActivityBytes(samples, entry.Value.transferId, VnidropMethods.ReceiverProgressKey(entry.Value.remoteEndpointId)) is { } bytes
                ? Strings.Size(bytes) : null);

    private Grid ReceiverRow(InvitationReceiver entry, TransferProgress? progress)
    {
        var receiver = entry.Value;
        var name = ReceiverName(receiver);
        var row = new Grid { Style = (Style)Application.Current.Resources["VniDropListRowStyle"] };
        row.ColumnDefinitions.Add(new() { Width = GridLength.Auto });
        row.ColumnDefinitions.Add(new() { Width = new(1, GridUnitType.Star) });
        row.ColumnDefinitions.Add(new() { Width = GridLength.Auto });
        row.Children.Add(new FontIcon { Glyph = "", FontSize = 20, VerticalAlignment = VerticalAlignment.Center });
        var text = new StackPanel { Spacing = 2, VerticalAlignment = VerticalAlignment.Center };
        text.Children.Add(new TextBlock { Text = name, TextTrimming = TextTrimming.CharacterEllipsis });
        var caption = ReceiverCaption(entry, progress);
        var captionBlock = new TextBlock { Text = caption, Style = (Style)Application.Current.Resources["VniDropCaptionTextStyle"] };
        receiverCaptions[receiver.id] = captionBlock;
        text.Children.Add(captionBlock);
        if (progress is not null)
            text.Children.Add(new ProgressBar { IsIndeterminate = progress.Fraction is null, Value = (progress.Fraction ?? 0) * 100, Margin = new(0, 4, 0, 0) });
        Grid.SetColumn(text, 1);
        row.Children.Add(text);
        UIElement? trailing = null;
        if (entry.Status == ReceiverStatus.Requested)
        {
            var buttons = new StackPanel { Orientation = Orientation.Horizontal, Spacing = 8, VerticalAlignment = VerticalAlignment.Center };
            var busy = deciding.Contains(receiver.id);
            var allow = new Button { Content = Strings.Get("pairing_allow_confirm"), IsEnabled = !busy, MinWidth = 0 };
            var decline = new Button { Content = Strings.Get("button_refuse"), IsEnabled = !busy, MinWidth = 0 };
            allow.Click += async (_, _) => await DecideAsync(receiver.id, true);
            decline.Click += async (_, _) => await DecideAsync(receiver.id, false);
            buttons.Children.Add(allow);
            buttons.Children.Add(decline);
            trailing = buttons;
        }
        else if (entry.Status == ReceiverStatus.Completed)
        {
            trailing = new FontIcon
            {
                Glyph = "",
                FontSize = 16,
                VerticalAlignment = VerticalAlignment.Center,
                Foreground = (Microsoft.UI.Xaml.Media.Brush)Application.Current.Resources["SystemFillColorSuccessBrush"],
            };
        }
        if (trailing is FrameworkElement element)
        {
            Grid.SetColumn(element, 2);
            row.Children.Add(element);
        }
        Microsoft.UI.Xaml.Automation.AutomationProperties.SetName(row, $"{name}, {caption}");
        return row;
    }

    private async Task DecideAsync(string id, bool allow)
    {
        if (!deciding.Add(id)) return;
        RenderReceivers();
        try
        {
            await App.Window.Model.PerformAsync(() => App.Window.Model.Session.RunAsync(core => core.RespondReceiverRequest(id, allow, null)));
            await App.Window.Model.RefreshAsync(true);
        }
        finally
        {
            deciding.Remove(id);
            receiversLayout = "";
            RenderReceivers();
        }
    }

    private async void EnlargeQr(object sender, RoutedEventArgs e)
    {
        if (qrPng is null) return;
        var image = new Image { Source = await Bitmap(qrPng), Width = 280, Height = 280, Stretch = Microsoft.UI.Xaml.Media.Stretch.Uniform };
        Microsoft.UI.Xaml.Automation.AutomationProperties.SetName(image, Strings.Get("transfer_qr_accessibility"));
        var panel = new StackPanel { Spacing = 8, HorizontalAlignment = HorizontalAlignment.Center };
        panel.Children.Add(new Border
        {
            Child = image,
            Padding = new(8),
            Background = new Microsoft.UI.Xaml.Media.SolidColorBrush(Microsoft.UI.Colors.White),
            CornerRadius = new(8),
            HorizontalAlignment = HorizontalAlignment.Center,
        });
        panel.Children.Add(new TextBlock { Text = Item.Name, Style = (Style)Application.Current.Resources["BodyStrongTextBlockStyle"], HorizontalAlignment = HorizontalAlignment.Center, TextWrapping = TextWrapping.Wrap });
        panel.Children.Add(new TextBlock
        {
            Text = Strings.Format("format_separated_pair", ("first", Item.Summary), ("second", Strings.Get("transfer_scan_qr"))),
            Style = (Style)Application.Current.Resources["VniDropCaptionTextStyle"],
            HorizontalAlignment = HorizontalAlignment.Center,
            TextAlignment = TextAlignment.Center,
        });
        await App.Window.ShowDialogAsync(new ContentDialog
        {
            Title = Strings.Get("windows_scan_invitation"),
            Content = panel,
            CloseButtonText = Strings.Get("button_close"),
            DefaultButton = ContentDialogButton.Close,
            CloseButtonStyle = (Style)Application.Current.Resources["VniDropDialogAccentButtonStyle"],
            CornerRadius = (CornerRadius)Application.Current.Resources["VniDropCardCornerRadius"],
        });
    }

    private async Task RunAsync(Func<Task> action)
    {
        if (actionRunning) return;
        actionRunning = true;
        Update();
        try { await action(); }
        catch (OperationCanceledException) { }
        catch (Exception ex) { App.Window.Model.Report(ex); }
        finally { actionRunning = false; Update(); }
    }

    private async void SaveInvitation(object sender, RoutedEventArgs e)
    {
        if (Item.Transfer.ticket is { } ticket) await RunAsync(() => WindowsFiles.SaveInvitationAsync(ticket, Item.Name));
    }

    private async void Share(object sender, RoutedEventArgs e)
    {
        if (Item.Transfer.ticket is { } ticket)
            await RunAsync(() => App.Window.NativeShare.ShowInvitationAsync(ticket, Item.Name, CancellationToken.None));
    }

    private async void Activity(object sender, RoutedEventArgs e) => await actions.ActivityAsync();

    private async void Stop(object sender, RoutedEventArgs e)
    {
        if (Item.CanStop)
        {
            var receiving = Requests().FirstOrDefault(r => r.Status == ReceiverStatus.Accepted);
            var body = receiving is { } busy
                ? Strings.Format("windows_stop_sharing_impact", ("device", busy.Value.receiverName ?? busy.Value.receiverDeviceName ?? Strings.Get("transfer_nearby_device")))
                : Strings.Get("windows_stop_sharing_body");
            var result = await App.Window.DialogAsync(
                Strings.Format("mac_stop_sharing_title", ("name", Item.Name)),
                body,
                Strings.Get("send_stop_sharing"),
                intent: DialogIntent.Destructive);
            if (result == ContentDialogResult.Primary) await actions.StopAsync();
        }
        else if (await actions.DeleteAsync()) ClosePage(sender, e);
    }

    private void ClosePage(object sender, RoutedEventArgs e)
    {
        if (!App.Window.GoBack()) App.Window.ShowHome();
    }
}
