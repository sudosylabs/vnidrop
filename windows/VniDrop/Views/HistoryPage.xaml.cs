using System.Collections.ObjectModel;
using Microsoft.UI.Xaml;
using Microsoft.UI.Xaml.Automation;
using Microsoft.UI.Xaml.Controls;
using Microsoft.UI.Xaml.Input;
using VniDrop.Core;
using VniDrop.Platform;
using VniDrop.ViewModels;

namespace VniDrop.Views;

/// <summary>Finished invitation transfers, newest first, from Home's clock or Ctrl+H. Selecting a row opens its
/// details; the context menu or Delete removes the record after asking, and received files stay.</summary>
public sealed partial class HistoryPage : Page
{
    private readonly ObservableCollection<TransferItem> items = [];
    private AppViewModel Model => App.Window.Model;

    public HistoryPage()
    {
        InitializeComponent();
        Loaded += (_, _) => { Model.Updated += Update; Update(); };
        Unloaded += (_, _) => Model.Updated -= Update;
    }

    private void Update()
    {
        var finished = TransferPresentation.History(Model.Transfers.Select(item => item.Invitation))
            .Select(invitation => Model.Transfers.First(item => ReferenceEquals(item.Invitation, invitation)))
            .ToArray();
        // Rebuilt only when membership or order changed, so focus and scroll stay put on routine refreshes.
        if (!finished.SequenceEqual(items))
        {
            items.Clear();
            foreach (var item in finished) items.Add(item);
        }
        var empty = items.Count == 0;
        Empty.Visibility = empty ? Visibility.Visible : Visibility.Collapsed;
        Footer.Visibility = empty ? Visibility.Collapsed : Visibility.Visible;
    }

    private void OpenTransfer(object sender, ItemClickEventArgs e) => App.Window.ShowTransferDetails((TransferItem)e.ClickedItem);
    private void ShowDetailsClicked(object sender, RoutedEventArgs e) => App.Window.ShowTransferDetails((TransferItem)((FrameworkElement)sender).Tag);
    private async void RemoveClicked(object sender, RoutedEventArgs e) => await RemoveAsync((TransferItem)((FrameworkElement)sender).Tag);

    private void RowChanged(ListViewBase sender, ContainerContentChangingEventArgs args)
    { if (args.Item is TransferItem item) AutomationProperties.SetName(args.ItemContainer, item.AutomationName); }

    private async void ListKeyDown(object sender, KeyRoutedEventArgs e)
    {
        if (e.Key != Windows.System.VirtualKey.Delete) return;
        if (FocusManager.GetFocusedElement(XamlRoot) is not ListViewItem container) return;
        if (Transfers.ItemFromContainer(container) is not TransferItem item) return;
        e.Handled = true;
        await RemoveAsync(item);
    }

    /// <summary>Removes the record only, in either direction; History never lists a running share.</summary>
    private async Task RemoveAsync(TransferItem item)
    {
        if (await App.Window.DialogAsync(
                Strings.Get("windows_history_remove_title"),
                Strings.Format("windows_history_remove_body", ("transferName", item.Name)),
                Strings.Get("button_remove"),
                intent: DialogIntent.Destructive) != ContentDialogResult.Primary) return;
        await Model.PerformAsync(() => Model.Session.RunAsync(c => c.DeleteTransfer(item.Transfer.transferId)));
    }
}
