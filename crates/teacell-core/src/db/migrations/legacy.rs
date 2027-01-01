use super::*;

pub(crate) fn migrate_v2(conn: &Connection) -> AppResult<()> {
    let existing: std::collections::HashSet<String> = {
        let mut stmt = conn.prepare("PRAGMA table_info(assets)")?;
        let rows = stmt.query_map([], |r| r.get::<_, String>(1))?; // col 1 = name
        rows.filter_map(|r| r.ok()).collect()
    };
    for (col, ty) in SCHEMA_V2_COLUMNS {
        if !existing.contains(*col) {
            conn.execute(&format!("ALTER TABLE assets ADD COLUMN {col} {ty}"), [])?;
        }
    }
    Ok(())
}

/// v3：BUG-B 写入侧根治（cjk_bigram 在 CJK↔非CJK 边界插空格）+ BUG-D 写入侧加固
/// （tag 触发器 group_concat 加 ORDER BY t.sort_order, t.id）。
/// 旧 cjk_bigram 产物不可逆，必须 DELETE fts_content 后回源重算 + FTS rebuild。
/// 幂等可重入：先完成重建（DROP 触发器→回源重算→rebuild）再 set user_version=3；
/// 中途崩溃（user_version 未提交）重启后重跑无副作用——DELETE+回源重算+rebuild 天然幂等，
/// 且 'rebuild' 会先清空 assets_fts 索引再从 fts_content 重灌，确保与任意前序状态一致。
pub(crate) const SCHEMA_V3: &str = r#"
-- ① 重建 3 个 tag 触发器（group_concat 固定顺序，与 assets.rs fill_tags 展示排序一致）
DROP TRIGGER IF EXISTS trg_at_ai;
DROP TRIGGER IF EXISTS trg_at_ad;
DROP TRIGGER IF EXISTS trg_tags_au;

CREATE TRIGGER trg_at_ai AFTER INSERT ON asset_tags BEGIN
  UPDATE fts_content SET tag_names = (
    SELECT cjk_bigram(COALESCE(group_concat(x.name, ' '), ''))
      FROM (SELECT t.name FROM asset_tags at JOIN tags t ON t.id = at.tag_id
             WHERE at.asset_id = new.asset_id
             ORDER BY t.sort_order, t.id) x
  ) WHERE asset_id = new.asset_id;
END;
CREATE TRIGGER trg_at_ad AFTER DELETE ON asset_tags BEGIN
  UPDATE fts_content SET tag_names = (
    SELECT cjk_bigram(COALESCE(group_concat(x.name, ' '), ''))
      FROM (SELECT t.name FROM asset_tags at JOIN tags t ON t.id = at.tag_id
             WHERE at.asset_id = old.asset_id
             ORDER BY t.sort_order, t.id) x
  ) WHERE asset_id = old.asset_id;
END;
CREATE TRIGGER trg_tags_au AFTER UPDATE OF name ON tags BEGIN
  UPDATE fts_content SET tag_names = (
    SELECT cjk_bigram(COALESCE(group_concat(x.name, ' '), ''))
      FROM (SELECT t.name FROM asset_tags at JOIN tags t ON t.id = at.tag_id
             WHERE at.asset_id = fts_content.asset_id
             ORDER BY t.sort_order, t.id) x
  ) WHERE asset_id IN (SELECT asset_id FROM asset_tags WHERE tag_id = new.id);
END;

-- ② 从源表全量回源重算 fts_content（旧 cjk_bigram 产物不可逆，必须 DELETE 后回源重算）
DELETE FROM fts_content;
INSERT INTO fts_content(asset_id, file_name, tag_names)
  SELECT a.id,
         cjk_bigram(a.file_name),
         (SELECT cjk_bigram(COALESCE(group_concat(x.name, ' '), ''))
            FROM (SELECT t.name FROM asset_tags at JOIN tags t ON t.id = at.tag_id
                   WHERE at.asset_id = a.id
                   ORDER BY t.sort_order, t.id) x)
  FROM assets a;

-- ③ 重建外部内容表 FTS 索引（确保 assets_fts 与 fts_content 完全一致）
INSERT INTO assets_fts(assets_fts) VALUES('rebuild');
"#;

/// v4：M3-02 去重扫描索引（hash GROUP BY 走索引，3 万素材红线）
pub(crate) const SCHEMA_V4: &str = r#"
CREATE INDEX IF NOT EXISTS idx_assets_hash ON assets(hash);
"#;

/// v5：S3 包——排序索引（R-21）+ 回收站 deleted_at（R-22）+ 打标流水 tag_ops（R-25）
pub(crate) const SCHEMA_V5: &str = r#"
CREATE INDEX IF NOT EXISTS idx_assets_taken_at ON assets(taken_at);
CREATE INDEX IF NOT EXISTS idx_assets_size     ON assets(file_size);
CREATE INDEX IF NOT EXISTS idx_assets_deleted  ON assets(deleted_at);

-- 打标操作流水（R-25）：确认/摘标签写入，撤销按 batch_id 反向操作
CREATE TABLE IF NOT EXISTS tag_ops (
  id         INTEGER PRIMARY KEY AUTOINCREMENT,
  asset_id   INTEGER NOT NULL REFERENCES assets(id) ON DELETE CASCADE,
  tag_id     INTEGER NOT NULL REFERENCES tags(id)  ON DELETE CASCADE,
  op         TEXT    NOT NULL,             -- add | remove
  actor      TEXT    NOT NULL,             -- manual | ai_cloud | ai_local
  batch_id   INTEGER,                      -- AI 批次 id（手工操作为 NULL）
  created_at INTEGER NOT NULL
);
CREATE INDEX IF NOT EXISTS idx_tag_ops_batch   ON tag_ops(batch_id);
CREATE INDEX IF NOT EXISTS idx_tag_ops_created ON tag_ops(created_at);
"#;

/// B37 同款容错：检查表是否已有某列（SQLite ALTER ADD COLUMN 不支持 IF NOT EXISTS，
/// 逐列检查再 ALTER，幂等可重入——中途崩溃重启重跑不会 panic）
pub(crate) fn has_column(conn: &Connection, table: &str, column: &str) -> AppResult<bool> {
    let mut stmt = conn.prepare(&format!("PRAGMA table_info({table})"))?;
    let rows = stmt.query_map([], |r| r.get::<_, String>(1))?;
    let mut names = rows.filter_map(|r| r.ok());
    Ok(names.any(|name| name == column))
}

/// B37 同款容错：先查列再 ALTER（deleted_at；SQLite ALTER 不支持 IF NOT EXISTS）
pub(crate) fn migrate_v5(conn: &Connection) -> AppResult<()> {
    if !has_column(conn, "assets", "deleted_at")? {
        conn.execute("ALTER TABLE assets ADD COLUMN deleted_at INTEGER", [])?;
    }
    conn.execute_batch(SCHEMA_V5)?;
    Ok(())
}

/// v6：本地打标错误详情——ai_suggestions 增加 last_error（单条失败原因落库供前端展示）
pub(crate) fn migrate_v6(conn: &Connection) -> AppResult<()> {
    if !has_column(conn, "ai_suggestions", "last_error")? {
        conn.execute("ALTER TABLE ai_suggestions ADD COLUMN last_error TEXT", [])?;
    }
    Ok(())
}

/// v7：P1-04 导出任务软提示——export_tasks 增加 warning 列（status=done 时的注意事项）
pub(crate) fn migrate_v7(conn: &Connection) -> AppResult<()> {
    if !has_column(conn, "export_tasks", "warning")? {
        conn.execute("ALTER TABLE export_tasks ADD COLUMN warning TEXT", [])?;
    }
    Ok(())
}

