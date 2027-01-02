# Saved devices UI contract (KMP + Apple)

Product UI for saved devices and targeted transfers. Rust UniFFI is the source
of behaviour; this document keeps Apple and KMP interaction semantics aligned.

Status: implemented, top-level product surface. KMP covers Android. Windows
and Linux releases use separate native WinUI and GTK implementations; see the
[platform overview](../../doc/architecture/platforms.md).

## Vocabulary

Use **saved device**, **device relationship**, **targeted transfer**, **invitation transfer**. Do not say contact, person, or account in UI copy.

## Product surface

- Android exposes Saved Devices as a top-level destination. It is not controlled
  by an experimental preference.
- Apple exposes saved devices on Home on both iOS and macOS.
- The populated main screen lists saved devices and outstanding consent
  requests. Targeted Transfer history belongs to the selected device's detail
  surface, not the global list.

## Events are wake-ups

`pairing` and `targeted_transfer` core events (and KMP `CoreSignal.PairingChanged` / `TargetedTransferChanged`) mean: refresh durable state via list/get APIs. Do not treat event payloads as authoritative storage. Deduplicate by event id/revision when needed.

Relevant kinds:

- **pairing:** `eligibility-available`, `eligibility-removed`, `relationship-changed`, `relationship-grant-rotated`, `saved-device-forgotten`, `device-blocked`
- **targeted_transfer:** `offer-received`, `approved`, `offer-declined`, `created`,
  `offering`, `awaiting-approval`, `connecting`, `transferring`, `progress`,
  `interrupted`, `completed`, `cancelled`, `failed`, `deleted`. Domain contract
  v2 transports no transfer identity in these wake-ups; refresh list/get after
  each event.

## Pairing

After a completed invitation transfer, eligibility may exist. The user may accept or decline. Mutual consent yields a saved device. Pending eligibility/relationship state must remain reachable if an in-flow prompt is dismissed.

A pending outgoing request replaces the Remember prompt. If the peer still has
eligibility, offer an explicit retry on that request. A timeout can leave the
original invitation available, while acknowledgment consumes it. Public
relationship records omit the session ID, so another invitation for the same
peer can also satisfy this display condition. Rust validates the original
session on retry. Surface a false result and refresh instead of silently
starting a different pairing. Never resend on refresh.

## Targeted approve / pull

1. List pending targeted offers (or react to `offer-received`).
2. `respond_to_targeted_offer(transfer_id, accepted)` → typed outcome only:
   - `Approved { transfer_id }`
   - `Declined`
   - `AlreadySettled { transfer_id }`
3. Never accept or display authorization/grant strings across the public binding.
4. Pull / resume with **transfer id + destination** (path or output sink).
   - Android KMP: the MediaStore Downloads sink used by Invitation receives.
   - Legacy Windows / Linux KMP hosts: configured filesystem receive folder path when no output sink is provided.

## Targeted lifecycle

The selected device's detail surface owns receive, resume, cancel, delete,
progress, and terminal Targeted Transfer states. Background approval
notifications are wake-ups into the same durable-state refresh path.

Label, forget, and block actions are available from Saved Devices. Label edits
preserve the draft and editor on failure and close only after a successful save.
