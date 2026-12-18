//! Durable device-relationship rows (schema + queries).
//!
//! Orchestration (custody, pairing RPC, events) stays on
//! [`super::DeviceRelationshipService`]; this store is the domain adapter held
//! in [`crate::persistence::AppDataStores`].

use sqlx::{Row, SqlitePool};

use crate::{
    api::{
        DeviceFormFactor, DeviceKind, DevicePlatform, DeviceRelationship, DeviceRelationshipState,
        SavedDevice,
    },
    error::VnidropError,
    util::now_ms,
};

/// Minimal non-secret tombstone for a revoked relationship generation.
///
/// Retains only what is needed to reject replay: peer identity, generation,
/// opaque grant ids, and revocation time. No names, filenames, history, or
/// capability material.
#[derive(Debug, Clone, PartialEq, Eq)]
pub(crate) struct GenerationTombstone {
    pub(crate) remote_endpoint_id: String,
    pub(crate) generation: u64,
    pub(crate) issued_grant_id: Option<String>,
    pub(crate) held_grant_id: Option<String>,
    pub(crate) revoked_at: i64,
}

#[derive(Debug, Clone)]
pub(super) struct RelationshipRow {
    pub(super) state: DeviceRelationshipState,
    pub(super) generation: u64,
    pub(super) minimum_protocol_version: u16,
    pub(super) session_id: Option<String>,
    pub(super) issued_grant_handle: Option<String>,
    pub(super) held_grant_handle: Option<String>,
    pub(super) issued_grant_id: Option<String>,
    pub(super) held_grant_id: Option<String>,
    pub(super) created_at: i64,
}

/// Compact projection used by grant-secret reconcile.
#[derive(Debug, Clone)]
pub(super) struct ReconcileRow {
    pub(super) remote_endpoint_id: String,
    pub(super) state: DeviceRelationshipState,
    pub(super) issued_grant_handle: Option<String>,
    pub(super) held_grant_handle: Option<String>,
}

pub(super) struct RelationshipUpsert<'a> {
    pub(super) remote_endpoint_id: &'a str,
    pub(super) state: DeviceRelationshipState,
    pub(super) generation: u64,
    pub(super) minimum_protocol_version: u16,
    pub(super) session_id: Option<&'a str>,
    pub(super) remote_display_name: Option<&'a str>,
    pub(super) remote_platform: DevicePlatform,
    pub(super) remote_form_factor: DeviceFormFactor,
    pub(super) last_authenticated_at: Option<i64>,
    pub(super) issued_grant_handle: Option<&'a str>,
    pub(super) held_grant_handle: Option<&'a str>,
    pub(super) issued_grant_id: Option<&'a str>,
    pub(super) held_grant_id: Option<&'a str>,
    pub(super) peer_ack: bool,
    pub(super) local_ack: bool,
    pub(super) created_at: i64,
    pub(super) updated_at: i64,
}

/// Domain store for `device_relationships` (+ generation tombstones).
#[derive(Clone)]
pub(crate) struct DeviceRelationshipStore {
    pool: SqlitePool,
}

impl DeviceRelationshipStore {
    pub(crate) fn new(pool: SqlitePool) -> Self {
        Self { pool }
    }