/// v8：标签系统地基——稳定分面、规范标签、别名、AI 候选明细与关联确认元数据。
/// 迁移仅增列/增表，保留现有 tag id 和 asset_tags 关联；所有步骤均可重入。
pub(crate) const SCHEMA_V8: &str = r#"
CREATE TABLE IF NOT EXISTS tag_facets (
  key            TEXT PRIMARY KEY,
  display_name   TEXT NOT NULL,
  description    TEXT NOT NULL DEFAULT '',
  selection_mode TEXT NOT NULL DEFAULT 'multi',
  max_items      INTEGER,
  sort_order     INTEGER NOT NULL DEFAULT 0,
  is_system      INTEGER NOT NULL DEFAULT 1,
  status         TEXT NOT NULL DEFAULT 'active',
  created_at     INTEGER NOT NULL,
  updated_at     INTEGER NOT NULL,
  CHECK(selection_mode IN ('single', 'multi')),
  CHECK(status IN ('active', 'deprecated'))
);

CREATE TABLE IF NOT EXISTS tag_aliases (
  id               INTEGER PRIMARY KEY AUTOINCREMENT,
  tag_id           INTEGER NOT NULL REFERENCES tags(id) ON DELETE CASCADE,
  alias            TEXT NOT NULL,
  normalized_alias TEXT NOT NULL,
  locale           TEXT NOT NULL DEFAULT '',
  alias_type       TEXT NOT NULL DEFAULT 'synonym',
  is_searchable    INTEGER NOT NULL DEFAULT 1,
  created_at       INTEGER NOT NULL,
  UNIQUE(tag_id, normalized_alias, locale),
  CHECK(alias_type IN ('synonym', 'old_name', 'translation', 'typo'))
);
CREATE INDEX IF NOT EXISTS idx_tag_aliases_lookup
  ON tag_aliases(normalized_alias, locale);

CREATE TABLE IF NOT EXISTS ai_suggestion_items (
  id              INTEGER PRIMARY KEY AUTOINCREMENT,
  suggestion_id   INTEGER NOT NULL REFERENCES ai_suggestions(id) ON DELETE CASCADE,
  facet_key       TEXT NOT NULL,
  raw_name        TEXT NOT NULL,
  normalized_name TEXT NOT NULL,
  tag_id          INTEGER REFERENCES tags(id) ON DELETE SET NULL,
  confidence      REAL,
  decision        TEXT NOT NULL DEFAULT 'pending',
  decision_reason TEXT,
  created_at      INTEGER NOT NULL,
  CHECK(confidence IS NULL OR (confidence >= 0 AND confidence <= 1)),
  CHECK(decision IN ('pending', 'accepted', 'modified', 'rejected'))
);
CREATE INDEX IF NOT EXISTS idx_ai_suggestion_items_suggestion
  ON ai_suggestion_items(suggestion_id);
CREATE INDEX IF NOT EXISTS idx_ai_suggestion_items_tag
  ON ai_suggestion_items(tag_id);

CREATE INDEX IF NOT EXISTS idx_tags_facet_status
  ON tags(facet_key, status, sort_order, id);
CREATE INDEX IF NOT EXISTS idx_tags_normalized
  ON tags(facet_key, normalized_name);
CREATE INDEX IF NOT EXISTS idx_asset_tags_confirmation
  ON asset_tags(confirmation, tag_id, asset_id);
"#;

pub(crate) fn add_column_if_missing(
    conn: &Connection,
    table: &str,
    column: &str,
    definition: &str,
) -> AppResult<()> {
    if !has_column(conn, table, column)? {
        conn.execute(
            &format!("ALTER TABLE {table} ADD COLUMN {column} {definition}"),
            [],
        )?;
    }
    Ok(())
}

