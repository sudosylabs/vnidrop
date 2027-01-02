//! Persistence open: one SQLite pool, every domain schema, [`AppDataStores`].
//!
//! Runtime talks to domain stores — not a raw pool. Schema application for each
//! domain is owned here (not orchestrated from the invitation store).

use std::{path::Path, str::FromStr};

use anyhow::{Context, Result};
use sqlx::{
    sqlite::{SqliteConnectOptions, SqlitePoolOptions},
    SqlitePool,
};

use crate::{
    blocked_devices::{self, BlockStore},
    device_relationship::DeviceRelationshipStore,
    identity_recovery::IdentityRecoveryStore,
    invitation::Repository,
    pairing_eligibility::PairingEligibilityStore,
    secure_secret::{self, SecretMetadataStore},
    targeted_transfer::{self, TargetedTransferStore},
};

/// Concrete domain stores for one app-data profile.
#[derive(Clone)]
pub(crate) struct AppDataStores {
    #[cfg(test)]
    pool: SqlitePool,
    /// Invitation-transfer history and related invitation tables.
    pub(crate) invitation: Repository,
    /// Targeted-transfer durable rows.
    pub(crate) targeted: TargetedTransferStore,
    /// Mutual-consent device relationships (+ generation tombstones).
    pub(crate) relationships: DeviceRelationshipStore,
    /// Post-transfer pairing eligibility rows.
    pub(crate) eligibility: PairingEligibilityStore,
    /// Non-secret metadata for protected credential handles.
    pub(crate) secrets: SecretMetadataStore,
    /// Identity-wide deny list.
    pub(crate) blocked: BlockStore,
    /// Explicit endpoint-identity reset transaction.
    pub(crate) identity_recovery: IdentityRecoveryStore,
}

#[cfg(test)]
impl AppDataStores {
    // Dropping the last handle does not wait for SQLite workers to release
    // their files. Windows needs that barrier before a test moves a profile.
    pub(crate) async fn close(self) {
        self.pool.close().await;
    }
}

/// Create the profile pool, apply all domain schemas, return [`AppDataStores`].
pub(crate) async fn open_all(app_data_dir: &Path) -> Result<AppDataStores> {
    let pool = open_pool(app_data_dir).await?;
    let invitation = Repository::from_pool(pool.clone());
    invitation.ensure_schema().await?;

    // Unreleased device-history prototype tables — no migration path.
    for table in ["held_offers", "grants_held", "grants_issued", "contacts"] {
        sqlx::query(sqlx::AssertSqlSafe(format!("DROP TABLE IF EXISTS {table}")))
            .execute(&pool)
            .await?;
    }

    blocked_devices::ensure_schema(&pool).await?;
    secure_secret::ensure_schema(&pool).await?;
    DeviceRelationshipStore::ensure_schema(&pool).await?;
    targeted_transfer::ensure_schema(&pool).await?;
    PairingEligibilityStore::ensure_schema(&pool).await?;

    Ok(AppDataStores {
        #[cfg(test)]
        pool: pool.clone(),
        targeted: TargetedTransferStore::new(pool.clone()),
        relationships: DeviceRelationshipStore::new(pool.clone()),
        eligibility: PairingEligibilityStore::new(pool.clone()),
        secrets: SecretMetadataStore::new(pool.clone()),
        identity_recovery: IdentityRecoveryStore::new(pool.clone()),
        blocked: BlockStore::new(pool),
        invitation,
    })
}

async fn open_pool(app_data_dir: &Path) -> Result<SqlitePool> {
    let db_path = app_data_dir.join("vnidrop.sqlite3");
    let options = SqliteConnectOptions::from_str("sqlite://")?
        .filename(db_path)
        .create_if_missing(true);
    // Queue event and domain transactions before SQLite so they cannot exhaust
    // its busy timeout competing for the same profile's write lock.
    SqlitePoolOptions::new()
        .max_connections(1)
        .connect_with(options)
        .await
        .context("failed to open app data sqlite")
}

#[cfg(test)]
#[path = "tests/persistence_contention.rs"]
mod contention_tests;
