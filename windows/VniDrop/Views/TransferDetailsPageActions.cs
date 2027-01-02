using Microsoft.UI.Xaml;
using Microsoft.UI.Xaml.Controls;
using VniDrop.Controls;
using VniDrop.Core;
using VniDrop.Platform;
using VniDrop.Services;
using VniDrop.ViewModels;

namespace VniDrop.Views;

public sealed class TransferDetailsPageActions(TransferItem item)
{
    private static TextBlock Text(string text, bool secondary = false)
    {
        var block = new TextBlock { Text = text, TextWrapping = TextWrapping.Wrap };
        if (secondary) block.Style = (Style)Application.Current.Resources["VniDropSecondaryTextStyle"];
        return block;
    }
    private static StackPanel Panel(params UIElement[] children)
    {
        var panel = new StackPanel { Spacing = 14, MaxWidth = 520 };
        foreach (var child in children) panel.Children.Add(child);
        return panel;
    }
    private async Task ShowAsync(string title, UIElement content) =>
        await App.Window.ShowDialogAsync(new ContentDialog
        {
            Title = title,
            Content = content,
            CloseButtonText = Strings.Get("button_close"),
            CloseButtonStyle = (Style)Application.Current.Resources["VniDropDialogButtonStyle"],
            HorizontalContentAlignment = HorizontalAlignment.Stretch,
            CornerRadius = (CornerRadius)Application.Current.Resources["VniDropCardCornerRadius"],
        });

    public async Task ShareAsync()
    {
        var panel = Panel();
        if (item.Transfer.ticket is not { } ticket)
        {
            panel.Children.Add(Text(Strings.Get("transfer_event_preparing"), true));
            await ShowAsync(Strings.Get("transfer_share_title"), panel); return;
        }
        await App.Window.ShowDialogAsync(new ShareTransferDialog(ticket, item.Name, item.Summary, item.Direction == InvitationDirection.Send ? item.Access : ""));
    }

    public async Task ActivityAsync()
    {
        var history = await App.Window.Model.ActivityEventsAsync(item.Transfer.transferId);
        var events = history
            .Select(e => (Event: e, Key: TransferPresentation.ActivityKey(e))).Where(e => e.Key is not null).OrderByDescending(e => e.Event.timestamp).ToArray();
        var panel = Panel();
        if (events.Length == 0) panel.Children.Add(Text(Strings.Get("transfer_no_activity"), true));
        foreach (var (entry, key) in events)
        {
            var row = new Grid { ColumnSpacing = 12, Padding = new(0, 8, 0, 8) };
            row.ColumnDefinitions.Add(new() { Width = new(20) }); row.ColumnDefinitions.Add(new() { Width = new(1, GridUnitType.Star) });
            row.Children.Add(new FontIcon { Glyph = "\uE916", FontSize = 14, Opacity = 0.72 });
            var content = new StackPanel { Spacing = 3 }; content.Children.Add(Text(Strings.Get(key!)));
            content.Children.Add(Text(DateTimeOffset.FromUnixTimeMilliseconds(entry.timestamp).ToLocalTime().ToString("g"), true)); Grid.SetColumn(content, 1); row.Children.Add(content); panel.Children.Add(row);
        }
        await App.Window.ShowDialogAsync(new ScrollableListDialog(Strings.Get("transfer_activity_title"), panel));
    }

    public async Task ReceiversAsync()
    {
        var receivers = App.Window.Model.Snapshot?.Requests.Where(r => r.Value.transferId == item.Transfer.transferId).OrderByDescending(r => r.Value.requestedAt).ToArray() ?? [];
        var samples = App.Window.Model.SenderProgress;
        var panel = Panel();
        if (receivers.Length == 0) panel.Children.Add(Text(Strings.Get("transfer_no_receivers"), true));
        foreach (var entry in receivers)
        {
            var receiver = entry.Value;
            var name = receiver.receiverName ?? receiver.receiverDeviceName ?? Strings.Get("transfer_nearby_device");
            var block = new StackPanel { Spacing = 5, Padding = new(0, 9, 0, 9) };
            block.Children.Add(new TextBlock { Text = name, FontWeight = Microsoft.UI.Text.FontWeights.SemiBold, TextTrimming = TextTrimming.CharacterEllipsis });
            if (receiver.receiverDeviceName is { } device && device != name) block.Children.Add(Text(device, true));
            var status = entry.Status;
            var progress = TransferDetailsPage.ReceiverActivity(entry, samples);
            if (progress is not null)
            {
                block.Children.Add(new ProgressBar { IsIndeterminate = true });
                block.Children.Add(Text(Strings.Get(progress.LabelKey) + (progress.FileName is { } bytes ? " · " + bytes : ""), true));
            }
            else block.Children.Add(Text(Strings.Get(status switch
            {
                ReceiverStatus.Requested => "transfer_receiver_requested",
                ReceiverStatus.Accepted => "transfer_receiver_accepted",
                ReceiverStatus.Completed => "transfer_receiver_completed",
                ReceiverStatus.Refused => "transfer_receiver_refused",
                ReceiverStatus.Expired => "transfer_receiver_expired",
                ReceiverStatus.Failed => "transfer_receiver_failed",
                ReceiverStatus.Unknown => "transfer_receiver_unknown",
                _ => throw new ArgumentOutOfRangeException(nameof(status)),
            }), true));
            // `reason` is an internal code ("repository-error") or text passed with a refusal, not copy for people.
            panel.Children.Add(block);
        }
        await App.Window.ShowDialogAsync(new ScrollableListDialog(Strings.Get("transfer_receivers_title"), panel));
    }

    /// <summary>
    /// Stops the transfer from any entry point (details, row menu). Stopping a share cuts off
    /// everyone using the invitation, so it is confirmed, naming a receiver still downloading.
    /// A receive stops at once, as it does from the Receive page.
    /// </summary>
    public async Task StopAsync()
    {
        if (!item.CanStop) return;
        if (item.Direction == InvitationDirection.Send)
        {
            var receiving = App.Window.Model.Snapshot?.Requests
                .FirstOrDefault(r => r.Value.transferId == item.Transfer.transferId && r.Status == ReceiverStatus.Accepted);
            var body = receiving is { } busy
                ? Strings.Format("windows_stop_sharing_impact", ("device", busy.Value.receiverName ?? busy.Value.receiverDeviceName ?? Strings.Get("transfer_nearby_device")))
                : Strings.Get("windows_stop_sharing_body");
            if (await App.Window.DialogAsync(
                    Strings.Format("mac_stop_sharing_title", ("name", item.Name)),
                    body,
                    Strings.Get("send_stop_sharing"),
                    intent: DialogIntent.Destructive) != ContentDialogResult.Primary) return;
        }
        await App.Window.Model.PerformAsync(() => App.Window.Model.Session.RunAsync(c => c.CancelTransfer(item.Transfer.transferId)));
    }
    public async Task<bool> DeleteAsync()
    {
        if (!item.CanDelete) return false;
        var body = item.Direction == InvitationDirection.Receive ? Strings.Format("receive_delete_history_description", ("transferName", item.Name)) : Strings.Format("transfer_delete_description", ("transferName", item.Name));
        if (await App.Window.DialogAsync(Strings.Get("transfer_delete_title"), body, Strings.Get("button_delete_transfer"), intent: DialogIntent.Destructive) != ContentDialogResult.Primary) return false;
        return await App.Window.Model.PerformAsync(() => App.Window.Model.Session.RunAsync(c => c.DeleteTransfer(item.Transfer.transferId)));
    }
}