pub(crate) fn migrate_v8(conn: &Connection) -> AppResult<()> {
    add_column_if_missing(conn, "tags", "canonical_name", "TEXT")?;
    add_column_if_missing(conn, "tags", "normalized_name", "TEXT")?;
    add_column_if_missing(conn, "tags", "facet_key", "TEXT NOT NULL DEFAULT 'custom'")?;
    add_column_if_missing(conn, "tags", "status", "TEXT NOT NULL DEFAULT 'active'")?;
    add_column_if_missing(conn, "tags", "is_system", "INTEGER NOT NULL DEFAULT 0")?;
    add_column_if_missing(conn, "tags", "description", "TEXT NOT NULL DEFAULT ''")?;

    add_column_if_missing(conn, "asset_tags", "confidence", "REAL")?;
    add_column_if_missing(
        conn,
        "asset_tags",
        "confirmation",
        "TEXT NOT NULL DEFAULT 'confirmed'",
    )?;
    add_column_if_missing(conn, "asset_tags", "confirmed_at", "INTEGER")?;
    add_column_if_missing(conn, "asset_tags", "confirmed_by", "TEXT")?;
    add_column_if_missing(conn, "asset_tags", "source_batch_id", "INTEGER")?;

    conn.execute_batch(SCHEMA_V8)?;
    crate::db::tag_facets::seed_system_facets(conn)?;

    conn.execute(
        "UPDATE tags SET canonical_name = name WHERE canonical_name IS NULL OR canonical_name = ''",
        [],
    )?;
    conn.execute(
        "UPDATE tags SET normalized_name = lower(trim(name)) WHERE normalized_name IS NULL OR normalized_name = ''",
        [],
    )?;
    conn.execute(
        "UPDATE asset_tags SET confirmed_by = 'migration', confirmed_at = created_at
          WHERE confirmed_by IS NULL",
        [],
    )?;

    // 旧分类根节点映射到稳定分面；未知根节点及其后代保留为 custom。
    const ROOT_MAPPINGS: &[(&str, &str)] = &[
        ("主体", "subject"),
        ("物体", "subject"),
        ("场景", "scene"),
        ("用途", "purpose"),
        ("风格", "style"),
        ("色彩风格", "style"),
        ("氛围情绪", "style"),
        ("色彩", "color"),
        ("构图视角", "composition"),
        ("构图/视角", "composition"),
        ("光线", "lighting"),
        ("光线/时间", "lighting"),
        ("人物", "people"),
        ("人物属性", "people"),
        ("技术", "technical"),
        ("可用性/技术特征", "technical"),
    ];
    for (root_name, facet_key) in ROOT_MAPPINGS {
        conn.execute(
            "WITH RECURSIVE sub(id) AS (
               SELECT id FROM tags WHERE parent_id IS NULL AND name = ?1
               UNION ALL SELECT t.id FROM tags t JOIN sub s ON t.parent_id = s.id
             )
             UPDATE tags SET facet_key = ?2,
                    is_system = CASE WHEN parent_id IS NULL THEN 1 ELSE is_system END
              WHERE id IN (SELECT id FROM sub)",
            rusqlite::params![root_name, facet_key],
        )?;
    }

    // FTS 文档包含规范标签名和可搜索别名；别名变化也会刷新相关素材。
    conn.execute_batch(
        r#"
DROP TRIGGER IF EXISTS trg_at_ai;
DROP TRIGGER IF EXISTS trg_at_ad;
DROP TRIGGER IF EXISTS trg_tags_au;
DROP TRIGGER IF EXISTS trg_tag_alias_ai;
DROP TRIGGER IF EXISTS trg_tag_alias_au;
DROP TRIGGER IF EXISTS trg_tag_alias_ad;

CREATE TRIGGER trg_at_ai AFTER INSERT ON asset_tags BEGIN
  UPDATE fts_content SET tag_names = (
    SELECT cjk_bigram(COALESCE(group_concat(x.term, ' '), '')) FROM (
      SELECT t.name AS term, t.sort_order AS ord, t.id AS tid, 0 AS kind
        FROM asset_tags at JOIN tags t ON t.id = at.tag_id
       WHERE at.asset_id = new.asset_id AND t.status = 'active'
      UNION ALL
      SELECT ta.alias AS term, t.sort_order AS ord, t.id AS tid, 1 AS kind
        FROM asset_tags at JOIN tags t ON t.id = at.tag_id
        JOIN tag_aliases ta ON ta.tag_id = t.id AND ta.is_searchable = 1
       WHERE at.asset_id = new.asset_id AND t.status = 'active'
      ORDER BY ord, tid, kind, term
    ) x
  ) WHERE asset_id = new.asset_id;
END;
CREATE TRIGGER trg_at_ad AFTER DELETE ON asset_tags BEGIN
  UPDATE fts_content SET tag_names = (
    SELECT cjk_bigram(COALESCE(group_concat(x.term, ' '), '')) FROM (
      SELECT t.name AS term, t.sort_order AS ord, t.id AS tid, 0 AS kind
        FROM asset_tags at JOIN tags t ON t.id = at.tag_id
       WHERE at.asset_id = old.asset_id AND t.status = 'active'
      UNION ALL
      SELECT ta.alias AS term, t.sort_order AS ord, t.id AS tid, 1 AS kind
        FROM asset_tags at JOIN tags t ON t.id = at.tag_id
        JOIN tag_aliases ta ON ta.tag_id = t.id AND ta.is_searchable = 1
       WHERE at.asset_id = old.asset_id AND t.status = 'active'
      ORDER BY ord, tid, kind, term
    ) x
  ) WHERE asset_id = old.asset_id;
END;
CREATE TRIGGER trg_tags_au AFTER UPDATE OF name, status ON tags BEGIN
  UPDATE fts_content SET tag_names = (
    SELECT cjk_bigram(COALESCE(group_concat(x.term, ' '), '')) FROM (
      SELECT t.name AS term, t.sort_order AS ord, t.id AS tid, 0 AS kind
        FROM asset_tags at JOIN tags t ON t.id = at.tag_id
       WHERE at.asset_id = fts_content.asset_id AND t.status = 'active'
      UNION ALL
      SELECT ta.alias AS term, t.sort_order AS ord, t.id AS tid, 1 AS kind
        FROM asset_tags at JOIN tags t ON t.id = at.tag_id
        JOIN tag_aliases ta ON ta.tag_id = t.id AND ta.is_searchable = 1
       WHERE at.asset_id = fts_content.asset_id AND t.status = 'active'
      ORDER BY ord, tid, kind, term
    ) x
  ) WHERE asset_id IN (SELECT asset_id FROM asset_tags WHERE tag_id = new.id);
END;
CREATE TRIGGER trg_tag_alias_ai AFTER INSERT ON tag_aliases BEGIN
  UPDATE fts_content SET tag_names = (
    SELECT cjk_bigram(COALESCE(group_concat(x.term, ' '), '')) FROM (
      SELECT t.name AS term, t.sort_order AS ord, t.id AS tid, 0 AS kind
        FROM asset_tags at JOIN tags t ON t.id = at.tag_id
       WHERE at.asset_id = fts_content.asset_id AND t.status = 'active'
      UNION ALL
      SELECT ta.alias AS term, t.sort_order AS ord, t.id AS tid, 1 AS kind
        FROM asset_tags at JOIN tags t ON t.id = at.tag_id
        JOIN tag_aliases ta ON ta.tag_id = t.id AND ta.is_searchable = 1
       WHERE at.asset_id = fts_content.asset_id AND t.status = 'active'
      ORDER BY ord, tid, kind, term
    ) x
  ) WHERE asset_id IN (SELECT asset_id FROM asset_tags WHERE tag_id = new.tag_id);
END;
CREATE TRIGGER trg_tag_alias_au AFTER UPDATE ON tag_aliases BEGIN
  UPDATE fts_content SET tag_names = (
    SELECT cjk_bigram(COALESCE(group_concat(x.term, ' '), '')) FROM (
      SELECT t.name AS term, t.sort_order AS ord, t.id AS tid, 0 AS kind
        FROM asset_tags at JOIN tags t ON t.id = at.tag_id
       WHERE at.asset_id = fts_content.asset_id AND t.status = 'active'
      UNION ALL
      SELECT ta.alias AS term, t.sort_order AS ord, t.id AS tid, 1 AS kind
        FROM asset_tags at JOIN tags t ON t.id = at.tag_id
        JOIN tag_aliases ta ON ta.tag_id = t.id AND ta.is_searchable = 1
       WHERE at.asset_id = fts_content.asset_id AND t.status = 'active'
      ORDER BY ord, tid, kind, term
    ) x
  ) WHERE asset_id IN (SELECT asset_id FROM asset_tags WHERE tag_id IN (old.tag_id, new.tag_id));
END;
CREATE TRIGGER trg_tag_alias_ad AFTER DELETE ON tag_aliases BEGIN
  UPDATE fts_content SET tag_names = (
    SELECT cjk_bigram(COALESCE(group_concat(x.term, ' '), '')) FROM (
      SELECT t.name AS term, t.sort_order AS ord, t.id AS tid, 0 AS kind
        FROM asset_tags at JOIN tags t ON t.id = at.tag_id
       WHERE at.asset_id = fts_content.asset_id AND t.status = 'active'
      UNION ALL
      SELECT ta.alias AS term, t.sort_order AS ord, t.id AS tid, 1 AS kind
        FROM asset_tags at JOIN tags t ON t.id = at.tag_id
        JOIN tag_aliases ta ON ta.tag_id = t.id AND ta.is_searchable = 1
       WHERE at.asset_id = fts_content.asset_id AND t.status = 'active'
      ORDER BY ord, tid, kind, term
    ) x
  ) WHERE asset_id IN (SELECT asset_id FROM asset_tags WHERE tag_id = old.tag_id);
END;

UPDATE fts_content SET tag_names = (
  SELECT cjk_bigram(COALESCE(group_concat(x.term, ' '), '')) FROM (
    SELECT t.name AS term, t.sort_order AS ord, t.id AS tid, 0 AS kind
      FROM asset_tags at JOIN tags t ON t.id = at.tag_id
     WHERE at.asset_id = fts_content.asset_id AND t.status = 'active'
    UNION ALL
    SELECT ta.alias AS term, t.sort_order AS ord, t.id AS tid, 1 AS kind
      FROM asset_tags at JOIN tags t ON t.id = at.tag_id
      JOIN tag_aliases ta ON ta.tag_id = t.id AND ta.is_searchable = 1
     WHERE at.asset_id = fts_content.asset_id AND t.status = 'active'
    ORDER BY ord, tid, kind, term
  ) x
);
INSERT INTO assets_fts(assets_fts) VALUES('rebuild');
"#,
    )?;
    Ok(())
}

/// v9：超级搜索查询索引（P1A）。只加索引，不改业务行数。
/// 评审 §三.3 取舍：只加 taken_at / camera / file_size / (width,height) 四个；
/// file_ext 基数极低不做；lens / duration_ms 等真出现慢查询再说；aspect_ratio 为派生表达式暂无索引承诺。
pub(crate) const SCHEMA_V9: &str = r#"
CREATE INDEX IF NOT EXISTS idx_assets_taken_at ON assets(taken_at);
CREATE INDEX IF NOT EXISTS idx_assets_camera   ON assets(camera);
CREATE INDEX IF NOT EXISTS idx_assets_file_size ON assets(file_size);
CREATE INDEX IF NOT EXISTS idx_assets_width_height ON assets(width, height);
"#;

