using Microsoft.UI.Xaml;
using Microsoft.UI.Xaml.Automation;
using Microsoft.UI.Xaml.Controls;
using VniDrop.Core;
using VniDrop.Native;
using VniDrop.Platform;
using VniDrop.ViewModels;
using Windows.ApplicationModel.DataTransfer;

namespace VniDrop.Views;

public sealed partial class HomePage : Page
{
    private string layout = "";
    // What each row opens, by row key. Rows outlive a refresh, so their click handler looks
    // the action up rather than capturing the item it was first built for.
    private readonly Dictionary<string, Action> opens = new(StringComparer.Ordinal);

    public AppViewModel Model => App.Window.Model;

    public HomePage()
    {
        InitializeComponent();
        KeyboardAcceleratorPlacementMode = Microsoft.UI.Xaml.Input.KeyboardAcceleratorPlacementMode.Hidden;
        Loaded += (_, _) => { layout = ""; Model.Updated += Update; Update(); };
        Unloaded += (_, _) => Model.Updated -= Update;
        var send = new Microsoft.UI.Xaml.Input.KeyboardAccelerator { Key = Windows.System.VirtualKey.N, Modifiers = Windows.System.VirtualKeyModifiers.Control };
        send.Invoked += async (_, args) => { args.Handled = true; await App.Window.ShowDraftAsync(); };
        KeyboardAccelerators.Add(send);
        var receive = new Microsoft.UI.Xaml.Input.KeyboardAccelerator { Key = Windows.System.VirtualKey.O, Modifiers = Windows.System.VirtualKeyModifiers.Control };
        receive.Invoked += async (_, args) => { args.Handled = true; await App.Window.ShowReceiveAsync(); };
        KeyboardAccelerators.Add(receive);
    }

    private void Update()
    {
        var active = ActiveTransfers();
        var devices = Model.Snapshot is { } snapshot ? HomeDevices.Recent(snapshot.Devices) : [];
        var attention = Model.Snapshot is { } current ? HomeAttention.Items(current) : [];
        var next = string.Join("|", active.Select(item => $"{item.Key}:{item.Title}:{item.Detail}"))
            + "#" + string.Join("|", devices.Select(device => $"{device.endpointId}:{SavedDevicesReadModel.DisplayName(device)}:{device.lastAuthenticatedAt}"))
            + "#" + string.Join("|", attention.Select(item => $"{item.Key}:{item.Name}"));
        if (next == layout) return;
        layout = next;

        // Rows are kept and refilled, not rebuilt, so a focused row survives each progress tick.
        opens.Clear();
        // Decisions open the Devices page, which owns Accept, Remember and Decline.
        KeyedViews.Synchronize(AttentionRows.Children, attention,
            item => item.Key, RowKey, item => Row(item.Key),
            (row, item) =>
            {
                opens[RowKey(row)!] = () => App.Window.NavigateTo(typeof(DevicesPage));
                Fill((Button)row, "", item.Name ?? Strings.Get("saved_devices_unnamed"), Strings.Get(item.DetailKey));
            });
        AttentionSection.Visibility = attention.Length == 0 ? Visibility.Collapsed : Visibility.Visible;

        KeyedViews.Synchronize(ActiveRows.Children, active,
            item => item.Key, RowKey, item => Row(item.Key),
            (row, item) =>
            {
                opens[RowKey(row)!] = item.Open;
                Fill((Button)row, item.Glyph, item.Title, item.Detail);
            });
        ActiveSection.Visibility = active.Length == 0 ? Visibility.Collapsed : Visibility.Visible;

        KeyedViews.Synchronize(DeviceRows.Children, devices,
            device => "device:" + device.endpointId, RowKey, device => Row("device:" + device.endpointId),
            (row, device) =>
            {
                var id = device.endpointId;
                opens[RowKey(row)!] = () => App.Window.NavigateTo(typeof(DeviceDetailsPage), id);
                Fill((Button)row, DeviceLabels.Glyph(device.remotePlatform),
                    SavedDevicesReadModel.DisplayName(device) ?? Strings.Get("saved_devices_unnamed"),
                    DeviceLabels.LastSeen(device.lastAuthenticatedAt));
            });
        DevicesEmpty.Visibility = devices.Count == 0 ? Visibility.Visible : Visibility.Collapsed;
    }

    private sealed record ActiveRow(string Key, string Glyph, string Title, string Detail, long CreatedAt, Action Open);

