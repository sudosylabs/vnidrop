using VniDrop.Native;

namespace VniDrop.Core;

/// <summary>
/// Which peers this device can offer to remember. Every screen and the prompt read this list,
/// so one peer is one decision however many invitation sessions it has.
/// </summary>
public static class PairingDecisions
{
    /// <summary>
    /// One entry per peer, newest session first. The core picks the session itself when asked to
    /// remember (the pending one on a retry, otherwise the newest), so the UI never chooses between
    /// sessions. A peer is left out while it is blocked or saved, or while a request is pending in
    /// either direction: eligibility outlives a request, and asking again would answer a question
    /// already asked. A revoked or declined relationship leaves the peer rememberable again.
    /// </summary>
    public static PairingEligibilitySummary[] Rememberable(
        IEnumerable<PairingEligibilitySummary> sessions,
        IEnumerable<DeviceRelationship> relationships,
        IEnumerable<SavedDevice> savedDevices,
        IEnumerable<string> blockedPeerIds)
    {
        var excluded = new HashSet<string>(blockedPeerIds, StringComparer.Ordinal);
        excluded.UnionWith(savedDevices.Select(device => device.endpointId));
        excluded.UnionWith(relationships
            .Where(relationship => relationship.state is not DeviceRelationshipState.Revoked)
            .Select(relationship => relationship.remoteEndpointId));
        return sessions
            .OrderByDescending(session => session.createdAt)
            .Where(session => !excluded.Contains(session.peerEndpointId))
            .DistinctBy(session => session.peerEndpointId, StringComparer.Ordinal)
            .ToArray();
    }

    // A timeout can leave the request pending. Rust alone selects and validates its original session.
    public static bool CanRetry(DeviceRelationship relationship, IEnumerable<PairingEligibilitySummary> sessions) =>
        relationship.state == DeviceRelationshipState.PendingOutgoing &&
        sessions.Any(session => session.peerEndpointId == relationship.remoteEndpointId);

    public static PairingEligibilitySummary[] Rememberable(CoreSnapshot snapshot) =>
        Rememberable(snapshot.EligibleDevices, snapshot.Relationships, snapshot.Devices, snapshot.BlockedDevices);
}