    pub(crate) async fn ensure_schema(pool: &SqlitePool) -> anyhow::Result<()> {
        sqlx::query(
            r#"
            CREATE TABLE IF NOT EXISTS device_relationships (
                remote_endpoint_id TEXT PRIMARY KEY,
                state TEXT NOT NULL,
                generation INTEGER NOT NULL,
                minimum_protocol_version INTEGER NOT NULL,
                session_id TEXT,
                remote_display_name TEXT,
                remote_platform INTEGER,
                remote_form_factor INTEGER,
                last_authenticated_at INTEGER,
                issued_grant_handle TEXT,
                held_grant_handle TEXT,
                issued_grant_id TEXT,
                held_grant_id TEXT,
                peer_ack INTEGER NOT NULL DEFAULT 0,
                local_ack INTEGER NOT NULL DEFAULT 0,
                created_at INTEGER NOT NULL,
                updated_at INTEGER NOT NULL
            );
            "#,
        )
        .execute(pool)
        .await?;
        let columns = sqlx::query("PRAGMA table_info(device_relationships)")
            .fetch_all(pool)
            .await?;
        let has = |name: &str| columns.iter().any(|row| row.get::<String, _>(1) == name);
        if !has("issued_grant_id") {
            sqlx::query("ALTER TABLE device_relationships ADD COLUMN issued_grant_id TEXT")
                .execute(pool)
                .await?;
        }
        if !has("held_grant_id") {
            sqlx::query("ALTER TABLE device_relationships ADD COLUMN held_grant_id TEXT")
                .execute(pool)
                .await?;
        }
        if !has("peer_address") {
            sqlx::query("ALTER TABLE device_relationships ADD COLUMN peer_address TEXT")
                .execute(pool)
                .await?;
        }
        if !has("local_label") {
            sqlx::query("ALTER TABLE device_relationships ADD COLUMN local_label TEXT")
                .execute(pool)
                .await?;
        }
        if !has("remote_display_name") {
            sqlx::query("ALTER TABLE device_relationships ADD COLUMN remote_display_name TEXT")
                .execute(pool)
                .await?;
        }
        if !has("remote_platform") {
            sqlx::query("ALTER TABLE device_relationships ADD COLUMN remote_platform INTEGER")
                .execute(pool)
                .await?;
        }
        if !has("remote_form_factor") {
            sqlx::query("ALTER TABLE device_relationships ADD COLUMN remote_form_factor INTEGER")
                .execute(pool)
                .await?;
        }
        if !has("last_authenticated_at") {
            sqlx::query(
                "ALTER TABLE device_relationships ADD COLUMN last_authenticated_at INTEGER",
            )
            .execute(pool)
            .await?;
        }
        sqlx::query(
            r#"
            CREATE TABLE IF NOT EXISTS relationship_generation_tombstones (
                remote_endpoint_id TEXT NOT NULL,
                generation INTEGER NOT NULL,
                issued_grant_id TEXT,
                held_grant_id TEXT,
                revoked_at INTEGER NOT NULL,
                PRIMARY KEY (remote_endpoint_id, generation)
            );
            "#,
        )
        .execute(pool)
        .await?;
        let columns = sqlx::query("PRAGMA table_info(relationship_generation_tombstones)")
            .fetch_all(pool)
            .await?;
        if !columns
            .iter()
            .any(|row| row.get::<String, _>("name") == "notify_peer")
        {
            sqlx::query("ALTER TABLE relationship_generation_tombstones ADD COLUMN notify_peer INTEGER NOT NULL DEFAULT 0").execute(pool).await?;
        }
        Ok(())
    }

    pub(super) async fn pending_revoke(
        &self,
        peer: &str,
    ) -> Result<Option<(u64, Option<String>)>, VnidropError> {
        let row: Option<(i64, Option<String>)> = sqlx::query_as(
            "SELECT generation, issued_grant_id FROM relationship_generation_tombstones
             WHERE remote_endpoint_id = ?1 AND notify_peer = 1 ORDER BY generation DESC LIMIT 1",
        )
        .bind(peer)
        .fetch_optional(&self.pool)
        .await
        .map_err(VnidropError::repository)?;
        Ok(row.map(|(generation, id)| (generation as u64, id)))
    }

    pub(super) async fn acknowledge_revoke(
        &self,
        peer: &str,
        generation: u64,
    ) -> Result<(), VnidropError> {
        sqlx::query(
            "UPDATE relationship_generation_tombstones SET notify_peer = 0
            WHERE remote_endpoint_id = ?1 AND generation <= ?2",
        )
        .bind(peer)
        .bind(generation as i64)
        .execute(&self.pool)
        .await
        .map_err(VnidropError::repository)?;
        Ok(())
    }