    /// <summary>Everything running, newest first. A saved-device transfer opens its device, whose page owns Cancel.</summary>
    private ActiveRow[] ActiveTransfers()
    {
        var invitations = Model.Transfers.Where(item => item.CanStop).Select(item => new ActiveRow(
            $"transfer:{item.Direction}:{item.Transfer.transferId}",
            DirectionGlyph(item.Direction == InvitationDirection.Send),
            item.Name,
            item.ShowProgress && item.ProgressText.Length > 0 ? item.ProgressText : item.Status,
            item.Transfer.createdAt,
            () => App.Window.ShowTransferDetails(item)));
        if (Model.Snapshot is not { } snapshot) return [.. invitations];
        var direct = TransferPresentation.ActiveTargeted(snapshot.TargetedTransfers).Select(transfer =>
        {
            var peer = SavedDevicesReadModel.PeerEndpointId(transfer);
            var name = SavedDevicesReadModel.DisplayName(snapshot.Devices.FirstOrDefault(device => device.endpointId == peer))
                ?? Strings.Get("saved_devices_unnamed");
            var item = new DeviceTransferItem(transfer, name, mutationBusy: false, receiveRunning: false,
                TransferPresentation.TargetedSenderActivityBytes(Model.SenderProgress, transfer.id, transfer.role, transfer.state));
            var progress = transfer.state == TargetedTransferState.Transferring && item.ProgressVisibility == Visibility.Visible
                ? (item.Progress / 100).ToString("P0") : item.Status;
            return new ActiveRow(
                "targeted:" + transfer.id,
                DirectionGlyph(transfer.role == TargetedTransferRole.Sender),
                item.Title,
                Strings.Format("format_separated_pair", ("first", item.Direction), ("second", progress)),
                transfer.createdAt,
                () => App.Window.NavigateTo(typeof(DeviceDetailsPage), peer));
        });
        return [.. invitations.Concat(direct).OrderByDescending(row => row.CreatedAt)];
    }

    private static string DirectionGlyph(bool sending) => sending ? "\uE724" : "\uE896";

    private static string? RowKey(UIElement row) => (row as FrameworkElement)?.Tag as string;

    private Button Row(string key)
    {
        var row = new Button
        {
            Tag = key,
            MinHeight = 56,
            Padding = new Thickness(14, 8, 14, 8),
            HorizontalAlignment = HorizontalAlignment.Stretch,
            HorizontalContentAlignment = HorizontalAlignment.Stretch,
        };
        row.Click += (_, _) => { if (opens.TryGetValue(key, out var open)) open(); };
        return row;
    }

    private static void Fill(Button row, string glyph, string title, string? detail)
    {
        var text = new StackPanel { VerticalAlignment = VerticalAlignment.Center };
        text.Children.Add(new TextBlock { Text = title, TextTrimming = TextTrimming.CharacterEllipsis });
        if (!string.IsNullOrEmpty(detail))
            text.Children.Add(new TextBlock { Text = detail, Style = (Style)Application.Current.Resources["VniDropCaptionTextStyle"] });
        var content = new Grid { ColumnSpacing = 14 };
        content.ColumnDefinitions.Add(new ColumnDefinition { Width = GridLength.Auto });
        content.ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(1, GridUnitType.Star) });
        content.ColumnDefinitions.Add(new ColumnDefinition { Width = GridLength.Auto });
        content.Children.Add(new FontIcon { Glyph = glyph, FontSize = 20, VerticalAlignment = VerticalAlignment.Center });
        Grid.SetColumn(text, 1);
        content.Children.Add(text);
        var chevron = new FontIcon { Style = (Style)Application.Current.Resources["VniDropChevronIconStyle"] };
        Grid.SetColumn(chevron, 2);
        content.Children.Add(chevron);
        row.Content = content;
        AutomationProperties.SetName(row, detail is null ? title : $"{title}, {detail}");
    }

    private async void SendClicked(object sender, RoutedEventArgs e) => await App.Window.ShowDraftAsync();

    private async void ReceiveClicked(object sender, RoutedEventArgs e) => await App.Window.ShowReceiveAsync();
    private void SettingsClicked(object sender, RoutedEventArgs e) => App.Window.NavigateTo(typeof(SettingsPage));
    private void HistoryClicked(object sender, RoutedEventArgs e) => App.Window.ShowHistory();

    private void DragOverFiles(object sender, DragEventArgs e)
    {
        if (!Model.Ready || !e.DataView.Contains(StandardDataFormats.StorageItems)) return;
        e.AcceptedOperation = DataPackageOperation.Copy;
        DropOverlay.Visibility = Visibility.Visible;
    }

    private void DragLeftFiles(object sender, DragEventArgs e) => DropOverlay.Visibility = Visibility.Collapsed;

    private async void DropFiles(object sender, DragEventArgs e)
    {
        DropOverlay.Visibility = Visibility.Collapsed;
        var deferral = e.GetDeferral();
        try
        {
            if (!Model.Ready || !e.DataView.Contains(StandardDataFormats.StorageItems)) return;
            var items = await e.DataView.GetStorageItemsAsync();
            deferral.Complete(); deferral = null;
            // A single invitation file opens it; anything else is sent.
            if (items.Count == 1 && items[0].Path.EndsWith(".vnd", StringComparison.OrdinalIgnoreCase))
                await App.Window.OpenInvitationAsync(items[0].Path);
            else
                await App.Window.ShowDraftAsync(sources: items.Select(i => WindowsFiles.Source(i.Path)).ToArray());
        }
        catch (Exception ex) { Model.Report(ex); }
        finally { deferral?.Complete(); }
    }
}