/// v10：tagCategories（中文名机器协议）→ ai_facet_configs（稳定 facet_key）已在上方 migrate() 处理。
/// v11：独立 color 分面补齐（指导书 C-3/C-5）。
/// 老库 V8 已建 tag_facets，但默认 AI 配置曾把「色彩风格」归 style 而缺少独立 color；
/// 新库由 default_tag_categories 覆盖（含「色彩」→color）。本迁移幂等：
///  ① INSERT OR IGNORE 补齐 color tag_facets 行；
///  ② 若 ai_facet_configs 缺 color 配置则补默认（不覆盖用户已有 style hint/配置内容）。
pub(crate) fn migrate_v11(conn: &Connection) -> AppResult<()> {
    let now = chrono::Utc::now().timestamp_millis();
    conn.execute(
        "INSERT OR IGNORE INTO tag_facets
         (key, display_name, description, selection_mode, max_items, sort_order, is_system, status, created_at, updated_at)
         VALUES ('color', '色彩', '主色、色调与色彩关系', 'multi', 3, 50, 1, 'active', ?1, ?1)",
        rusqlite::params![now],
    )?;
    crate::db::settings::ensure_color_facet_config(conn)?;
    Ok(())
}

/// v12：媒体元数据结构化字段 + 原始 JSON + 扫描状态（指导书 §7.4/§13.1）。
/// 只新增列，不改业务行；不在此迁移中扫描/回填视频（回填由可取消后台任务负责）。
/// 逐列 ALTER，幂等可重入（中途崩溃重启重跑不 panic）。
pub(crate) const V12_COLUMNS: &[(&str, &str)] = &[
    ("media_kind", "TEXT"), // image | video | unknown（后端探测事实源）
    ("container_format", "TEXT"),
    ("video_profile", "TEXT"),
    ("pixel_format", "TEXT"),
    ("bit_depth", "INTEGER"),
    ("frame_rate", "REAL"), // 简化：平均帧率小数；分子/分母原始值见 media_metadata_json
    ("video_bit_rate", "INTEGER"),
    ("color_range", "TEXT"),
    ("color_space", "TEXT"),
    ("color_transfer", "TEXT"),
    ("color_primaries", "TEXT"),
    ("audio_sample_rate", "INTEGER"),
    ("audio_channels", "INTEGER"),
    ("audio_layout", "TEXT"),
    ("rotation", "INTEGER"),
    ("media_metadata_json", "TEXT"),    // 原始 ffprobe JSON 留底
    ("metadata_version", "INTEGER"),    // 探测协议版本
    ("metadata_scanned_at", "INTEGER"), // 最近一次探测时间（ms）
    ("metadata_error", "TEXT"),         // 探测失败原因；NULL 表示未探测/成功
];

pub(crate) fn migrate_v12(conn: &Connection) -> AppResult<()> {
    for (col, ty) in V12_COLUMNS {
        add_column_if_missing(conn, "assets", col, ty)?;
    }
    Ok(())
}

/// v13：标签分面生命周期能力（指导书 §12.2/§13.1 仅补真实缺失能力）。
/// ① 给 tag_facets 增加 `applies_to`（all|image|video，默认 all）；
/// ② 状态拓宽为 active|inactive|deprecated（原 CHECK 只有 active|deprecated）。
/// SQLite 无法 ALTER CHECK，需重建表；无任何表以 FK 引用 tag_facets（tags.facet_key 只是普通 TEXT 列），
/// 重建安全。幂等：仅当缺 applies_to 列时执行。
pub(crate) const V13_FACETS: &str = r#"
CREATE TABLE tag_facets_new (
  key            TEXT PRIMARY KEY,
  display_name   TEXT NOT NULL,
  description    TEXT NOT NULL DEFAULT '',
  selection_mode TEXT NOT NULL DEFAULT 'multi',
  max_items      INTEGER,
  sort_order     INTEGER NOT NULL DEFAULT 0,
  is_system      INTEGER NOT NULL DEFAULT 1,
  status         TEXT NOT NULL DEFAULT 'active',
  applies_to     TEXT NOT NULL DEFAULT 'all',
  created_at     INTEGER NOT NULL,
  updated_at     INTEGER NOT NULL,
  CHECK(selection_mode IN ('single', 'multi')),
  CHECK(status IN ('active', 'inactive', 'deprecated')),
  CHECK(applies_to IN ('all', 'image', 'video'))
);
INSERT INTO tag_facets_new
  (key, display_name, description, selection_mode, max_items, sort_order, is_system, status, applies_to, created_at, updated_at)
SELECT key, display_name, description, selection_mode, max_items, sort_order, is_system,
       CASE WHEN status = 'deprecated' THEN 'inactive' ELSE status END,
       'all', created_at, updated_at
  FROM tag_facets;
DROP TABLE tag_facets;
ALTER TABLE tag_facets_new RENAME TO tag_facets;
"#;

pub(crate) fn migrate_v13(conn: &Connection) -> AppResult<()> {
    if !has_column(conn, "tag_facets", "applies_to")? {
        conn.execute_batch(V13_FACETS)?;
    }
    Ok(())
}

/// v14：视频兼容代理缓存（指导书 §8.3）。记录按素材 + 变体生成/查询状态，不替换原文件。
/// 状态机：queued|running|ready|failed|canceled。代理失败原因可展示；清理缓存不影响原文件。
pub(crate) const V14: &str = r#"
CREATE TABLE IF NOT EXISTS video_proxies (
  asset_id   INTEGER NOT NULL REFERENCES assets(id) ON DELETE CASCADE,
  variant    TEXT    NOT NULL DEFAULT 'h264_mp4',
  status     TEXT    NOT NULL DEFAULT 'queued',
  path       TEXT,
  error      TEXT,
  created_at INTEGER NOT NULL,
  updated_at INTEGER NOT NULL,
  PRIMARY KEY (asset_id, variant),
  CHECK(status IN ('queued', 'running', 'ready', 'failed', 'canceled'))
);
CREATE INDEX IF NOT EXISTS idx_video_proxies_asset ON video_proxies(asset_id);
"#;

pub(crate) fn migrate_v14(conn: &Connection) -> AppResult<()> {
    conn.execute_batch(V14)?;
    Ok(())
}

/// v15：AI 连接档案 + 用途绑定（指导书 §6.3/§7.3）。
///  - 创建 ai_connections / ai_usage_bindings；
///  - 迁移旧 settings.app_settings 的每个 profile 到连接表；
///  - 按 kind 映射 deployment（local→local，其他→cloud）；
///  - 按 apiMode 映射 protocol（openai→openai_chat，anthropic→anthropic_messages，缺失→openai_chat + warning）；
///  - API Key 写入系统凭据（keyring），成功后 api_key_ref = connection_id；
///    写入失败则保留旧 JSON 里的明文 key，并返回迁移 warning（不丢 key）；
///  - 旧 active_profile 同时绑定到 super_search 和 tagging，用户可在 UI 分别修改；
///  - 幂等：以 ai_connections 表非空 / user_version 提交为准，重复执行无副作用。
pub(crate) const V15_SCHEMA: &str = r#"
CREATE TABLE IF NOT EXISTS ai_connections (
  id TEXT PRIMARY KEY,
  name TEXT NOT NULL,
  deployment TEXT NOT NULL CHECK (deployment IN ('cloud','local')),
  protocol TEXT NOT NULL CHECK (protocol IN ('openai_chat','anthropic_messages')),
  base_url TEXT NOT NULL,
  model TEXT NOT NULL,
  api_key_ref TEXT,
  enabled INTEGER NOT NULL DEFAULT 1,
  created_at INTEGER NOT NULL,
  updated_at INTEGER NOT NULL
);

