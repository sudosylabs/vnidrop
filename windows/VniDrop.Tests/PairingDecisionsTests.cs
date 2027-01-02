using VniDrop.Core;
using VniDrop.Native;
using Xunit;

namespace VniDrop.Tests;

public sealed class PairingDecisionsTests
{
    private static PairingEligibilitySummary Session(string peer, string id, long createdAt, string? name = null) =>
        new(peer, name, DevicePlatform.Unknown, DeviceFormFactor.Unknown, id, 1, createdAt, createdAt + 100);

    private static DeviceRelationship Relationship(string peer, DeviceRelationshipState state) =>
        new(peer, state, 1, 1, 1, 2, null, DevicePlatform.Unknown, DeviceFormFactor.Unknown);

    [Fact]
    public void OnlyAnOutgoingRequestWithRetainedEligibilityOffersRetry()
    {
        var pending = Relationship("phone", DeviceRelationshipState.PendingOutgoing);
        var session = Session("phone", "s1", 1);
        Assert.True(PairingDecisions.CanRetry(pending, [session]));
        Assert.False(PairingDecisions.CanRetry(pending, [Session("other", "s2", 1)]));
        Assert.False(PairingDecisions.CanRetry(Relationship("phone", DeviceRelationshipState.PendingIncoming), [session]));
    }

    [Fact]
    public void SeveralSessionsForOnePeerAreOneDecisionNamedByTheNewest()
    {
        var rememberable = PairingDecisions.Rememberable(
            [Session("laptop", "s1", 1, "Old name"), Session("laptop", "s2", 5, "Site laptop"), Session("phone", "s3", 3)],
            [], [], []);

        Assert.Equal(["s2", "s3"], rememberable.Select(session => session.sessionId));
    }

    [Fact]
    public void RequestsInEitherDirectionSavedAndBlockedPeersOfferNoRememberDecision()
    {
        var peers = new[] { "incoming", "outgoing", "saved", "saved-relationship", "blocked", "declined-before", "fresh" };
        var rememberable = PairingDecisions.Rememberable(
            peers.Select((peer, index) => Session(peer, "s-" + peer, index)),
            [
                Relationship("incoming", DeviceRelationshipState.PendingIncoming),
                Relationship("outgoing", DeviceRelationshipState.PendingOutgoing),
                Relationship("saved-relationship", DeviceRelationshipState.Saved),
                Relationship("declined-before", DeviceRelationshipState.Revoked),
            ],
            [new SavedDevice("saved", null, "Desk", DevicePlatform.Unknown, DeviceFormFactor.Unknown, 1, 1)],
            ["blocked"]);

        Assert.Equal(["fresh", "declined-before"], rememberable.Select(session => session.peerEndpointId));
    }

    [Fact]
    public void NotNowOnOneSessionDefersThePeerSoAnotherSessionDoesNotAskAgain()
    {
        var first = PairingPromptPolicy.Next([], [Session("laptop", "s1", 1)], new HashSet<string>());
        var dismissed = new HashSet<string> { first!.Key };

        var afterAnotherInvitation = PairingPromptPolicy.Next(
            [], PairingDecisions.Rememberable([Session("laptop", "s1", 1), Session("laptop", "s2", 2)], [], [], []), dismissed);

        Assert.Null(afterAnotherInvitation);
    }

    [Fact]
    public void HomeListsOneRowPerPeerWithIncomingRequestsFirst()
    {
        var snapshot = new CoreSnapshot(null!, null!, [], [],
            [
                Relationship("asks", DeviceRelationshipState.PendingIncoming),
                Relationship("waiting", DeviceRelationshipState.PendingOutgoing),
            ],
            [
                Session("asks", "s0", 1, "Market day"),
                Session("laptop", "s1", 2),
                Session("laptop", "s2", 3, "Site laptop"),
                Session("waiting", "s3", 4),
            ],
            [], [], [], []);

        var items = HomeAttention.Items(snapshot);

        Assert.Equal(
            [
                new HomeAttentionItem("attention:asks", "asks", "Market day", "saved_devices_pending_incoming"),
                new HomeAttentionItem("attention:laptop", "laptop", "Site laptop", "saved_devices_eligibility_title"),
            ],
            items);
    }
}
