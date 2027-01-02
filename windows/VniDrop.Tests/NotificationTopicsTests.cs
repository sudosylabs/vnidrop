using VniDrop.Core;
using Xunit;

namespace VniDrop.Tests;

public class NotificationTopicsTests
{
    [Fact]
    public void PreferencesSavedBeforeTopicsExistedAllowEveryTopic()
    {
        var directory = Path.Combine(Path.GetTempPath(), "vnidrop-topics-" + Guid.NewGuid().ToString("N"));
        Directory.CreateDirectory(directory);
        try
        {
            File.WriteAllText(Path.Combine(directory, "windows-preferences.json"),
                "{\"Username\":\"Office PC\",\"ReceiveDirectory\":\"C:\\\\Received\",\"Theme\":\"System\",\"Notifications\":true}");
            Assert.Equal(NotificationTopics.All, AppPreferences.Load(directory).NotificationTopics);

            var quiet = AppPreferences.Load(directory) with { NotificationTopics = new(Devices: false) };
            quiet.Save(directory);
            Assert.Equal(new NotificationTopics(true, false, true), AppPreferences.Load(directory).NotificationTopics);
        }
        finally { Directory.Delete(directory, true); }
    }

    [Fact]
    public void EachNoticeBelongsToTheTopicItsCheckboxNames()
    {
        Assert.Equal(NotificationTopic.Requests, NotificationTopics.For(SavedDeviceNotificationKind.PairingRequest));
        Assert.Equal(NotificationTopic.Devices, NotificationTopics.For(SavedDeviceNotificationKind.TargetedOffer));
        foreach (var kind in new[]
        {
            SavedDeviceNotificationKind.TargetedReceiveCompleted, SavedDeviceNotificationKind.TargetedReceiveFailed,
            SavedDeviceNotificationKind.TargetedSendCompleted, SavedDeviceNotificationKind.TargetedSendFailed,
        })
            Assert.Equal(NotificationTopic.Finished, NotificationTopics.For(kind));
        Assert.Equal(NotificationTopic.Requests, NotificationTopics.For(ReceiverStatus.Requested));
        Assert.Equal(NotificationTopic.Finished, NotificationTopics.For(ReceiverStatus.Completed));
        Assert.False(new NotificationTopics(Finished: false).Allows(NotificationTopic.Finished));
        Assert.True(new NotificationTopics(Finished: false).Allows(NotificationTopic.Requests));
    }
}
