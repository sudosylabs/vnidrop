use std::time::Duration;

use crate::{
    api::{CoreEvent, TargetedTransferRole, TargetedTransferState},
    invitation::Repository,
    targeted_transfer::{self, TargetedTransferRow, TargetedTransferStore},
};

#[tokio::test]
async fn targeted_progress_waits_for_event_transaction_and_completes_durably() {
    let temp = tempfile::tempdir().unwrap();
    let pool = super::open_pool(temp.path()).await.unwrap();
    let invitation = Repository::from_pool(pool.clone());
    invitation.ensure_schema().await.unwrap();
    targeted_transfer::ensure_schema(&pool).await.unwrap();
    use futures::FutureExt as _;
    let targeted = TargetedTransferStore::new(pool.clone());
    let reconciler = targeted.clone();
    assert_eq!(
        reconciler.next_reconciliation_attempt().await.unwrap(),
        None
    );
    assert!(reconciler.reconciliation_changed().now_or_never().is_none());
    targeted.insert(&transferring_receiver()).await.unwrap();
    assert_eq!(targeted.clear_terminal_history().await.unwrap(), 0);
    assert_eq!(targeted.list().await.unwrap().len(), 1);
    let event = CoreEvent {
        id: "progress".to_string(),
        revision: 1,
        timestamp: 1,
        scope: "endpoint".to_string(),
        transfer_id: None,
        direction: None,
        phase: "targeted_transfer".to_string(),
        kind: "progress".to_string(),
        data_json: "{}".to_string(),
    };
    invitation.insert_event(&event, 10).await.unwrap();

    // Make SQLite contention fail immediately; queuing must happen in the pool.
    pool.set_connect_options(
        pool.connect_options()
            .as_ref()
            .clone()
            .busy_timeout(Duration::ZERO),
    );
    let mut connections = Vec::new();
    for _ in 0..pool.size() {
        let mut connection = pool.acquire().await.unwrap();
        sqlx::query("PRAGMA busy_timeout = 0")
            .execute(&mut *connection)
            .await
            .unwrap();
        connections.push(connection);
    }
    drop(connections);

    let mut event_transaction = pool.begin().await.unwrap();
    sqlx::query("UPDATE transfer_events SET revision = 2 WHERE id = 'progress'")
        .execute(&mut *event_transaction)
        .await
        .unwrap();
    let progress = targeted.advance_verified_bytes("receive", 8);
    tokio::pin!(progress);
    let before_commit = tokio::time::timeout(Duration::from_millis(100), &mut progress).await;
    event_transaction.commit().await.unwrap();
    assert!(
        before_commit.is_err(),
        "progress must wait for the event transaction, got {before_commit:?}"
    );
    assert!(tokio::time::timeout(Duration::from_secs(2), progress)
        .await
        .expect("progress must resume after the event transaction commits")
        .unwrap());

    targeted
        .complete_receiver_and_enqueue("receive", 8)
        .await
        .unwrap();
    assert!(reconciler.reconciliation_changed().now_or_never().is_some());
    let due = reconciler
        .next_reconciliation_attempt()
        .await
        .unwrap()
        .unwrap();
    assert!(due <= crate::util::now_ms());
    let completed = targeted.get_row("receive").await.unwrap().unwrap();
    assert_eq!(completed.state, TargetedTransferState::Completed);
    assert_eq!(completed.verified_bytes, completed.total_size);
    assert_eq!(targeted.clear_terminal_history().await.unwrap(), 1);
    assert!(targeted.list().await.unwrap().is_empty());
    let pending = targeted.list_pending_completions().await.unwrap();
    assert_eq!(pending.len(), 1);
    assert_eq!(pending[0].id, completed.id);
    targeted
        .defer_pending_completion(&completed.id, i64::MAX)
        .await
        .unwrap();
    assert_eq!(
        reconciler.next_reconciliation_attempt().await.unwrap(),
        Some(i64::MAX)
    );
    assert!(reconciler
        .list_pending_completions()
        .await
        .unwrap()
        .is_empty());
    targeted
        .clear_pending_completion(&completed.id)
        .await
        .unwrap();
    assert_eq!(
        reconciler.next_reconciliation_attempt().await.unwrap(),
        None
    );
    let events = invitation.list_events(None, 10).await.unwrap();
    assert_eq!(events.len(), 1);
    assert_eq!((&events[0].id, events[0].revision), (&event.id, 2));
}

