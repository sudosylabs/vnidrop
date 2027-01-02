using Microsoft.UI.Dispatching;
using Microsoft.UI.Xaml;
using Microsoft.UI.Xaml.Controls;
using Microsoft.UI.Xaml.Media;
using Microsoft.UI.Xaml.Navigation;
using VniDrop.Core;
using VniDrop.Native;
using VniDrop.Platform;
using VniDrop.Services;
using VniDrop.ViewModels;
using VniDrop.Views;
using VniDrop.Views.Settings;

namespace VniDrop;

public sealed partial class MainWindow : Window
{
    public AppViewModel Model { get; }
    [System.Runtime.InteropServices.DllImport("user32.dll")]
    private static extern uint GetDpiForWindow(nint window);
    private readonly DispatcherQueueTimer refreshTimer;
    private readonly HashSet<string> shownRequests = [];
    private bool checkingRequests;
    private bool closing;
    private bool canClose;
    private readonly ExternalInvitationQueue invitations;
    private readonly NativeNotifications notifications;
    private readonly ShellIntegration shell;
    private bool active;
    /// <summary>The window is closed, and VniDrop runs from the notification area.</summary>
    private bool inBackground;
    public NativeShare NativeShare { get; }
    public DialogService Dialogs { get; }

    public MainWindow(string profile, string[] invitations)
    {
        App.Window = this;
        Model = new(profile); notifications = new(profile); this.invitations = new(invitations);
        InitializeComponent();
        Model.PropertyChanged += ModelPropertyChanged;
        Dialogs = new(Root);
        NativeShare = new(this);
        // One compact window: the width is fixed, the height follows the page up to 880 epx.
        var handle = WinRT.Interop.WindowNative.GetWindowHandle(this);
        displayScale = () => GetDpiForWindow(handle) / 96.0;
        var scale = displayScale();
        windowHeight = new(scale, CompactWindowSize.InitialHeight(scale));
        ApplyWindowLimits(scale);
        AppWindow.Resize(new Windows.Graphics.SizeInt32(CompactWindowSize.For(scale).Width, CompactWindowSize.InitialHeight(scale)));
        AppWindow.Changed += (_, args) => { if (args.DidSizeChange) windowHeight.Resized(AppWindow.Size.Height, displayScale()); };
        if (AppWindow.Presenter is Microsoft.UI.Windowing.OverlappedPresenter presenter) presenter.IsMaximizable = false;
        // This arrives while Windows is still resizing the window for the new scale. Resizing inside
        // that leaves the page laid out at the old size, so wait for the next turn.
        Root.Loaded += (_, _) => Root.XamlRoot.Changed += (_, _) => DispatcherQueue.TryEnqueue(FollowDisplayScale);
        var icon = Path.Combine(AppContext.BaseDirectory, "Assets/app-icon.ico");
        AppWindow.SetIcon(icon);
        // The shell calls back inside a window message; dialogs and navigation wait for the next turn.
        shell = new(
            handle,
            icon,
            open: () => DispatcherQueue.TryEnqueue(BringToFront),
            quit: () => DispatcherQueue.TryEnqueue(async () => await QuitAsync()),
            status: () => (ActivityStatus, Model.HasRequests ? Strings.Get("windows_review_requests") : null));
        Closed += (_, _) => shell.Dispose();
        SystemBackdrop = new MicaBackdrop();
        ExtendsContentIntoTitleBar = true;
        AppWindow.TitleBar.PreferredHeightOption = Microsoft.UI.Windowing.TitleBarHeightOption.Tall;
        SetTitleBar(AppTitleBar);
        refreshTimer = DispatcherQueue.CreateTimer(); refreshTimer.Interval = TimeSpan.FromMilliseconds(350);
        // The timer, not each event, notices that a waiting invitation can open: closing a page,
        // a dialog or an error changes nothing in the model.
        refreshTimer.Tick += async (_, _) => { await Model.RefreshAsync(); await DrainInvitationsAsync(); };
        Model.Updated += OnUpdated;
        var back = new Microsoft.UI.Xaml.Input.KeyboardAccelerator
        {
            Key = Windows.System.VirtualKey.Left,
            Modifiers = Windows.System.VirtualKeyModifiers.Menu,
        };
        back.Invoked += (_, args) => args.Handled = GoBack();
        Root.KeyboardAccelerators.Add(back);
        // Ctrl+H opens History, as in Windows browsers.
        var history = new Microsoft.UI.Xaml.Input.KeyboardAccelerator
        {
            Key = Windows.System.VirtualKey.H,
            Modifiers = Windows.System.VirtualKeyModifiers.Control,
        };
        history.Invoked += (_, args) => args.Handled = ShowHistory();
        Root.KeyboardAccelerators.Add(history);
        Activated += (_, args) => active = args.WindowActivationState != WindowActivationState.Deactivated;
        AppWindow.Closing += OnClosing;
        Root.Loaded += async (_, _) => await StartAsync();
        NavigateRoot(typeof(HomePage));
    }
    private readonly Func<double> displayScale;
    private readonly CompactWindowHeight windowHeight;

