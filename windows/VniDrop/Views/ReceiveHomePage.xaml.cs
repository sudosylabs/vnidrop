using Microsoft.UI.Xaml;
using Microsoft.UI.Xaml.Automation;
using Microsoft.UI.Xaml.Controls;
using VniDrop.Platform;
using VniDrop.Core;
using VniDrop.ViewModels;
using Windows.ApplicationModel.DataTransfer;

namespace VniDrop.Views;

public sealed partial class ReceiveHomePage : Page
{
    public AppViewModel Model => App.Window.Model;

    public ReceiveHomePage()
    {
        InitializeComponent();
        KeyboardAcceleratorPlacementMode = Microsoft.UI.Xaml.Input.KeyboardAcceleratorPlacementMode.Hidden;
        Loaded += (_, _) => { UpdateContentWidth(); Model.Updated += Update; Update(); };
        Unloaded += (_, _) => Model.Updated -= Update;
        SizeChanged += (_, _) =>
        {
            UpdateContentWidth();
            DispatcherQueue.TryEnqueue(UpdateContentWidth);
        };
        var keyboard = new Microsoft.UI.Xaml.Input.KeyboardAccelerator { Key = Windows.System.VirtualKey.N, Modifiers = Windows.System.VirtualKeyModifiers.Control };
        keyboard.Invoked += (_, args) => { OpenInvitation(this, new()); args.Handled = true; }; KeyboardAccelerators.Add(keyboard);
    }

    private void UpdateContentWidth()
    {
        var maximum = (double)Application.Current.Resources["VniDropPageMaxWidth"];
        var available = Math.Max(0, PageRoot.ActualWidth - PageRoot.Padding.Left - PageRoot.Padding.Right);
        ContentColumn.Width = Math.Min(maximum, available);
    }

    private void Update()
    {
        History.Visibility = Model.Incoming.Count > 0 ? Visibility.Visible : Visibility.Collapsed;
        ClearHistoryButton.IsEnabled = Model.Incoming.Any(t => t.CanDelete);
    }

    private async void OpenInvitation(object sender, RoutedEventArgs e) => await App.Window.ShowReceiveAsync();
    private void OpenTransfer(object sender, ItemClickEventArgs e) => App.Window.ShowTransferDetails((TransferItem)e.ClickedItem);
    private void RowChanged(ListViewBase sender, ContainerContentChangingEventArgs args)
    { if (args.Item is TransferItem item) AutomationProperties.SetName(args.ItemContainer, item.AutomationName); }
    private async void ShareTransfer(object? sender, TransferItem item) => await new TransferDetailsPageActions(item).ShareAsync();
    private async void StopTransfer(object? sender, TransferItem item) => await new TransferDetailsPageActions(item).StopAsync();
    private async void DeleteTransfer(object? sender, TransferItem item) => await new TransferDetailsPageActions(item).DeleteAsync();
    private void OpenFolder(object sender, RoutedEventArgs e)
    { try { WindowsFiles.OpenFolder(Model.Preferences.ReceiveDirectory); } catch (Exception ex) { Model.Report(ex); } }
    private async void ClearHistory(object sender, RoutedEventArgs e)
    {
        if (await App.Window.DialogAsync(Strings.Get("receive_clear_history_title"), Strings.Get("receive_clear_history_description"), Strings.Get("button_clear"), intent: DialogIntent.Destructive) == ContentDialogResult.Primary)
            await Model.PerformAsync(() => Model.Session.RunAsync(c => c.DeleteReceiveHistory()));
    }

    private void ShowDropTarget(bool visible)
        => VisualStateManager.GoToState(this, visible ? nameof(DropActive) : nameof(DropIdle), false);
    private void DragOverFiles(object sender, DragEventArgs e)
    {
        if (!Model.Ready || !e.DataView.Contains(StandardDataFormats.StorageItems)) return;
        e.AcceptedOperation = DataPackageOperation.Copy;
        ShowDropTarget(true);
    }
    private void DragLeftFiles(object sender, DragEventArgs e) => ShowDropTarget(false);
    private async void DropFiles(object sender, DragEventArgs e)
    {
        ShowDropTarget(false);
        var deferral = e.GetDeferral();
        try
        {
            if (!Model.Ready || !e.DataView.Contains(StandardDataFormats.StorageItems)) return;
            var items = await e.DataView.GetStorageItemsAsync();
            deferral.Complete(); deferral = null;
            if (items.Count == 1) await App.Window.OpenInvitationAsync(items[0].Path);
        }
        catch (Exception ex) { Model.Report(ex); }
        finally { deferral?.Complete(); }
    }
}
