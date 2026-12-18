use super::*;

#[test]
fn startup_validates_issued_grants_before_restoring_approved_shares() {
    let owner = ProtectedNode::new();
    let lost = ProtectedNode::new();
    let valid = ProtectedNode::new();
    establish_saved(&owner, &lost, 110_330);
    establish_saved(&owner, &valid, 110_331);
    let stale = approve_one(&owner, &lost, b"lost grant", "a.txt");
    let kept = approve_one(&owner, &valid, b"unrelated", "b.txt");
    let peer = lost.core().status().endpoint_id;
    let handle = owner
        .core()
        .targeted_faults_for_test()
        .store
        .issued_grant_handle(&peer);
    let protocol_id = owner
        .core()
        .targeted_blob_ticket_for_test(stale.id.clone())
        .unwrap()
        .0;
    assert!(owner.core().serving_for_test(protocol_id));
    owner.core().shutdown();
    owner.secret_store.remove_for_test(&handle);
    let owner = owner.restart();
    assert!(owner
        .core()
        .list_saved_devices()
        .unwrap()
        .iter()
        .all(|d| d.endpoint_id != peer));
    assert!(
        !owner.core().serving_for_test(protocol_id),
        "removed relationship still served"
    );
    assert!(!owner
        .core()
        .targeted_payload_is_registered_for_test(stale.id.clone())
        .unwrap());
    assert_eq!(
        owner
            .core()
            .get_targeted_transfer(stale.id.clone())
            .unwrap()
            .unwrap()
            .state,
        TargetedTransferState::Cancelled
    );
    assert_eq!(
        owner
            .core()
            .runtime_obligation_facts()
            .unwrap()
            .targeted_provider_availability,
        1
    );
    let output = tempfile::tempdir().unwrap();
    let destination = output.path().to_string_lossy().into_owned();
    assert!(lost
        .core()
        .receive_targeted_transfer(stale.id, destination.clone())
        .is_err());
    assert!(!output.path().join("a.txt").exists());
    valid
        .core()
        .receive_targeted_transfer(kept.id, destination)
        .unwrap();
    assert_eq!(
        std::fs::read(output.path().join("b.txt")).unwrap(),
        b"unrelated"
    );
}

#[test]
fn locked_issued_grant_defers_access_until_a_verified_restart() {
    let owner = ProtectedNode::new();
    let peer = ProtectedNode::new();
    establish_saved(&owner, &peer, 110_332);
    let transfer = approve_one(&owner, &peer, b"preserve", "paused.txt");
    let handle = owner
        .core()
        .targeted_faults_for_test()
        .store
        .issued_grant_handle(&peer.core().status().endpoint_id);
    owner.core().shutdown();
    owner.secret_store.lock_handle(Some(handle));
    let owner = owner.restart();
    assert_eq!(owner.core().list_saved_devices().unwrap().len(), 1);
    assert!(!owner
        .core()
        .targeted_payload_is_registered_for_test(transfer.id.clone())
        .unwrap());
    assert!(owner.core().targeted_pinned_for_test(&transfer.id));
    owner.secret_store.lock_handle(None);
    let owner = owner.restart();
    assert!(owner
        .core()
        .targeted_payload_is_registered_for_test(transfer.id.clone())
        .unwrap());
    let dir = tempfile::tempdir().unwrap();
    peer.core()
        .receive_targeted_transfer(transfer.id, dir.path().to_string_lossy().into_owned())
        .unwrap();
    assert_eq!(
        std::fs::read(dir.path().join("paused.txt")).unwrap(),
        b"preserve"
    );
}

#[test]
fn fresh_pairing_uses_the_newest_mutual_invitation_after_asymmetric_dismissal() {
    let alice = ProtectedNode::new();
    let bob = ProtectedNode::new();
    let alice_id = alice.core().status().endpoint_id;
    let bob_id = bob.core().status().endpoint_id;
    complete_transfer(&alice, &bob, 110_333);
    bob.core()
        .decline_pairing_eligibility(alice_id.clone())
        .unwrap();
    complete_transfer(&bob, &alice, 110_334);
    assert_eq!(alice.core().list_pairing_eligibilities().unwrap().len(), 2);
    assert!(alice
        .core()
        .request_saved_device_pairing(bob_id.clone())
        .unwrap());
    assert_eq!(bob.core().list_device_relationships().unwrap().len(), 1);
    assert!(bob
        .core()
        .respond_to_device_pairing(alice_id, true)
        .unwrap());
    wait_for_relationship(&alice.core(), &bob_id, DeviceRelationshipState::Saved);
    assert!(alice
        .core()
        .list_pairing_eligibilities()
        .unwrap()
        .is_empty());
    verify_both_directions(&alice, &bob);
}

