# VniDrop Core Send/Receive Flow

This crate owns the transfer backend. Platform/UI code should pass file handles
or paths into Rust and react to `CoreEvent` updates; it should not move file
bytes through Kotlin memory.

## Send

1. `initialize(app_data_dir, event_sink)` starts the Iroh endpoint, blob
   provider, handshake protocol, SQLite repository, and event hub.
2. `share_files(sources, metadata)` validates platform sources, streams each
   file into `iroh-blobs`, stores a collection, and returns a VniDrop ticket.
3. New VniDrop shares are `ApprovalRequired` by default. A copied ticket is not
   enough to read bytes until the sender approves the receiver endpoint.
4. The blob provider is **default-deny**: only hashes registered for an active
   share (collection root **and** each member blob) may be served, and only when
   access policy allows that remote endpoint. Unknown hashes are refused.
5. The sender observes receiver requests through `CoreEvent` entries with
   `phase="approval"` and can query them with
   `list_receiver_requests(transfer_id)`.
6. `respond_receiver_request(request_id, accepted, reason)` accepts or refuses a
   pending request. Accepted requests create a time-limited access session for
   the receiver endpoint. Only one unanswered request per endpoint and
   transfer is admitted. When capacity exceeds one, a single peer cannot
   occupy the final slot.
7. Ticket strings are capabilities. Share events emit hash/size metadata only —
   never the full ticket payload.

## Receive

1. `receive(ticket, output_dir, receiver_name)` parses and validates the ticket.
2. VniDrop tickets first connect to the handshake ALPN
   `/vnidrop/handshake/4` (offering `/3` and `/2` for older senders) and send
   `RequestTransfer` metadata, including this device's platform and form
   factor, to the sender.
3. If approved, the receiver connects to the blobs ALPN, downloads the
   collection, and streams files to `output_dir`. Each export must match the
   downloaded collection's file size before publication.
4. If refused, expired, unknown, or cancelled, the receive transfer is marked
   `failed` or `cancelled` and emits an error/lifecycle event.
5. Only `vnd1:` VniDrop tickets are accepted. Raw iroh `BlobTicket` strings are
   rejected at parse time so receive always runs the approval handshake.

## Saved Devices And Targeted Transfers

1. A completed authenticated invitation transfer creates a short-lived pairing
   eligibility. Both devices must explicitly consent before either relationship
   becomes `Saved`; decline, forget, block, expiry, or replay cannot save it.
2. A saved device's remote display name comes from authenticated transfer
   metadata and may refresh after later authenticated transfers. A local label
   is private to this installation, takes display precedence in the UI, and is
   preserved independently across restart and schema migration.
3. `new_targeted_transfer_preparation` creates a one-shot sender preparation.
   Its `send` operation imports an immutable manifest, returns the durable
   identity after registration, and sends only a receiver-bound offer. Approval
   stores protected authorization in core custody; targeted work creates no
   invitation history, receiver approval request, invitation delivery receipt,
   received-artifact row, or pairing eligibility.
4. Targeted blobs are default-deny and scoped to the intended saved endpoint.
   Knowing a transfer id, manifest hash, member hash, or blob address does not
   authorize another device to discover, approve, or download the payload.
5. Approved receives use the same streaming, no-overwrite paths, and output-sink
   terminal-callback guarantees as invitation receives. Verified progress is
   monotonic and bounded; interrupted work and protected authorization resume
   after restart without another approval. A targeted receive records staging
   identity before publishing each output. On resume, Rust verifies the content
   of any matching published checkpoint before skipping it.
6. Receiver completion is durable locally and acknowledged to the sender with
   idempotent retry. Targeted cancel and delete synchronously signal local active
   work before durable cleanup; forget and block revoke affected relationships
   and active targeted work within their core operation. All four durably deny
   reuse and perform idempotent payload/secret cleanup. Locally cancelled or
   deleted transfers retry peer notification for up to seven days while the
   relationship remains saved.
7. A missing or corrupted endpoint credential remains fail-closed during normal
   startup. The explicit pre-start identity-reset constructor accepts only that
   unrecoverable state, atomically invalidates identity-bound relationships,
   eligibility, targeted authorization, and retry state, then creates a new
   protected identity. Transfer history and received files remain; old active
   Invitation transfers are stopped and Saved devices must be paired again.
8. Saved devices, relationships, pairing eligibility, and targeted transfers are
   shipped Rust core domains. KMP and Apple expose Saved Devices as a top-level
   destination without an experimental preference gate. Their read models derive
   action availability from durable core reads; see the
   [UI contract](../../shared/docs/saved-devices-ui-contract.md).

