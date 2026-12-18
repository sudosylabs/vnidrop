using System.Collections.ObjectModel;
using Microsoft.UI.Xaml;
using Microsoft.UI.Xaml.Controls;
using VniDrop.Core;
using VniDrop.Native;
using VniDrop.Platform;
using VniDrop.ViewModels;

namespace VniDrop.Views;

public sealed partial class DevicesPage : Page
{
    private readonly HashSet<string> busy = [];
    private readonly ObservableCollection<SavedDeviceItem> savedItems = [];
    private readonly ObservableCollection<DeviceActionRowItem> reviewItems = [];
    private readonly ObservableCollection<DeviceActionRowItem> blockedItems = [];
    private string? selectedEndpointId;
    private bool isWide;
    private bool rendering;
    private bool subscribed;

    public DevicesPage()
    {
        InitializeComponent();
        SavedDevices.ItemsSource = savedItems;
        ReviewItems.ItemsSource = reviewItems;
        BlockedItems.ItemsSource = blockedItems;
        Loaded += OnLoaded;
        Unloaded += OnUnloaded;
        SizeChanged += PageSizeChanged;
        DetailsView.BusyChanged += DetailsBusyChanged;
        DetailsView.DeviceUnavailable += DetailsUnavailable;
    }

    private void OnLoaded(object sender, RoutedEventArgs e)
    {
        if (!subscribed)
        {
            App.Window.Model.Updated += ModelUpdated;
            subscribed = true;
        }
        Update();
    }

    private void OnUnloaded(object sender, RoutedEventArgs e)
    {
        if (subscribed)
        {
            App.Window.Model.Updated -= ModelUpdated;
            subscribed = false;
        }
    }

    private void ModelUpdated()
    {
        if (!DispatcherQueue.HasThreadAccess)
        {
            DispatcherQueue.TryEnqueue(Update);
            return;
        }
        Update();
    }

    private void Update()
    {
        if (App.Window.Model.Snapshot is not { } snapshot)
        {
            return;
        }

        var pending = snapshot.Relationships
            .Where(relationship => relationship.state is DeviceRelationshipState.PendingIncoming or DeviceRelationshipState.PendingOutgoing)
            .Select(relationship => DeviceActionRowItem.Pending(
                relationship,
                DeviceNames.For(snapshot, relationship.remoteEndpointId, relationship.remoteDisplayName),
                busy.Contains($"relationship:{relationship.remoteEndpointId}"),
                PairingDecisions.CanRetry(relationship, snapshot.EligibleDevices)))
            .ToArray();
        var eligible = snapshot.RememberableDevices
            .Select(candidate => DeviceActionRowItem.Eligible(
                candidate,
                string.IsNullOrWhiteSpace(candidate.remoteDisplayName)
                    ? DeviceNames.For(snapshot, candidate.peerEndpointId)
                    : candidate.remoteDisplayName,
                busy.Contains($"eligibility:{candidate.peerEndpointId}")))
            .ToArray();
        var review = pending.Concat(eligible).ToArray();

        var devices = snapshot.Devices
            .Select(device =>
            {
                var transfers = snapshot.TargetedTransfers
                    .Where(transfer => transfer.state != TargetedTransferState.Deleted && PeerId(transfer) == device.endpointId)
                    .ToArray();
                return new SavedDeviceItem(
                    device,
                    transfers.Length,
                    TransferPresentation.DeviceAttention(transfers),
                    DetailsView.IsBusy($"device:{device.endpointId}"));
            })
            .ToArray();

        rendering = true;
        try
        {
            DeviceListRows.Synchronize(reviewItems, review, item => item.Key);
            ReviewHeading.Text = Strings.Format("linux_device_attention", ("count", review.Length));
            ReviewSection.Visibility = review.Length == 0 ? Visibility.Collapsed : Visibility.Visible;
            DeviceListRows.Synchronize(
                blockedItems,
                snapshot.BlockedDevices.Select(endpoint => DeviceActionRowItem.Blocked(endpoint, busy.Contains($"blocked:{endpoint}"))).ToArray(),
                item => item.Key);
            BlockedEmpty.Visibility = blockedItems.Count == 0 ? Visibility.Visible : Visibility.Collapsed;
            BlockedCard.Visibility = blockedItems.Count == 0 ? Visibility.Collapsed : Visibility.Visible;
            DeviceListRows.Synchronize(savedItems, devices, item => item.Id);
            SavedEmpty.Visibility = savedItems.Count == 0 ? Visibility.Visible : Visibility.Collapsed;
        }
        finally
        {
            rendering = false;
        }

        ApplyResponsiveLayout();
    }

    private void PageSizeChanged(object sender, SizeChangedEventArgs e) => ApplyResponsiveLayout();