    pub(super) async fn count_active_slots(&self) -> Result<u64, VnidropError> {
        let row = sqlx::query(
            r#"
            SELECT COUNT(*) AS n FROM device_relationships
            WHERE state IN ('saved', 'pending_outgoing', 'pending_incoming')
            "#,
        )
        .fetch_one(&self.pool)
        .await
        .map_err(VnidropError::repository)?;
        Ok(row.get::<i64, _>("n") as u64)
    }

    pub(super) async fn list_reconcile_rows(&self) -> Result<Vec<ReconcileRow>, VnidropError> {
        let rows = sqlx::query(
            r#"
            SELECT remote_endpoint_id, issued_grant_handle, held_grant_handle, state
            FROM device_relationships
            "#,
        )
        .fetch_all(&self.pool)
        .await
        .map_err(VnidropError::repository)?;
        rows.into_iter()
            .map(|row| {
                Ok(ReconcileRow {
                    remote_endpoint_id: row.get("remote_endpoint_id"),
                    state: parse_state(&row.get::<String, _>("state"))?,
                    issued_grant_handle: row.get("issued_grant_handle"),
                    held_grant_handle: row.get("held_grant_handle"),
                })
            })
            .collect()
    }

    pub(super) async fn list(&self) -> Result<Vec<DeviceRelationship>, VnidropError> {
        let rows = sqlx::query(
            r#"
            SELECT remote_endpoint_id, state, generation, minimum_protocol_version, created_at, updated_at,
                remote_display_name, remote_platform, remote_form_factor
            FROM device_relationships
            ORDER BY updated_at DESC
            "#,
        )
        .fetch_all(&self.pool)
        .await
        .map_err(VnidropError::repository)?;
        rows.into_iter().map(row_to_relationship).collect()
    }

    pub(crate) async fn list_saved_devices(&self) -> Result<Vec<SavedDevice>, VnidropError> {
        let rows = sqlx::query(
            r#"
            SELECT remote_endpoint_id, local_label, remote_display_name, remote_platform,
                   remote_form_factor, created_at, last_authenticated_at
            FROM device_relationships
            WHERE state = 'saved'
            ORDER BY updated_at DESC
            "#,
        )
        .fetch_all(&self.pool)
        .await
        .map_err(VnidropError::repository)?;
        Ok(rows
            .into_iter()
            .map(|row| SavedDevice {
                endpoint_id: row.get("remote_endpoint_id"),
                local_label: row.get("local_label"),
                remote_display_name: row.get("remote_display_name"),
                remote_platform: DevicePlatform::from_stored(row.get("remote_platform")),
                remote_form_factor: DeviceFormFactor::from_stored(row.get("remote_form_factor")),
                created_at: row.get("created_at"),
                last_authenticated_at: row.get("last_authenticated_at"),
            })
            .collect())
    }

    pub(crate) async fn refresh_authenticated_peer(
        &self,
        peer_endpoint_id: &str,
        remote_display_name: Option<&str>,
        remote: DeviceKind,
        authenticated_at: i64,
    ) -> Result<bool, VnidropError> {
        let result = sqlx::query(
            r#"
            UPDATE device_relationships
            SET remote_display_name = COALESCE(?2, remote_display_name),
                remote_platform = COALESCE(?4, remote_platform),
                remote_form_factor = COALESCE(?5, remote_form_factor),
                last_authenticated_at = ?3,
                updated_at = ?3
            WHERE remote_endpoint_id = ?1 AND state = 'saved'
            "#,
        )
        .bind(peer_endpoint_id)
        .bind(remote_display_name)
        .bind(authenticated_at)
        .bind(remote.platform.stored())
        .bind(remote.form_factor.stored())
        .execute(&self.pool)
        .await
        .map_err(VnidropError::repository)?;
        Ok(result.rows_affected() > 0)
    }