    // Limits are physical pixels, so a window moved to a display with another scale would keep
    // the old display's size: clipped going up, stretched going down.
    private void FollowDisplayScale()
    {
        if (closing || canClose) return;
        var scale = displayScale();
        if (windowHeight.MoveTo(scale) is not { } height) return;
        ApplyWindowLimits(scale);
        AppWindow.Resize(new Windows.Graphics.SizeInt32(CompactWindowSize.For(scale).Width, height));
    }

    private void ApplyWindowLimits(double scale)
    {
        if (AppWindow.Presenter is not Microsoft.UI.Windowing.OverlappedPresenter presenter) return;
        var limits = CompactWindowSize.For(scale);
        // Widen before narrowing so the minimum never exceeds the maximum in between.
        if (limits.Width > presenter.PreferredMaximumWidth.GetValueOrDefault(int.MaxValue))
        {
            presenter.PreferredMaximumWidth = limits.Width;
            presenter.PreferredMinimumWidth = limits.Width;
        }
        else
        {
            presenter.PreferredMinimumWidth = limits.Width;
            presenter.PreferredMaximumWidth = limits.Width;
        }
        presenter.PreferredMaximumHeight = Math.Max(limits.MaxHeight, presenter.PreferredMinimumHeight.GetValueOrDefault());
        presenter.PreferredMinimumHeight = limits.MinHeight;
        presenter.PreferredMaximumHeight = limits.MaxHeight;
    }

    private async Task StartAsync(bool reset = false)
    {
        await Model.StartAsync(reset);
        await FinishStartupAsync();
    }

    private async Task FinishStartupAsync()
    {
        if (!Model.Ready) return;
        Startup.Visibility = Visibility.Collapsed;
        ApplyAppearance(); refreshTimer.Start();
        await DrainInvitationsAsync();
    }
    public void ApplyAppearance()
    {
        Root.RequestedTheme = Model.Preferences.Theme switch
        { "Light" => ElementTheme.Light, "Dark" => ElementTheme.Dark, _ => ElementTheme.Default };
        AppWindow.TitleBar.PreferredTheme = Model.Preferences.Theme switch
        { "Light" => Microsoft.UI.Windowing.TitleBarTheme.Light, "Dark" => Microsoft.UI.Windowing.TitleBarTheme.Dark, _ => Microsoft.UI.Windowing.TitleBarTheme.UseDefaultAppMode };
    }

    private void ModelPropertyChanged(object? sender, System.ComponentModel.PropertyChangedEventArgs args)
    {
        if (args.PropertyName is not (nameof(AppViewModel.Ready) or nameof(AppViewModel.Maintaining))) return;
        if (DispatcherQueue.HasThreadAccess) UpdateInteractionState();
        else DispatcherQueue.TryEnqueue(UpdateInteractionState);
    }

    private void UpdateInteractionState()
    {
        ContentFrame.IsEnabled = CanNavigate;
        AppTitleBar.IsEnabled = CanNavigate;
        AppTitleBar.IsBackButtonEnabled = CanNavigate && ContentFrame.CanGoBack;
    }

    private bool CanNavigate => WindowInteractionPolicy.AllowsNavigation(Model.Ready, Model.Maintaining, closing);

