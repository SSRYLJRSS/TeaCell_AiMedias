//! Persisted conversation metadata, drafts, attachments, and stable links.
//!
//! This module owns SQL only. The Pi transcript remains the single source of
//! conversational context; these rows are a rebuildable host projection. It
//! never stores a second copy of the transcript and never deletes assets.

use rusqlite::{Connection, OptionalExtension};

use crate::error::AppResult;

const TERMINAL_OPERATION_STATES: &str = "'succeeded','partially_succeeded','failed','cancelled'";

#[derive(Debug, Clone, PartialEq, Eq)]
pub struct ConversationRecord {
    pub conversation_id: String,
    pub principal_id: String,
    pub title: String,
    pub status: String,
    pub created_at: i64,
    pub updated_at: i64,
    pub archived_at: Option<i64>,
    /// 用户手动置顶（服务端持久，跨设备/清缓存仍在）。
    pub pinned: bool,
    pub pinned_at: Option<i64>,
    /// 最近一次真实对话活动（发消息时 touch）；用于按最近活动排序，与 updated_at
    /// （元数据变更，如改名/存草稿）解耦，避免保存草稿把会话顶到列表最前。
    pub last_message_at: Option<i64>,
}

#[derive(Debug, Clone, PartialEq, Eq)]
pub struct DraftRecord {
    pub conversation_id: String,
    pub draft_kind: String,
    pub payload: String,
    pub revision: i64,
    pub updated_at: i64,
}

#[derive(Debug, Clone, PartialEq, Eq)]
pub struct AttachmentRecord {
    pub attachment_id: String,
    pub conversation_id: String,
    pub asset_id: i64,
    pub display_name: String,
    pub created_at: i64,
    pub available: bool,
}

#[derive(Debug, Clone, PartialEq, Eq)]
pub struct LinkRecord {
    pub conversation_id: String,
    pub link_kind: String,
    pub link_ref: String,
}

pub(super) fn migrate_structure(conn: &Connection) -> AppResult<()> {
    conn.execute_batch(
        "CREATE TABLE IF NOT EXISTS conversations (
            conversation_id TEXT PRIMARY KEY,
            principal_id TEXT NOT NULL REFERENCES authorization_principals(principal_id)
                ON DELETE CASCADE,
            title TEXT NOT NULL,
            status TEXT NOT NULL CHECK(status IN ('active','archived')),
            created_at INTEGER NOT NULL,
            updated_at INTEGER NOT NULL,
            archived_at INTEGER,
            deleted_at INTEGER,
            pinned INTEGER NOT NULL DEFAULT 0,
            pinned_at INTEGER,
            last_message_at INTEGER
        );
        CREATE INDEX IF NOT EXISTS idx_conversations_principal
            ON conversations(principal_id, status, deleted_at, updated_at DESC);
        CREATE TABLE IF NOT EXISTS conversation_drafts (
            conversation_id TEXT NOT NULL REFERENCES conversations(conversation_id)
                ON DELETE CASCADE,
            draft_kind TEXT NOT NULL,
            payload TEXT NOT NULL,
            revision INTEGER NOT NULL,
            updated_at INTEGER NOT NULL,
            PRIMARY KEY(conversation_id, draft_kind)
        );
        CREATE TABLE IF NOT EXISTS conversation_attachments (
            attachment_id TEXT PRIMARY KEY,
            conversation_id TEXT NOT NULL REFERENCES conversations(conversation_id)
                ON DELETE CASCADE,
            asset_id INTEGER NOT NULL,
            display_name TEXT NOT NULL,
            created_at INTEGER NOT NULL
        );
        CREATE INDEX IF NOT EXISTS idx_conversation_attachments_conversation
            ON conversation_attachments(conversation_id);
        CREATE TABLE IF NOT EXISTS conversation_links (
            conversation_id TEXT NOT NULL REFERENCES conversations(conversation_id)
                ON DELETE CASCADE,
            link_kind TEXT NOT NULL CHECK(link_kind IN ('plan','operation','batch','selection')),
            link_ref TEXT NOT NULL,
            created_at INTEGER NOT NULL,
            PRIMARY KEY(conversation_id, link_kind, link_ref),
            UNIQUE(link_kind, link_ref)
        );
        ",
    )?;
    // A3-08: a handed-off library selection is a first-class link so the assistant
    // can show the exact collection that was handed over. Widening the CHECK
    // constraint needs the table rebuild pattern used elsewhere (SQLite cannot
    // ALTER a CHECK). The guard keeps re-running this on an already-migrated
    // database a no-op.
    let needs_selection_link = conn
        .query_row(
            "SELECT sql FROM sqlite_master WHERE type='table' AND name='conversation_links'",
            [],
            |row| row.get::<_, Option<String>>(0),
        )
        .optional()?
        .flatten()
        .is_some_and(|sql| !sql.contains("'selection'"));
    if needs_selection_link {
        let tx = conn.unchecked_transaction()?;
        tx.execute_batch(
            "ALTER TABLE conversation_links RENAME TO conversation_links_previous;
             CREATE TABLE conversation_links (
                conversation_id TEXT NOT NULL REFERENCES conversations(conversation_id)
                    ON DELETE CASCADE,
                link_kind TEXT NOT NULL CHECK(link_kind IN ('plan','operation','batch','selection')),
                link_ref TEXT NOT NULL,
                created_at INTEGER NOT NULL,
                PRIMARY KEY(conversation_id, link_kind, link_ref),
                UNIQUE(link_kind, link_ref)
             );
             INSERT INTO conversation_links(conversation_id, link_kind, link_ref, created_at)
                SELECT conversation_id, link_kind, link_ref, created_at
                  FROM conversation_links_previous;
             DROP TABLE conversation_links_previous;",
        )?;
        tx.commit()?;
    }
    // P2：置顶（pinned/pinned_at）与最近活动时间（last_message_at）列。
    // 逐列 PRAGMA 探测后 ALTER，保证对已迁移库重复执行是 no-op（无需推进 user_version）。
    if !table_has_column(conn, "conversations", "pinned")? {
        conn.execute_batch(
            "ALTER TABLE conversations ADD COLUMN pinned INTEGER NOT NULL DEFAULT 0;",
        )?;
    }
    if !table_has_column(conn, "conversations", "pinned_at")? {
        conn.execute_batch("ALTER TABLE conversations ADD COLUMN pinned_at INTEGER;")?;
    }
    if !table_has_column(conn, "conversations", "last_message_at")? {
        conn.execute_batch("ALTER TABLE conversations ADD COLUMN last_message_at INTEGER;")?;
    }
    Ok(())
}

