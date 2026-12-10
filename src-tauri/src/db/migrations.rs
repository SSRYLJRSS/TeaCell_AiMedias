//! 建表迁移：按 PRAGMA user_version 版本推进
//! v1 = 架构 v1.3 §1.4 全量 schema（含 fts_content 中间表 + 9 个触发器）

use rusqlite::{Connection, OptionalExtension};

use crate::error::AppResult;

const SCHEMA_V1: &str = r#"
-- 素材表
CREATE TABLE assets (
  id            INTEGER PRIMARY KEY AUTOINCREMENT,
  file_path     TEXT    NOT NULL UNIQUE,
  file_name     TEXT    NOT NULL,
  file_ext      TEXT    NOT NULL,
  file_size     INTEGER NOT NULL,
  mime_type     TEXT    NOT NULL,
  width         INTEGER,
  height        INTEGER,
  duration_ms   INTEGER,
  video_codec   TEXT,
  audio_codec   TEXT,
  taken_at      INTEGER,
  created_at    INTEGER NOT NULL,
  modified_at   INTEGER NOT NULL,
  hash          TEXT,
  placeholder_path TEXT,
  hd_thumbnail_path TEXT
);
CREATE INDEX idx_assets_mime    ON assets(mime_type);
CREATE INDEX idx_assets_created ON assets(created_at);

-- 标签表（父子层级，方案B）
CREATE TABLE tags (
  id          INTEGER PRIMARY KEY AUTOINCREMENT,
  name        TEXT    NOT NULL,
  parent_id   INTEGER REFERENCES tags(id) ON DELETE CASCADE,
  is_preset   INTEGER NOT NULL DEFAULT 0,
  sort_order  INTEGER NOT NULL DEFAULT 0,
  UNIQUE(parent_id, name)
);
CREATE INDEX idx_tags_parent ON tags(parent_id);

-- 素材-标签关联
CREATE TABLE asset_tags (
  asset_id   INTEGER NOT NULL REFERENCES assets(id) ON DELETE CASCADE,
  tag_id     INTEGER NOT NULL REFERENCES tags(id)  ON DELETE CASCADE,
  source     TEXT    NOT NULL DEFAULT 'manual',
  created_at INTEGER NOT NULL,
  PRIMARY KEY (asset_id, tag_id)
);
CREATE INDEX idx_asset_tags_tag   ON asset_tags(tag_id);
CREATE INDEX idx_asset_tags_asset ON asset_tags(asset_id);

-- FTS5 方案2：独立 fts_content 中间表（外部内容表）
CREATE TABLE fts_content (
  asset_id   INTEGER PRIMARY KEY,
  file_name  TEXT NOT NULL,
  tag_names  TEXT
);
CREATE VIRTUAL TABLE assets_fts USING fts5(
  file_name,
  tag_names,
  content='fts_content',
  content_rowid='asset_id',
  tokenize='unicode61'
);

-- 第一层触发器：FTS 索引维护（挂 fts_content，官方 old/new 三段式；
-- delete 必须提供原始插入值，否则旧 token 残留产生幻影命中——已实测）
CREATE TRIGGER trg_fc_ai AFTER INSERT ON fts_content BEGIN
  INSERT INTO assets_fts(rowid, file_name, tag_names)
    VALUES (new.asset_id, new.file_name, new.tag_names);
END;
CREATE TRIGGER trg_fc_ad AFTER DELETE ON fts_content BEGIN
  INSERT INTO assets_fts(assets_fts, rowid, file_name, tag_names)
    VALUES ('delete', old.asset_id, old.file_name, old.tag_names);
END;
CREATE TRIGGER trg_fc_au AFTER UPDATE ON fts_content BEGIN
  INSERT INTO assets_fts(assets_fts, rowid, file_name, tag_names)
    VALUES ('delete', old.asset_id, old.file_name, old.tag_names);
  INSERT INTO assets_fts(rowid, file_name, tag_names)
    VALUES (new.asset_id, new.file_name, new.tag_names);
END;