    private void NavigateRoot(Type pageType, object? parameter = null)
    {
        ContentFrame.Navigate(pageType, parameter);
        ContentFrame.BackStack.Clear();
        UpdateInteractionState();
    }

    public void NavigateTo(Type pageType, object? parameter = null) => ContentFrame.Navigate(pageType, parameter);

    public bool GoBack()
    {
        if (!CanNavigate || Dialogs.HasActiveDialog) return false;
        if (!ContentFrame.CanGoBack || ContentFrame.Content is ReceivePage { IsReceiving: true }) return false;
        ContentFrame.GoBack();
        return true;
    }

    private void TitleBarBackRequested(TitleBar sender, object args) => GoBack();

    private void FrameNavigated(object sender, NavigationEventArgs e)
    {
        UpdateInteractionState();
    }

    /// Home is the only root; every other page is pushed on top of it.
    public void ShowHome() => NavigateRoot(typeof(HomePage));

    /// <summary>History sits one level above Home, so Back always returns there.</summary>
    public bool ShowHistory()
    {
        if (!WindowInteractionPolicy.AllowsHistoryShortcut(
                CanNavigate,
                Dialogs.HasActiveDialog,
                receiving: ContentFrame.Content is ReceivePage { IsReceiving: true },
                preparingShare: ContentFrame.Content is DraftPage { IsBusy: true })) return false;
        if (ContentFrame.Content is HistoryPage) return true;
        ShowHome();
        NavigateTo(typeof(HistoryPage));
        return true;
    }

    public void ShowTransferDetails(TransferItem item)
    {
        if (item.Direction == InvitationDirection.Receive)
            NavigateTo(typeof(ReceivePage), new ReceiveRequest(null, item.Transfer.transferId));
        else
            NavigateTo(typeof(TransferDetailsPage), item);
    }

    public void ShowDevices()
    {
        if (ContentFrame.Content is DevicesPage) return;
        NavigateTo(typeof(DevicesPage));
    }
    public Task ShowDraftAsync(SavedDevice? receiver = null, IReadOnlyList<DraftSource>? sources = null)
    {
        if (Dialogs.HasActiveDialog || !Model.Ready || ContentFrame.Content is DraftPage) return Task.CompletedTask;
        NavigateTo(typeof(DraftPage), new DraftRequest(receiver, sources));
        return Task.CompletedTask;
    }

    public Task CompleteDraftAsync(object? result)
    {
        if (result is ShareResult share && Model.Outgoing.FirstOrDefault(t => t.Transfer.transferId == share.transferId) is { } item)
        {
            ShowHome();
            ShowTransferDetails(item);
        }
        else if (result is not null)
        {
            ShowHome();
            ShowDevices();
        }
        else if (ContentFrame.CanGoBack) ContentFrame.GoBack();
        else ShowHome();
        return Task.CompletedTask;
    }
    public Task ShowReceiveAsync(string? ticket = null) => TakeInvitationAsync(ticket);

    /// <summary>
    /// Opens the receive page on <paramref name="ticket"/>. Completes once the page has taken it
    /// (review or error shown, or the page left), with false when the page could not be opened.
    /// </summary>
    private Task<bool> TakeInvitationAsync(string? ticket)
    {
        if (Dialogs.HasActiveDialog || !Model.Ready) return Task.FromResult(false);
        // A running receive keeps its page; it is not replaced by another invitation.
        if (ContentFrame.Content is ReceivePage { IsReceiving: true }) return Task.FromResult(false);
        var request = new ReceiveRequest(ticket);
        var replacing = ContentFrame.Content is ReceivePage;
        NavigateTo(typeof(ReceivePage), request);
        // The replaced page is finished with; Back must not ask about its invitation again.
        if (replacing && ContentFrame.Content is ReceivePage { Request: var shown } && ReferenceEquals(shown, request))
        {
            ContentFrame.BackStack.RemoveAt(ContentFrame.BackStack.Count - 1);
            UpdateInteractionState();
        }
        if (ContentFrame.Content is not ReceivePage page || !ReferenceEquals(page.Request, request)) request.Taken.TrySetResult(false);
        return request.Taken.Task;
    }
    public void EnableNavigation(bool enabled) => AppTitleBar.IsBackButtonEnabled = enabled && CanNavigate && ContentFrame.CanGoBack;
    public async Task OpenInvitationAsync(string path)
    {
        invitations.Enqueue(path);
        await DrainInvitationsAsync();
    }
    // An opened invitation waits for a dialog to close, a share being prepared to finish
    // (leaving would cancel it) and an undecided or running receive (it would be replaced).
    // The refresh timer drains it again.
    private bool CanShowExternalInvitation() =>
        Model.Ready && !closing && !Dialogs.HasActiveDialog &&
        ContentFrame.Content is not DraftPage { IsBusy: true } and not ReceivePage { CanTakeInvitation: false };