CREATE TABLE IF NOT EXISTS ai_usage_bindings (
  usage TEXT PRIMARY KEY CHECK (usage IN ('super_search','tagging')),
  connection_id TEXT NOT NULL REFERENCES ai_connections(id),
  updated_at INTEGER NOT NULL
);
"#;

/// §6.4 apiMode → protocol 固定映射（缺失/未知 → openai_chat + warning）。
pub(crate) fn map_protocol(api_mode: &str) -> &'static str {
    match api_mode {
        "anthropic" => "anthropic_messages",
        _ => "openai_chat",
    }
}

pub(crate) fn migrate_v15(conn: &Connection) -> AppResult<()> {
    conn.execute_batch(V15_SCHEMA)?;
    // 幂等：已有连接档案（
    let count: i64 = conn.query_row("SELECT COUNT(*) FROM ai_connections", [], |r| r.get(0))?;
    if count > 0 {
        return Ok(());
    }

    // 读取旧 settings（app_settings），迁入连接表
    let raw: Option<String> = conn
        .query_row(
            "SELECT value FROM settings WHERE key = 'app_settings'",
            [],
            |r| r.get(0),
        )
        .ok();
    let Some(raw) = raw else {
        return Ok(());
    };
    let s: serde_json::Value = match serde_json::from_str(&raw) {
        Ok(v) => v,
        Err(e) => {
            tracing::warn!("v15 迁移：settings JSON 解析失败，跳过连接迁移: {e}");
            return Ok(());
        }
    };
    let ai = s.get("ai").cloned().unwrap_or_default();
    let profiles = ai
        .get("profiles")
        .and_then(|p| p.as_array())
        .cloned()
        .unwrap_or_default();
    let active_id = ai
        .get("activeProfile")
        .and_then(|v| v.as_str())
        .unwrap_or("")
        .to_string();
    let now = chrono::Utc::now().timestamp_millis();

    for p in &profiles {
        let id = p
            .get("id")
            .and_then(|v| v.as_str())
            .unwrap_or("")
            .to_string();
        if id.is_empty() {
            tracing::warn!("v15 迁移：跳过无 id 的 profile");
            continue;
        }
        let name = p
            .get("name")
            .and_then(|v| v.as_str())
            .unwrap_or("未命名")
            .to_string();
        let kind = p.get("kind").and_then(|v| v.as_str()).unwrap_or("");
        let deployment = if kind == "local" { "local" } else { "cloud" };
        let api_mode = p.get("apiMode").and_then(|v| v.as_str()).unwrap_or("");
        let protocol = map_protocol(api_mode);
        if api_mode.is_empty() || (api_mode != "openai" && api_mode != "anthropic") {
            tracing::warn!(
                "v15 迁移：profile {name}({id}) 的 apiMode 缺失/未知({api_mode:?})，按 openai_chat 处理"
            );
        }
        let base_url = p
            .get("baseUrl")
            .and_then(|v| v.as_str())
            .unwrap_or("")
            .to_string();
        let model = p
            .get("model")
            .and_then(|v| v.as_str())
            .unwrap_or("")
            .to_string();
        let api_key = p
            .get("apiKey")
            .and_then(|v| v.as_str())
            .unwrap_or("")
            .to_string();

        // API Key → keyring；成功才置 api_key_ref，失败保留旧 JSON（不丢 key + warning）
        let mut api_key_ref: Option<String> = None;
        if !api_key.is_empty() {
            match crate::services::credentials::save_api_key(&id, &api_key) {
                Ok(()) => api_key_ref = Some(id.clone()),
                Err(e) => {
                    tracing::warn!(
                        "v15 迁移：profile {name}({id}) 的 API Key 写入系统凭据失败，保留旧 JSON: {e}"
                    );
                }
            }
        }
        conn.execute(
            "INSERT OR IGNORE INTO ai_connections
               (id, name, deployment, protocol, base_url, model, api_key_ref, enabled, created_at, updated_at)
             VALUES (?1, ?2, ?3, ?4, ?5, ?6, ?7, 1, ?8, ?8)",
            rusqlite::params![id, name, deployment, protocol, base_url, model, api_key_ref, now],
        )?;
    }

    // 旧 active_profile 同时绑定 super_search + tagging（UI 可分别修改）
    if !active_id.is_empty() {
        let exists: i64 = conn.query_row(
            "SELECT EXISTS(SELECT 1 FROM ai_connections WHERE id = ?1)",
            [&active_id],
            |r| r.get(0),
        )?;
        if exists != 0 {
            for usage in ["super_search", "tagging"] {
                conn.execute(
                    "INSERT OR IGNORE INTO ai_usage_bindings (usage, connection_id, updated_at)
                     VALUES (?1, ?2, ?3)",
                    rusqlite::params![usage, active_id, now],
                )?;
            }
        }
    }

    // 迁移成功后：原 settings JSON 移除明文 API Key（写备份副本；失败保留旧数据并 warning）
    if let Ok(mut s2) = serde_json::from_str::<serde_json::Value>(&raw) {
        // 备份副本
        let _ = conn.execute(
            "INSERT OR REPLACE INTO settings (key, value) VALUES ('app_settings_backup_v15', ?1)",
            [&raw],
        );
        let profiles = s2
            .get_mut("ai")
            .and_then(|a| a.get_mut("profiles"))
            .and_then(|p| p.as_array_mut());
        if let Some(profiles) = profiles {
            let mut all_migrated = true;
            for p in profiles.iter_mut() {
                let has_key = p
                    .get("apiKey")
                    .and_then(|v| v.as_str())
                    .map(|k| !k.is_empty())
                    .unwrap_or(false);
                if has_key {
                    let id = p.get("id").and_then(|v| v.as_str()).unwrap_or("");
                    // 只有该连接成功写入凭据才清除明文；否则保留（不丢 key）
                    let cleared: bool = conn
                        .query_row(
                            "SELECT EXISTS(SELECT 1 FROM ai_connections WHERE id = ?1 AND api_key_ref = ?1)",
                            [&id],
                            |r| r.get(0),
                        )
                        .unwrap_or(false);
                    if cleared {
                        if let Some(obj) = p.as_object_mut() {
                            obj.insert("apiKey".into(), serde_json::Value::String(String::new()));
                        }
                    } else {
                        all_migrated = false;
                    }
                }
            }
            if all_migrated {
                if let Ok(cleaned) = serde_json::to_string(&s2) {
                    let _ = conn.execute(
                        "UPDATE settings SET value = ?1 WHERE key = 'app_settings'",
                        [&cleaned],
                    );
                }
            } else {
                tracing::warn!("v15 迁移：部分 profile 未成功写入凭据，settings JSON 保留明细（备份见 app_settings_backup_v15）");
            }
        }
    }
    Ok(())
}

/// FB2-08（§14.8）V16：颜色从 AI 分面改为算法主色属性。
///
///  - `assets` 加 6 列（palette_json / palette_version / palette_scanned_at / dominant_hue|sat|lum）+ 3 索引；
///  - color 分面停用：`tag_facets.status = 'inactive'`、`ai_facet_configs` 里 color 的 `enabledForAi = false`、
///    `visibleInWorkbench = false`（存量 color 标签保留可搜索，只是不再由 AI 生成、工作台默认收起）。
///  - 幂等：add_column_if_missing + IF NOT EXISTS + UPDATE 无条件（重复执行无副作用）。
pub(crate) const V16_COLUMNS: &[(&str, &str)] = &[
    ("palette_json", "TEXT"),
    ("palette_version", "INTEGER"),
    ("palette_scanned_at", "INTEGER"),
    ("dominant_hue", "INTEGER"),
    ("dominant_sat", "INTEGER"),
    ("dominant_lum", "INTEGER"),
];

