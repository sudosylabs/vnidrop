use sqlx::{Sqlite, Transaction};

use super::*;

impl Repository {
    /// Records the collection's file list once a receive has read its names.
    /// A retried receive of the same transfer replaces the earlier list.
    pub(crate) async fn record_transfer_files(
        &self,
        transfer_id: u64,
        files: &[TransferFile],
    ) -> Result<()> {
        self.maybe_fail_write()?;
        let mut transaction = self.pool.begin_with("BEGIN IMMEDIATE").await?;
        replace_transfer_files(&mut transaction, transfer_id, files).await?;
        transaction.commit().await?;
        Ok(())
    }

    pub(crate) async fn list_transfer_files(&self, transfer_id: u64) -> Result<Vec<TransferFile>> {
        let rows = sqlx::query(
            r#"
            SELECT f.relative_path, f.size
            FROM transfer_files f
            JOIN transfers t ON t.local_id = f.local_id
            WHERE t.transfer_id = ?1
            ORDER BY f.position
            "#,
        )
        .bind(to_db_id(transfer_id)?)
        .fetch_all(&self.pool)
        .await?;
        Ok(rows
            .into_iter()
            .map(|row| TransferFile {
                relative_path: row.get("relative_path"),
                size: row.get::<i64, _>("size") as u64,
            })
            .collect())
    }
}

pub(super) async fn replace_transfer_files(
    transaction: &mut Transaction<'_, Sqlite>,
    transfer_id: u64,
    files: &[TransferFile],
) -> Result<()> {
    let local_id: String =
        sqlx::query_scalar("SELECT local_id FROM transfers WHERE transfer_id = ?1")
            .bind(to_db_id(transfer_id)?)
            .fetch_one(&mut **transaction)
            .await
            .context("transfer files need a recorded transfer")?;
    sqlx::query("DELETE FROM transfer_files WHERE local_id = ?1")
        .bind(&local_id)
        .execute(&mut **transaction)
        .await?;
    for (position, file) in files.iter().enumerate() {
        sqlx::query(
            "INSERT INTO transfer_files (local_id, position, relative_path, size) VALUES (?1, ?2, ?3, ?4)",
        )
        .bind(&local_id)
        .bind(to_db_id(position as u64)?)
        .bind(&file.relative_path)
        .bind(to_db_id(file.size)?)
        .execute(&mut **transaction)
        .await?;
    }
    Ok(())
}
