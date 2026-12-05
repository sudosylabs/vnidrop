using Microsoft.UI.Xaml;
using Microsoft.UI.Xaml.Automation;
using Microsoft.UI.Xaml.Controls;
using VniDrop.Core;
using VniDrop.Platform;
using VniDrop.ViewModels;
using Windows.ApplicationModel.DataTransfer;

namespace VniDrop.Views;

public sealed partial class TransfersPage : Page
{
    public AppViewModel Model => App.Window.Model;
    public TransfersPage()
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
        keyboard.Invoked += async (_, args) => { args.Handled = true; await App.Window.ShowDraftAsync(); }; KeyboardAccelerators.Add(keyboard);
    }

    private void UpdateContentWidth()
    {
        var maximum = (double)Application.Current.Resources["VniDropPageMaxWidth"];
        var available = Math.Max(0, PageRoot.ActualWidth - PageRoot.Padding.Left - PageRoot.Padding.Right);
        ContentColumn.Width = Math.Min(maximum, available);
    }

    private void Update() => Empty.Visibility = Model.Transfers.Count == 0 ? Visibility.Visible : Visibility.Collapsed;
    private async void SendFilesClicked(object sender, RoutedEventArgs e) => await App.Window.ShowDraftAsync();
    private async void PickFiles(object sender, RoutedEventArgs e) => await PickAsync(false);
    private async void PickFolder(object sender, RoutedEventArgs e) => await PickAsync(true);
    private async Task PickAsync(bool folder)
    {
        try
        {
            var sources = await WindowsFiles.PickAsync(folder);
            if (sources.Length > 0) await App.Window.ShowDraftAsync(sources: sources);
        }
        catch (Exception ex) { Model.Report(ex); }
    }
    private async void OpenInvitationClicked(object sender, RoutedEventArgs e) => await App.Window.ShowReceiveAsync();
    private void OpenTransfer(object sender, ItemClickEventArgs e) => App.Window.ShowTransferDetails((TransferItem)e.ClickedItem);
    private void RowChanged(ListViewBase sender, ContainerContentChangingEventArgs args)
    { if (args.Item is TransferItem item) AutomationProperties.SetName(args.ItemContainer, item.AutomationName); }
    private async void ShareTransfer(object? sender, TransferItem item) => await new TransferDetailsPageActions(item).ShareAsync();
    private async void StopTransfer(object? sender, TransferItem item) => await new TransferDetailsPageActions(item).StopAsync();
    private async void DeleteTransfer(object? sender, TransferItem item) => await new TransferDetailsPageActions(item).DeleteAsync();
    private void DragOverFiles(object sender, DragEventArgs e)
    {
        if (!Model.Ready || !e.DataView.Contains(StandardDataFormats.StorageItems)) return;
        e.AcceptedOperation = DataPackageOperation.Copy;
        DropTarget.Visibility = Visibility.Visible;
    }
    private void DragLeftFiles(object sender, DragEventArgs e) => DropTarget.Visibility = Visibility.Collapsed;
    private async void DropFiles(object sender, DragEventArgs e)
    {
        DropTarget.Visibility = Visibility.Collapsed;
        var deferral = e.GetDeferral();
        try
        {
            if (!Model.Ready || !e.DataView.Contains(StandardDataFormats.StorageItems)) return;
            var items = await e.DataView.GetStorageItemsAsync();
            var sources = items.Select(i => WindowsFiles.Source(i.Path)).ToArray();
            deferral.Complete(); deferral = null;
            await App.Window.ShowDraftAsync(sources: sources);
        }
        catch (Exception ex) { Model.Report(ex); }
        finally { deferral?.Complete(); }
    }
}