#[test]
fn offline_pairing_retains_a_retry_until_the_peer_acknowledges() {
    let alice = ProtectedNode::new();
    let bob = ProtectedNode::new();
    let bob_id = bob.core().status().endpoint_id;
    let alice_id = alice.core().status().endpoint_id;
    complete_transfer(&alice, &bob, 110_349);
    bob.core().shutdown();
    let request = || {
        alice
            .core()
            .request_saved_device_pairing(bob_id.clone())
            .unwrap()
    };
    let outgoing = || alice.core().list_device_relationships().unwrap().remove(0);
    assert!(request());
    let pending = outgoing();
    assert_eq!(pending.state, DeviceRelationshipState::PendingOutgoing);
    assert_eq!(alice.core().list_pairing_eligibilities().unwrap().len(), 1);

    let bob = bob.restart();
    assert!(request());
    wait_for_relationship(
        &bob.core(),
        &alice_id,
        DeviceRelationshipState::PendingIncoming,
    );
    assert_eq!(outgoing().generation, pending.generation);
    assert!(alice
        .core()
        .list_pairing_eligibilities()
        .unwrap()
        .is_empty());
    assert!(bob
        .core()
        .respond_to_device_pairing(alice_id, true)
        .unwrap());
    wait_for_relationship(&alice.core(), &bob_id, DeviceRelationshipState::Saved);
}

#[test]
fn a_retry_stays_on_its_session_but_rejection_frees_the_newer_invitation() {
    let alice = ProtectedNode::new();
    let bob = ProtectedNode::new();
    let alice_id = alice.core().status().endpoint_id;
    let bob_id = bob.core().status().endpoint_id;
    complete_transfer(&alice, &bob, 110_335);
    bob.core()
        .decline_pairing_eligibility(alice_id.clone())
        .unwrap();
    bob.core().shutdown();
    assert!(alice
        .core()
        .request_saved_device_pairing(bob_id.clone())
        .unwrap());
    let bob = bob.restart();
    complete_transfer(&bob, &alice, 110_336);
    // The pending request belongs to the first, now dismissed invitation.
    // It must not silently switch to the new one on retry.
    assert!(!alice
        .core()
        .request_saved_device_pairing(bob_id.clone())
        .unwrap());
    assert!(alice.core().list_device_relationships().unwrap().is_empty());
    assert!(bob.core().list_device_relationships().unwrap().is_empty());
    assert!(alice
        .core()
        .request_saved_device_pairing(bob_id.clone())
        .unwrap());
    assert!(bob
        .core()
        .respond_to_device_pairing(alice_id, true)
        .unwrap());
    wait_for_relationship(&alice.core(), &bob_id, DeviceRelationshipState::Saved);
    verify_both_directions(&alice, &bob);
}

#[test]
fn remember_after_the_peer_request_arrives_completes_the_original_pairing() {
    let alice = ProtectedNode::new();
    let bob = ProtectedNode::new();
    let alice_id = alice.core().status().endpoint_id;
    let bob_id = bob.core().status().endpoint_id;
    complete_transfer(&alice, &bob, 110_339);
    alice
        .core()
        .request_saved_device_pairing(bob_id.clone())
        .unwrap();
    let incoming = wait_for_relationship(
        &bob.core(),
        &alice_id,
        DeviceRelationshipState::PendingIncoming,
    );
    // Bob chose Remember on the invitation just as Alice's request arrived.
    assert!(bob.core().request_saved_device_pairing(alice_id).unwrap());
    for node in [&alice, &bob] {
        let relationships = node.core().list_device_relationships().unwrap();
        assert_eq!(relationships.len(), 1);
        assert_eq!(relationships[0].generation, incoming.generation);
        assert_eq!(relationships[0].state, DeviceRelationshipState::Saved);
    }
    verify_both_directions(&alice, &bob);
}