    pub(super) async fn set_saved_device_label(
        &self,
        peer_endpoint_id: &str,
        label: Option<String>,
    ) -> Result<bool, VnidropError> {
        let result = sqlx::query(
            r#"
            UPDATE device_relationships
            SET local_label = ?2, updated_at = ?3
            WHERE remote_endpoint_id = ?1 AND state = 'saved'
            "#,
        )
        .bind(peer_endpoint_id)
        .bind(label)
        .bind(now_ms())
        .execute(&self.pool)
        .await
        .map_err(VnidropError::repository)?;
        Ok(result.rows_affected() > 0)
    }

    pub(super) async fn set_issued_grant(
        &self,
        peer_endpoint_id: &str,
        handle: &str,
        grant_id: &str,
    ) -> Result<(), VnidropError> {
        sqlx::query(
            r#"
            UPDATE device_relationships
            SET issued_grant_handle = ?2, issued_grant_id = ?3, updated_at = ?4
            WHERE remote_endpoint_id = ?1
            "#,
        )
        .bind(peer_endpoint_id)
        .bind(handle)
        .bind(grant_id)
        .bind(now_ms())
        .execute(&self.pool)
        .await
        .map_err(VnidropError::repository)?;
        Ok(())
    }

    pub(super) async fn set_held_grant(
        &self,
        peer_endpoint_id: &str,
        handle: &str,
        grant_id: &str,
    ) -> Result<(), VnidropError> {
        sqlx::query(
            r#"
            UPDATE device_relationships
            SET held_grant_handle = ?2, held_grant_id = ?3, updated_at = ?4
            WHERE remote_endpoint_id = ?1
            "#,
        )
        .bind(peer_endpoint_id)
        .bind(handle)
        .bind(grant_id)
        .bind(now_ms())
        .execute(&self.pool)
        .await
        .map_err(VnidropError::repository)?;
        Ok(())
    }

    #[cfg(test)]
    pub(super) async fn set_minimum_protocol_version(
        &self,
        peer_endpoint_id: &str,
        minimum_protocol_version: u16,
    ) -> Result<(), VnidropError> {
        sqlx::query(
            "UPDATE device_relationships SET minimum_protocol_version = ?2, updated_at = ?3 WHERE remote_endpoint_id = ?1",
        )
        .bind(peer_endpoint_id)
        .bind(i64::from(minimum_protocol_version))
        .bind(now_ms())
        .execute(&self.pool)
        .await
        .map_err(VnidropError::repository)?;
        Ok(())
    }

    pub(super) async fn set_acks(
        &self,
        peer_endpoint_id: &str,
        local_ack: bool,
        peer_ack: bool,
    ) -> Result<(), VnidropError> {
        sqlx::query(
            "UPDATE device_relationships SET local_ack = ?2, peer_ack = ?3, updated_at = ?4 WHERE remote_endpoint_id = ?1",
        )
        .bind(peer_endpoint_id)
        .bind(i64::from(local_ack))
        .bind(i64::from(peer_ack))
        .bind(now_ms())
        .execute(&self.pool)
        .await
        .map_err(VnidropError::repository)?;
        Ok(())
    }

    pub(super) async fn activate_saved(
        &self,
        peer_endpoint_id: &str,
    ) -> Result<bool, VnidropError> {
        let updated = sqlx::query(
            r#"
            UPDATE device_relationships SET state = 'saved', updated_at = ?2
            WHERE remote_endpoint_id = ?1 AND (
                state = 'saved' OR (
                    state IN ('pending_outgoing', 'pending_incoming')
                    AND issued_grant_handle IS NOT NULL AND issued_grant_id IS NOT NULL
                    AND held_grant_handle IS NOT NULL AND held_grant_id IS NOT NULL
                )
            )
            "#,
        )
        .bind(peer_endpoint_id)
        .bind(now_ms())
        .execute(&self.pool)
        .await
        .map_err(VnidropError::repository)?;
        Ok(updated.rows_affected() == 1)
    }