fn transferring_receiver() -> TargetedTransferRow {
    TargetedTransferRow {
        id: "receive".to_string(),
        protocol_transfer_id: 1,
        sender_endpoint_id: "sender".to_string(),
        receiver_endpoint_id: "receiver".to_string(),
        manifest_id: "manifest".to_string(),
        content_hash: "content".to_string(),
        transfer_name: "payload".to_string(),
        file_count: 1,
        total_size: 8,
        verified_bytes: 0,
        blob_ticket: None,
        authorization_secret_handle: None,
        role: TargetedTransferRole::Receiver,
        state: TargetedTransferState::Transferring,
        created_at: 1,
        updated_at: 1,
    }
}

#[tokio::test]
async fn terminal_notice_survives_restart_and_a_stale_cancel_ack() {
    let temp = tempfile::tempdir().unwrap();
    let pool = super::open_pool(temp.path()).await.unwrap();
    targeted_transfer::ensure_schema(&pool).await.unwrap();
    let store = TargetedTransferStore::new(pool.clone());
    let row = transferring_receiver();
    store.insert(&row).await.unwrap();
    assert_eq!(
        store
            .transition_terminal(&row.id, TargetedTransferState::Cancelled, true)
            .await
            .unwrap(),
        targeted_transfer::store_outbox::TerminalChange::Terminated
    );
    store
        .settle_terminal_notice(&row.id, false, false)
        .await
        .unwrap();
    assert!(store.next_reconciliation_attempt().await.unwrap().is_some());
    pool.close().await;

    let pool = super::open_pool(temp.path()).await.unwrap();
    let store = TargetedTransferStore::new(pool.clone());
    assert!(store.next_reconciliation_attempt().await.unwrap().is_some());
    assert_eq!(
        store
            .transition_terminal(&row.id, TargetedTransferState::Deleted, true)
            .await
            .unwrap(),
        targeted_transfer::store_outbox::TerminalChange::Terminated
    );
    store
        .settle_terminal_notice(&row.id, false, true)
        .await
        .unwrap();
    sqlx::query("UPDATE targeted_terminal_notices SET next_attempt_at = 0")
        .execute(&pool)
        .await
        .unwrap();
    let (id, peer, deleted, expiry) = store.next_terminal_notice().await.unwrap().unwrap();
    assert_eq!(
        (id, peer, deleted),
        (row.id.clone(), row.sender_endpoint_id, true)
    );
    assert!(expiry > crate::util::now_ms());
    store
        .settle_terminal_notice(&row.id, true, true)
        .await
        .unwrap();
    assert_eq!(store.next_reconciliation_attempt().await.unwrap(), None);
}

#[tokio::test]
async fn retry_expiry_uses_enqueue_time_and_preserves_delivery_history() {
    let temp = tempfile::tempdir().unwrap();
    let pool = super::open_pool(temp.path()).await.unwrap();
    targeted_transfer::ensure_schema(&pool).await.unwrap();
    let store = TargetedTransferStore::new(pool.clone());
    store.insert(&transferring_receiver()).await.unwrap();
    store
        .complete_receiver_and_enqueue("receive", 8)
        .await
        .unwrap();
    let mut sender = transferring_receiver();
    sender.id = "send".into();
    sender.protocol_transfer_id = 2;
    sender.role = TargetedTransferRole::Sender;
    sender.state = TargetedTransferState::Approved;
    store.insert(&sender).await.unwrap();
    sqlx::query("INSERT INTO targeted_authorization_delivery_outbox VALUES ('send', 100, 200)")
        .execute(&pool)
        .await
        .unwrap();
    sqlx::query("UPDATE targeted_completion_outbox SET created_at=100, next_attempt_at=300")
        .execute(&pool)
        .await
        .unwrap();
    let deadline = 100 + 7 * 24 * 60 * 60 * 1000;
    assert!(store
        .expire_deliveries(deadline - 1)
        .await
        .unwrap()
        .is_empty());
    assert_eq!(
        store.next_reconciliation_attempt().await.unwrap(),
        Some(200)
    );
    assert_eq!(
        store.expire_deliveries(deadline).await.unwrap(),
        ["receive"]
    );
    assert_eq!(store.next_reconciliation_attempt().await.unwrap(), None);
    assert_eq!(
        store.get_row("receive").await.unwrap().unwrap().state,
        TargetedTransferState::Completed
    );
    assert_eq!(
        store.get_row("send").await.unwrap().unwrap().state,
        TargetedTransferState::Approved
    );
}