A completed receiver can remove its history while the sender is unreachable.
The completion outbox keeps the protected authorization needed to deliver
the receipt. History deletion does not send cancellation in that case.
Reconciliation spaces out retries up to five minutes for an unreachable peer.
The authorization and completion queues stop automatic delivery after seven
days from enqueue, even if the transfer was subsequently edited or hidden.
The v3 wire rejection can also indicate a temporary credential failure. An
authenticated peer stop is definitive. A generic rejection keeps the bounded
retry schedule. Expiring a notification does not cancel an approved transfer.

Startup checks saved relationships against the protected grants issued to each
peer before restoring sender access. The router starts after recovery. Missing
or corrupt issued grants retire the relationship and its transfers. A temporarily
unreadable issued grant keeps the relationship and payload pinned without
restoring provider access. A subsequent verified restart restores it. A missing
held grant during rotation is a different case. Failure to establish the local
endpoint identity still prevents startup.

New pairing requests and eligibility summaries use the same order, newest
first with insertion order breaking timestamp ties. An existing attempt uses
only its original session. A matching incoming request followed by a local
Remember decision answers the existing request in its original generation.
A rejection can release an unacknowledged outgoing request only while its
peer, session and generation still match and neither grant has been stored.
The next explicit attempt can select a newer valid invitation.

An outgoing pairing attempt keeps its original protected capability until a
positive reply, explicit decision, revocation or the original 24-hour expiry.
An explicit retry after a timeout can reuse its pending session and generation.
A missed local revocation is tracked by generation. On the next valid invitation
contact the core tries to deliver it before creating new pairing eligibility.
A stale notice cannot end a newer relationship. This recovery requires contact
and does not run a background discovery service.

Peer teardown revokes every live stream before reclaiming the first payload.
An unavailable credential store can postpone physical erasure. Disabled secret
metadata remains available to retry cleanup. Endpoint identity errors continue
to prevent an unsafe restart.

## Core States And Events

- Invitation transfer statuses include `importing`, `sharing`, `receiving`,
  `done`, `failed`, `cancelled`, and `stopped`.
- Event phases include `startup`, `recovery`, `shutdown`, `provider`, `error`,
  `import`, `ticket`, `lifecycle`, `network`, `download`, `export`, `access`,
  `handshake`, `approval`, `transfer`, `delivery`, `pairing`,
  `targeted_transfer`, and `runtime_obligation`.
- Events reach `CoreEventSink` immediately. `list_events` flushes queued
  persistence before reading SQLite. Progress samples occupy at most a quarter
  of the configured history. Approval, delivery and lifecycle events bypass
  the routine queue limit.
- `shutdown()` is idempotent and flushes events before stopping the router.

### Sender progress

`list_sender_progress()` returns live attributable requests after the first
file bytes are observed. Match `SenderProgress.transfer` directly to the
corresponding public record.

| TransferIdentity | Public record |
| --- | --- |
| `Invitation { id }` | `StoredTransfer.transfer_id` (numeric) |
| `Targeted { id }` | `TargetedTransfer.id` (string) |

Use the receiver key to distinguish receivers. Connection and request IDs
identify this stream only. Replace the previous `request_payload_bytes`
sample for that stream. A reconnect can start a different request that
sends only missing ranges. Never add successive samples together or present
this counter as an overall verified percentage. Use the receiver's durable
`verified_bytes` where available. Only a receipt confirms delivery.
Absence of a live sample does not imply completion.

This changes the pre-release sender snapshot binding. Regenerate platform
bindings with the core. The network protocol and stored IDs are unchanged.

The provider emits cumulative payload bytes in `payload_bytes` and the existing
`end_offset` field. File offsets reset at each blob. Rust counts the requested
ranges of each file and excludes the collection header, names and size probes.
A probe marker has no payload count. A request that could belong to multiple
authorized shares has no attributed progress. Every requested hash must keep
at least one of its original authorizations until that request finishes.

### Pairing and targeted-transfer event catalog

Treat every event as a wake-up: refresh durable state via list/get APIs.
Targeted progress updates persist monotonic `verified_bytes`; Targeted events
are refresh hints and the durable targeted-transfer snapshot is authoritative.

**`pairing`:** `eligibility-available`, `eligibility-removed`,
`relationship-changed`, `relationship-grant-rotated`, `saved-device-forgotten`,
`device-blocked`.