    pub(super) async fn list_expired_pending_peers(
        &self,
        cutoff_ms: i64,
    ) -> Result<Vec<String>, VnidropError> {
        let rows = sqlx::query(
            r#"
            SELECT remote_endpoint_id FROM device_relationships
            WHERE state IN ('pending_outgoing', 'pending_incoming') AND updated_at < ?1
            "#,
        )
        .bind(cutoff_ms)
        .fetch_all(&self.pool)
        .await
        .map_err(VnidropError::repository)?;
        Ok(rows.into_iter().map(|row| row.get(0)).collect())
    }

    pub(super) async fn delete(&self, peer_endpoint_id: &str) -> Result<(), VnidropError> {
        sqlx::query("DELETE FROM device_relationships WHERE remote_endpoint_id = ?1")
            .bind(peer_endpoint_id)
            .execute(&self.pool)
            .await
            .map_err(VnidropError::repository)?;
        Ok(())
    }

    pub(super) async fn remember_address(
        &self,
        peer: &str,
        address: &str,
    ) -> Result<(), VnidropError> {
        sqlx::query(
            "UPDATE device_relationships SET peer_address = ?1
             WHERE remote_endpoint_id = ?2 AND peer_address IS NOT ?1",
        )
        .bind(address)
        .bind(peer)
        .execute(&self.pool)
        .await
        .map_err(VnidropError::repository)?;
        Ok(())
    }

    pub(super) async fn saved_address(&self, peer: &str) -> Result<Option<String>, VnidropError> {
        sqlx::query_scalar(
            "SELECT peer_address FROM device_relationships WHERE remote_endpoint_id = ? AND peer_address IS NOT NULL",
        )
        .bind(peer)
        .fetch_optional(&self.pool)
        .await
        .map_err(VnidropError::repository)
    }

    pub(super) async fn find_row(
        &self,
        peer_endpoint_id: &str,
    ) -> Result<Option<RelationshipRow>, VnidropError> {
        let row = sqlx::query(
            r#"
            SELECT remote_endpoint_id, state, generation, minimum_protocol_version, session_id,
                   issued_grant_handle, held_grant_handle, issued_grant_id, held_grant_id,
                   peer_ack, local_ack, created_at, updated_at
            FROM device_relationships WHERE remote_endpoint_id = ?1
            "#,
        )
        .bind(peer_endpoint_id)
        .fetch_optional(&self.pool)
        .await
        .map_err(VnidropError::repository)?;
        row.map(relationship_row_from_sql).transpose()
    }

    pub(super) async fn generation_floor(
        &self,
        peer_endpoint_id: &str,
    ) -> Result<u64, VnidropError> {
        let row = sqlx::query(
            r#"
            SELECT MAX(generation) AS generation
            FROM (
                SELECT generation FROM device_relationships WHERE remote_endpoint_id = ?1
                UNION ALL
                SELECT generation FROM relationship_generation_tombstones WHERE remote_endpoint_id = ?1
            )
            "#,
        )
        .bind(peer_endpoint_id)
        .fetch_one(&self.pool)
        .await
        .map_err(VnidropError::repository)?;
        Ok(row.get::<Option<i64>, _>("generation").unwrap_or(0) as u64)
    }

    pub(super) async fn drop_rejected_request(
        &self,
        peer: &str,
        session: &str,
        generation: u64,
    ) -> Result<bool, VnidropError> {
        let deleted = sqlx::query(
            "DELETE FROM device_relationships
             WHERE remote_endpoint_id = ?1 AND session_id = ?2 AND generation = ?3
               AND state = 'pending_outgoing'
               AND issued_grant_handle IS NULL AND held_grant_handle IS NULL",
        )
        .bind(peer)
        .bind(session)
        .bind(generation as i64)
        .execute(&self.pool)
        .await
        .map_err(VnidropError::repository)?;
        Ok(deleted.rows_affected() == 1)
    }

