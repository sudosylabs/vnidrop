using System.Collections.ObjectModel;
using Microsoft.UI.Xaml;
using Microsoft.UI.Xaml.Automation;
using Microsoft.UI.Xaml.Controls;
using Microsoft.UI.Xaml.Navigation;
using VniDrop.Core;
using VniDrop.Platform;
using VniDrop.Services;
using VniDrop.ViewModels;
using Windows.ApplicationModel.DataTransfer;

namespace VniDrop.Views;

public sealed partial class TransfersPage : Page
{
    public AppViewModel Model => App.Window.Model;
    public ObservableCollection<TransferItem> Items => receive ? Model.Incoming : Model.Transfers;
    public string Heading => Strings.Get(receive ? "receive_title" : "linux_transfers");
    public string ListHeading => Strings.Get("receive_history_title");
    public string PrimaryLabel => Strings.Get(receive ? "button_receive_files" : "button_create_new_transfer");
    public string EmptyTitle => Strings.Get(receive ? "receive_empty_title" : "transfers_empty_title");
    public string EmptyBody => Strings.Get(receive ? "receive_empty_body" : "send_empty_body");
    public string EmptyGlyph => receive ? "\uE896" : "\uE898";
    public string EmptyButtonLabel => receive ? PrimaryLabel : "";
    private bool receive;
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
        keyboard.Invoked += (_, args) => { Create(this, new()); args.Handled = true; }; KeyboardAccelerators.Add(keyboard);
    }

    private void UpdateContentWidth()
    {
        var maximum = (double)Application.Current.Resources["VniDropPageMaxWidth"];
        var available = Math.Max(0, PageRoot.ActualWidth - PageRoot.Padding.Left - PageRoot.Padding.Right);
        ContentColumn.Width = Math.Min(maximum, available);
    }

    protected override void OnNavigatedTo(NavigationEventArgs e)
    {
        base.OnNavigatedTo(e);
        receive = e.Parameter is true;
        HistoryActions.Visibility = receive ? Visibility.Visible : Visibility.Collapsed;
        SendActions.Visibility = OpenInvitation.Visibility = receive ? Visibility.Collapsed : Visibility.Visible;
        Empty.Style = receive ? null : (Style)Application.Current.Resources["VniDropCardStyle"];
        Bindings.Update();
        Update();
    }
    private void Update()
    {
        Empty.Visibility = Items.Count == 0 ? Visibility.Visible : Visibility.Collapsed;
        CreateTransfer.Visibility = receive && Items.Count > 0 ? Visibility.Visible : Visibility.Collapsed;
        ListHeader.Visibility = receive && Items.Count > 0 ? Visibility.Visible : Visibility.Collapsed;
        ClearHistoryButton.IsEnabled = Items.Any(t => t.CanDelete);
    }
    private async void Create(object sender, RoutedEventArgs e)
    { if (receive) await App.Window.ShowReceiveAsync(); else await App.Window.ShowDraftAsync(); }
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
    private void OpenFolder(object sender, RoutedEventArgs e)
    { try { WindowsFiles.OpenFolder(Model.Preferences.ReceiveDirectory); } catch (Exception ex) { Model.Report(ex); } }
    private async void ClearHistory(object sender, RoutedEventArgs e)
    {
        if (await App.Window.DialogAsync(Strings.Get("receive_clear_history_title"), Strings.Get("receive_clear_history_description"), Strings.Get("button_clear"), intent: DialogIntent.Destructive) == ContentDialogResult.Primary)
            await Model.PerformAsync(() => Model.Session.RunAsync(c => c.DeleteReceiveHistory()));
    }
    private void DragOverFiles(object sender, DragEventArgs e)
    {
        if (!Model.Ready || !e.DataView.Contains(StandardDataFormats.StorageItems)) return;
        e.AcceptedOperation = DataPackageOperation.Copy;
        if (!receive) DropTarget.Visibility = Visibility.Visible;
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
            var sources = receive ? null : items.Select(i => WindowsFiles.Source(i.Path)).ToArray();
            deferral.Complete(); deferral = null;
            if (receive) { if (items.Count == 1) await App.Window.OpenInvitationAsync(items[0].Path); }
            else await App.Window.ShowDraftAsync(sources: sources);
        }
        catch (Exception ex) { Model.Report(ex); }
        finally { deferral?.Complete(); }
    }
}