    private Task DrainInvitationsAsync() => invitations.DrainAsync(
        CanShowExternalInvitation,
        InvitationDocument.ReadAsync,
        TakeInvitationAsync,
        Model.Report);
    public Task<ContentDialogResult> DialogAsync(
        string title,
        object content,
        string primary,
        string? secondary = null,
        DialogIntent intent = DialogIntent.Standard,
        DialogPriority priority = DialogPriority.Standard,
        Func<bool>? canShow = null,
        string? close = null) =>
        Dialogs.DecideAsync(title, content, primary, secondary, intent, priority, canShow, close);

    public Task<ContentDialogResult> ShowDialogAsync(ContentDialog dialog) => Dialogs.ShowAsync(dialog);

    private async void OnUpdated()
    {
        if (Model.Snapshot is { } snapshot)
        {
            var receives = Model.RunningReceives();
            notifications.Update(snapshot, receives, Model.Preferences.Notifications, background: !active, Model.Preferences.NotificationTopics);
            shell.SetStatus(ActivityStatus);
            shell.SetProgress(TransferActivity.Taskbar(receives, TransferActivity.IsSending(snapshot, Model.SenderProgress, VnidropMethods.ReceiverProgressKey)));
        }
        Dialogs.HideSettled();
        // A closed window cannot show a question; it asks when the window opens again.
        if (Model.Ready && !checkingRequests && !closing && !inBackground) await CheckRequestsAsync();
        await DrainInvitationsAsync();
    }

    private string? ActivityStatus => Model.HasActiveTransfers
        ? Strings.Plural("background_active_transfers", (ulong)Model.ActiveTransfers) : null;

    /// <summary>Opens the window from the notification area, the taskbar or behind other windows.</summary>
    public void BringToFront()
    {
        var returning = inBackground;
        inBackground = false;
        if (returning) AppWindow.Show();
        if (AppWindow.Presenter is Microsoft.UI.Windowing.OverlappedPresenter { State: Microsoft.UI.Windowing.OverlappedPresenterState.Minimized } presenter)
            presenter.Restore();
        Activate();
        ShellIntegration.BringToForeground(WinRT.Interop.WindowNative.GetWindowHandle(this));
        if (returning) OnUpdated();
    }

    private void ContinueInBackground()
    {
        inBackground = true;
        active = false;
        AppWindow.Hide();
        OnUpdated();
    }

    /// <summary>Answers the question a notification asked, without opening the window unless something is wrong.</summary>
    public async Task AnswerNotificationAsync(NotificationAnswer answer)
    {
        if (closing) return;
        if (!Model.Ready || Model.Snapshot is not { } snapshot || !answer.IsPending(snapshot))
        {
            BringToFront();
            return;
        }
        var answered = answer.Question switch
        {
            NotificationQuestion.ReceiverRequest => await RespondToRequestAsync(answer.Id, answer.Accepted),
            NotificationQuestion.SavedDeviceOffer => await RespondToOfferAsync(answer.Id, answer.Accepted),
            NotificationQuestion.PairingRequest => await RespondToPairingAsync(answer.Id, answer.Accepted),
            _ => throw new ArgumentOutOfRangeException(nameof(answer)),
        };
        if (!answered) BringToFront();
    }