/// 判断某表是否已有某列（PRAGMA table_info）。供幂等加列复用。
fn table_has_column(conn: &Connection, table: &str, column: &str) -> AppResult<bool> {
    let mut statement = conn.prepare(&format!("PRAGMA table_info({table})"))?;
    let rows = statement.query_map([], |row| row.get::<_, String>(1))?;
    for name in rows {
        if name? == column {
            return Ok(true);
        }
    }
    Ok(false)
}

pub fn insert_conversation(
    conn: &Connection,
    conversation_id: &str,
    principal_id: &str,
    title: &str,
    now: i64,
) -> AppResult<()> {
    conn.execute(
        "INSERT INTO conversations(
            conversation_id,principal_id,title,status,created_at,updated_at,last_message_at
         ) VALUES(?1,?2,?3,'active',?4,?4,?4)",
        rusqlite::params![conversation_id, principal_id, title, now],
    )?;
    Ok(())
}

fn map_conversation(row: &rusqlite::Row<'_>) -> rusqlite::Result<ConversationRecord> {
    Ok(ConversationRecord {
        conversation_id: row.get(0)?,
        principal_id: row.get(1)?,
        title: row.get(2)?,
        status: row.get(3)?,
        created_at: row.get(4)?,
        updated_at: row.get(5)?,
        archived_at: row.get(6)?,
        pinned: row.get::<_, i64>(7)? != 0,
        pinned_at: row.get(8)?,
        last_message_at: row.get(9)?,
    })
}

pub fn conversation(
    conn: &Connection,
    conversation_id: &str,
) -> AppResult<Option<ConversationRecord>> {
    Ok(conn
        .query_row(
            "SELECT conversation_id,principal_id,title,status,created_at,updated_at,archived_at,
                    pinned,pinned_at,last_message_at
               FROM conversations
              WHERE conversation_id=?1 AND deleted_at IS NULL",
            [conversation_id],
            map_conversation,
        )
        .optional()?)
}

