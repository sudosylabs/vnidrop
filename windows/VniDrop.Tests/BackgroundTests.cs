using VniDrop.Core;
using VniDrop.Native;
using Xunit;

namespace VniDrop.Tests;

/// VniDrop running without its window: what the taskbar, notifications and their buttons do.
public sealed class BackgroundTests
{
    private static readonly DateTimeOffset Start = DateTimeOffset.UnixEpoch;

    private static CoreSnapshot Snapshot(
        InvitationTransfer[]? transfers = null,
        TargetedTransfer[]? targeted = null,
        InvitationReceiver[]? requests = null,
        PendingTargetedOffer[]? offers = null,
        DeviceRelationship[]? relationships = null) =>
        new(null!, null!, transfers ?? [], [], relationships ?? [], [], offers ?? [], targeted ?? [], requests ?? [], []);

    private static InvitationTransfer Receiving(ulong id, ulong size, string status = "receiving") => new(new StoredTransfer(
        "local-" + id, id, null, "receive", status, "Files", null, null, 1, size, TransferAccessMode.ApprovalRequired, 1, 1));

    private static TargetedTransfer Direct(TargetedTransferRole role, TargetedTransferState state, ulong verified = 50) =>
        new("direct", role, "sender", "receiver", "manifest", "Photos", 1, 100, verified, state, 1, 1);

    private static InvitationReceiver Request(string status) => new(new ReceiverRequest(
        "request", 7, "endpoint", "Files", "Ana", null, DevicePlatform.Unknown, DeviceFormFactor.Unknown, "", status, null, 1, null, null));

    private static RunningReceive Receive(double? fraction, string id = "receive:1") => new(id, "Files", null, fraction, 1000);

    [Fact]
    public void SavingAfterTheDownloadNeverMovesProgressBackwards()
    {
        var snapshot = Snapshot([Receiving(1, 1000)]);
        double? Fraction(TransferProgress? progress) => TransferActivity.Receives(snapshot, _ => progress).Single().Fraction;
        Assert.Equal(0.6, Fraction(new(0.6, "progress_downloading")));
        Assert.Equal(1, Fraction(new(0.1, "progress_saving")));
        // Waiting for the sender's approval is not progress, and neither is an unknown amount.
        Assert.Null(Fraction(new(null, "progress_requesting_access")));
        Assert.Null(Fraction(null));
    }

    [Fact]
    public void OnlyRunningReceivesCount()
    {
        TransferProgress? Half(StoredTransfer _) => new(0.5, "progress_downloading");
        Assert.Empty(TransferActivity.Receives(Snapshot([Receiving(1, 1000, "done")]), Half));
        Assert.Empty(TransferActivity.Receives(Snapshot(targeted: [Direct(TargetedTransferRole.Sender, TargetedTransferState.Transferring)]), Half));
        Assert.Empty(TransferActivity.Receives(Snapshot(targeted: [Direct(TargetedTransferRole.Receiver, TargetedTransferState.Interrupted)]), Half));
        var direct = Assert.Single(TransferActivity.Receives(Snapshot(targeted: [Direct(TargetedTransferRole.Receiver, TargetedTransferState.Transferring)]), Half));
        Assert.Equal("targeted:direct", direct.Id);
        Assert.Equal(0.5, direct.Fraction);
    }

    [Fact]
    public void TheTaskbarWeighsReceivesBySizeAndShowsSendingAsActivity()
    {
        var small = new RunningReceive("a", null, null, 1, 100);
        var large = new RunningReceive("b", null, null, 0.5, 900);
        Assert.Equal(0.55, TransferActivity.Taskbar([small, large], sending: true).Fraction!.Value, 6);
        Assert.Equal(new TaskbarProgress(true, null), TransferActivity.Taskbar([], sending: true));
        Assert.Equal(TaskbarProgress.None, TransferActivity.Taskbar([], sending: false));
        Assert.Equal(TaskbarProgress.None, TransferActivity.Taskbar([Receive(null)], sending: false));
    }

    [Fact]
    public void AnOpenShareIsNotSendingUntilAReceiverDownloads()
    {
        var snapshot = Snapshot(requests: [Request("accepted")]);
        Assert.False(TransferActivity.IsSending(snapshot, [], endpoint => endpoint));
        Assert.True(TransferActivity.IsSending(snapshot, [new(new TransferIdentity.Invitation(7), "endpoint", 1, 1, 10)], endpoint => endpoint));
    }