-- 第二层触发器：业务表只维护 fts_content
CREATE TRIGGER trg_assets_ai AFTER INSERT ON assets BEGIN
  INSERT INTO fts_content(asset_id, file_name, tag_names)
    VALUES (new.id, cjk_bigram(new.file_name), '');
END;
CREATE TRIGGER trg_assets_ad AFTER DELETE ON assets BEGIN
  DELETE FROM fts_content WHERE asset_id = old.id;
END;
CREATE TRIGGER trg_assets_au AFTER UPDATE OF file_name ON assets BEGIN
  UPDATE fts_content SET file_name = cjk_bigram(new.file_name) WHERE asset_id = new.id;
END;
-- COALESCE 必须包在 cjk_bigram 参数内（无标签时 group_concat 为 NULL，直传报错——已实测）
CREATE TRIGGER trg_at_ai AFTER INSERT ON asset_tags BEGIN
  UPDATE fts_content SET tag_names = (
    SELECT cjk_bigram(COALESCE(group_concat(t.name, ' '), ''))
      FROM asset_tags at JOIN tags t ON t.id = at.tag_id
     WHERE at.asset_id = new.asset_id
  ) WHERE asset_id = new.asset_id;
END;
CREATE TRIGGER trg_at_ad AFTER DELETE ON asset_tags BEGIN
  UPDATE fts_content SET tag_names = (
    SELECT cjk_bigram(COALESCE(group_concat(t.name, ' '), ''))
      FROM asset_tags at JOIN tags t ON t.id = at.tag_id
     WHERE at.asset_id = old.asset_id
  ) WHERE asset_id = old.asset_id;
END;
CREATE TRIGGER trg_tags_au AFTER UPDATE OF name ON tags BEGIN
  UPDATE fts_content SET tag_names = (
    SELECT cjk_bigram(COALESCE(group_concat(t2.name, ' '), ''))
      FROM asset_tags at JOIN tags t2 ON t2.id = at.tag_id
     WHERE at.asset_id = fts_content.asset_id
  ) WHERE asset_id IN (SELECT asset_id FROM asset_tags WHERE tag_id = new.id);
END;

-- AI 打标批次
CREATE TABLE ai_batches (
  id         INTEGER PRIMARY KEY AUTOINCREMENT,
  status     TEXT NOT NULL DEFAULT 'pending',
  mode       TEXT NOT NULL,
  total      INTEGER NOT NULL DEFAULT 0,
  processed  INTEGER NOT NULL DEFAULT 0,
  confirmed  INTEGER NOT NULL DEFAULT 0,
  created_at INTEGER NOT NULL
);

-- AI 建议（确认才写 asset_tags）
CREATE TABLE ai_suggestions (
  id             INTEGER PRIMARY KEY AUTOINCREMENT,
  batch_id       INTEGER NOT NULL REFERENCES ai_batches(id) ON DELETE CASCADE,
  asset_id       INTEGER NOT NULL REFERENCES assets(id) ON DELETE CASCADE,
  suggested_tags TEXT NOT NULL,
  status         TEXT NOT NULL DEFAULT 'pending',
  confirmed_tags TEXT,
  created_at     INTEGER NOT NULL
);
CREATE INDEX idx_ai_sugg_batch ON ai_suggestions(batch_id);

-- 设置（键值对）
CREATE TABLE settings (
  key   TEXT PRIMARY KEY,
  value TEXT NOT NULL
);

-- 网盘账号绑定
CREATE TABLE cloud_accounts (
  id            INTEGER PRIMARY KEY AUTOINCREMENT,
  provider      TEXT NOT NULL,
  name          TEXT,
  access_token  TEXT,
  refresh_token TEXT,
  cookie        TEXT,
  expires_at    INTEGER,
  created_at    INTEGER NOT NULL
);

