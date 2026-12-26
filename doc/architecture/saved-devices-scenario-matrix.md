# Saved Devices read-model scenario matrix

This is the canonical behavior matrix for the Kotlin and Apple in-process Saved
Devices read models. Each platform implements the matrix independently over the
same Rust reads. It is a contract for presentation facts, not a request for a
cross-platform UI implementation or a revisioned Rust aggregate snapshot.

## Durable read inputs

The read model accepts the current results of:

- pairing eligibilities;
- device relationships;
- saved devices;
- pending Targeted offers;
- Targeted transfer history.

Events are not an input. An event only wakes the platform, which performs the
reads again. Reconstructing the read model after process restart with the same
durable inputs produces the same relationship, history, and action facts.

Pending Targeted offers are live-session state and can disappear on restart,
timeout, disconnect, or sender cancellation. The durable transfer history is
still derived independently of that queue.

## Relationship scenarios

| Core read result | Main Saved Devices fact | Available decision |
|---|---|---|
| Pairing eligibility only | Eligible peer, not a Saved device | Remember or decline |
| `PendingIncoming` relationship | Outstanding consent request | Accept or decline |
| `PendingOutgoing` relationship | Outstanding consent request | No local decision while the peer answers |
| Saved-device row | Saved device | Open details; send, label, forget, or block there |
| `Saved` relationship without a saved-device row | No usable device row | Refresh on the next signal; do not synthesize identity data |
| `Revoked` / forgotten relationship | No pending or saved row | No action on the absent relationship |
| `Blocked` relationship | No pending or saved row | Unblocking is not part of this feature surface |
| Identity reset | Old Saved-device rows are absent from current reads | Devices must pair again; retained transfer roles still determine direction |

### One decision per peer

The core keeps one eligibility per invitation session, so a peer met through
several invitations has several. The core also keeps a peer's eligibility
until the device is saved, so it is still listed while a request is pending
in either direction. Every platform therefore derives decisions per peer from
the same rule (Apple and Kotlin `SavedDevicesReadModel`, Windows
`PairingDecisions`, Linux `devices.rs`):

- A peer offers Remember only when it is not saved, not blocked, and has no
  `PendingIncoming`, `PendingOutgoing`, `Saved` or `Blocked` relationship. A
  `Revoked` relationship leaves it rememberable. The newest session names it.
- A `PendingIncoming` relationship offers Accept or Decline and carries the best
  known name: the newest session's, then the relationship's, then the saved one.
- Home's Needs Attention, the Devices list, the prompt and notifications all read
  this one result, so they never disagree on a count or a name.

An incoming request outranks an eligibility in the single prompt host because
the remote peer is waiting for the local decision. Not now is session-local
suppression keyed by peer, not a durable decline: another invitation from the
same peer does not ask again, and the decision stays in the main list. Decline
is durable (`decline_pairing_eligibility` removes every session of the peer).

`request_saved_device_pairing` and `respond_to_device_pairing` return `false`
when the call worked but nothing happened: the peer declined, the request
expired or was already answered. Platforms report that outcome
(`pairing_request_unsuccessful`, `pairing_response_unsuccessful`) and read the
lists again; they never treat it as success.

## Targeted transfer action matrix

The same action facts apply on Kotlin and Apple. `Receive` and `Resume` are
receiver-only because they pull bytes into a local destination.

| Durable state | Sender actions | Receiver actions | Receiver progress |
|---|---|---|---|
| `Preparing` | Cancel | Cancel | Hidden |
| `Offering` | Cancel | Cancel | Hidden |
| `AwaitingApproval` | Cancel | Cancel | Hidden |
| `Approved` | Cancel | Receive, Cancel | Hidden |
| `Connecting` | Cancel | Cancel | Visible when total size is known |
| `Transferring` | Cancel | Cancel | Visible when total size is known |
| `Interrupted` | Cancel | Resume, Cancel | Preserved and visible when total size is known |
| `Completed` | Delete | Delete | Hidden |
| `Declined` | Delete | Delete | Hidden |
| `Cancelled` | Delete | Delete | Hidden |
| `Failed` | Delete | Delete | Hidden |
| `Deleted` | Not rendered | Not rendered | Hidden |

The sender never shows a fraction: only the receiver verifies bytes. Only the
receiver enters `Connecting` and `Transferring`. The sender stays `Approved`
while serving the receiver until settlement. In that state its row reads Sending with
the bytes of the requests in flight when `list_sender_progress` has a
`TransferIdentity::Targeted` sample for it, and its durable state otherwise. A
sample that disappears is not completion; the durable state decides. Invitation
receivers follow the same rule: an accepted receiver reads Sending only with a
current sample for its receiver key, and Approved otherwise.

Transfer direction comes from the durable sender/receiver role recorded by the
core, not by comparing endpoints with the installation's current identity. This
keeps history correct after identity reset.

## Lifecycle scenarios

| Scenario | Read-model result |
|---|---|
| Cancel completes | Durable `Cancelled` row with Delete action |
| Sender abandons before approval | No history row after cancellation and removal settle |
| Approval wins the stop race | Durable cancellation semantics; eventual `Cancelled` row |
| Offer or delivery fails after registration | Durable `Failed` row with Delete action |
| Retry after failure | A new transfer identity; both history rows remain independently derived |
| Event is missed | Next refresh derives entirely from current reads |
| Process restarts | Durable relationships and transfers reconstruct the same facts; live offers may be gone |

Abandonment is not a separate durable state. Platforms stop through the
preparation handle, and the core decides whether the result is no history or a
durable `Cancelled` row. Neither read model maintains a hidden-transfer overlay.

## Test mapping

- Kotlin: `SavedDevicesReadModelTest`
- Apple: `SavedDevicesReadModelTests`

Both suites cover sender and receiver actions, receiver-only progress, sorting
and joins, deleted-row filtering, role-based direction after identity reset,
terminal relationship filtering, cancel/race/failure/retry history inputs, and
event-independent rebuilds. A live offer without a receiver-side durable
transfer row remains separate from transfer history, characterizing the current
offer/history boundary without synthesizing lifecycle state.

## Wave 1 Runtime obligation matrix

Runtime retention is a separate application-lifetime policy; whether a
notification is currently displayed does not affect it. Android still keeps the
process alive for idle saved-device receive when background notifications are
enabled, because those offers never become a core receiver obligation until the
user approves them.

| Core fact | Sender obligation | Receiver obligation |
|---|---|---|
| Invitation `Importing` | Yes | Not a valid receiver combination |
| Invitation `Sharing` | Yes | Not a valid receiver combination |
| Invitation `Receiving` | Not a valid sender combination | Yes |
| Targeted preparation before registration | Yes through neutral core facts | No |
| Targeted durable `Preparing` | Yes | No |
| Targeted `Offering` / `AwaitingApproval` | Yes | No |
| Targeted `Approved` / `Connecting` / `Transferring` | Yes | Yes |
| Targeted `Interrupted` | Yes while sender content remains available | No active receive obligation |
| Any terminal state | No | No |

The core contract exposes Targeted Transfer preparation before durable
registration through neutral Runtime obligation facts. Both platform lifecycle
adapters now consume those facts directly.