/// Live conversations for one principal. `query` filters the rebuildable title
/// projection; it never searches transcript content. 排序口径：置顶优先 → 未归档优先 →
/// 最近真实对话活动（last_message_at，缺失回退 updated_at）→ 稳定的 conversation_id。
pub fn list_conversations(
    conn: &Connection,
    principal_id: &str,
    include_archived: bool,
    query: Option<&str>,
    limit: Option<i64>,
    offset: Option<i64>,
) -> AppResult<Vec<ConversationRecord>> {
    let pattern = query
        .map(str::trim)
        .filter(|value| !value.is_empty())
        .map(|value| format!("%{value}%"));
    let mut statement = conn.prepare(
        "SELECT conversation_id,principal_id,title,status,created_at,updated_at,archived_at,
                pinned,pinned_at,last_message_at
           FROM conversations
          WHERE principal_id=?1 AND deleted_at IS NULL
            AND (?2=1 OR status='active')
            AND (?3 IS NULL OR title LIKE ?3)
          ORDER BY pinned DESC, (status='archived'), COALESCE(last_message_at, updated_at) DESC,
                   conversation_id
          LIMIT ?4 OFFSET ?5",
    )?;
    let rows = statement.query_map(
        rusqlite::params![
            principal_id,
            include_archived,
            pattern,
            limit.unwrap_or(-1),
            offset.unwrap_or(0),
        ],
        map_conversation,
    )?;
    Ok(rows.collect::<Result<Vec<_>, _>>()?)
}

pub fn rename_conversation(
    conn: &Connection,
    conversation_id: &str,
    title: &str,
    now: i64,
) -> AppResult<bool> {
    let changed = conn.execute(
        "UPDATE conversations SET title=?1,updated_at=?2
          WHERE conversation_id=?3 AND deleted_at IS NULL",
        rusqlite::params![title, now, conversation_id],
    )?;
    Ok(changed == 1)
}

pub fn set_archived(
    conn: &Connection,
    conversation_id: &str,
    archived: bool,
    now: i64,
) -> AppResult<bool> {
    let changed = conn.execute(
        "UPDATE conversations
            SET status=?1,archived_at=?2,updated_at=?3
          WHERE conversation_id=?4 AND deleted_at IS NULL",
        rusqlite::params![
            if archived { "archived" } else { "active" },
            archived.then_some(now),
            now,
            conversation_id,
        ],
    )?;
    Ok(changed == 1)
}

/// Live count of unfinished operations linked to a conversation. Used to stop
/// deletion before it would orphan an in-flight task.
pub fn unfinished_operation_count(conn: &Connection, conversation_id: &str) -> AppResult<i64> {
    Ok(conn.query_row(
        &format!(
            "SELECT COUNT(*) FROM conversation_links cl
              JOIN operations o ON o.operation_id=cl.link_ref
             WHERE cl.conversation_id=?1 AND cl.link_kind='operation'
               AND o.state NOT IN ({TERMINAL_OPERATION_STATES})"
        ),
        [conversation_id],
        |row| row.get(0),
    )?)
}

pub fn soft_delete_conversation(
    conn: &Connection,
    conversation_id: &str,
    now: i64,
) -> AppResult<bool> {
    let changed = conn.execute(
        "UPDATE conversations SET deleted_at=?1,updated_at=?1
          WHERE conversation_id=?2 AND deleted_at IS NULL",
        rusqlite::params![now, conversation_id],
    )?;
    Ok(changed == 1)
}

/// 服务端置顶。解除置顶时清空 pinned_at；不触碰 updated_at，避免置顶操作改变
/// 「最近活动」之外的元数据时间语义。
pub fn set_pinned(
    conn: &Connection,
    conversation_id: &str,
    pinned: bool,
    now: i64,
) -> AppResult<bool> {
    let changed = conn.execute(
        "UPDATE conversations SET pinned=?1,pinned_at=?2
          WHERE conversation_id=?3 AND deleted_at IS NULL",
        rusqlite::params![
            if pinned { 1 } else { 0 },
            pinned.then_some(now),
            conversation_id
        ],
    )?;
    Ok(changed == 1)
}

/// 记录一次真实对话活动（发消息）。只更新 last_message_at，不动 updated_at，
/// 这样「按最近活动排序」与「元数据修改时间」解耦。
pub fn touch_activity(conn: &Connection, conversation_id: &str, now: i64) -> AppResult<bool> {
    let changed = conn.execute(
        "UPDATE conversations SET last_message_at=?1
          WHERE conversation_id=?2 AND deleted_at IS NULL",
        rusqlite::params![now, conversation_id],
    )?;
    Ok(changed == 1)
}

