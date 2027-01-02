using Microsoft.UI.Xaml;
using Microsoft.UI.Xaml.Controls;
using Microsoft.UI.Xaml.Media;
using Microsoft.UI.Xaml.Navigation;
using VniDrop.Core;
using VniDrop.Native;
using VniDrop.Platform;
using VniDrop.ViewModels;
using Windows.ApplicationModel.DataTransfer;

namespace VniDrop.Views;

public sealed record DraftRequest(SavedDevice? Receiver, IReadOnlyList<DraftSource>? Sources);

public sealed partial class DraftPage : Page
{
    private TransferDraft draft = new(null);
    private bool picking;
    private bool completed;
    public bool IsBusy => draft.IsSubmitting || picking;

    public DraftPage() => InitializeComponent();

    protected override void OnNavigatedTo(NavigationEventArgs e)
    {
        base.OnNavigatedTo(e);
        var request = e.Parameter as DraftRequest ?? new(null, null);
        var receiver = request.Receiver;
        draft = new(receiver);
        if (AccessChoices.SelectedIndex < 0) AccessChoices.SelectedIndex = 0;
        Recipient.Visibility = receiver is null ? Visibility.Collapsed : Visibility.Visible;
        Recipient.Text = receiver is null ? "" : Strings.Format("saved_devices_transfer_direction_outgoing", ("device", receiver.localLabel ?? receiver.remoteDisplayName ?? Strings.Get("saved_devices_unnamed")));
        AccessOptions.Visibility = receiver is null ? Visibility.Visible : Visibility.Collapsed;
        RenderAccessChoice();
        try { if (request.Sources is { Count: > 0 } sources) draft.Select(sources, MultipleName); }
        catch (Exception ex) { Error.Message = Strings.Error(ex); Error.IsOpen = true; }
        Render();
    }

    // Leaving mid-preparation would orphan the import; cancel it and stay until it settles.
    protected override void OnNavigatingFrom(NavigatingCancelEventArgs e)
    {
        if (IsBusy && !completed)
        {
            e.Cancel = true;
            CancelPreparation();
            return;
        }
        base.OnNavigatingFrom(e);
    }

    protected override void OnNavigatedFrom(NavigationEventArgs e)
    {
        base.OnNavigatedFrom(e);
        App.Window.EnableNavigation(true);
    }

    public void CancelPreparation()
    {
        if (draft.IsSubmitting) draft.CancelPreparation();
    }

    private string MultipleName(int count) => Strings.Format("send_default_transfer_name", ("count", count));
    private void Select(IReadOnlyList<DraftSource> sources) { draft.Select(sources, MultipleName); Render(); }

    private void Render()
    {
        var review = draft.Sources.Count > 0;
        Heading.Text = Strings.Get("send_choose_file_title");
        Sources.ItemsSource = draft.Sources.Select(s => new DraftSourceItem(s)).ToArray();
        SelectionSummary.Text = Strings.FileSummary((ulong)draft.Sources.Count, (ulong)draft.Sources.Sum(source => source.Size ?? 0));
        Selection.Visibility = review ? Visibility.Visible : Visibility.Collapsed;
        var interactive = !IsBusy;
        SetControlsEnabled(Body, interactive);
        CancelButton.IsEnabled = !picking;
        SubmitButton.Content = Strings.Get(draft.Receiver is null ? "windows_create_invitation" : "saved_devices_send_action");
        SubmitButton.IsEnabled = review && interactive && !string.IsNullOrWhiteSpace(draft.Name);
        Preparation.Visibility = draft.IsSubmitting ? Visibility.Visible : Visibility.Collapsed;
        App.Window.EnableNavigation(!IsBusy);
    }

    private static void SetControlsEnabled(DependencyObject root, bool enabled)
    {
        var count = VisualTreeHelper.GetChildrenCount(root);
        for (var index = 0; index < count; index++)
        {
            var child = VisualTreeHelper.GetChild(root, index);
            if (child is Control control) control.IsEnabled = enabled;
            SetControlsEnabled(child, enabled);
        }
    }

    private void AccessChanged(object sender, SelectionChangedEventArgs e) => RenderAccessChoice();
    private void RenderAccessChoice()
    {
        if (PublicWarning is null) return;
        PublicWarning.IsOpen = AccessChoices.SelectedIndex == 1;
    }

    private async Task PickAsync(bool folder)
    {
        if (IsBusy) return;
        picking = true; Error.IsOpen = false; Render();
        try { Select(await WindowsFiles.PickAsync(folder)); }
        catch (Exception ex) { Error.Message = Strings.Error(ex); Error.IsOpen = true; }
        finally { picking = false; Render(); }
    }
    private async void ChooseFiles(object sender, RoutedEventArgs e) => await PickAsync(false);
    private async void ChooseFolder(object sender, RoutedEventArgs e) => await PickAsync(true);
    private void RemoveSource(object sender, RoutedEventArgs e) { draft.Remove((DraftSource)((Button)sender).Tag, MultipleName); Render(); }

    private async void Cancel(object sender, RoutedEventArgs e)
    {
        if (picking) return;
        if (draft.IsSubmitting) { draft.CancelPreparation(); return; }
        await CompleteAsync(null);
    }

    private async void Submit(object sender, RoutedEventArgs e)
    {
        if (IsBusy) return;
        object? result;
        try
        {
            Error.IsOpen = false;
            var pending = draft.SubmitAsync(App.Window.Model.Session, App.Window.Model.Preferences.Username.Trim(), AccessChoices.SelectedIndex != 1);
            Render(); result = await pending;
            await App.Window.Model.RefreshAsync(true);
            if (result is ShareResult share) _ = App.Window.Model.SavePreviewAsync(share.transferId, draft.Sources);
        }
        catch (OperationCanceledException)
        {
            result = null;
            await App.Window.Model.RefreshAsync(true);
        }
        catch (Exception ex)
        {
            Error.Message = Strings.Error(ex); Error.IsOpen = true;
            Render();
            return;
        }
        Render();
        await CompleteAsync(result);
    }

    private async Task CompleteAsync(object? result)
    {
        completed = true;
        await App.Window.CompleteDraftAsync(result);
    }

    private void DragOverFiles(object sender, DragEventArgs e)
    { if (!IsBusy && e.DataView.Contains(StandardDataFormats.StorageItems)) e.AcceptedOperation = DataPackageOperation.Copy; }
    private async void DropFiles(object sender, DragEventArgs e)
    {
        var deferral = e.GetDeferral();
        try { if (!IsBusy) Select((await e.DataView.GetStorageItemsAsync()).Select(i => WindowsFiles.Source(i.Path)).ToArray()); }
        catch (Exception ex) { Error.Message = Strings.Error(ex); Error.IsOpen = true; }
        finally { deferral.Complete(); }
    }
}