-- 导出任务
CREATE TABLE export_tasks (
  id         INTEGER PRIMARY KEY AUTOINCREMENT,
  target     TEXT NOT NULL,
  status     TEXT NOT NULL DEFAULT 'pending',
  total      INTEGER NOT NULL DEFAULT 0,
  done       INTEGER NOT NULL DEFAULT 0,
  dest_dir   TEXT,
  account_id INTEGER,
  share_url  TEXT,
  error      TEXT,
  created_at INTEGER NOT NULL
);
"#;

/// v2：EXIF 元信息列（PRD 5.5，打标工作台 2.0）
/// B37：逐列定义，配合 migrate_v2 容错（PRAGMA table_info 检查再 ALTER）
const SCHEMA_V2_COLUMNS: &[(&str, &str)] = &[
    ("camera", "TEXT"),
    ("lens", "TEXT"),
    ("iso", "INTEGER"),
    ("aperture", "REAL"),
    ("shutter", "TEXT"),
    ("focal", "REAL"),
];

/// B37：逐列检查再 ALTER，幂等可重入
/// SQLite ALTER TABLE ADD COLUMN 不支持 IF NOT EXISTS 语法，
/// 中途崩溃（部分列已加但 user_version 未提交）重启后重跑不会 panic。
mod facets;
mod legacy;
mod recent;

use facets::migrate_v22a;
pub use facets::{
    apply_v22b_constraints, create_tag_terms_table_for_test, create_terms_facet_defenses_for_test,
    rebuild_fts_triggers_for_gated_terms,
};
pub(crate) use legacy::*;
pub(crate) use recent::*;