pub(crate) const V16_INDEXES: &str = r#"
CREATE INDEX IF NOT EXISTS idx_assets_dominant_hue ON assets(dominant_hue);
CREATE INDEX IF NOT EXISTS idx_assets_dominant_sat ON assets(dominant_sat);
CREATE INDEX IF NOT EXISTS idx_assets_dominant_lum ON assets(dominant_lum);
"#;

/// V16 迁移：加色板列 + 索引 + color 分面停用（AI 侧摘除，见 §14.3）。
pub(crate) fn migrate_v16(conn: &Connection) -> AppResult<()> {
    // 1. 只增列 + 索引（ALTER / CREATE INDEX IF NOT EXISTS 天然幂等，放事务外）
    for (col, ty) in V16_COLUMNS {
        add_column_if_missing(conn, "assets", col, ty)?;
    }
    conn.execute_batch(V16_INDEXES)?;

    let now = chrono::Utc::now().timestamp_millis();
    // 数据写操作包事务：否则中途失败会留下"做了一半、版本号未升"的库，
    // 每次启动都在同一句报错（FX-01 的生产表现）。
    let tx = conn.unchecked_transaction()?;

    // 2. color 分面停用（'deprecated' 语义已在 V13 收敛到 'inactive'）
    tx.execute(
        "UPDATE tag_facets SET status = 'inactive', updated_at = ?1 WHERE key = 'color'",
        rusqlite::params![now],
    )?;

    // 3. settings JSON（camelCase）一次读-改-写：
    //    - color: enabledForAi=false + visibleInWorkbench=false；
    //    - style: hint 追加「不包含颜色」——WHY: hint 是 settings JSON 的字段（settings.rs AiFacetConfig），
    //      tag_facets 表里从来没有这一列（V8 建表 / V13 重建均无），写表会 no such column（FX-01）。
    if let Some(raw) = tx
        .query_row(
            "SELECT value FROM settings WHERE key = 'app_settings'",
            [],
            |r| r.get::<_, Option<String>>(0),
        )
        .optional()?
        .flatten()
    {
        if let Ok(mut v) = serde_json::from_str::<serde_json::Value>(&raw) {
            let mut changed = false;
            if let Some(arr) = v.get_mut("aiFacetConfigs").and_then(|c| c.as_array_mut()) {
                for cfg in arr.iter_mut() {
                    let key = cfg.get("facetKey").and_then(|k| k.as_str()).unwrap_or("");
                    match key {
                        "color" => {
                            if let Some(o) = cfg.as_object_mut() {
                                o.insert("enabledForAi".into(), serde_json::Value::Bool(false));
                                o.insert(
                                    "visibleInWorkbench".into(),
                                    serde_json::Value::Bool(false),
                                );
                                changed = true;
                            }
                        }
                        "style" => {
                            let old = cfg.get("hint").and_then(|h| h.as_str()).unwrap_or("");
                            if !old.contains("不包含颜色") {
                                let next = if old.trim().is_empty() {
                                    "风格描述不包含颜色（颜色由算法主色呈现）".to_string()
                                } else {
                                    format!("{old}。风格描述不包含颜色（颜色由算法主色呈现）")
                                };
                                if let Some(o) = cfg.as_object_mut() {
                                    o.insert("hint".into(), serde_json::Value::String(next));
                                    changed = true;
                                }
                            }
                        }
                        _ => {}
                    }
                }
            }
            if changed {
                if let Ok(s) = serde_json::to_string(&v) {
                    tx.execute(
                        "UPDATE settings SET value = ?1 WHERE key = 'app_settings'",
                        [&s],
                    )?;
                }
            }
        }
    }
    tx.commit()?;
    Ok(())
}

/// FB5-05（§7.2）V17：素材一句话描述（content_description）。
///
///  - 幂等加列：assets.content_description / ai_suggestions.suggested_description
///    + confirmed_description / fts_content.content_description；
///  - FTS5 虚拟表不能 ALTER 加索引列 → 重建 assets_fts 为三列
///    （file_name/tag_names/content_description），重建 trg_fc_*（delete 必须写全旧三列，防幽灵 token）
///    与 trg_assets_ai / trg_assets_au；
///  - trg_assets_au 改为 `AFTER UPDATE OF file_name, content_description`，两列都经 cjk_bigram；
///  - 保留 V8「规范标签 + 可搜索别名 + active 状态」的 tag_names 聚合语义
///    （trg_at_* / trg_tags_au / trg_tag_alias_* 不动，不退回 V1 简单 group_concat）；
///  - 从 assets 回填 fts_content.content_description（回填 UPDATE 经过新三列触发器）；
///  - INSERT INTO assets_fts(assets_fts) VALUES('rebuild')；
///  - 全部完成后再写 user_version=17：中途崩溃保留 version=16，下次启动重跑，
///    重建是 DROP/CREATE + 回源回填，不重复丢业务数据。
pub(crate) fn migrate_v17(conn: &Connection) -> AppResult<()> {
    // 1. 加列（幂等）
    add_column_if_missing(
        conn,
        "assets",
        "content_description",
        "TEXT NOT NULL DEFAULT ''",
    )?;
    add_column_if_missing(
        conn,
        "ai_suggestions",
        "suggested_description",
        "TEXT NOT NULL DEFAULT ''",
    )?;
    add_column_if_missing(conn, "ai_suggestions", "confirmed_description", "TEXT")?;
    add_column_if_missing(
        conn,
        "fts_content",
        "content_description",
        "TEXT NOT NULL DEFAULT ''",
    )?;

    // 2-5. 重建 FTS 虚表 + 第一/第二层触发器（trg_at_*/trg_tags_au/trg_tag_alias_* 保留 V8 语义）
    conn.execute_batch(
        r#"
DROP TRIGGER IF EXISTS trg_fc_ai;
DROP TRIGGER IF EXISTS trg_fc_ad;
DROP TRIGGER IF EXISTS trg_fc_au;
DROP TRIGGER IF EXISTS trg_assets_ai;
DROP TRIGGER IF EXISTS trg_assets_au;

DROP TABLE IF EXISTS assets_fts;
CREATE VIRTUAL TABLE assets_fts USING fts5(
  file_name,
  tag_names,
  content_description,
  content='fts_content',
  content_rowid='asset_id',
  tokenize='unicode61'
);

-- 第一层：FTS 索引维护（delete 写全旧三列，否则旧 token 残留产生幻影命中）
CREATE TRIGGER trg_fc_ai AFTER INSERT ON fts_content BEGIN
  INSERT INTO assets_fts(rowid, file_name, tag_names, content_description)
    VALUES (new.asset_id, new.file_name, new.tag_names, new.content_description);
END;
CREATE TRIGGER trg_fc_ad AFTER DELETE ON fts_content BEGIN
  INSERT INTO assets_fts(assets_fts, rowid, file_name, tag_names, content_description)
    VALUES ('delete', old.asset_id, old.file_name, old.tag_names, old.content_description);
END;
CREATE TRIGGER trg_fc_au AFTER UPDATE ON fts_content BEGIN
  INSERT INTO assets_fts(assets_fts, rowid, file_name, tag_names, content_description)
    VALUES ('delete', old.asset_id, old.file_name, old.tag_names, old.content_description);
  INSERT INTO assets_fts(rowid, file_name, tag_names, content_description)
    VALUES (new.asset_id, new.file_name, new.tag_names, new.content_description);
END;

-- 第二层：业务表只维护 fts_content（file_name 与 content_description 都经 cjk_bigram）
CREATE TRIGGER trg_assets_ai AFTER INSERT ON assets BEGIN
  INSERT INTO fts_content(asset_id, file_name, tag_names, content_description)
    VALUES (new.id, cjk_bigram(new.file_name), '', cjk_bigram(new.content_description));
END;
CREATE TRIGGER trg_assets_au AFTER UPDATE OF file_name, content_description ON assets BEGIN
  UPDATE fts_content
     SET file_name = cjk_bigram(new.file_name),
         content_description = cjk_bigram(new.content_description)
   WHERE asset_id = new.id;
END;
"#,
    )?;

    // 5b. 预同步：重建后先 rebuild 一次，把既有 fts_content 行灌进新索引——
    //     否则回填 UPDATE 触发的 delete 命令会命中「索引中不存在」的行，
    //     FTS5 外部内容表对此报 SQLITE_CORRUPT_VTAB(267)（已实测）。
    //     不违反 §7.2 顺序：触发器仍在回填之前就位，最后仍有一次 rebuild 收尾。
    conn.execute_batch("INSERT INTO assets_fts(assets_fts) VALUES('rebuild');")?;

    // 7. 从 assets 回填 fts_content.content_description（此时新触发器已就位，回填 UPDATE 同步 FTS）
    conn.execute(
        "UPDATE fts_content SET content_description = (
           SELECT cjk_bigram(COALESCE(a.content_description, ''))
             FROM assets a WHERE a.id = fts_content.asset_id
         )",
        [],
    )?;

    // 8. 重建 FTS 索引（确保 assets_fts 与 fts_content 完全一致）
    conn.execute_batch("INSERT INTO assets_fts(assets_fts) VALUES('rebuild');")?;
    Ok(())
}

