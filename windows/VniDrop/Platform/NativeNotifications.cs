using System.Security.Cryptography;
using System.Text;
using Microsoft.Windows.AppNotifications;
using Microsoft.Windows.AppNotifications.Builder;
using VniDrop.Core;

namespace VniDrop.Platform;

public sealed class NativeNotifications(string profile)
{
    private const string Group = "vnidrop";

    public static bool Available { get; private set; }
    private static Action<NotificationAnswer?>? activate;
    private static bool registered;
    private Dictionary<string, string>? previous;
    private readonly ProgressNotices progress = new();
    private readonly HashSet<string> questions = [];
    private readonly HashSet<string> progressShown = [];
    private uint progressSequence = 1;

    /// <param name="onActivate">Called on a background thread, with null when the notification itself was clicked.</param>
    public static void Register(Action<NotificationAnswer?> onActivate)
    {
        if (registered || !AppNotificationManager.IsSupported()) return;
        activate = onActivate;
        try
        {
            AppNotificationManager.Default.NotificationInvoked += Invoked;
            AppNotificationManager.Default.Register();
            Available = registered = true;
        }
        catch (System.Runtime.InteropServices.COMException)
        {
            AppNotificationManager.Default.NotificationInvoked -= Invoked;
            activate = null;
            Available = false;
        }
    }
    private static void Invoked(AppNotificationManager sender, AppNotificationActivatedEventArgs args) =>
        activate?.Invoke(NotificationAnswer.Parse(args.Arguments));
    public static void Unregister()
    {
        if (!registered) return;
        AppNotificationManager.Default.NotificationInvoked -= Invoked;
        try { AppNotificationManager.Default.Unregister(); }
        finally { activate = null; Available = registered = false; }
    }

    /// <param name="enabled">The person turned notifications on.</param>
    /// <param name="background">VniDrop is not the window in use, so notifications may appear.</param>
    public void Update(CoreSnapshot snapshot, IReadOnlyList<RunningReceive> receives, bool enabled, bool background, NotificationTopics topics)
    {
        var current = new Dictionary<string, string>();
        var asked = new HashSet<string>();
        var ended = UpdateProgress(receives, enabled && topics.Allows(NotificationTopic.Finished), background);

        void Notice(string id, string state, NotificationTopic topic, string? title, string body, bool pending = false,
            NotificationQuestion? question = null, string questionId = "")
        {
            var primed = previous is not null;
            var already = primed && previous!.GetValueOrDefault(id) == state;
            var shown = false;
            if (question is not null && enabled && topics.Allows(topic)) asked.Add(id);
            if (enabled && background && topics.Allows(topic) && Available && primed && !already && title is not null)
            {
                var builder = new AppNotificationBuilder().AddText(title).AddText(body);
                if (question is { } asks)
                {
                    builder.AddButton(Answer(new(asks, questionId, true)));
                    builder.AddButton(Answer(new(asks, questionId, false)));
                }
                shown = Show(id, builder);
                if (shown && question is not null) questions.Add(id);
                // It took the place of this transfer's progress.
                if (shown) ended.Remove(id);
            }
            if (SavedDevicesReadModel.RememberNotice(pending, shown) || already)
            {
                current[id] = state;
            }
        }
        foreach (var transfer in snapshot.Transfers.Where(t => t.Direction == InvitationDirection.Receive))
            Notice(TransferActivity.ReceiveNoticeId(transfer.Value), transfer.Value.status, NotificationTopic.Finished, transfer.Status switch
            {
                InvitationStatus.Done => Strings.Get("notifications_receive_completed_title"),
                InvitationStatus.Failed => Strings.Get("notifications_receive_failed_title"),
                InvitationStatus.Importing or InvitationStatus.Sharing or InvitationStatus.Receiving
                    or InvitationStatus.Cancelled or InvitationStatus.Stopped or InvitationStatus.Unknown => null,
                _ => throw new ArgumentOutOfRangeException(nameof(transfer.Value.status)),
            },
                transfer.Value.transferName ?? Strings.Get("receive_unknown_transfer"));
        foreach (var request in snapshot.Requests)
        {
            var requested = request.Status == ReceiverStatus.Requested;
            Notice("request:" + request.Value.id, request.Value.status, NotificationTopics.For(request.Status), request.Status switch
            {
                // The answer hands files to this device, so its name leads.
                ReceiverStatus.Requested => Strings.Format("notifications_request_title", ("device", request.Value.receiverName ?? request.Value.receiverDeviceName ?? Strings.Get("approval_nearby_device"))),
                ReceiverStatus.Completed => Strings.Get("notifications_receiver_completed_title"),
                ReceiverStatus.Failed => Strings.Get("notifications_receiver_failed_title"),
                ReceiverStatus.Accepted or ReceiverStatus.Refused or ReceiverStatus.Expired or ReceiverStatus.Unknown => null,
                _ => throw new ArgumentOutOfRangeException(nameof(request.Value.status)),
            },
                requested ? Strings.Format("notifications_request_body", ("transferName", request.Value.transferName)) : request.Value.transferName,
                question: requested ? NotificationQuestion.ReceiverRequest : null,
                questionId: request.Value.id);
        }
        foreach (var notice in SavedDevicesReadModel.Derive(SavedDevicesReadInputs.FromSnapshot(snapshot)).Notifications)
            Notice(
                notice.Id,
                notice.State,
                notice.Kind is { } topicKind ? NotificationTopics.For(topicKind) : NotificationTopic.Finished,
                notice.Kind is { } kind ? Strings.Get(SavedDevicesReadModel.TitleKey(kind)) : null,
                SavedDeviceNoticeBody(notice),
                notice.Pending,
                notice.Question,
                notice.QuestionId);
        // A question answered elsewhere, expired or switched off must not keep its buttons.
        foreach (var id in questions.Where(id => !asked.Contains(id)).ToArray())
        {
            questions.Remove(id);
            _ = RemoveAsync(id);
        }
        foreach (var id in ended) _ = RemoveAsync(id);
        previous = current;
    }