pub fn migrate(conn: &Connection) -> AppResult<()> {
    let version: i64 = conn.query_row("PRAGMA user_version", [], |r| r.get(0))?;
    if version < 1 {
        // W0-8：V1 建库包事务。全裸 CREATE TABLE 非幂等，首装中途崩溃 → 重跑报
        // "table already exists" → 启动永久阻断。事务保证要么全建成功要么全无。
        // user_version 必须与 DDL 同事务提交；否则 commit 后、pragma 前崩溃会留下
        // version=0 但表已存在的半初始化库，重跑 V1 仍会被 "table already exists" 阻断。
        let tx = conn.unchecked_transaction()?;
        tx.execute_batch(SCHEMA_V1)?;
        tx.pragma_update(None, "user_version", 1)?;
        tx.commit()?;
    }
    if version < 2 {
        // B37：逐列容错 ALTER，幂等可重入
        migrate_v2(conn)?;
        conn.pragma_update(None, "user_version", 2)?;
    }
    if version < 3 {
        // 先完成重建再提交 user_version=3：中途崩溃重启能重跑（V3 天然幂等）
        conn.execute_batch(SCHEMA_V3)?;
        conn.pragma_update(None, "user_version", 3)?;
    }
    if version < 4 {
        conn.execute_batch(SCHEMA_V4)?;
        conn.pragma_update(None, "user_version", 4)?;
    }
    if version < 5 {
        migrate_v5(conn)?;
        conn.pragma_update(None, "user_version", 5)?;
    }
    if version < 6 {
        migrate_v6(conn)?;
        conn.pragma_update(None, "user_version", 6)?;
    }
    if version < 7 {
        migrate_v7(conn)?;
        conn.pragma_update(None, "user_version", 7)?;
    }
    if version < 8 {
        migrate_v8(conn)?;
        conn.pragma_update(None, "user_version", 8)?;
    }
    if version < 9 {
        conn.execute_batch(SCHEMA_V9)?;
        conn.pragma_update(None, "user_version", 9)?;
    }
    if version < 10 {
        // V10：旧 tagCategories（中文名机器协议）→ ai_facet_configs（稳定 facet_key）。
        // 设置在键值表存 JSON，这里读出来转换后写回；幂等（已转则不变）。
        super::settings::normalize_settings_persist(conn)?;
        conn.pragma_update(None, "user_version", 10)?;
    }
    if version < 11 {
        // V11：独立 color 分面补齐（新库/存量库都成立），幂等
        migrate_v11(conn)?;
        conn.pragma_update(None, "user_version", 11)?;
    }
    if version < 12 {
        // V12：媒体元数据结构化字段（只增列，不扫描/回填视频）
        migrate_v12(conn)?;
        conn.pragma_update(None, "user_version", 12)?;
    }
    if version < 13 {
        // V13：标签分面生命周期字段（applies_to + 状态放宽）
        migrate_v13(conn)?;
        conn.pragma_update(None, "user_version", 13)?;
    }
    if version < 14 {
        // V14：视频兼容代理缓存表（queued|running|ready|failed|canceled）
        migrate_v14(conn)?;
        conn.pragma_update(None, "user_version", 14)?;
    }
    if version < 15 {
        // V15：AI 连接档案 + 用途绑定（keyring 凭据迁移；§6.3/§7.3）
        migrate_v15(conn)?;
        conn.pragma_update(None, "user_version", 15)?;
    }
    if version < 16 {
        // FB2-08（§14.8）：颜色改为算法主色属性 + color 分面停用（AI 侧摘除）
        migrate_v16(conn)?;
        conn.pragma_update(None, "user_version", 16)?;
    }
    if version < 17 {
        // FB5-05（§7.2）：一句话描述列 + FTS 三列重建 + 触发器升级
        migrate_v17(conn)?;
        conn.pragma_update(None, "user_version", 17)?;
    }
    if version < 18 {
        // GPS 定位属性：latitude/longitude 列 + 索引（只增列，不回填；回填走 media_refill）
        migrate_v18(conn)?;
        conn.pragma_update(None, "user_version", 18)?;
    }
    if version < 19 {
        migrate_v19(conn)?;
        conn.pragma_update(None, "user_version", 19)?;
    }
    if version < 20 {
        // V20：分面合表（低风险段）。V21 FTS 触发器独立版本号，失败可单独延后。
        migrate_v20(conn)?;
        conn.pragma_update(None, "user_version", 20)?;
    }
    if version < 21 {
        // V21 = FTS 触发器（高风险）。独立版本号使其可单独延后。
        migrate_v21(conn)?;
        conn.pragma_update(None, "user_version", 21)?;
    }
    if version < 22 {
        // V22a（F1 无条件段）：能力列 + 环/深度触发器 + review_state + 溯源列。
        // V22b（F2 条件段，冲突跳过）也在 22 内，见 apply_tag_constraints。
        migrate_v22a(conn)?;
        conn.pragma_update(None, "user_version", 22)?;
    }
    // V23（C-1）：色板关系表 —— 无条件幂等段（CREATE IF NOT EXISTS），
    // 不推进 user_version（既有版本号不可改；存量库每次启动自愈补齐）。
    migrate_v23(conn)?;
    // V24（§6）：数值化分面 —— tag_facets num_* 五列 + asset_facet_numbers 载荷表
    // + ai_suggestion_items 数值两列。无条件幂等段（逐列容错 ALTER + IF NOT EXISTS），
    // 不推进 user_version（与 V23 同理；存量库每次启动自愈补齐）。
    migrate_v24(conn)?;
    // V25：在线连接限额字段。无版本幂等段，旧库启动时自动补齐。
    migrate_v25(conn)?;
    // V26：视频代理缓存指纹。无版本幂等追加；旧 ready 代理的 NULL 指纹会触发安全重建。
    migrate_v26_video_proxy_fingerprints(conn)?;
    // A3-02：为 Agent 增加独立 AI 用途绑定。历史用途绑定原样保留，Agent 不继承旧 active profile。
    migrate_agent_usage_binding(conn)?;
    // A3-02：每次保存连接都更换不可预测的配置修订，覆盖端点/模型/凭据轮换。
    migrate_agent_connection_revision(conn)?;
    // WF-2：为 Agent 模型补充真实窗口/自适应输出预算/推理能力列（幂等追加，不改旧行默认行为）。
    migrate_agent_model_budget_columns(conn)?;
    // V27: append-only protection records; paths remain unverified until service checks.
    super::libraries::migrate_structure(conn)?;
    // A1-03: append-only authorization state. Handles are opaque and never
    // become authority without the subject/generation checks in services.
    super::authorization::migrate_structure(conn)?;
    // A1-04: append-only plans, approvals, and operations. Prepared plans are
    // distinct from execution; approval consumption is enforced in services.
    super::plans::migrate_structure(conn)?;
    // A1-05: operation steps/items/receipts and recovery summaries.
    super::operations::migrate_structure(conn)?;
    // A1-06: append-only conversation index, drafts, attachments, and links.
    // The Pi transcript remains the single source of conversational context.
    super::conversations::migrate_structure(conn)?;
    // A2-01: import preparation plans bind candidates, fingerprints and rename
    // previews. Preparing never copies files or writes asset rows.
    super::import_plans::migrate_structure(conn)?;
    super::import_execution::migrate_structure(conn)?;
    // A2-03: recoverable manual dispositions for unverified historical assets.
    super::legacy_assets::migrate_structure(conn)?;
    // A2-04: approved tagging batch identity, provenance and persistent budget.
    super::tagging::migrate_structure(conn)?;
    // A3-03: agent selection snapshots referenced by Pi/MCP tools. References are
    // opaque and re-checked against principal, library epoch and expiry on use.
    super::selections::migrate_structure(conn)?;
    // A4-01: per-file export outcomes. A single task counter cannot say which
    // files failed and why, so retry guidance and the completion summary read
    // this table instead of inferring from export_tasks.done.
    super::export_items::migrate_structure(conn)?;
    // A4-02: per-file relocation intents. A move touches the file system before
    // the row can be updated, so intent and post-move evidence must survive a
    // crash for the reconciliation pass to find a unique true location.
    super::move_journal::migrate_structure(conn)?;
    // A4-02: collections are directories inside the managed root. The reference
    // is derived from (library, epoch, relative path) so an old-root reference
    // goes stale instead of resolving to a different folder.
    super::collections::migrate_structure(conn)?;
    // A4-04: per-file permanent deletion evidence. Deleting bytes cannot be
    // rolled back by a SQL transaction, so both the trusted-GUI trash empty and
    // the scheduled expiry sweep record intent before the file goes away and
    // the outcome after, which is what lets a crash be told apart from a lie.
    super::deletion_journal::migrate_structure(conn)?;
    // A4-05: whole-library migration journal. A move crosses the file system and
    // the locator row, which one transaction cannot cover, so each persistent
    // phase is recorded and a crash at any point resumes instead of half-moving.
    super::library_migration::migrate_structure(conn)?;
    // A4-07: personal workflow templates. Versions are append-only so editing can
    // never rewrite the snapshot a running task already instantiated.
    super::workflows::migrate_structure(conn)?;
    // A5-01: external MCP pairing records. A pairing carries scope and
    // revocation only; the handshake token is derived from a key that lives in
    // the running host's memory, so there is no secret to store here.
    super::mcp_pairings::migrate_structure(conn)?;
    // 产品默认修正：用途和可用性/技术特征需要人工判断，不再进入 AI 提示词。
    migrate_manual_only_system_facets(conn)?;
    // 风格/氛围无法由 AI 稳定判断，且历史结果几乎全是「未知」；彻底下线该系统分面。
    migrate_remove_style_facet(conn)?;
    // 用途/技术特征不再是产品预置分类；空默认行移除，有历史数据或自定义配置则保留为用户分类。
    migrate_remove_legacy_manual_system_facets(conn)?;
    Ok(())
}

/// V24（§6.3）：数值化分面。幂等：
/// ① tag_facets 追加五列（num_min/num_max/num_unit/num_decimals/num_step）—— 逐列探测再 ALTER；
/// ② asset_facet_numbers 载荷表（PK (asset_id, facet_key)，覆盖索引）；
/// ③ ai_suggestion_items 追加 item_kind/num_value 两列。
/// facet_kind 只做应用层校验，不加 DB CHECK（§10 决策 6：重建表不值得）。
#[cfg(test)]
mod tests;
