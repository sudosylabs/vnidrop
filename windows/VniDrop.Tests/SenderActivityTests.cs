using VniDrop.Core;
using VniDrop.Native;
using Xunit;

namespace VniDrop.Tests;

/// Approval, transmission and delivery are separate facts: only a current sample means Sending,
/// and only the durable receiver status means delivered.
public sealed class SenderActivityTests
{
    private static readonly SenderProgress[] Samples =
    [
        new(new TransferIdentity.Invitation(7), "key-b", 1, 1, 10),
        new(new TransferIdentity.Invitation(7), "key-c", 1, 2, 10),
        new(new TransferIdentity.Targeted("t1"), "key-a", 2, 4, 300),
    ];

    [Fact]
    public void AnApprovedReceiverIsSendingOnlyWhileTheProviderServesIt()
    {
        Assert.False(TransferPresentation.IsSending(ReceiverStatus.Accepted, Samples, 7, "key-a"));
        Assert.True(TransferPresentation.IsSending(ReceiverStatus.Accepted, Samples, 7, "key-b"));
        Assert.False(TransferPresentation.IsSending(ReceiverStatus.Accepted, [], 7, "key-b"));
        // A finished receiver's last sample can linger; its durable status decides.
        Assert.False(TransferPresentation.IsSending(ReceiverStatus.Completed, Samples, 7, "key-c"));
    }

    [Fact]
    public void DirectTransferActivityMatchesOnlyItsTargetedIdentity()
    {
        Assert.Null(TransferPresentation.TargetedSenderActivityBytes(Samples, "t1", TargetedTransferRole.Sender, TargetedTransferState.Completed));
        Assert.Null(TransferPresentation.TargetedSenderActivityBytes(Samples, "t1", TargetedTransferRole.Receiver, TargetedTransferState.Approved));
        Assert.Equal(300UL, TransferPresentation.TargetedSenderActivityBytes(Samples, "t1", TargetedTransferRole.Sender, TargetedTransferState.Approved));
        Assert.Null(TransferPresentation.TargetedSenderActivityBytes(Samples, "7", TargetedTransferRole.Sender, TargetedTransferState.Approved));
        Assert.Null(TransferPresentation.TargetedSenderActivityBytes([], "t1", TargetedTransferRole.Sender, TargetedTransferState.Approved));
    }
}