    private Task<bool> RespondToRequestAsync(string requestId, bool accepted) =>
        Model.PerformAsync(() => Model.Session.RunAsync(core => core.RespondReceiverRequest(requestId, accepted, null)));

    private Task<bool> RespondToOfferAsync(string transferId, bool accepted) => Model.PerformAsync(async () =>
    {
        var response = await Model.Session.RunAsync(core => core.RespondToTargetedOffer(transferId, accepted));
        if (response is TargetedOfferResponse.Approved approved)
            Model.StartTargetedReceive(approved.transferId, resume: false);
    });

    private async Task<bool> RespondToPairingAsync(string peerEndpointId, bool accepted)
    {
        var applied = false;
        if (!await Model.PerformAsync(async () => applied = await Model.Session.RunAsync(core =>
            core.RespondToDevicePairing(peerEndpointId, accepted)))) return false;
        if (!applied) Model.Report("pairing_response_unsuccessful");
        return applied;
    }

    private async Task CheckRequestsAsync()
    {
        checkingRequests = true;
        try
        {
            while (Model.Ready && !closing && Model.Snapshot is { } snapshot)
            {
                var pendingRequests = snapshot.Requests
                    .Where(candidate => candidate.Status == ReceiverStatus.Requested)
                    .ToArray();
                var request = pendingRequests.FirstOrDefault(candidate =>
                    !shownRequests.Contains("invitation:" + candidate.Value.id));
                if (request is not null)
                {
                    var key = "invitation:" + request.Value.id;
                    shownRequests.Add(key);
                    // The invitation page answers its own receivers inline.
                    if (ContentFrame.Content is TransferDetailsPage page && page.TransferId == request.Value.transferId) continue;
                    var position = Array.IndexOf(pendingRequests, request) + 1;
                    var result = await DialogAsync(
                        Strings.Get("approval_connection_request"),
                        ApprovalContent(
                            Strings.Format(
                                "approval_request_body",
                                ("receiver", request.Value.receiverName ?? request.Value.receiverDeviceName ?? Strings.Get("approval_nearby_device")),
                                ("transferName", request.Value.transferName)),
                            request.Value.remoteEndpointId,
                            position,
                            pendingRequests.Length),
                        Strings.Get("button_approve"),
                        Strings.Get("button_refuse"),
                        intent: DialogIntent.Consent,
                        priority: DialogPriority.Attention,
                        canShow: () => Model.Snapshot?.Requests.Any(candidate =>
                            candidate.Value.id == request.Value.id && candidate.Status == ReceiverStatus.Requested) == true);
                    if (!Model.Ready || closing || result == ContentDialogResult.None)
                    {
                        return;
                    }

                    var success = await RespondToRequestAsync(request.Value.id, result == ContentDialogResult.Primary);
                    if (!success)
                    {
                        shownRequests.Remove(key);
                        return;
                    }
                    continue;
                }
                var offer = snapshot.Offers.FirstOrDefault(candidate =>
                    !shownRequests.Contains("offer:" + candidate.transferId));
                if (offer is not null)
                {
                    var key = "offer:" + offer.transferId;
                    shownRequests.Add(key);
                    var sender = snapshot.Devices.FirstOrDefault(d => d.endpointId == offer.senderEndpointId);
                    var name = sender?.localLabel ?? sender?.remoteDisplayName ?? Strings.Get("saved_devices_unnamed");
                    var result = await DialogAsync(
                        Strings.Get("targeted_offer_title"),
                        PromptContent(
                            Strings.Format("targeted_offer_body", ("device", name), ("transferName", offer.transferName)),
                            Strings.Format("saved_devices_transfer_files", ("count", offer.fileCount), ("size", Strings.Size(offer.totalSize)))),
                        Strings.Get("button_receive"),
                        Strings.Get("button_refuse"),
                        intent: DialogIntent.Consent,
                        priority: DialogPriority.Attention,
                        canShow: () => Model.Snapshot?.Offers.Any(candidate =>
                            candidate.transferId == offer.transferId) == true);
                    if (!Model.Ready || closing || result == ContentDialogResult.None)
                    {
                        return;
                    }

                    var success = await RespondToOfferAsync(offer.transferId, result == ContentDialogResult.Primary);
                    if (!success)
                    {
                        shownRequests.Remove(key);
                        return;
                    }
                    continue;
                }
                var pairing = PairingPromptPolicy.Next(
                    snapshot.Relationships,
                    snapshot.RememberableDevices,
                    shownRequests);
                if (pairing is null)
                {
                    return;
                }

                shownRequests.Add(pairing.Key);
                var deviceName = PairingDeviceName(snapshot, pairing);
                var pairingResult = pairing.Kind == PairingPromptKind.IncomingRequest
                    ? await DialogAsync(
                        Strings.Get("pairing_request_title"),
                        Strings.Format("pairing_request_body", ("device", deviceName)),
                        Strings.Get("pairing_accept"),
                        Strings.Get("saved_devices_decline_action"),
                        intent: DialogIntent.Consent,
                        priority: DialogPriority.Attention,
                        canShow: () => PairingStillPending(Model.Snapshot, pairing),
                        close: Strings.Get("pairing_decline"))
                    : await DialogAsync(
                        Strings.Get("pairing_allow_title"),
                        PromptContent(deviceName, Strings.Get("pairing_allow_body"), emphasizePrimary: true),
                        Strings.Get("saved_devices_remember_action"),
                        Strings.Get("saved_devices_decline_action"),
                        intent: DialogIntent.Consent,
                        priority: DialogPriority.Attention,
                        canShow: () => PairingStillPending(Model.Snapshot, pairing),
                        close: Strings.Get("pairing_decline"));
                // Not now (the close button) answers nothing: the key stays shown for this
                // session and the decision stays on Home and Devices.
                if (!Model.Ready || closing || pairingResult == ContentDialogResult.None)
                {
                    return;
                }

                var applied = true;
                var pairingSuccess = await Model.PerformAsync(async () =>
                {
                    if (pairing.Kind == PairingPromptKind.IncomingRequest)
                    {
                        applied = await Model.Session.RunAsync(core => core.RespondToDevicePairing(
                            pairing.PeerEndpointId,
                            pairingResult == ContentDialogResult.Primary));
                    }
                    else if (pairingResult == ContentDialogResult.Primary)
                    {
                        applied = await Model.Session.RunAsync(core =>
                            core.RequestSavedDevicePairing(pairing.PeerEndpointId));
                    }
                    else
                    {
                        await Model.Session.RunAsync(core =>
                            core.DeclinePairingEligibility(pairing.PeerEndpointId));
                    }
                });
                if (!pairingSuccess)
                {
                    // The failure was reported; ask again on the next refresh.
                    shownRequests.Remove(pairing.Key);
                    return;
                }
                if (!applied)
                {
                    // The call worked but nothing happened. Keep the key so the same question is
                    // not asked again at once; the refreshed lists show what remains to decide.
                    Model.Report(pairing.Kind == PairingPromptKind.IncomingRequest
                        ? "pairing_response_unsuccessful"
                        : "pairing_request_unsuccessful");
                    return;
                }
            }
        }
        finally { checkingRequests = false; }
    }