**`targeted_transfer`:** `offer-received`, `approved`, `offer-declined`,
`created`, `offering`, `awaiting-approval`, `connecting`, `transferring`,
`progress`, `interrupted`, `completed`, `cancelled`, `failed`, `deleted`.
Domain contract v2 does not transport transfer identity in these event payloads.

## Platform File Rules

- Desktop uses normal filesystem paths.
- Android expands SAF folders to relative document names before import. Rust
  asks Kotlin for each file when a streaming slot opens and owns its detached
  descriptor. Direct file selections can also lend descriptors for duplication.
  The source limit counts picker selections and the collection limit counts files.
- iOS starts the security-scoped URL lease in Swift and keeps it alive while
  Rust streams from the accessible file URL/path.

## Durability And Filesystem Policy

- SQLite records have a local UUID in addition to the protocol transfer ID.
  Schema-v2 records are migrated in place and keep their tickets and history.
- Imports and receives are recorded before work begins. A process restart marks
  interrupted work failed and expires approval requests that no longer have an
  in-memory responder.
- Pending invitation delivery receipts retry for up to 24 hours after the
  receive outcome. Expiry leaves the local transfer outcome intact.
- Persisted shares are restored only when their root collection is complete and
  readable. Missing or corrupt roots fail closed and emit a recovery event.
- Receive destinations use a no-overwrite policy. Rust syncs each file in
  a uniquely named staging directory on the destination filesystem before
  publishing it with a no-clobber hard link or exclusive rename. App-profile
  ownership records let startup and storage maintenance reclaim interrupted
  staging. Cleanup only touches recorded files whose ownership marker matches.
  Invitation retries verify the published file identity, size, and content
  before reusing it, including after a process restart.
- Android defaults to the shared system Downloads collection via MediaStore
  (`ReceiveFolderKind.AndroidPublicDownloads` on API 29+). Files show up in the
  user's Downloads UI like a browser download. Custom folders still use a SAF
  tree URI from the folder picker. Both Android sinks open a writable file
  descriptor for each staged file and lend it to Rust through
  `ReceiveOutputSinkV2`. On invitation retry the sink reopens only a recorded
  publication at the requested destination. Rust verifies its content hash
  and size before skipping it. An unrecorded file remains a conflict.
- Foreign output sinks receive exactly one terminal callback after a successful
  `start_file`: `finish_file` or `abort_file`.

## Blob Retention Policy

Stopping a share immediately removes its provider mapping and approval state,
so outstanding VniDrop tickets can no longer download content. Physical blob
chunks are not force-deleted at stop time because content-addressed chunks may be
shared by another active collection. Every active outgoing share has a persistent
`vnidrop/share/<local-id>` tag; stopping or deleting it removes that tag, and the
configured garbage collector later reclaims content with no remaining persistent
or temporary tag. Invitation downloads keep a temporary tag through export.
Targeted downloads retain a persistent tag while interrupted and release it
on completion or termination. Restart reconciliation repairs active-share tags,
removes orphan share tags, and honors outstanding stop markers before serving.
A failed stop write does not count as a live share. If neither SQLite nor the
marker can be written, the error explicitly limits denial to this run.

The store checks for unreferenced blobs every minute. A sweep is allowed only
after successful restoration. A session shorter than a minute can still leave
data for a later session. The collector traces shared collection members
through their tags. Never delete individual content hashes on a stop.

The explicit transfer-cache action is available only when no transfer or share is
active. It shuts the core down cleanly, removes the app-owned blob store, and then
restarts the core with the same identity and network configuration. Clearing
terminal history preserves ongoing transfers, pending receipts, and published
files. Cache cleanup runs when the core is idle and no resumable transfer or
pending offer needs its cache.

## Resource Limits

`CoreLimits` controls source count, collection files and bytes, path and ticket
sizes, metadata, retained events, pending approvals, concurrent transfers, and
the event persistence queue. `initialize` uses conservative defaults (including
bounded ticket size, pending approvals, and total collection bytes);
`initialize_with_limits` supports stricter deployments and tests. Invitation
sends check the selected source count and transfer name before inserting the
`importing` record. Import then expands sources and enforces collection path,
file count, and byte limits before publishing a share. Receives check ticket
limits before connecting and bound remote collection metadata before downloading
file content.

Manual `approve_endpoint_for_transfer` only applies to active shares, requires a
non-empty endpoint id, and creates a time-limited session (same TTL as handshake
approval), never a permanent grant.