    private void ApplyResponsiveLayout()
    {
        if (ActualWidth <= 0)
        {
            return;
        }

        var maximumWidth = (double)Application.Current.Resources["VniDropPageMaxWidth"];
        var availableWidth = Math.Max(0, PageRoot.ActualWidth - PageRoot.Padding.Left - PageRoot.Padding.Right);
        BodyGrid.Width = Math.Min(maximumWidth, availableWidth);
        isWide = BodyGrid.Width >= 960;

        var showDetails = isWide && savedItems.Count > 0;
        PaneDividerColumn.Width = showDetails ? new GridLength(37) : new GridLength(0);
        DetailsColumn.Width = showDetails ? new GridLength(420) : new GridLength(0);
        PaneDivider.Visibility = showDetails ? Visibility.Visible : Visibility.Collapsed;
        DetailsHost.Visibility = showDetails ? Visibility.Visible : Visibility.Collapsed;

        if (showDetails)
        {
            var selected = savedItems.FirstOrDefault(item => item.Id == selectedEndpointId) ?? savedItems[0];
            selectedEndpointId = selected.Id;
            rendering = true;
            SavedDevices.SelectedItem = selected;
            rendering = false;
            DetailsView.ShowDevice(selected.Id);
        }
        else
        {
            DetailsView.ShowDevice(null);
        }
    }

    private void DeviceSelectionChanged(object sender, SelectionChangedEventArgs e)
    {
        if (rendering || !isWide || SavedDevices.SelectedItem is not SavedDeviceItem selected)
        {
            return;
        }

        selectedEndpointId = selected.Id;
        DetailsView.ShowDevice(selected.Id);
    }

    private void DeviceClicked(object sender, ItemClickEventArgs e)
    {
        if (e.ClickedItem is not SavedDeviceItem item)
        {
            return;
        }

        selectedEndpointId = item.Id;
        if (isWide)
        {
            DetailsView.ShowDevice(item.Id);
        }
        else
        {
            App.Window.NavigateTo(typeof(DeviceDetailsPage), item.Id);
        }
    }

    private void DeviceRowLoaded(object sender, RoutedEventArgs e)
    {
        if (sender is FrameworkElement { Tag: SavedDeviceItem item } target)
        {
            target.ContextFlyout = DetailsView.BuildDeviceMenu(item);
        }
    }

    private void DeviceMore(object sender, RoutedEventArgs e)
    {
        if (sender is FrameworkElement { Tag: SavedDeviceItem item } target)
        {
            DetailsView.BuildDeviceMenu(item).ShowAt(target);
        }
    }

    private async void ActionPrimary(object sender, RoutedEventArgs e)
    {
        if (sender is FrameworkElement { Tag: DeviceActionRowItem item })
        {
            await ExecutePageActionAsync(item, item.PrimaryAction);
        }
    }

    private async void ActionSecondary(object sender, RoutedEventArgs e)
    {
        if (sender is FrameworkElement { Tag: DeviceActionRowItem item })
        {
            await ExecutePageActionAsync(item, item.SecondaryAction);
        }
    }

    private async Task ExecutePageActionAsync(DeviceActionRowItem item, DevicePageAction action)
    {
        if (action == DevicePageAction.None || !busy.Add(item.Key))
        {
            return;
        }

        Update();
        try
        {
            // `false` means the call worked but nothing happened (declined, expired, already
            // answered): report it rather than passing it as success.
            var applied = true;
            var succeeded = await App.Window.Model.PerformAsync(async () => applied = await App.Window.Model.Session.RunAsync(core =>
            {
                switch (action)
                {
                    case DevicePageAction.AcceptPairing:
                        return core.RespondToDevicePairing(item.EndpointId, true);
                    case DevicePageAction.DeclinePairing:
                        return core.RespondToDevicePairing(item.EndpointId, false);
                    case DevicePageAction.RequestPairing:
                        return core.RequestSavedDevicePairing(item.EndpointId);
                    case DevicePageAction.DeclineEligibility:
                        core.DeclinePairingEligibility(item.EndpointId);
                        return true;
                    case DevicePageAction.Unblock:
                        core.UnblockDevice(item.EndpointId);
                        return true;
                    default:
                        throw new ArgumentOutOfRangeException(nameof(action), action, null);
                }
            }));
            if (succeeded && !applied)
            {
                App.Window.Model.Report(action == DevicePageAction.RequestPairing
                    ? "pairing_request_unsuccessful"
                    : "pairing_response_unsuccessful");
            }
        }
        finally
        {
            busy.Remove(item.Key);
            Update();
        }
    }

    private void DetailsBusyChanged(object? sender, EventArgs e) => Update();

    private void DetailsUnavailable(object? sender, EventArgs e)
    {
        selectedEndpointId = null;
        if (DispatcherQueue.HasThreadAccess)
        {
            Update();
        }
        else
        {
            DispatcherQueue.TryEnqueue(Update);
        }
    }

    private static string PeerId(TargetedTransfer transfer)
    {
        return transfer.role == TargetedTransferRole.Sender
            ? transfer.receiverEndpointId
            : transfer.senderEndpointId;
    }
}
