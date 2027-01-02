using VniDrop.Native;

namespace VniDrop.Core;

/// <summary>
/// A receive that is running now, by invitation or from a saved device. <c>Fraction</c> is null while the
/// amount is unknown, for example while the sender decides. <c>Id</c> is the notice ID its outcome uses.
/// </summary>
public sealed record RunningReceive(string Id, string? Name, string? Sender, double? Fraction, ulong TotalSize)
{
    public ulong Bytes => (ulong)((Fraction ?? 0) * TotalSize);
}

/// <summary>What the taskbar button shows: nothing, activity of unknown length, or a fraction.</summary>
public readonly record struct TaskbarProgress(bool Visible, double? Fraction)
{
    public static readonly TaskbarProgress None = new(false, null);
}

public static class TransferActivity
{
    public static string ReceiveNoticeId(StoredTransfer transfer) => "receive:" + transfer.localId;

    public static IReadOnlyList<RunningReceive> Receives(
        CoreSnapshot snapshot,
        Func<StoredTransfer, TransferProgress?> progressOf)
    {
        var invitations = snapshot.Transfers
            .Where(transfer => transfer.Direction == InvitationDirection.Receive && transfer.Status == InvitationStatus.Receiving)
            .Select(transfer => new RunningReceive(
                ReceiveNoticeId(transfer.Value),
                transfer.Value.transferName,
                null,
                DownloadedFraction(progressOf(transfer.Value)),
                transfer.Value.totalSize));
        var direct = SavedDevicesReadModel.Derive(SavedDevicesReadInputs.FromSnapshot(snapshot)).TargetedTransfers
            .Where(transfer => transfer.Direction == SavedDeviceTransferDirection.Incoming
                && transfer.State is TargetedTransferState.Connecting or TargetedTransferState.Transferring)
            .Select(transfer => new RunningReceive(
                SavedDevicesReadModel.TransferNoticeId(transfer.Id),
                transfer.TransferName,
                transfer.PeerDisplayName,
                transfer.State == TargetedTransferState.Transferring ? transfer.ProgressFraction : null,
                transfer.TotalSize));
        return [.. invitations, .. direct];
    }

    // Saving counts each file from zero again, after every byte has arrived.
    private static double? DownloadedFraction(TransferProgress? progress) => progress?.LabelKey switch
    {
        "progress_downloading" => progress.Fraction,
        "progress_saving" => 1,
        _ => null,
    };

    /// <summary>
    /// Receives add up by size. A sender never knows how much a receiver still needs, so sending shows
    /// activity without a fraction. A share nobody is downloading shows nothing.
    /// </summary>
    public static TaskbarProgress Taskbar(IReadOnlyList<RunningReceive> receives, bool sending)
    {
        var measured = receives.Where(receive => receive.Fraction is not null && receive.TotalSize > 0).ToArray();
        if (measured.Length == 0) return sending ? new(true, null) : TaskbarProgress.None;
        var total = measured.Sum(receive => (double)receive.TotalSize);
        return new(true, Math.Clamp(measured.Sum(receive => receive.Fraction!.Value * receive.TotalSize) / total, 0, 1));
    }

    public static bool IsSending(CoreSnapshot snapshot, IReadOnlyList<SenderProgress> samples, Func<string, string> receiverKey) =>
        samples.Count > 0
        && (snapshot.Requests.Any(request => TransferPresentation.IsSending(
                request.Status, samples, request.Value.transferId, receiverKey(request.Value.remoteEndpointId)))
            || snapshot.TargetedTransfers.Any(transfer => TransferPresentation.TargetedSenderActivityBytes(
                samples, transfer.id, transfer.role, transfer.state) is not null));
}