/// GPS 定位属性 V18：assets 加经纬度列。
///
///  - `latitude REAL` / `longitude REAL`：有符号十进制度（北纬东经为正），无定位为 NULL；
///  - 各自建索引（按经纬度区间检索 / 位置分面聚合走索引）；
///  - 幂等：add_column_if_missing + CREATE INDEX IF NOT EXISTS（重复执行无副作用）。
///  - 本期只存原始经纬度，不做城市反向地理编码（决策）。
pub(crate) fn migrate_v18(conn: &Connection) -> AppResult<()> {
    add_column_if_missing(conn, "assets", "latitude", "REAL")?;
    add_column_if_missing(conn, "assets", "longitude", "REAL")?;
    conn.execute_batch(
        r#"
CREATE INDEX IF NOT EXISTS idx_assets_latitude ON assets(latitude);
CREATE INDEX IF NOT EXISTS idx_assets_longitude ON assets(longitude);
"#,
    )?;
    Ok(())
}

/// V19：基础版能力补齐的数据列。全部幂等（add_column_if_missing + IF NOT EXISTS）。
pub(crate) fn migrate_v19(conn: &Connection) -> AppResult<()> {
    add_column_if_missing(conn, "assets", "favorite", "INTEGER NOT NULL DEFAULT 0")?;
    add_column_if_missing(conn, "assets", "rating", "INTEGER NOT NULL DEFAULT 0")?;
    // user_rotation：用户手动旋转（0/90/180/270）。
    // 严禁复用 assets.rotation —— 那是 V12 的 ffprobe 媒体元数据语义。
    add_column_if_missing(
        conn,
        "assets",
        "user_rotation",
        "INTEGER NOT NULL DEFAULT 0",
    )?;
    add_column_if_missing(conn, "assets", "phash", "INTEGER")?;
    conn.execute_batch(
        r#"
CREATE INDEX IF NOT EXISTS idx_assets_favorite ON assets(favorite)
  WHERE favorite = 1 AND deleted_at IS NULL;
CREATE INDEX IF NOT EXISTS idx_assets_rating   ON assets(rating)
  WHERE rating > 0 AND deleted_at IS NULL;
CREATE INDEX IF NOT EXISTS idx_assets_phash    ON assets(phash)
  WHERE phash IS NOT NULL;
"#,
    )?;
    Ok(())
}

/// V20：分面单一事实源（低风险段）。settings.aiFacetConfigs 的语义搬进 tag_facets。
/// 幂等：add_column_if_missing + UPDATE 回填（可重跑）。
pub(crate) fn migrate_v20(conn: &Connection) -> AppResult<()> {
    let now = chrono::Utc::now().timestamp_millis();

    // ① 加列。SQLite 的 ALTER ADD COLUMN 不能带 CHECK（tag_facets 已有 3 个 CHECK，
    //    只能建表时声明）→ input_mode 靠 Rust 层 validate 兜底。
    add_column_if_missing(
        conn,
        "tag_facets",
        "input_mode",
        "TEXT NOT NULL DEFAULT 'ai_and_manual'",
    )?;

    // ② 回填。实测库：6 个 enabledForAi=true → ai_and_manual；color(false) → manual_only。
    //    hint 并入 description（拼接不覆盖，instr 守卫防重跑重复拼）。
    let s = crate::db::settings::get_settings(conn)?;
    for cfg in &s.ai_facet_configs {
        let mode = if cfg.enabled_for_ai {
            "ai_and_manual"
        } else {
            "manual_only"
        };
        conn.execute(
            "UPDATE tag_facets SET
                input_mode = ?2,
                description = CASE
                    WHEN ?3 = ''                    THEN description
                    WHEN trim(description) = ''     THEN ?3
                    WHEN instr(description, ?3) > 0 THEN description
                    ELSE description || char(10) || ?3
                END,
                display_name = COALESCE(NULLIF(trim(?4), ''), display_name),
                updated_at = ?5
              WHERE key = ?1",
            rusqlite::params![
                cfg.facet_key,
                mode,
                cfg.hint.trim(),
                cfg.display_name.as_deref().unwrap_or(""),
                now
            ],
        )?;
    }

    // ③ 无 aiFacetConfigs 条目的分面（实测库：purpose / technical / custom 三个）
    //    保持列默认 ai_and_manual。但 purpose / technical 天然是手工类 → 修正。
    //    守卫：只改「还没有任何标签」的分面，不覆盖已在用的配置。
    conn.execute(
        "UPDATE tag_facets SET input_mode='manual_only', updated_at=?1
          WHERE key IN ('purpose','technical') AND is_system=1
            AND NOT EXISTS (SELECT 1 FROM tags WHERE facet_key = tag_facets.key)",
        rusqlite::params![now],
    )?;

    // ④ 清空 JSON 侧（此后 Settings.ai_facet_configs 为 skip_serializing）
    let mut s2 = crate::db::settings::get_settings(conn)?;
    s2.ai_facet_configs.clear();
    crate::db::settings::save_settings(conn, &s2)?;
    Ok(())
}

