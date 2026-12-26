using System.Text.Json;
using VniDrop.Native;

namespace VniDrop.Core;

/// <summary>A phase and, when known, its fraction. <c>FileName</c> is the text after the label: the file in
/// progress, or for a share's receiver the bytes of its request in flight.</summary>
public sealed record TransferProgress(double? Fraction, string LabelKey, string? FileName = null);

public static class TransferPresentation
{
    public static bool ShowsTargetedProgress(TargetedTransferState state, ulong totalSize) =>
        totalSize > 0 && state is TargetedTransferState.Connecting
            or TargetedTransferState.Transferring or TargetedTransferState.Interrupted;

    public static int ActiveCount(IEnumerable<InvitationTransfer> transfers, IEnumerable<TargetedTransfer> targeted) =>
        transfers.Count(transfer => transfer.Status is InvitationStatus.Importing or InvitationStatus.Sharing or InvitationStatus.Receiving)
        + ActiveTargeted(targeted).Count;

    /// <summary>The saved-device transfers Home lists under Active, the same ones the notification area counts.
    /// An interrupted transfer waits for Resume on its device's page.</summary>
    public static IReadOnlyList<TargetedTransfer> ActiveTargeted(IEnumerable<TargetedTransfer> transfers) => transfers
        .Where(transfer => transfer.state is TargetedTransferState.Preparing
            or TargetedTransferState.Offering
            or TargetedTransferState.AwaitingApproval
            or TargetedTransferState.Approved
            or TargetedTransferState.Connecting
            or TargetedTransferState.Transferring)
        .ToArray();

    public static (int Interrupted, int AwaitingApproval) DeviceAttention(IEnumerable<TargetedTransfer> transfers) =>
        transfers.Aggregate((Interrupted: 0, AwaitingApproval: 0), (counts, transfer) => transfer.state switch
        {
            TargetedTransferState.Interrupted => (counts.Interrupted + 1, counts.AwaitingApproval),
            TargetedTransferState.AwaitingApproval => (counts.Interrupted, counts.AwaitingApproval + 1),
            _ => counts,
        });

    /// <summary>What the History page lists: invitation transfers, both directions, that can no longer change, newest
    /// first. Running work stays on Home; direct transfers stay on their device's page. Matches iPhone and Mac History.</summary>
    public static IReadOnlyList<InvitationTransfer> History(IEnumerable<InvitationTransfer> transfers) => transfers
        .Where(transfer => transfer.Direction != InvitationDirection.Unknown && IsFinished(transfer.Status))
        .OrderByDescending(transfer => transfer.Value.updatedAt)
        .ToArray();

    private static bool IsFinished(InvitationStatus status) =>
        status is InvitationStatus.Done or InvitationStatus.Cancelled or InvitationStatus.Stopped or InvitationStatus.Failed;

    public static ulong[] DeletableHistoryIds(IEnumerable<InvitationTransfer> transfers) => transfers
        .Where(transfer => IsFinished(transfer.Status))
        .Select(transfer => transfer.Value.transferId)
        .Distinct()
        .ToArray();

    public static string[] DeletableTargetedHistoryIds(IEnumerable<TargetedTransfer> transfers) => transfers
        .Where(transfer => transfer.state is TargetedTransferState.Completed
            or TargetedTransferState.Declined
            or TargetedTransferState.Cancelled
            or TargetedTransferState.Failed)
        .Select(transfer => transfer.id)
        .Distinct(StringComparer.Ordinal)
        .ToArray();

    public static TransferProgress? Progress(IReadOnlyList<CoreEvent> events, ulong id, string direction, ulong size)
    {
        var latest = events.LastOrDefault(e => e.transferId == id && e.direction == direction && e.phase is "import" or "network" or "handshake" or "download" or "export" or "lifecycle");
        if (latest is null || latest.kind is "done" or "failed" or "cancelled" or "share-stopped") return null;
        var data = Data(latest);
        var done = Number(data, "exported", "downloaded", "offset", "end_offset", "transferred", "written");
        var total = Number(data, "file_size", "total_size", "size", "total") ?? size;
        var label = latest.phase switch
        {
            "import" => "progress_preparing", "handshake" => "progress_requesting_access", "network" => "progress_connecting",
            "download" => latest.kind == "found-collection" ? "progress_getting_ready" : "progress_downloading",
            "export" => "progress_saving", _ => "progress_working"
        };
        return new(done is not null && total > 0 ? Math.Clamp(done.Value / total, 0, 1) : null, label, Text(data, "file_name"));
    }

