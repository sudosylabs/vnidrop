using System.ComponentModel;
using Microsoft.UI.Xaml;
using Microsoft.UI.Xaml.Automation;
using Microsoft.UI.Xaml.Controls;
using VniDrop.Core;
using VniDrop.Platform;
using VniDrop.ViewModels;

namespace VniDrop.Controls;

public sealed partial class TransferRow : UserControl
{
    public static readonly DependencyProperty ItemProperty = DependencyProperty.Register(
        nameof(Item), typeof(TransferItem), typeof(TransferRow), new PropertyMetadata(null, ItemChanged));

    public TransferItem? Item
    {
        get => (TransferItem?)GetValue(ItemProperty);
        set => SetValue(ItemProperty, value);
    }

    public event EventHandler<TransferItem>? ShareRequested;
    public event EventHandler<TransferItem>? StopRequested;
    public event EventHandler<TransferItem>? DeleteRequested;

    private readonly PropertyChangeSubscription itemChanges;

    public TransferRow()
    {
        itemChanges = new(ItemPropertyChanged);
        InitializeComponent();
        Loaded += (_, _) =>
        {
            itemChanges.Observe(Item);
            Render();
        };
        Unloaded += (_, _) => itemChanges.Observe(null);
        Render();
    }

    private static void ItemChanged(DependencyObject sender, DependencyPropertyChangedEventArgs args)
    {
        if (sender is not TransferRow row) return;
        row.itemChanges.Observe(row.IsLoaded ? args.NewValue as TransferItem : null);
        row.Render();
    }

    private void ItemPropertyChanged(object? sender, PropertyChangedEventArgs e) => Render();

    private void Render()
    {
        if (Item is not { } item)
        {
            RootGrid.Visibility = Visibility.Collapsed;
            return;
        }
        RootGrid.Visibility = Visibility.Visible;
        NameText.Text = item.Name;
        Artwork.FileName = item.Name;
        Artwork.FileCount = item.Transfer.fileCount;
        Artwork.TransferId = item.PreviewTransferId;
        Artwork.SourcePath = item.PreviewPath;
        DetailText.Text = $"{item.CatalogDetail} · {item.Date}";
        Badge.Text = item.Status;
        Badge.Glyph = item.StatusGlyph;
        Badge.Tone = item.StatusTone;
        ProgressPanel.Visibility = item.ShowProgress ? Visibility.Visible : Visibility.Collapsed;
        Progress.IsIndeterminate = item.IsIndeterminate;
        Motion.AnimateProgress(Progress, item.Progress);
        ProgressText.Text = item.ProgressText;
        ShareMenuItem.Visibility = item.CanShare ? Visibility.Visible : Visibility.Collapsed;
        StopMenuItem.Text = Strings.Get(TransferPresentation.StopActionKey(item.Direction));
        StopMenuItem.Visibility = item.CanStop ? Visibility.Visible : Visibility.Collapsed;
        DeleteMenuItem.Visibility = item.CanDelete ? Visibility.Visible : Visibility.Collapsed;
        DestructiveSeparator.Visibility = item.CanShare && (item.CanStop || item.CanDelete)
            ? Visibility.Visible
            : Visibility.Collapsed;
        AutomationProperties.SetName(this, item.AutomationName);
        AutomationProperties.SetName(MoreButton, Strings.Get("button_more_actions"));
        ToolTipService.SetToolTip(MoreButton, Strings.Get("button_more_actions"));
    }

    private void ShowActions(object sender, RoutedEventArgs e) =>
        ((MenuFlyout)Resources["TransferActionsFlyout"]).ShowAt(MoreButton);

    private void ShareClicked(object sender, RoutedEventArgs e)
    {
        if (Item is { } item) ShareRequested?.Invoke(this, item);
    }

    private void StopClicked(object sender, RoutedEventArgs e)
    {
        if (Item is { } item) StopRequested?.Invoke(this, item);
    }

    private void DeleteClicked(object sender, RoutedEventArgs e)
    {
        if (Item is { } item) DeleteRequested?.Invoke(this, item);
    }
}