    private static string PairingDeviceName(CoreSnapshot snapshot, PairingPromptCandidate pairing)
    {
        var name = DeviceNames.For(snapshot, pairing.PeerEndpointId, pairing.RemoteDisplayName);
        if (name != pairing.PeerEndpointId)
        {
            return name;
        }

        return pairing.PeerEndpointId.Length <= 12
            ? pairing.PeerEndpointId
            : pairing.PeerEndpointId[..8] + "…";
    }

    private static bool PairingStillPending(CoreSnapshot? snapshot, PairingPromptCandidate pairing) =>
        snapshot is not null && PairingPromptPolicy.IsPending(
            pairing,
            snapshot.Relationships,
            snapshot.RememberableDevices);

    private static StackPanel ApprovalContent(string body, string endpointId, int position, int count)
    {
        var content = new StackPanel { Spacing = 10, MaxWidth = 520 };
        content.Children.Add(new TextBlock { Text = body, TextWrapping = TextWrapping.Wrap });
        content.Children.Add(new Border
        {
            Style = (Style)Application.Current.Resources["VniDropCodeBlockStyle"],
            Child = new TextBlock
            {
                Text = Strings.Format("approval_endpoint_id", ("deviceId", endpointId)),
                FontFamily = new Microsoft.UI.Xaml.Media.FontFamily("Cascadia Mono, Consolas"),
                TextWrapping = TextWrapping.Wrap,
                IsTextSelectionEnabled = true,
                Style = (Style)Application.Current.Resources["VniDropCaptionTextStyle"],
            },
        });
        var scope = Strings.Get("approval_scope_note");
        content.Children.Add(new TextBlock
        {
            Text = count > 1 ? Strings.Format("approval_request_position", ("position", position), ("count", count)) + " · " + scope : scope,
            TextWrapping = TextWrapping.Wrap,
            Style = (Style)Application.Current.Resources["VniDropCaptionTextStyle"],
        });
        return content;
    }