    pub(super) async fn set_pending_generation(
        &self,
        peer_endpoint_id: &str,
        session_id: &str,
        generation: u64,
    ) -> Result<bool, VnidropError> {
        let result = sqlx::query(
            r#"
            UPDATE device_relationships
            SET generation = ?3,
                issued_grant_handle = CASE WHEN generation = ?3 THEN issued_grant_handle ELSE NULL END,
                held_grant_handle = CASE WHEN generation = ?3 THEN held_grant_handle ELSE NULL END,
                issued_grant_id = CASE WHEN generation = ?3 THEN issued_grant_id ELSE NULL END,
                held_grant_id = CASE WHEN generation = ?3 THEN held_grant_id ELSE NULL END,
                peer_ack = CASE WHEN generation = ?3 THEN peer_ack ELSE 0 END,
                local_ack = CASE WHEN generation = ?3 THEN local_ack ELSE 0 END,
                updated_at = ?4
            WHERE remote_endpoint_id = ?1
              AND session_id = ?2
              AND state IN ('pending_outgoing', 'pending_incoming')
            "#,
        )
        .bind(peer_endpoint_id)
        .bind(session_id)
        .bind(generation as i64)
        .bind(now_ms())
        .execute(&self.pool)
        .await
        .map_err(VnidropError::repository)?;
        Ok(result.rows_affected() == 1)
    }

    pub(super) async fn upsert(&self, entry: RelationshipUpsert<'_>) -> Result<(), VnidropError> {
        sqlx::query(
            r#"
            INSERT INTO device_relationships (
                remote_endpoint_id, state, generation, minimum_protocol_version, session_id,
                remote_display_name,
                last_authenticated_at,
                issued_grant_handle, held_grant_handle, issued_grant_id, held_grant_id,
                peer_ack, local_ack, created_at, updated_at, remote_platform, remote_form_factor
            ) VALUES (?1, ?2, ?3, ?4, ?5, ?6, ?7, ?8, ?9, ?10, ?11, ?12, ?13, ?14, ?15, ?16, ?17)
            ON CONFLICT(remote_endpoint_id) DO UPDATE SET
                state = excluded.state,
                generation = excluded.generation,
                minimum_protocol_version = excluded.minimum_protocol_version,
                session_id = excluded.session_id,
                remote_display_name = COALESCE(excluded.remote_display_name, device_relationships.remote_display_name),
                remote_platform = COALESCE(excluded.remote_platform, device_relationships.remote_platform),
                remote_form_factor = COALESCE(excluded.remote_form_factor, device_relationships.remote_form_factor),
                last_authenticated_at = COALESCE(excluded.last_authenticated_at, device_relationships.last_authenticated_at),
                issued_grant_handle = CASE
                    WHEN excluded.generation = device_relationships.generation
                    THEN COALESCE(excluded.issued_grant_handle, device_relationships.issued_grant_handle)
                    ELSE excluded.issued_grant_handle
                END,
                held_grant_handle = CASE
                    WHEN excluded.generation = device_relationships.generation
                    THEN COALESCE(excluded.held_grant_handle, device_relationships.held_grant_handle)
                    ELSE excluded.held_grant_handle
                END,
                issued_grant_id = CASE
                    WHEN excluded.generation = device_relationships.generation
                    THEN COALESCE(excluded.issued_grant_id, device_relationships.issued_grant_id)
                    ELSE excluded.issued_grant_id
                END,
                held_grant_id = CASE
                    WHEN excluded.generation = device_relationships.generation
                    THEN COALESCE(excluded.held_grant_id, device_relationships.held_grant_id)
                    ELSE excluded.held_grant_id
                END,
                peer_ack = excluded.peer_ack,
                local_ack = excluded.local_ack,
                updated_at = excluded.updated_at
            "#,
        )
        .bind(entry.remote_endpoint_id)
        .bind(state_as_str(entry.state))
        .bind(entry.generation as i64)
        .bind(i64::from(entry.minimum_protocol_version))
        .bind(entry.session_id)
        .bind(entry.remote_display_name)
        .bind(entry.last_authenticated_at)
        .bind(entry.issued_grant_handle)
        .bind(entry.held_grant_handle)
        .bind(entry.issued_grant_id)
        .bind(entry.held_grant_id)
        .bind(i64::from(entry.peer_ack))
        .bind(i64::from(entry.local_ack))
        .bind(entry.created_at)
        .bind(entry.updated_at)
        .bind(entry.remote_platform.stored())
        .bind(entry.remote_form_factor.stored())
        .execute(&self.pool)
        .await
        .map_err(VnidropError::repository)?;
        Ok(())
    }

