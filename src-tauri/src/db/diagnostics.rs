//! 诊断摘要的数据访问层：只负责读取诊断所需的数据库事实，不处理日志读取与
//! zip 打包。放在 db/ 下，避免 commands/ 直接拼 SQL。

use rusqlite::Connection;
use serde::Serialize;

use crate::error::AppResult;

#[derive(Debug, Serialize)]
#[serde(rename_all = "camelCase")]
pub struct AiBatchSummary {
    pub id: i64,
    pub status: String,
    pub mode: String,
    pub total: i64,
    pub processed: i64,
    pub confirmed: i64,
    pub created_at: i64,
}

#[derive(Debug)]
pub struct DbDiagnosticsSummary {
    pub schema_version: i64,
    pub asset_count: i64,
    pub trashed_asset_count: i64,
    pub tag_count: i64,
    pub log_level: String,
    pub recent_ai_batches: Vec<AiBatchSummary>,
}

pub fn summary(conn: &Connection) -> AppResult<DbDiagnosticsSummary> {
    let schema_version: i64 = conn.query_row("PRAGMA user_version", [], |row| row.get(0))?;
    let asset_count: i64 = conn.query_row(
        "SELECT COUNT(*) FROM assets WHERE deleted_at IS NULL",
        [],
        |row| row.get(0),
    )?;
    let trashed_asset_count: i64 = conn.query_row(
        "SELECT COUNT(*) FROM assets WHERE deleted_at IS NOT NULL",
        [],
        |row| row.get(0),
    )?;
    let tag_count: i64 = conn.query_row("SELECT COUNT(*) FROM tags", [], |row| row.get(0))?;
    let log_level = crate::db::settings::get_settings(conn)
        .map(|settings| settings.log_level)
        .unwrap_or_else(|_| "info".to_string());
    let mut stmt = conn.prepare(
        "SELECT id, status, mode, total, processed, confirmed, created_at
         FROM ai_batches ORDER BY id DESC LIMIT 20",
    )?;
    let recent_ai_batches = stmt
        .query_map([], |row| {
            Ok(AiBatchSummary {
                id: row.get(0)?,
                status: row.get(1)?,
                mode: row.get(2)?,
                total: row.get(3)?,
                processed: row.get(4)?,
                confirmed: row.get(5)?,
                created_at: row.get(6)?,
            })
        })?
        .collect::<Result<Vec<_>, _>>()?;
    Ok(DbDiagnosticsSummary {
        schema_version,
        asset_count,
        trashed_asset_count,
        tag_count,
        log_level,
        recent_ai_batches,
    })
}
