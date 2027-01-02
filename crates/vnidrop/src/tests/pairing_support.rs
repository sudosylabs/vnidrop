//! Steps shared by tests that pair two real cores.

use std::time::{Duration, Instant};

use crate::{DeviceRelationship, DeviceRelationshipState, ReceiverRequest, VnidropCore};

/// Only a hang should reach this. A loaded CI runner can lose a first attempt, and the
/// core retries a delivery receipt after 10 seconds and again after 25.
const PEER_WAIT: Duration = Duration::from_secs(60);

fn wait_for<T>(expected: impl std::fmt::Display, mut find: impl FnMut() -> Option<T>) -> T {
    let started = Instant::now();
    loop {
        if let Some(found) = find() {
            return found;
        }
        assert!(started.elapsed() < PEER_WAIT, "timed out: {expected}");
        std::thread::sleep(Duration::from_millis(25));
    }
}

pub(super) fn wait_for_receiver_request(sender: &VnidropCore, transfer_id: u64) -> ReceiverRequest {
    wait_for("receiver request never arrived", || {
        sender
            .list_receiver_requests(transfer_id)
            .unwrap()
            .into_iter()
            .find(|request| request.status == "requested")
    })
}

pub(super) fn wait_for_eligibility(core: &VnidropCore, peer: &str) {
    wait_for(format!("eligibility for {peer} never appeared"), || {
        core.list_pairing_eligibilities()
            .unwrap()
            .into_iter()
            .find(|entry| entry.peer_endpoint_id == peer)
    });
}

fn relationship(core: &VnidropCore, peer: &str) -> Option<DeviceRelationship> {
    core.list_device_relationships()
        .unwrap()
        .into_iter()
        .find(|entry| entry.remote_endpoint_id == peer)
}

pub(super) fn wait_for_relationship(
    core: &VnidropCore,
    peer: &str,
    state: DeviceRelationshipState,
) -> DeviceRelationship {
    wait_for(
        format!("relationship {peer} never reached {state:?}"),
        || relationship(core, peer).filter(|entry| entry.state == state),
    )
}

/// Accepts until both sides are saved. Accepting makes one attempt; if that times out, the
/// request stays pending for the person to accept again, so waiting alone cannot finish it.
pub(super) fn accept_pairing(accepter: &VnidropCore, requester: &VnidropCore) {
    let requester_id = requester.status().endpoint_id;
    let accepter_id = accepter.status().endpoint_id;
    let state = |core: &VnidropCore, peer: &str| relationship(core, peer).map(|entry| entry.state);
    let accept = || {
        accepter
            .respond_to_device_pairing(requester_id.clone(), true)
            .unwrap()
    };
    assert!(accept());
    wait_for("pairing never reached Saved on both sides", || {
        let accepted = state(accepter, &requester_id);
        if accepted == Some(DeviceRelationshipState::PendingIncoming) {
            accept();
        }
        (accepted == Some(DeviceRelationshipState::Saved)
            && state(requester, &accepter_id) == Some(DeviceRelationshipState::Saved))
        .then_some(())
    });
}