    private static StackPanel PromptContent(
        string primaryText,
        string secondaryText,
        bool emphasizePrimary = false)
    {
        var primary = new TextBlock
        {
            Text = primaryText,
            TextWrapping = TextWrapping.Wrap,
        };
        if (emphasizePrimary)
        {
            primary.FontWeight = Microsoft.UI.Text.FontWeights.SemiBold;
        }

        var secondary = new TextBlock
        {
            Text = secondaryText,
            TextWrapping = TextWrapping.Wrap,
            Style = (Style)Application.Current.Resources["VniDropSecondaryTextStyle"],
        };
        var content = new StackPanel { Spacing = 8, MaxWidth = 520 };
        content.Children.Add(primary);
        content.Children.Add(secondary);
        return content;
    }
    private async void ReviewRequests(object sender, RoutedEventArgs e)
    {
        ShowDevices();
        shownRequests.Clear();
        if (!checkingRequests) await CheckRequestsAsync();
    }
    private void ErrorClosed(InfoBar sender, InfoBarClosedEventArgs args) => Model.ClearError();
    public Visibility Hidden(bool value) => value ? Visibility.Collapsed : Visibility.Visible;
    private async void RetryStartup(object sender, RoutedEventArgs e) => await StartAsync();

    // The Network page needs a running core, so the error page asks for the same choices here.
    private async void StartupNetworkSettings(object sender, RoutedEventArgs e)
    {
        if (Model.StartupPreferences is not { } saved) return;
        var modes = new[] { CoreRelayMode.Automatic, CoreRelayMode.LocalOnly, CoreRelayMode.CustomWithDirectFallback, CoreRelayMode.StrictCustom };
        var choices = new RadioButtons { Header = Strings.Get("settings_network_title") };
        foreach (var key in new[] { "relay_mode_automatic", "relay_mode_local_only", "relay_mode_custom_direct_fallback", "relay_mode_custom" })
            choices.Items.Add(Strings.Get(key));
        choices.SelectedIndex = Array.IndexOf(modes, saved.RelayMode);
        var urls = new TextBox
        {
            Header = Strings.Get("relay_custom_urls_label"),
            Text = string.Join("\r", saved.RelayUrls),
            AcceptsReturn = true,
            TextWrapping = TextWrapping.Wrap,
            MinHeight = 80,
        };
        void Render() => urls.IsEnabled = RelaySettingsPolicy.UsesCustomUrls(modes[Math.Max(choices.SelectedIndex, 0)]);
        choices.SelectionChanged += (_, _) => Render();
        Render();
        var content = new StackPanel { Spacing = 12, MinWidth = 320 };
        content.Children.Add(choices);
        content.Children.Add(urls);
        if (await DialogAsync(Strings.Get("startup_network_settings"), content, Strings.Get("relay_apply"), Strings.Get("button_cancel")) != ContentDialogResult.Primary) return;
        var mode = modes[Math.Max(choices.SelectedIndex, 0)];
        var entered = urls.Text.Split(['\r', '\n'], StringSplitOptions.RemoveEmptyEntries | StringSplitOptions.TrimEntries);
        // Shown on the error page, which keeps this button for another try.
        if (!RelaySettingsPolicy.TryNormalize(mode, entered, saved.RelayUrls, out var normalized))
        {
            Model.Report(new InvalidDataException("windows_relay_invalid"));
            return;
        }
        await Model.StartWithNetworkAsync(mode, normalized);
        await FinishStartupAsync();
    }