    [Fact]
    public void AReceiveShowsOneProgressNoticeOnceItRunsBehindTheWindow()
    {
        var notices = new ProgressNotices();
        Assert.Empty(notices.Update([Receive(0.1)], allowed: true, background: false, Start).Show);
        Assert.Empty(notices.Update([Receive(0.2)], true, true, Start).Show);
        Assert.Single(notices.Update([Receive(0.3)], true, true, Start + ProgressNotices.Delay).Show);

        var moved = notices.Update([Receive(0.4)], true, true, Start + ProgressNotices.Delay * 2);
        Assert.Empty(moved.Show);
        Assert.Single(moved.Update);
        // Returning to the window and leaving again must not pop it up a second time.
        Assert.Single(notices.Update([Receive(0.5)], true, false, Start + ProgressNotices.Delay * 3).Update);
        Assert.Empty(notices.Update([Receive(0.6)], true, true, Start + ProgressNotices.Delay * 9).Show);
        // An unknown amount for a moment does not end it; leaving the list does.
        Assert.Empty(notices.Update([Receive(null)], true, true, Start + ProgressNotices.Delay * 9).Remove);
        Assert.Equal(["receive:1"], notices.Update([], true, true, Start + ProgressNotices.Delay * 9).Remove);
    }

    [Fact]
    public void ADismissedOrSwitchedOffProgressNoticeStaysAway()
    {
        var notices = new ProgressNotices();
        notices.Update([Receive(0.1)], true, true, Start);
        Assert.Single(notices.Update([Receive(0.2)], true, true, Start + ProgressNotices.Delay).Show);
        notices.Dismissed("receive:1");
        var later = notices.Update([Receive(0.3)], true, true, Start + ProgressNotices.Delay * 4);
        Assert.Empty(later.Show);
        Assert.Empty(later.Update);

        notices = new ProgressNotices();
        notices.Update([Receive(0.1)], true, true, Start);
        notices.Update([Receive(0.2)], true, true, Start + ProgressNotices.Delay);
        Assert.Equal(["receive:1"], notices.Update([Receive(0.3)], allowed: false, true, Start + ProgressNotices.Delay * 2).Remove);
    }

    [Fact]
    public void ANotificationButtonCarriesItsQuestionAndAnswer()
    {
        foreach (var question in Enum.GetValues<NotificationQuestion>())
            foreach (var accepted in new[] { true, false })
            {
                var answer = new NotificationAnswer(question, "id", accepted);
                Assert.Equal(answer, NotificationAnswer.Parse(new Dictionary<string, string>(answer.Arguments)));
            }
    }

    [Theory]
    [InlineData("ReceiverRequest", "request", "yes")]
    [InlineData("ReceiverRequest", "", "accept")]
    [InlineData("0", "request", "accept")]
    [InlineData("Other", "request", "accept")]
    public void AnythingButAnExactAnswerOnlyOpensTheApp(string question, string id, string answer)
    {
        Assert.Null(NotificationAnswer.Parse(new Dictionary<string, string> { ["question"] = question, ["id"] = id, ["answer"] = answer }));
        Assert.Null(NotificationAnswer.Parse(new Dictionary<string, string>()));
    }

    [Fact]
    public void AnAnswerCountsOnlyWhileItsQuestionIsOpen()
    {
        var request = new NotificationAnswer(NotificationQuestion.ReceiverRequest, "request", true);
        Assert.True(request.IsPending(Snapshot(requests: [Request("requested")])));
        Assert.False(request.IsPending(Snapshot(requests: [Request("expired")])));
        Assert.False(request.IsPending(Snapshot()));

        var pairing = new NotificationAnswer(NotificationQuestion.PairingRequest, "peer", true);
        DeviceRelationship Relationship(DeviceRelationshipState state) =>
            new("peer", state, 1, 2, 1, 1, "Ana", DevicePlatform.Unknown, DeviceFormFactor.Unknown);
        Assert.True(pairing.IsPending(Snapshot(relationships: [Relationship(DeviceRelationshipState.PendingIncoming)])));
        Assert.False(pairing.IsPending(Snapshot(relationships: [Relationship(DeviceRelationshipState.PendingOutgoing)])));
    }

    [Fact]
    public void PreferencesSavedBeforeTheSwitchExistedQuitWithTheWindow()
    {
        var directory = Path.Combine(Path.GetTempPath(), "vnidrop-background-" + Guid.NewGuid().ToString("N"));
        Directory.CreateDirectory(directory);
        try
        {
            File.WriteAllText(Path.Combine(directory, "windows-preferences.json"),
                "{\"Username\":\"Office PC\",\"ReceiveDirectory\":\"C:\\\\Received\"}");
            var loaded = AppPreferences.Load(directory);
            Assert.False(loaded.KeepRunning);
            (loaded with { KeepRunning = true }).Save(directory);
            Assert.True(AppPreferences.Load(directory).KeepRunning);
        }
        finally { Directory.Delete(directory, true); }
    }
}
