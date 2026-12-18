//! Persistence open returns domain stores without exporting a raw pool to callers.

use sqlx::Row;

use crate::{
    api::{DeviceFormFactor, DeviceKind, DevicePlatform},
    persistence,
};

async fn open_profile_pool(app_data_dir: &std::path::Path) -> sqlx::SqlitePool {
    let db = app_data_dir.join("vnidrop.sqlite3");
    let options = sqlx::sqlite::SqliteConnectOptions::new()
        .filename(&db)
        .create_if_missing(false);
    sqlx::SqlitePool::connect_with(options).await.unwrap()
}

#[tokio::test]
async fn open_all_returns_all_domain_stores_and_schemas() {
    let temp = tempfile::tempdir().unwrap();
    let stores = persistence::open_all(temp.path()).await.unwrap();

    assert!(stores.blocked.list_blocked().await.unwrap().is_empty());
    assert!(stores.targeted.list().await.unwrap().is_empty());
    assert!(stores.invitation.list_transfers().await.unwrap().is_empty());
    assert!(stores
        .eligibility
        .list_summaries()
        .await
        .unwrap()
        .is_empty());

    let pool = open_profile_pool(temp.path()).await;
    for table in [
        "device_relationships",
        "relationship_generation_tombstones",
        "pairing_eligibilities",
        "protected_secret_refs",
        "blocked_endpoints",
        "targeted_transfers",
        "targeted_accepted_offer_intents",
        "targeted_authorization_delivery_outbox",
        "targeted_schema_migrations",
        "targeted_completion_outbox",
        "targeted_payload_release_outbox",
        "transfers",
    ] {
        let row = sqlx::query(
            "SELECT COUNT(*) AS n FROM sqlite_master WHERE type = 'table' AND name = ?1",
        )
        .bind(table)
        .fetch_one(&pool)
        .await
        .unwrap();
        assert_eq!(
            row.get::<i64, _>("n"),
            1,
            "{table} must exist after open_all"
        );
    }
}

#[tokio::test]
async fn a_future_profile_is_rejected_without_changing_its_schema() {
    let temp = tempfile::tempdir().unwrap();
    drop(persistence::open_all(temp.path()).await.unwrap());
    let pool = open_profile_pool(temp.path()).await;
    sqlx::raw_sql("PRAGMA user_version = 32767; CREATE TABLE contacts (id INTEGER);")
        .execute(&pool)
        .await
        .unwrap();

    let err = persistence::open_all(temp.path())
        .await
        .err()
        .expect("newer schema was opened");
    assert!(err.to_string().contains("32767"));
    assert_eq!(
        sqlx::query_scalar::<_, i64>("PRAGMA user_version")
            .fetch_one(&pool)
            .await
            .unwrap(),
        32767
    );
    assert_eq!(
        sqlx::query_scalar::<_, i64>("SELECT COUNT(*) FROM sqlite_master WHERE name = 'contacts'")
            .fetch_one(&pool)
            .await
            .unwrap(),
        1
    );
}

#[tokio::test]
async fn a_failed_invitation_migration_rolls_back_earlier_schema_updates() {
    let temp = tempfile::tempdir().unwrap();
    let options = sqlx::sqlite::SqliteConnectOptions::new()
        .filename(temp.path().join("vnidrop.sqlite3"))
        .create_if_missing(true);
    let pool = sqlx::SqlitePool::connect_with(options).await.unwrap();
    sqlx::raw_sql(
        "PRAGMA user_version = 7;
         CREATE TABLE transfers (transfer_id INTEGER PRIMARY KEY, direction TEXT NOT NULL);
         CREATE TABLE transfer_events (id TEXT PRIMARY KEY);",
    )
    .execute(&pool)
    .await
    .unwrap();

    assert!(persistence::open_all(temp.path()).await.is_err());
    assert_eq!(
        sqlx::query_scalar::<_, i64>("PRAGMA user_version")
            .fetch_one(&pool)
            .await
            .unwrap(),
        7
    );
    assert_eq!(
        sqlx::query_scalar::<_, String>("SELECT name FROM pragma_table_info('transfers')")
            .fetch_all(&pool)
            .await
            .unwrap(),
        ["transfer_id", "direction"],
    );
    assert_eq!(
        sqlx::query_scalar::<_, String>("SELECT name FROM pragma_table_info('transfer_events')")
            .fetch_all(&pool)
            .await
            .unwrap(),
        ["id"],
    );
}

#[tokio::test]
async fn approved_sender_rows_backfill_authorization_delivery_once() {
    let temp = tempfile::tempdir().unwrap();
    let stores = persistence::open_all(temp.path()).await.unwrap();
    let now = crate::util::now_ms();
    stores
        .targeted
        .insert(&crate::targeted_transfer::TargetedTransferRow {
            id: "legacy-approved".to_string(),
            protocol_transfer_id: 991,
            sender_endpoint_id: "sender".to_string(),
            receiver_endpoint_id: "receiver".to_string(),
            manifest_id: "manifest".to_string(),
            content_hash: "content".to_string(),
            transfer_name: "legacy".to_string(),
            file_count: 1,
            total_size: 4,
            verified_bytes: 0,
            blob_ticket: Some("ticket".to_string()),
            authorization_secret_handle: Some("handle".to_string()),
            role: crate::targeted_transfer::TargetedTransferRole::Sender,
            state: crate::TargetedTransferState::Approved,
            created_at: now,
            updated_at: now,
        })
        .await
        .unwrap();
    let pool = open_profile_pool(temp.path()).await;
    sqlx::query(
        "DELETE FROM targeted_schema_migrations WHERE name = 'authorization-delivery-outbox-v1'",
    )
    .execute(&pool)
    .await
    .unwrap();
    drop(pool);

    drop(stores);
    let stores = persistence::open_all(temp.path()).await.unwrap();
    assert_eq!(
        stores
            .targeted
            .list_pending_authorization_deliveries()
            .await
            .unwrap()
            .len(),
        1
    );
    stores
        .targeted
        .clear_pending_authorization_delivery("legacy-approved")
        .await
        .unwrap();
    drop(stores);
    let stores = persistence::open_all(temp.path()).await.unwrap();
    assert!(stores
        .targeted
        .list_pending_authorization_deliveries()
        .await
        .unwrap()
        .is_empty());
}