    private async void ResetIdentity(object sender, RoutedEventArgs e)
    {
        if (await DialogAsync(Strings.Get("app_identity_reset_title"), Strings.Get("app_identity_reset_confirmation"), Strings.Get("app_identity_reset_action"), intent: DialogIntent.Destructive) == ContentDialogResult.Primary)
            await StartAsync(true);
    }
    private async void OnClosing(Microsoft.UI.Windowing.AppWindow sender, Microsoft.UI.Windowing.AppWindowClosingEventArgs args)
    {
        if (canClose) return;
        args.Cancel = true;
        if (Model.Ready && !closing && Model.Preferences.KeepRunning && shell.IconVisible) { ContinueInBackground(); return; }
        if (Dialogs.HasActiveDialog) { Dialogs.HideActive(); return; }
        if (ContentFrame.Content is DraftPage { IsBusy: true } draft) { draft.CancelPreparation(); return; }
        await QuitAsync();
    }

    private async Task QuitAsync()
    {
        if (closing || canClose) return;
        closing = true;
        var preferenceWritesPaused = false;
        var keepRunning = false;
        UpdateInteractionState();
        try
        {
            // Quit in the notification area can find a dialog open.
            Dialogs.HideActive();
            await Dialogs.WaitForIdleAsync();
            if (ContentFrame.Content is PreferencesPage preferences && !await preferences.FlushAsync()) { ShowProblem(); return; }
            Model.PausePreferenceWrites();
            preferenceWritesPaused = true;
            await Model.FlushPreferenceWritesAsync();
            await Model.WaitForMaintenanceAsync();
            if (Model.Ready)
            {
                var facts = await Model.Session.RunAsync(c => c.RuntimeObligationFacts());
                if (facts.activeInvitationTransfers + facts.activeTargetedTransfers + facts.invitationProviderAvailability + facts.targetedProviderAvailability + facts.targetedPreparations > 0)
                {
                    // Quit was chosen with the window closed: it is already running there.
                    var offerBackground = !inBackground && shell.IconVisible;
                    if (inBackground) BringToFront();
                    var content = CloseContent(offerBackground, () => { keepRunning = true; Dialogs.HideActive(); });
                    if (await DialogAsync(Strings.Get("windows_close_title"), content, Strings.Get("button_close"), intent: DialogIntent.Destructive) != ContentDialogResult.Primary) return;
                }
            }
            refreshTimer.Stop(); NativeShare.Dispose();
            await notifications.WithdrawAsync();
            await Model.Session.DisposeAsync();
            canClose = true; Close();
        }
        catch (Exception ex) { Model.Report(ex); ShowProblem(); }
        finally
        {
            if (!canClose && preferenceWritesPaused) Model.ResumePreferenceWrites();
            closing = false;
            if (!canClose) UpdateInteractionState();
        }
        if (keepRunning) ContinueInBackground();
    }

    // A problem that stops Quit is reported in the window.
    private void ShowProblem()
    {
        if (inBackground) BringToFront();
    }

    private static StackPanel CloseContent(bool offerBackground, Action continueInBackground)
    {
        var content = new StackPanel { Spacing = 16, MaxWidth = 520 };
        content.Children.Add(new TextBlock { Text = Strings.Get("windows_close_body"), TextWrapping = TextWrapping.Wrap });
        if (!offerBackground) return content;
        var background = new Button
        {
            Content = new TextBlock { Text = Strings.Get("windows_keep_running_tray"), TextWrapping = TextWrapping.Wrap, TextAlignment = TextAlignment.Center },
            HorizontalAlignment = HorizontalAlignment.Stretch,
            Style = (Style)Application.Current.Resources["VniDropSecondaryButtonStyle"],
        };
        Microsoft.UI.Xaml.Automation.AutomationProperties.SetAutomationId(background, "KeepRunningButton");
        background.Click += (_, _) => continueInBackground();
        content.Children.Add(background);
        return content;
    }
}
