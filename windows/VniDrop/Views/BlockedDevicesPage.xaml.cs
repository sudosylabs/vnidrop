using System.Collections.ObjectModel;
using Microsoft.UI.Xaml;
using Microsoft.UI.Xaml.Controls;
using VniDrop.Core;
using VniDrop.ViewModels;

namespace VniDrop.Views;

public sealed partial class BlockedDevicesPage : Page
{
    private readonly HashSet<string> busy = [];
    private readonly ObservableCollection<DeviceActionRowItem> items = [];
    private bool leaving;

    public BlockedDevicesPage()
    {
        InitializeComponent();
        BlockedItems.ItemsSource = items;
        Loaded += (_, _) => { App.Window.Model.Updated += Update; Update(); };
        Unloaded += (_, _) => App.Window.Model.Updated -= Update;
    }

    private void Update()
    {
        if (leaving || App.Window.Model.Snapshot is not { } snapshot) return;
        if (snapshot.BlockedDevices.Length == 0)
        {
            leaving = true;
            // Nothing is left to unblock; return to Devices instead of showing an empty card.
            if (!App.Window.GoBack()) App.Window.ShowDevices();
            return;
        }
        DeviceListRows.Synchronize(
            items,
            snapshot.BlockedDevices.Select(endpoint => DeviceActionRowItem.Blocked(endpoint, busy.Contains(endpoint))).ToArray(),
            item => item.Key);
    }

    private async void Unblock(object sender, RoutedEventArgs e)
    {
        if (sender is not FrameworkElement { Tag: DeviceActionRowItem item } || !busy.Add(item.EndpointId)) return;
        Update();
        try
        {
            await App.Window.Model.PerformAsync(() => App.Window.Model.Session.RunAsync(core => core.UnblockDevice(item.EndpointId)));
        }
        finally
        {
            busy.Remove(item.EndpointId);
            Update();
        }
    }
}