    /// <summary>Before quitting: nothing left behind may ask for an answer or claim to be receiving.</summary>
    public async Task WithdrawAsync()
    {
        var ids = questions.Concat(progressShown).ToArray();
        questions.Clear();
        progressShown.Clear();
        await Task.WhenAll(ids.Select(RemoveAsync));
    }

    /// <returns>IDs whose receive ended; their notification is stale unless an outcome replaces it.</returns>
    private HashSet<string> UpdateProgress(IReadOnlyList<RunningReceive> receives, bool allowed, bool background)
    {
        var changes = progress.Update(receives, allowed && Available, background, DateTimeOffset.UtcNow);
        foreach (var receive in changes.Show)
        {
            var builder = new AppNotificationBuilder()
                .AddText(Strings.Format("notifications_progress_receiving_title", ("transferName", receive.Name ?? Strings.Get("receive_unknown_transfer"))))
                .AddProgressBar(new AppNotificationProgressBar().BindStatus().BindValue().BindValueStringOverride())
                .MuteAudio();
            if (receive.Sender is { } sender) builder.AddText(Strings.Format("live_activity_receiving_from", ("device", sender)));
            if (Show(receive.Id, builder, ProgressData(receive))) progressShown.Add(receive.Id);
            else progress.Dismissed(receive.Id);
        }
        foreach (var receive in changes.Update) _ = UpdateProgressAsync(receive);
        progressShown.ExceptWith(changes.Remove);
        return [.. changes.Remove];
    }

    private async Task UpdateProgressAsync(RunningReceive receive)
    {
        try
        {
            if (await AppNotificationManager.Default.UpdateAsync(ProgressData(receive), Tag(receive.Id), Group) == AppNotificationProgressResult.AppNotificationNotFound)
            {
                progress.Dismissed(receive.Id);
                progressShown.Remove(receive.Id);
            }
        }
        catch (System.Runtime.InteropServices.COMException) { }
    }

    private AppNotificationProgressData ProgressData(RunningReceive receive) => new(progressSequence++)
    {
        Status = Strings.Get("status_receiving"),
        Value = receive.Fraction ?? 0,
        ValueStringOverride = Strings.Format("saved_devices_transfer_progress", ("verified", Strings.Size(receive.Bytes)), ("total", Strings.Size(receive.TotalSize))),
    };

    private bool Show(string id, AppNotificationBuilder builder, AppNotificationProgressData? data = null)
    {
        try
        {
            var notification = builder.SetTag(Tag(id)).SetGroup(Group).BuildNotification();
            if (data is not null) notification.Progress = data;
            AppNotificationManager.Default.Show(notification);
            return true;
        }
        catch (System.Runtime.InteropServices.COMException) { Available = false; return false; }
    }

    private async Task RemoveAsync(string id)
    {
        try { await AppNotificationManager.Default.RemoveByTagAndGroupAsync(Tag(id), Group); }
        catch (System.Runtime.InteropServices.COMException) { }
    }

    // Tags are limited to 64 characters and shared by every profile of this app.
    private string Tag(string id) => Convert.ToHexString(SHA256.HashData(Encoding.UTF8.GetBytes(profile + "\n" + id)))[..32];

    private static AppNotificationButton Answer(NotificationAnswer answer)
    {
        var button = new AppNotificationButton(Strings.Get(answer.Accepted
            ? answer.Question switch
            {
                NotificationQuestion.ReceiverRequest => "button_approve",
                NotificationQuestion.SavedDeviceOffer => "button_receive",
                NotificationQuestion.PairingRequest => "pairing_accept",
                _ => throw new ArgumentOutOfRangeException(nameof(answer)),
            }
            : "button_refuse"));
        foreach (var (key, value) in answer.Arguments) button.AddArgument(key, value);
        return button;
    }

    private static string SavedDeviceNoticeBody(SavedDeviceNotificationFact notice)
    {
        var device = notice.DeviceName ?? Strings.Get("saved_devices_unnamed");
        var transfer = notice.TransferName ?? Strings.Get("receive_unknown_transfer");
        return notice.Kind switch
        {
            SavedDeviceNotificationKind.PairingRequest =>
                Strings.Format(SavedDevicesReadModel.BodyKey(notice.Kind.Value), ("device", device)),
            SavedDeviceNotificationKind.TargetedOffer =>
                Strings.Format(SavedDevicesReadModel.BodyKey(notice.Kind.Value), ("device", device), ("transferName", transfer)),
            SavedDeviceNotificationKind.TargetedReceiveCompleted or SavedDeviceNotificationKind.TargetedReceiveFailed =>
                Strings.Format(SavedDevicesReadModel.BodyKey(notice.Kind.Value), ("transferName", transfer)),
            SavedDeviceNotificationKind.TargetedSendCompleted or SavedDeviceNotificationKind.TargetedSendFailed =>
                Strings.Format(SavedDevicesReadModel.BodyKey(notice.Kind.Value), ("receiver", device), ("transferName", transfer)),
            _ => transfer,
        };
    }
}