#[tokio::test]
async fn open_all_migrates_targeted_completion_retry_schedule() {
    let temp = tempfile::tempdir().unwrap();
    let db = temp.path().join("vnidrop.sqlite3");
    let options = sqlx::sqlite::SqliteConnectOptions::new()
        .filename(&db)
        .create_if_missing(true);
    let pool = sqlx::SqlitePool::connect_with(options).await.unwrap();
    sqlx::query(
        r#"
        CREATE TABLE targeted_completion_outbox (
            transfer_id TEXT PRIMARY KEY,
            created_at INTEGER NOT NULL
        )
        "#,
    )
    .execute(&pool)
    .await
    .unwrap();
    drop(pool);

    let _stores = persistence::open_all(temp.path()).await.unwrap();
    let pool = open_profile_pool(temp.path()).await;
    let columns = sqlx::query("PRAGMA table_info(targeted_completion_outbox)")
        .fetch_all(&pool)
        .await
        .unwrap();
    assert!(columns
        .iter()
        .any(|row| row.get::<String, _>("name") == "next_attempt_at"));
}

#[tokio::test]
async fn open_all_migrates_name_columns_without_losing_existing_local_labels() {
    let temp = tempfile::tempdir().unwrap();
    let db = temp.path().join("vnidrop.sqlite3");
    let options = sqlx::sqlite::SqliteConnectOptions::new()
        .filename(&db)
        .create_if_missing(true);
    let pool = sqlx::SqlitePool::connect_with(options).await.unwrap();
    sqlx::query(
        r#"
        CREATE TABLE device_relationships (
            remote_endpoint_id TEXT PRIMARY KEY, state TEXT NOT NULL,
            generation INTEGER NOT NULL, minimum_protocol_version INTEGER NOT NULL,
            session_id TEXT, issued_grant_handle TEXT, held_grant_handle TEXT,
            issued_grant_id TEXT, held_grant_id TEXT, peer_ack INTEGER NOT NULL,
            local_ack INTEGER NOT NULL, created_at INTEGER NOT NULL,
            updated_at INTEGER NOT NULL, local_label TEXT
        )
        "#,
    )
    .execute(&pool)
    .await
    .unwrap();
    sqlx::query(
        r#"
        INSERT INTO device_relationships (
            remote_endpoint_id, state, generation, minimum_protocol_version,
            peer_ack, local_ack, created_at, updated_at, local_label
        ) VALUES ('peer', 'saved', 1, 1, 1, 1, 10, 20, 'My tablet')
        "#,
    )
    .execute(&pool)
    .await
    .unwrap();
    drop(pool);

    let stores = persistence::open_all(temp.path()).await.unwrap();
    let saved = stores.relationships.list_saved_devices().await.unwrap();
    assert_eq!(saved[0].local_label.as_deref(), Some("My tablet"));
    assert_eq!(saved[0].remote_display_name, None);
    assert_eq!(saved[0].last_authenticated_at, None);
    assert_eq!(saved[0].remote_platform, DevicePlatform::Unknown);
    assert_eq!(saved[0].remote_form_factor, DeviceFormFactor::Unknown);
}

#[tokio::test]
async fn a_saved_device_keeps_its_platform_when_a_later_peer_sends_none() {
    let temp = tempfile::tempdir().unwrap();
    let stores = persistence::open_all(temp.path()).await.unwrap();
    let pool = open_profile_pool(temp.path()).await;
    sqlx::query(
        r#"
        INSERT INTO device_relationships (
            remote_endpoint_id, state, generation, minimum_protocol_version,
            peer_ack, local_ack, created_at, updated_at
        ) VALUES ('peer', 'saved', 1, 1, 1, 1, 10, 20)
        "#,
    )
    .execute(&pool)
    .await
    .unwrap();

    let mac_mini = DeviceKind::new(DevicePlatform::Macos, DeviceFormFactor::Desktop);
    for (sent, kept) in [
        (mac_mini, mac_mini),
        // An old peer build reports nothing; that must not erase what is known.
        (DeviceKind::default(), mac_mini),
        // A build from before form factors sends only its platform.
        (
            DeviceKind::new(DevicePlatform::Macos, DeviceFormFactor::Unknown),
            mac_mini,
        ),
    ] {
        assert!(stores
            .relationships
            .refresh_authenticated_peer("peer", None, sent, 30)
            .await
            .unwrap());
        let saved = stores.relationships.list_saved_devices().await.unwrap();
        assert_eq!(
            DeviceKind::new(saved[0].remote_platform, saved[0].remote_form_factor),
            kept
        );
    }
}
