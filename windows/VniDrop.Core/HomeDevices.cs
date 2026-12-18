using VniDrop.Native;

namespace VniDrop.Core;

public enum LastSeenDay
{
    Today,
    Yesterday,
    Earlier,
}

/// Home lists only the most recently seen saved devices; the full list lives in Settings.
public static class HomeDevices
{
    public const int Limit = 3;

    public static IReadOnlyList<SavedDevice> Recent(IEnumerable<SavedDevice> devices) => devices
        .OrderByDescending(device => device.lastAuthenticatedAt ?? device.createdAt)
        .ThenBy(device => device.endpointId, StringComparer.Ordinal)
        .Take(Limit)
        .ToArray();

    public static LastSeenDay Day(DateTime seen, DateTime today) =>
        (today.Date - seen.Date).Days switch
        {
            <= 0 => LastSeenDay.Today,
            1 => LastSeenDay.Yesterday,
            _ => LastSeenDay.Earlier,
        };
}

/// <summary>One pairing decision waiting on this device, as Home lists it.</summary>
public sealed record HomeAttentionItem(string Key, string PeerEndpointId, string? Name, string DetailKey);

/// <summary>
/// Home's Needs Attention rows: incoming requests, then peers ready to remember, one row per peer.
/// An outgoing request waits on the other device and is not listed.
/// </summary>
public static class HomeAttention
{
    public static HomeAttentionItem[] Items(CoreSnapshot snapshot)
    {
        var incoming = snapshot.Relationships
            .Where(relationship => relationship.state == DeviceRelationshipState.PendingIncoming)
            .OrderByDescending(relationship => relationship.updatedAt)
            .Select(relationship => new HomeAttentionItem(
                "attention:" + relationship.remoteEndpointId,
                relationship.remoteEndpointId,
                Named(DeviceNames.For(snapshot, relationship.remoteEndpointId, relationship.remoteDisplayName), relationship.remoteEndpointId),
                "saved_devices_pending_incoming"));
        var rememberable = snapshot.RememberableDevices
            .Select(session => new HomeAttentionItem(
                "attention:" + session.peerEndpointId,
                session.peerEndpointId,
                string.IsNullOrWhiteSpace(session.remoteDisplayName) ? null : session.remoteDisplayName,
                "saved_devices_eligibility_title"));
        return incoming.Concat(rememberable).ToArray();
    }

    // DeviceNames falls back to the ID; Home shows an unnamed device instead.
    private static string? Named(string name, string endpointId) => name == endpointId ? null : name;
}