    /// <summary>
    /// Bytes the provider is moving to one receiver of a share right now, or null when it serves no
    /// request for that receiver. A sample covers one request and restarts on the next, so callers
    /// show activity, never a percentage, and take delivery only from the receiver's durable status.
    /// </summary>
    /// <param name="receiverKey">The receiver's <c>VnidropMethods.ReceiverProgressKey</c>.</param>
    public static ulong? SenderActivityBytes(IReadOnlyList<SenderProgress> samples, ulong transferId, string receiverKey)
    {
        var live = samples.Where(sample => sample.transfer is TransferIdentity.Invitation invitation
            && invitation.id == transferId && sample.receiverKey == receiverKey).ToArray();
        return live.Length == 0 ? null : live.Aggregate(0UL, (sum, sample) => sum + sample.requestPayloadBytes);
    }

    /// <summary>
    /// Whether the provider is sending to this receiver now. Approval alone is not sending: an
    /// accepted receiver with no current sample (connecting, between requests, dropped) reads Approved.
    /// </summary>
    public static bool IsSending(ReceiverStatus status, IReadOnlyList<SenderProgress> samples, ulong transferId, string receiverKey) =>
        status == ReceiverStatus.Accepted && SenderActivityBytes(samples, transferId, receiverKey) is not null;

    /// <summary>
    /// Bytes the provider is sending for one direct transfer now, or null. Activity only: the sender
    /// never shows a fraction of a direct transfer, and a vanished sample is not completion.
    /// </summary>
    public static ulong? TargetedSenderActivityBytes(IReadOnlyList<SenderProgress> samples, string transferId,
        TargetedTransferRole role, TargetedTransferState state)
    {
        if (role != TargetedTransferRole.Sender || state != TargetedTransferState.Approved) return null;
        var live = samples.Where(sample => sample.transfer is TransferIdentity.Targeted targeted && targeted.id == transferId).ToArray();
        return live.Length == 0 ? null : live.Aggregate(0UL, (sum, sample) => sum + sample.requestPayloadBytes);
    }

    public static string? ActivityKey(CoreEvent e) => (e.phase, e.kind) switch
    {
        ("import", "started") => "transfer_event_preparing", ("ticket", "created") => "transfer_event_ready",
        ("network", "connecting" or "connected") => "transfer_event_connecting", ("download", "found-collection") => "transfer_event_downloading",
        (_, "receiver-requested") => "transfer_event_requested", (_, "receiver-accepted" or "receiver-auto-approved") => "transfer_event_approved",
        (_, "receiver-refused") => "transfer_event_refused", (_, "receiver-completed") or ("lifecycle", "done") => "transfer_event_completed",
        (_, "share-stopped") or ("lifecycle", "cancelled") => "transfer_event_stopped", (_, "failed") => "transfer_event_failed", _ => null
    };

    private static JsonElement Data(CoreEvent e)
    {
        try { using var data = JsonDocument.Parse(e.dataJson); return data.RootElement.Clone(); }
        catch (JsonException) { return default; }
    }
    private static string? Text(JsonElement data, string key) => data.ValueKind == JsonValueKind.Object && data.TryGetProperty(key, out var value) && value.ValueKind is JsonValueKind.String or JsonValueKind.Number ? value.ToString() : null;
    private static double? Number(JsonElement data, params string[] keys)
    {
        foreach (var key in keys)
            if (data.ValueKind == JsonValueKind.Object && data.TryGetProperty(key, out var value) && value.ValueKind == JsonValueKind.Number && value.TryGetDouble(out var number) && double.IsFinite(number) && number >= 0) return number;
        return null;
    }
}