pub fn upsert_draft(
    conn: &Connection,
    conversation_id: &str,
    kind: &str,
    payload: &str,
    now: i64,
) -> AppResult<i64> {
    conn.execute(
        "INSERT INTO conversation_drafts(conversation_id,draft_kind,payload,revision,updated_at)
         VALUES(?1,?2,?3,1,?4)
         ON CONFLICT(conversation_id,draft_kind) DO UPDATE SET
            payload=excluded.payload,
            revision=conversation_drafts.revision+1,
            updated_at=excluded.updated_at",
        rusqlite::params![conversation_id, kind, payload, now],
    )?;
    conn.execute(
        "UPDATE conversations SET updated_at=?1 WHERE conversation_id=?2",
        rusqlite::params![now, conversation_id],
    )?;
    let revision: i64 = conn.query_row(
        "SELECT revision FROM conversation_drafts
          WHERE conversation_id=?1 AND draft_kind=?2",
        rusqlite::params![conversation_id, kind],
        |row| row.get(0),
    )?;
    Ok(revision)
}

pub fn drafts(conn: &Connection, conversation_id: &str) -> AppResult<Vec<DraftRecord>> {
    let mut statement = conn.prepare(
        "SELECT conversation_id,draft_kind,payload,revision,updated_at
           FROM conversation_drafts
          WHERE conversation_id=?1 ORDER BY draft_kind",
    )?;
    let rows = statement.query_map([conversation_id], |row| {
        Ok(DraftRecord {
            conversation_id: row.get(0)?,
            draft_kind: row.get(1)?,
            payload: row.get(2)?,
            revision: row.get(3)?,
            updated_at: row.get(4)?,
        })
    })?;
    Ok(rows.collect::<Result<Vec<_>, _>>()?)
}

pub fn insert_attachment(
    conn: &Connection,
    attachment_id: &str,
    conversation_id: &str,
    asset_id: i64,
    display_name: &str,
    now: i64,
) -> AppResult<()> {
    conn.execute(
        "INSERT INTO conversation_attachments(
            attachment_id,conversation_id,asset_id,display_name,created_at
         ) VALUES(?1,?2,?3,?4,?5)",
        rusqlite::params![attachment_id, conversation_id, asset_id, display_name, now],
    )?;
    Ok(())
}

/// Attachments expose availability only; resolving a missing file never
/// re-grants directory access.
pub fn attachments(conn: &Connection, conversation_id: &str) -> AppResult<Vec<AttachmentRecord>> {
    use crate::db::libraries::VERIFIED_ASSET_SCOPE;
    let mut statement = conn.prepare(&format!(
        "SELECT ca.attachment_id,ca.conversation_id,ca.asset_id,ca.display_name,ca.created_at,
                EXISTS(SELECT 1 FROM assets a WHERE a.id=ca.asset_id AND {VERIFIED_ASSET_SCOPE})
           FROM conversation_attachments ca
          WHERE ca.conversation_id=?1
          ORDER BY ca.created_at,ca.attachment_id"
    ))?;
    let rows = statement.query_map([conversation_id], |row| {
        Ok(AttachmentRecord {
            attachment_id: row.get(0)?,
            conversation_id: row.get(1)?,
            asset_id: row.get(2)?,
            display_name: row.get(3)?,
            created_at: row.get(4)?,
            available: row.get::<_, i64>(5)? != 0,
        })
    })?;
    Ok(rows.collect::<Result<Vec<_>, _>>()?)
}

/// Bind a plan/operation/batch to a conversation on explicit handoff. The
/// unique `(link_kind, link_ref)` guard keeps one task in one conversation.
pub fn link(
    conn: &Connection,
    conversation_id: &str,
    link_kind: &str,
    link_ref: &str,
    now: i64,
) -> AppResult<()> {
    conn.execute(
        "INSERT OR IGNORE INTO conversation_links(
            conversation_id,link_kind,link_ref,created_at
         ) VALUES(?1,?2,?3,?4)",
        rusqlite::params![conversation_id, link_kind, link_ref, now],
    )?;
    Ok(())
}

pub fn links(conn: &Connection, conversation_id: &str) -> AppResult<Vec<LinkRecord>> {
    let mut statement = conn.prepare(
        "SELECT conversation_id,link_kind,link_ref
           FROM conversation_links
          WHERE conversation_id=?1 ORDER BY link_kind,link_ref",
    )?;
    let rows = statement.query_map([conversation_id], |row| {
        Ok(LinkRecord {
            conversation_id: row.get(0)?,
            link_kind: row.get(1)?,
            link_ref: row.get(2)?,
        })
    })?;
    Ok(rows.collect::<Result<Vec<_>, _>>()?)
}