    /// Bump generation and clear grant columns after a prior generation was tombstoned.
    pub(super) async fn begin_grant_rotation(
        &self,
        peer_endpoint_id: &str,
        new_generation: u64,
    ) -> Result<(), VnidropError> {
        sqlx::query(
            r#"
            UPDATE device_relationships
            SET generation = ?2,
                issued_grant_handle = NULL,
                held_grant_handle = NULL,
                issued_grant_id = NULL,
                held_grant_id = NULL,
                updated_at = ?3
            WHERE remote_endpoint_id = ?1
            "#,
        )
        .bind(peer_endpoint_id)
        .bind(new_generation as i64)
        .bind(now_ms())
        .execute(&self.pool)
        .await
        .map_err(VnidropError::repository)?;
        Ok(())
    }

    pub(super) async fn insert_tombstone(
        &self,
        peer_endpoint_id: &str,
        row: &RelationshipRow,
        notify_peer: bool,
    ) -> Result<(), VnidropError> {
        sqlx::query(
            r#"
            INSERT INTO relationship_generation_tombstones (
                remote_endpoint_id, generation, issued_grant_id, held_grant_id, revoked_at, notify_peer
            ) VALUES (?1, ?2, ?3, ?4, ?5, ?6)
            ON CONFLICT(remote_endpoint_id, generation) DO UPDATE SET
                issued_grant_id = COALESCE(excluded.issued_grant_id, relationship_generation_tombstones.issued_grant_id),
                held_grant_id = COALESCE(excluded.held_grant_id, relationship_generation_tombstones.held_grant_id),
                revoked_at = excluded.revoked_at, notify_peer = excluded.notify_peer
            "#,
        )
        .bind(peer_endpoint_id)
        .bind(row.generation as i64)
        .bind(row.issued_grant_id.as_deref())
        .bind(row.held_grant_id.as_deref())
        .bind(now_ms()).bind(notify_peer)
        .execute(&self.pool)
        .await
        .map_err(VnidropError::repository)?;
        Ok(())
    }

    pub(super) async fn find_tombstone(
        &self,
        peer_endpoint_id: &str,
        generation: u64,
    ) -> Result<Option<GenerationTombstone>, VnidropError> {
        let row = sqlx::query(
            r#"
            SELECT remote_endpoint_id, generation, issued_grant_id, held_grant_id, revoked_at
            FROM relationship_generation_tombstones
            WHERE remote_endpoint_id = ?1 AND generation = ?2
            "#,
        )
        .bind(peer_endpoint_id)
        .bind(generation as i64)
        .fetch_optional(&self.pool)
        .await
        .map_err(VnidropError::repository)?;
        Ok(row.map(|row| GenerationTombstone {
            remote_endpoint_id: row.get("remote_endpoint_id"),
            generation: row.get::<i64, _>("generation") as u64,
            issued_grant_id: row.get("issued_grant_id"),
            held_grant_id: row.get("held_grant_id"),
            revoked_at: row.get("revoked_at"),
        }))
    }

