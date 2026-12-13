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
        var active = Model.Transfers.Where(item => item.CanStop).ToArray();
        var devices = Model.Snapshot is { } snapshot ? HomeDevices.Recent(snapshot.Devices) : [];
        var next = string.Join("|", active.Select(item => $"{item.Transfer.transferId}:{item.Direction}:{item.Name}:{item.Status}:{item.ProgressText}"))
            + "#" + string.Join("|", devices.Select(device => $"{device.endpointId}:{SavedDevicesReadModel.DisplayName(device)}:{device.lastAuthenticatedAt}"));
        if (next == layout) return;
        layout = next;

        ActiveRows.Children.Clear();
        foreach (var item in active)
            ActiveRows.Children.Add(Row(item.Direction == InvitationDirection.Send ? "" : "", item.Name,
                item.ShowProgress && item.ProgressText.Length > 0 ? item.ProgressText : item.Status,
                () => App.Window.ShowTransferDetails(item)));
        ActiveSection.Visibility = active.Length == 0 ? Visibility.Collapsed : Visibility.Visible;

        DeviceRows.Children.Clear();
        foreach (var device in devices)
        {
            var id = device.endpointId;
            DeviceRows.Children.Add(Row(PlatformGlyph(device.remotePlatform),
                SavedDevicesReadModel.DisplayName(device) ?? Strings.Get("saved_devices_unnamed"),
                LastSeen(device.lastAuthenticatedAt),
                () => App.Window.NavigateTo(typeof(DeviceDetailsPage), id)));
        }
        DevicesEmpty.Visibility = devices.Count == 0 ? Visibility.Visible : Visibility.Collapsed;
    }

    private static Button Row(string glyph, string title, string? detail, Action open)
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
        var chevron = new FontIcon { Glyph = "", FontSize = 12, VerticalAlignment = VerticalAlignment.Center, Foreground = (Microsoft.UI.Xaml.Media.Brush)Application.Current.Resources["TextFillColorSecondaryBrush"] };
        Grid.SetColumn(chevron, 2);
        content.Children.Add(chevron);
        var row = new Button
        {
            Content = content,
            MinHeight = 56,
            Padding = new Thickness(14, 8, 14, 8),
            HorizontalAlignment = HorizontalAlignment.Stretch,
            HorizontalContentAlignment = HorizontalAlignment.Stretch,
        };
        AutomationProperties.SetName(row, detail is null ? title : $"{title}, {detail}");
        row.Click += (_, _) => open();
        return row;
    }

    private static string PlatformGlyph(DevicePlatform platform) => platform switch
    {
        DevicePlatform.Android or DevicePlatform.Ios => "",
        DevicePlatform.Macos or DevicePlatform.Linux => "",
        DevicePlatform.Windows => "",
        DevicePlatform.Unknown => "",
        _ => throw new ArgumentOutOfRangeException(nameof(platform)),
    };

    private static string? LastSeen(long? milliseconds)
    {
        if (milliseconds is not { } value) return null;
        var seen = DateTimeOffset.FromUnixTimeMilliseconds(value).LocalDateTime;
        var day = HomeDevices.Day(seen, DateTime.Now) switch
        {
            LastSeenDay.Today => Strings.Get("linux_today"),
            LastSeenDay.Yesterday => Strings.Get("linux_yesterday"),
            LastSeenDay.Earlier => seen.ToString(seen.Year == DateTime.Now.Year ? "d MMM" : "d MMM yyyy"),
            _ => throw new ArgumentOutOfRangeException(nameof(milliseconds)),
        };
        return Strings.Format("saved_devices_last_seen", ("time", day));
    }

    private async void SendClicked(object sender, RoutedEventArgs e) => await App.Window.ShowDraftAsync();

    private async void ReceiveClicked(object sender, RoutedEventArgs e) => await App.Window.ShowReceiveAsync();
    private void SettingsClicked(object sender, RoutedEventArgs e) => App.Window.NavigateTo(typeof(SettingsPage));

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
