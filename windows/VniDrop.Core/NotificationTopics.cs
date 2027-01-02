namespace VniDrop.Core;

public enum NotificationTopic
{
    Requests,
    Devices,
    Finished,
}

/// Which kinds of notification the user wants while VniDrop is in the background.
public sealed record NotificationTopics(bool Requests = true, bool Devices = true, bool Finished = true)
{
    public static readonly NotificationTopics All = new();

    public bool Allows(NotificationTopic topic) => topic switch
    {
        NotificationTopic.Requests => Requests,
        NotificationTopic.Devices => Devices,
        NotificationTopic.Finished => Finished,
        _ => throw new ArgumentOutOfRangeException(nameof(topic)),
    };

    public static NotificationTopic For(SavedDeviceNotificationKind kind) => kind switch
    {
        SavedDeviceNotificationKind.PairingRequest => NotificationTopic.Requests,
        SavedDeviceNotificationKind.TargetedOffer => NotificationTopic.Devices,
        SavedDeviceNotificationKind.TargetedReceiveCompleted or SavedDeviceNotificationKind.TargetedReceiveFailed
            or SavedDeviceNotificationKind.TargetedSendCompleted or SavedDeviceNotificationKind.TargetedSendFailed => NotificationTopic.Finished,
        _ => throw new ArgumentOutOfRangeException(nameof(kind)),
    };

    /// A receiver asking is a request; its finished or failed delivery is a finished transfer.
    public static NotificationTopic For(ReceiverStatus status) =>
        status == ReceiverStatus.Requested ? NotificationTopic.Requests : NotificationTopic.Finished;
}