/// FTS 触发器重建。facets 条件由调用方传入（V21 用 status='active'；V22a 起用
/// cfg_searchable=1 —— 语义变更：停用分面的标签仍可搜）。
/// facet_refresh_col：分面表的哪一列变化需要刷新其下素材的 FTS 词（V21=status，
/// V22a=cfg_searchable —— 必须与 facet_cond 依赖的列一致，否则刷新时机不对）。
/// 铁律：①复制现有 SQL 再改（V8 语义逐字保留，只换 EXISTS 条件）②改完立即 rebuild
/// ③先在内存库跑通全部 FTS 测试再上真库。
pub(crate) fn rebuild_fts_triggers_with_cond(
    conn: &Connection,
    facet_cond: &str,
    facet_refresh_col: &str,
) -> AppResult<()> {
    // P0-4（铁律 9）：tag_unique_terms=1 后 tag_aliases 冻结（新别名只写 tag_terms），
    // FTS 词源必须跟着切到 tag_terms —— 否则 gate 开后新增的别名永远进不了 FTS。
    let gated = crate::db::schema_features::feature_enabled(conn, "tag_unique_terms")?;
    // 别名半段的词源：gate 关读旧表（V8 语义逐字保留），gate 开读 tag_terms 的非 canonical 行。
    let alias_source = if gated {
        r#"      SELECT tt.term AS term, t.sort_order AS ord, t.id AS tid, 1 AS kind
        FROM asset_tags at JOIN tags t ON t.id = at.tag_id
        JOIN tag_terms tt ON tt.tag_id = t.id
         AND tt.is_searchable = 1 AND tt.term_kind != 'canonical'
       WHERE at.asset_id = {ASSET_REF} AND t.status = 'active' {facet_cond}"#
    } else {
        r#"      SELECT ta.alias AS term, t.sort_order AS ord, t.id AS tid, 1 AS kind
        FROM asset_tags at JOIN tags t ON t.id = at.tag_id
        JOIN tag_aliases ta ON ta.tag_id = t.id AND ta.is_searchable = 1
       WHERE at.asset_id = {ASSET_REF} AND t.status = 'active' {facet_cond}"#
    };
    // 聚合子查询模板：与 V8 完全一致的分母 + 分面条件（注入）+ 按 gate 选别名词源
    // 注意：alias_source 是独立的原始字符串，其中的 {facet_cond} 不会被外层 format! 处理，
    // 组装后再整体 replace 一次（主字面量里的 {facet_cond} 已在 format! 时替换）。
    let term_words = format!(
        r#"SELECT t.name AS term, t.sort_order AS ord, t.id AS tid, 0 AS kind
        FROM asset_tags at JOIN tags t ON t.id = at.tag_id
       WHERE at.asset_id = {{ASSET_REF}} AND t.status = 'active' {facet_cond}
      UNION ALL
{alias_source}
      ORDER BY ord, tid, kind, term"#,
        alias_source = alias_source
    )
    .replace("{facet_cond}", facet_cond);
    let agg = |asset_ref: &str| -> String {
        format!(
            "SELECT cjk_bigram(COALESCE(group_concat(x.term, ' '), '')) FROM ({}) x",
            term_words.replace("{ASSET_REF}", asset_ref)
        )
    };

    // 别名词源的维护触发器按 gate 分两组（旧表一组 / tag_terms 一组）。
    // 无论哪组都先 DROP 全部相关触发器（幂等重跑 + gate 切换都安全）。
    conn.execute_batch(
        r#"
DROP TRIGGER IF EXISTS trg_at_ai;
DROP TRIGGER IF EXISTS trg_at_ad;
DROP TRIGGER IF EXISTS trg_tags_au;
DROP TRIGGER IF EXISTS trg_tag_alias_ai;
DROP TRIGGER IF EXISTS trg_tag_alias_au;
DROP TRIGGER IF EXISTS trg_tag_alias_ad;
DROP TRIGGER IF EXISTS trg_terms_ai;
DROP TRIGGER IF EXISTS trg_terms_au;
DROP TRIGGER IF EXISTS trg_terms_ad;
DROP TRIGGER IF EXISTS trg_facet_status_au;
"#,
    )?;

    // ① asset_tags INSERT/DELETE：按 new/old.asset_id 刷新
    conn.execute_batch(&format!(
        r#"CREATE TRIGGER trg_at_ai AFTER INSERT ON asset_tags BEGIN
  UPDATE fts_content SET tag_names = ({agg_new}) WHERE asset_id = new.asset_id;
END;
CREATE TRIGGER trg_at_ad AFTER DELETE ON asset_tags BEGIN
  UPDATE fts_content SET tag_names = ({agg_old}) WHERE asset_id = old.asset_id;
END;"#,
        agg_new = agg("new.asset_id"),
        agg_old = agg("old.asset_id"),
    ))?;

    // ② tags 名字/状态变化：刷新该标签关联的全部素材
    conn.execute_batch(&format!(
        r#"CREATE TRIGGER trg_tags_au AFTER UPDATE OF name, status ON tags BEGIN
  UPDATE fts_content SET tag_names = ({agg_fc})
   WHERE asset_id IN (SELECT asset_id FROM asset_tags WHERE tag_id = new.id);
END;"#,
        agg_fc = agg("fts_content.asset_id"),
    ))?;

    // ③ 别名词源维护触发器：gate 关 → 挂 tag_aliases（冻结前仍由它维护）；
    //    gate 开 → 挂 tag_terms（新别名/旧词迁移后的唯一事实源，维护时机对齐）。
    if gated {
        conn.execute_batch(&format!(
            r#"CREATE TRIGGER trg_terms_ai AFTER INSERT ON tag_terms BEGIN
  UPDATE fts_content SET tag_names = ({agg_fc})
   WHERE asset_id IN (SELECT asset_id FROM asset_tags WHERE tag_id = new.tag_id);
END;
CREATE TRIGGER trg_terms_au AFTER UPDATE ON tag_terms BEGIN
  UPDATE fts_content SET tag_names = ({agg_fc})
   WHERE asset_id IN (SELECT asset_id FROM asset_tags WHERE tag_id IN (old.tag_id, new.tag_id));
END;
CREATE TRIGGER trg_terms_ad AFTER DELETE ON tag_terms BEGIN
  UPDATE fts_content SET tag_names = ({agg_fc})
   WHERE asset_id IN (SELECT asset_id FROM asset_tags WHERE tag_id = old.tag_id);
END;"#,
            agg_fc = agg("fts_content.asset_id"),
        ))?;
    } else {
        conn.execute_batch(&format!(
            r#"CREATE TRIGGER trg_tag_alias_ai AFTER INSERT ON tag_aliases BEGIN
  UPDATE fts_content SET tag_names = ({agg_fc})
   WHERE asset_id IN (SELECT asset_id FROM asset_tags WHERE tag_id = new.tag_id);
END;
CREATE TRIGGER trg_tag_alias_au AFTER UPDATE ON tag_aliases BEGIN
  UPDATE fts_content SET tag_names = ({agg_fc})
   WHERE asset_id IN (SELECT asset_id FROM asset_tags WHERE tag_id IN (old.tag_id, new.tag_id));
END;
CREATE TRIGGER trg_tag_alias_ad AFTER DELETE ON tag_aliases BEGIN
  UPDATE fts_content SET tag_names = ({agg_fc})
   WHERE asset_id IN (SELECT asset_id FROM asset_tags WHERE tag_id = old.tag_id);
END;"#,
            agg_fc = agg("fts_content.asset_id"),
        ))?;
    }

    // ④ 分面条件变化 → 刷新其下标签关联的全部素材（列由调用方指定）
    conn.execute_batch(&format!(
        r#"CREATE TRIGGER trg_facet_status_au AFTER UPDATE OF {facet_col} ON tag_facets BEGIN
  UPDATE fts_content SET tag_names = ({agg_fc})
   WHERE asset_id IN (
     SELECT at.asset_id FROM asset_tags at JOIN tags t ON t.id = at.tag_id
      WHERE t.facet_key = new.key
   );
END;"#,
        facet_col = facet_refresh_col,
        agg_fc = agg("fts_content.asset_id"),
    ))?;

    Ok(())
}

/// V21 入口：重建触发器 + 全量 rebuild（FTS 与内容表对齐）。
/// V21 在 V22a 之前运行（列尚不存在），必须用 status 条件；
/// V22a 迁移会把 FACET_COND 换成 cfg_searchable 后再次重建。
pub(crate) fn migrate_v21(conn: &Connection) -> AppResult<()> {
    rebuild_fts_triggers_with_cond(
        conn,
        "AND EXISTS (SELECT 1 FROM tag_facets f WHERE f.key = t.facet_key AND f.status = 'active')",
        "status",
    )?;
    conn.execute_batch("INSERT INTO assets_fts(assets_fts) VALUES('rebuild');")?;
    Ok(())
}