    #[cfg(test)]
    pub(crate) async fn list_tombstones(
        &self,
        peer_endpoint_id: &str,
    ) -> Result<Vec<GenerationTombstone>, VnidropError> {
        let rows = sqlx::query(
            r#"
            SELECT remote_endpoint_id, generation, issued_grant_id, held_grant_id, revoked_at
            FROM relationship_generation_tombstones
            WHERE remote_endpoint_id = ?1
            ORDER BY generation ASC
            "#,
        )
        .bind(peer_endpoint_id)
        .fetch_all(&self.pool)
        .await
        .map_err(VnidropError::repository)?;
        Ok(rows
            .into_iter()
            .map(|row| GenerationTombstone {
                remote_endpoint_id: row.get("remote_endpoint_id"),
                generation: row.get::<i64, _>("generation") as u64,
                issued_grant_id: row.get("issued_grant_id"),
                held_grant_id: row.get("held_grant_id"),
                revoked_at: row.get("revoked_at"),
            })
            .collect())
    }

    #[cfg(test)]
    pub(crate) async fn insert_tombstone_for_test(
        &self,
        peer_endpoint_id: &str,
        generation: u64,
    ) -> Result<(), VnidropError> {
        sqlx::query(
            r#"
            INSERT INTO relationship_generation_tombstones (
                remote_endpoint_id, generation, issued_grant_id, held_grant_id, revoked_at
            ) VALUES (?1, ?2, NULL, NULL, ?3)
            "#,
        )
        .bind(peer_endpoint_id)
        .bind(generation as i64)
        .bind(now_ms())
        .execute(&self.pool)
        .await
        .map_err(VnidropError::repository)?;
        Ok(())
    }
}

pub(super) fn state_as_str(state: DeviceRelationshipState) -> &'static str {
    match state {
        DeviceRelationshipState::PendingOutgoing => "pending_outgoing",
        DeviceRelationshipState::PendingIncoming => "pending_incoming",
        DeviceRelationshipState::Saved => "saved",
        DeviceRelationshipState::Revoked => "revoked",
        DeviceRelationshipState::Blocked => "blocked",
    }
}

fn parse_state(value: &str) -> Result<DeviceRelationshipState, VnidropError> {
    match value {
        "pending_outgoing" => Ok(DeviceRelationshipState::PendingOutgoing),
        "pending_incoming" => Ok(DeviceRelationshipState::PendingIncoming),
        "saved" => Ok(DeviceRelationshipState::Saved),
        "revoked" => Ok(DeviceRelationshipState::Revoked),
        "blocked" => Ok(DeviceRelationshipState::Blocked),
        _ => Err(VnidropError::Internal {
            reason: "unknown device relationship state".to_string(),
        }),
    }
}

fn row_to_relationship(row: sqlx::sqlite::SqliteRow) -> Result<DeviceRelationship, VnidropError> {
    Ok(DeviceRelationship {
        remote_endpoint_id: row.get("remote_endpoint_id"),
        state: parse_state(&row.get::<String, _>("state"))?,
        generation: row.get::<i64, _>("generation") as u64,
        minimum_protocol_version: row.get::<i64, _>("minimum_protocol_version") as u16,
        created_at: row.get("created_at"),
        updated_at: row.get("updated_at"),
        remote_display_name: row.get("remote_display_name"),
        remote_platform: DevicePlatform::from_stored(row.get("remote_platform")),
        remote_form_factor: DeviceFormFactor::from_stored(row.get("remote_form_factor")),
    })
}

fn relationship_row_from_sql(
    row: sqlx::sqlite::SqliteRow,
) -> Result<RelationshipRow, VnidropError> {
    Ok(RelationshipRow {
        state: parse_state(&row.get::<String, _>("state"))?,
        generation: row.get::<i64, _>("generation") as u64,
        minimum_protocol_version: row.get::<i64, _>("minimum_protocol_version") as u16,
        session_id: row.get("session_id"),
        issued_grant_handle: row.get("issued_grant_handle"),
        held_grant_handle: row.get("held_grant_handle"),
        issued_grant_id: row.get("issued_grant_id"),
        held_grant_id: row.get("held_grant_id"),
        created_at: row.get("created_at"),
    })
}
