use super::*;

// Freeze one real provider notification so even small requests can be
// inspected through the public snapshot before their stream disappears.
fn progress_during(sender: &ProtectedNode, receive: impl FnOnce() + Send) -> crate::SenderProgress {
    let (arrived, wait) = std::sync::mpsc::channel();
    *sender.sink.progress_gate.lock().unwrap() = Some(arrived);
    std::thread::scope(|scope| {
        let handle = scope.spawn(receive);
        let release = wait
            .recv_timeout(Duration::from_secs(20))
            .expect("no file progress");
        let mut samples = sender.core().list_sender_progress();
        // Observe the sender while its provider is serving, before the receipt settles.
        if let crate::TransferIdentity::Targeted { id } = &samples[0].transfer {
            let row = sender
                .core()
                .list_targeted_transfers()
                .unwrap()
                .into_iter()
                .find(|row| row.id == *id)
                .unwrap();
            assert_eq!(row.state, crate::TargetedTransferState::Approved);
        }
        release.send(()).unwrap();
        handle.join().unwrap();
        assert_eq!(samples.len(), 1);
        samples.pop().unwrap()
    })
}

#[test]
fn restored_invitation_progress_joins_the_public_transfer_record() {
    let config = CoreNetworkConfig {
        mode: CoreRelayMode::LocalOnly,
        relay_urls: vec![],
    };
    let sender = ProtectedNode::with_network_config(config.clone());
    let receiver = ProtectedNode::with_network_config(config);
    let source = tempfile::NamedTempFile::new().unwrap();
    std::fs::write(source.path(), b"invitation").unwrap();
    let share = share_path(&sender.core(), source.path(), 110_337);
    sender
        .core()
        .set_transfer_access_mode(share.transfer_id, TransferAccessMode::Public)
        .unwrap();
    let sender = sender.restart();
    let stored = sender.core().list_transfers().unwrap().remove(0);
    let output = tempfile::tempdir().unwrap();
    let sample = progress_during(&sender, || {
        receiver
            .core()
            .receive(
                stored.ticket.unwrap(),
                output.path().to_string_lossy().into_owned(),
                None,
            )
            .unwrap();
    });
    assert_eq!(
        sample.transfer,
        crate::TransferIdentity::Invitation {
            id: stored.transfer_id
        }
    );
    assert_eq!(sample.request_payload_bytes, 10);
    assert_eq!(
        sample.receiver_key,
        crate::receiver_progress_key(receiver.core().status().endpoint_id)
    );
}

#[test]
fn two_sends_to_the_same_peer_keep_their_public_ids_across_restart() {
    let sender = ProtectedNode::new();
    let receiver = ProtectedNode::new();
    establish_saved(&sender, &receiver, 110_338);
    let first = approve_one(&sender, &receiver, b"first", "same.txt");
    let second = approve_one(&sender, &receiver, b"second", "same.txt");
    let check = |owner: &ProtectedNode, row: crate::TargetedTransfer, expected: &[u8]| {
        let out = tempfile::tempdir().unwrap();
        let sample = progress_during(owner, || {
            receiver
                .core()
                .receive_targeted_transfer(
                    row.id.clone(),
                    out.path().to_string_lossy().into_owned(),
                )
                .unwrap();
        });
        assert_eq!(
            sample.transfer,
            crate::TransferIdentity::Targeted { id: row.id }
        );
        assert_eq!(
            sample.receiver_key,
            crate::receiver_progress_key(row.receiver_endpoint_id)
        );
        assert_eq!(sample.request_payload_bytes, expected.len() as u64);
        assert_eq!(
            std::fs::read(out.path().join("same.txt")).unwrap(),
            expected
        );
    };
    check(&sender, first, b"first");
    let sender = sender.restart();
    check(&sender, second, b"second");
}
