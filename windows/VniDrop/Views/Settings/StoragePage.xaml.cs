using Microsoft.UI.Xaml;
using Microsoft.UI.Xaml.Controls;
using Microsoft.UI.Xaml.Navigation;
using VniDrop.Core;
using VniDrop.Platform;
using VniDrop.Services;

namespace VniDrop.Views.Settings;

public sealed partial class StoragePage : Page
{
    private bool working;
    private WindowsStorageUsage? usage;

    public StoragePage() => InitializeComponent();

    protected override void OnNavigatedTo(NavigationEventArgs e)
    {
        base.OnNavigatedTo(e);
        _ = LoadStorageAsync();
    }

    private void Back(object sender, RoutedEventArgs e) => App.Window.GoBack();

    private async Task LoadStorageAsync()
    {
        if (working) return;
        if (!App.Window.Model.Ready)
        {
            ShowStatus("storage_unavailable");
            return;
        }

        working = true;
        SetActionsEnabled(false);
        StorageLoading.Visibility = Visibility.Visible;
        StorageLoading.IsActive = true;
        StorageStatus.Visibility = Visibility.Collapsed;
        try
        {
            var core = await App.Window.Model.Session.RunAsync(c => c.StorageUsage());
            var artifacts = await App.Window.Model.Session.RunAsync(c => c.ListReceivedArtifacts());
            var storage = await Task.Run(() => WindowsStorage.Inspect(
                App.Window.Model.Session.ProfileDirectory,
                core,
                artifacts));
            usage = storage;
            ReceivedUsage.Text = Strings.Size(storage.Received);
            TransferUsage.Text = Strings.Size(storage.Transfer);
            TemporaryUsage.Text = Strings.Size(storage.Temporary);
            TotalUsage.Text = Strings.Size(storage.Total);
            ShowBar(storage);
        }
        catch (Exception ex)
        {
            usage = null;
            ShowStatus("storage_unavailable");
            App.Window.Model.Report(ex);
        }
        finally
        {
            StorageLoading.IsActive = false;
            StorageLoading.Visibility = Visibility.Collapsed;
            working = false;
            SetActionsEnabled(true);
        }
    }

    private async void FreeSpace(object sender, RoutedEventArgs e)
    {
        if (!BeginWork(FreeSpaceButton, "storage_cleaning")) return;
        try
        {
            var facts = await App.Window.Model.Session.RunAsync(c => c.RuntimeObligationFacts());
            if (facts.activeInvitationTransfers + facts.activeTargetedTransfers + facts.invitationProviderAvailability + facts.targetedProviderAvailability + facts.targetedPreparations > 0)
                throw new InvalidOperationException("windows_network_busy");
            await Task.Run(() => WindowsStorage.ReclaimTemporary(
                App.Window.Model.Session.ProfileDirectory));
        }
        catch (Exception ex) { App.Window.Model.Report(ex); }
        finally
        {
            EndWork();
            await LoadStorageAsync();
        }
    }

    private async void ClearCache(object sender, RoutedEventArgs e)
    {
        if (await App.Window.DialogAsync(
                Strings.Get("storage_clear_transfer_cache"),
                Strings.Get("storage_clear_transfer_cache_description"),
                Strings.Get("storage_clear_transfer_cache"),
                intent: DialogIntent.Destructive) != ContentDialogResult.Primary ||
            !BeginWork(ClearCacheButton, "storage_clearing_transfer_cache")) return;
        try { await App.Window.Model.ClearCacheAsync(); }
        catch (Exception ex) { App.Window.Model.Report(ex); }
        finally
        {
            EndWork();
            await LoadStorageAsync();
        }
    }

    private async void DeleteAll(object sender, RoutedEventArgs e)
    {
        if (await App.Window.DialogAsync(
                Strings.Get("storage_delete_transfers"),
                Strings.Get("storage_delete_transfers_description"),
                Strings.Get("storage_delete_transfers"),
                intent: DialogIntent.Destructive) != ContentDialogResult.Primary ||
            !BeginWork(DeleteAllButton, "storage_deleting")) return;
        try
        {
            var canReclaimCache = await App.Window.Model.Session.RunAsync(c => c.DeleteTerminalTransferHistory());
            await App.Window.Model.RefreshAsync(true);
            if (canReclaimCache)
                await App.Window.Model.ClearCacheAsync();
        }
        catch (Exception ex) { App.Window.Model.Report(ex); }
        finally
        {
            EndWork();
            await LoadStorageAsync();
        }
    }

    private bool BeginWork(Button active, string statusKey)
    {
        if (working) return false;
        working = true;
        SetActionsEnabled(false);
        active.Content = Strings.Get(statusKey);
        return true;
    }

    private void EndWork()
    {
        working = false;
        FreeSpaceButton.Content = Strings.Get("storage_free_up_action");
        ClearCacheButton.Content = Strings.Get("button_clear");
        DeleteAllButton.Content = Strings.Get("windows_delete_ellipsis");
        SetActionsEnabled(true);
    }

    private void ShowStatus(string key)
    {
        StorageStatus.Text = Strings.Get(key);
        StorageStatus.Visibility = Visibility.Visible;
    }

    private void ShowBar(WindowsStorageUsage storage)
    {
        var total = Math.Max(1d, storage.Total);
        ReceivedColumn.Width = new GridLength(storage.Received / total, GridUnitType.Star);
        TransferColumn.Width = new GridLength(storage.Transfer / total, GridUnitType.Star);
        TemporaryColumn.Width = new GridLength(storage.Temporary / total, GridUnitType.Star);
        RestColumn.Width = new GridLength(storage.AppData / total + (storage.Total == 0 ? 1 : 0), GridUnitType.Star);
    }

    // Clean-up stays disabled until there is something it would remove.
    private void SetActionsEnabled(bool enabled)
    {
        var transfers = App.Window.Model.Snapshot?.Transfers.Length ?? 0;
        FreeSpaceButton.IsEnabled = enabled && usage is not { Temporary: 0 };
        ClearCacheButton.IsEnabled = enabled && usage is not { Transfer: 0 };
        DeleteAllButton.IsEnabled = enabled && transfers > 0;
    }
}
