use super::*;

pub(crate) fn migrate_v24(conn: &Connection) -> AppResult<()> {
    // ① tag_facets 五列（铁律 2：追加末尾，FACET_COLS 同步）
    let cols: Vec<String> = {
        let mut stmt = conn.prepare("PRAGMA table_info(tag_facets)")?;
        let rows = stmt.query_map([], |r| r.get::<_, String>(1))?;
        rows.filter_map(|r| r.ok()).collect()
    };
    for (ddl, col) in [
        ("ALTER TABLE tag_facets ADD COLUMN num_min REAL", "num_min"),
        ("ALTER TABLE tag_facets ADD COLUMN num_max REAL", "num_max"),
        (
            "ALTER TABLE tag_facets ADD COLUMN num_unit TEXT NOT NULL DEFAULT ''",
            "num_unit",
        ),
        (
            "ALTER TABLE tag_facets ADD COLUMN num_decimals INTEGER NOT NULL DEFAULT 0",
            "num_decimals",
        ),
        (
            "ALTER TABLE tag_facets ADD COLUMN num_step REAL NOT NULL DEFAULT 1",
            "num_step",
        ),
    ] {
        if !cols.iter().any(|c| c == col) {
            conn.execute_batch(ddl)?;
        }
    }
    // ② 数值载荷表（不做通用 EAV：单 REAL 窄表）
    conn.execute_batch(
        r#"
CREATE TABLE IF NOT EXISTS asset_facet_numbers (
  asset_id        INTEGER NOT NULL REFERENCES assets(id) ON DELETE CASCADE,
  facet_key       TEXT    NOT NULL,
  value           REAL    NOT NULL,
  source          TEXT    NOT NULL DEFAULT 'manual',
  review_state    TEXT    NOT NULL DEFAULT 'ai_unreviewed',
  source_batch_id INTEGER,
  created_at      INTEGER NOT NULL,
  PRIMARY KEY (asset_id, facet_key)
);
CREATE INDEX IF NOT EXISTS ix_afn_value ON asset_facet_numbers(facet_key, value, asset_id);
"#,
    )?;
    // ③ 建议项数值两列
    let item_cols: Vec<String> = {
        let mut stmt = conn.prepare("PRAGMA table_info(ai_suggestion_items)")?;
        let rows = stmt.query_map([], |r| r.get::<_, String>(1))?;
        rows.filter_map(|r| r.ok()).collect()
    };
    if !item_cols.iter().any(|c| c == "item_kind") {
        conn.execute_batch(
            "ALTER TABLE ai_suggestion_items ADD COLUMN item_kind TEXT NOT NULL DEFAULT 'tag'",
        )?;
    }
    if !item_cols.iter().any(|c| c == "num_value") {
        conn.execute_batch("ALTER TABLE ai_suggestion_items ADD COLUMN num_value REAL")?;
    }
    Ok(())
}

/// V25：在线连接限流字段。无版本幂等段，兼容当前 V22 user_version 与 V23/V24
/// 的存量自愈迁移约定；只追加列，不改变既有连接的默认行为。
pub(crate) fn migrate_v25(conn: &Connection) -> AppResult<()> {
    for (column, sql) in [
        (
            "max_concurrency",
            "ALTER TABLE ai_connections ADD COLUMN max_concurrency INTEGER NOT NULL DEFAULT 0",
        ),
        (
            "requests_per_minute",
            "ALTER TABLE ai_connections ADD COLUMN requests_per_minute INTEGER NOT NULL DEFAULT 0",
        ),
        (
            "requests_per_hour",
            "ALTER TABLE ai_connections ADD COLUMN requests_per_hour INTEGER NOT NULL DEFAULT 0",
        ),
    ] {
        if !has_column(conn, "ai_connections", column)? {
            conn.execute(sql, [])?;
        }
    }
    Ok(())
}

/// WF-2：Agent 模型的真实窗口/自适应输出预算/推理能力列。
/// 无版本幂等段：只追加列，旧连接沿用保守默认（32768 窗口、4096 输出、不推理），
/// 不改变既有行为；与 V25 同理，存量库每次启动自愈补齐。
pub(crate) fn migrate_agent_model_budget_columns(conn: &Connection) -> AppResult<()> {
    for (column, sql) in [
        (
            "context_window",
            "ALTER TABLE ai_connections ADD COLUMN context_window INTEGER NOT NULL DEFAULT 32768",
        ),
        (
            "max_output_tokens",
            "ALTER TABLE ai_connections ADD COLUMN max_output_tokens INTEGER NOT NULL DEFAULT 4096",
        ),
        (
            "reasoning_supported",
            "ALTER TABLE ai_connections ADD COLUMN reasoning_supported INTEGER NOT NULL DEFAULT 0",
        ),
    ] {
        if !has_column(conn, "ai_connections", column)? {
            conn.execute(sql, [])?;
        }
    }
    Ok(())
}

/// V26（视频代理缓存指纹）：只追加新列，不修改已发布的 V14 表迁移。
/// 旧 ready 记录保留 NULL 指纹，服务层因此将其判为过期并从源文件重建。
pub(crate) fn migrate_v26_video_proxy_fingerprints(conn: &Connection) -> AppResult<()> {
    for (column, sql) in [
        (
            "source_fingerprint",
            "ALTER TABLE video_proxies ADD COLUMN source_fingerprint TEXT",
        ),
        (
            "encoder_version",
            "ALTER TABLE video_proxies ADD COLUMN encoder_version INTEGER",
        ),
        (
            "tool_fingerprint",
            "ALTER TABLE video_proxies ADD COLUMN tool_fingerprint TEXT",
        ),
        (
            "source_path",
            "ALTER TABLE video_proxies ADD COLUMN source_path TEXT",
        ),
    ] {
        if !has_column(conn, "video_proxies", column)? {
            conn.execute(sql, [])?;
        }
    }
    Ok(())
}

/// A3-02：扩大 AI 用途绑定允许值，保留现有行并保持旧档案不自动绑定 Agent。
/// V15 已发布定义不可修改；仅在旧 CHECK 缺少 agent 时事务性重建，重复启动无副作用。
pub(crate) fn migrate_agent_usage_binding(conn: &Connection) -> AppResult<()> {
    let definition: Option<String> = conn
        .query_row(
            "SELECT sql FROM sqlite_master WHERE type='table' AND name='ai_usage_bindings'",
            [],
            |row| row.get(0),
        )
        .optional()?;
    let Some(definition) = definition else {
        return Ok(());
    };
    if definition.to_ascii_lowercase().contains("'agent'") {
        return Ok(());
    }

    let tx = conn.unchecked_transaction()?;
    tx.execute_batch(
        "CREATE TABLE ai_usage_bindings_agent_next (
           usage TEXT PRIMARY KEY CHECK (usage IN ('super_search','tagging','agent')),
           connection_id TEXT NOT NULL REFERENCES ai_connections(id),
           updated_at INTEGER NOT NULL
         );
         INSERT INTO ai_usage_bindings_agent_next (usage, connection_id, updated_at)
           SELECT usage, connection_id, updated_at FROM ai_usage_bindings;
         DROP TABLE ai_usage_bindings;
         ALTER TABLE ai_usage_bindings_agent_next RENAME TO ai_usage_bindings;",
    )?;
    tx.commit()?;
    Ok(())
}

/// 连接修订同时标识配置与凭据引用的一代；时间戳可能在同毫秒内重复，不能作请求新鲜度凭据。
pub(crate) fn migrate_agent_connection_revision(conn: &Connection) -> AppResult<()> {
    if !has_column(conn, "ai_connections", "config_revision")? {
        conn.execute(
            "ALTER TABLE ai_connections ADD COLUMN config_revision TEXT",
            [],
        )?;
    }
    conn.execute(
        "UPDATE ai_connections
            SET config_revision = lower(hex(randomblob(16)))
          WHERE config_revision IS NULL OR config_revision = ''",
        [],
    )?;
    Ok(())
}

/// 用独立标记只修正一次存量库；之后用户若主动移回 AI 组，不会在重启时被覆盖。
pub(crate) fn migrate_manual_only_system_facets(conn: &Connection) -> AppResult<()> {
    let applied: Option<String> = conn
        .query_row(
            "SELECT value FROM settings WHERE key='manual_only_system_facets_v1'",
            [],
            |row| row.get(0),
        )
        .optional()?;
    if applied.as_deref() == Some("1") {
        return Ok(());
    }
    let now = chrono::Utc::now().timestamp_millis();
    conn.execute(
        "UPDATE tag_facets
            SET cfg_ai_assignable = 0, input_mode = 'manual_only', updated_at = ?1
          WHERE is_system = 1 AND key IN ('purpose', 'technical')",
        [now],
    )?;
    conn.execute(
        "INSERT INTO settings (key, value) VALUES ('manual_only_system_facets_v1', '1')
         ON CONFLICT(key) DO UPDATE SET value='1'",
        [],
    )?;
    Ok(())
}

/// 一次性移除 `style / 风格/氛围` 系统分面，并级联清理标签、素材关联、建议项和流水。
/// 标记保证迁移只执行一次；以后用户若主动创建同名自定义分面，不会被启动迁移再次删除。
pub(crate) fn migrate_remove_style_facet(conn: &Connection) -> AppResult<()> {
    let applied: Option<String> = conn
        .query_row(
            "SELECT value FROM settings WHERE key='style_facet_removed_v1'",
            [],
            |row| row.get(0),
        )
        .optional()?;
    if applied.as_deref() == Some("1") {
        return Ok(());
    }

    let is_system_style: Option<i64> = conn
        .query_row(
            "SELECT is_system FROM tag_facets WHERE key='style'",
            [],
            |row| row.get(0),
        )
        .optional()?;
    if is_system_style == Some(1) {
        crate::db::tag_facets::delete_facet_cascade(conn, "style")?;
    }
    // 分面级联只清 ai_suggestion_items；历史建议 JSON 仍会被工作台读取，必须一并移除 style。
    conn.execute(
        "UPDATE ai_suggestions
            SET suggested_tags = json_remove(suggested_tags, '$.style'),
                confirmed_tags = CASE
                    WHEN confirmed_tags IS NULL THEN NULL
                    ELSE json_remove(confirmed_tags, '$.style')
                END
          WHERE json_type(suggested_tags, '$.style') IS NOT NULL
             OR (confirmed_tags IS NOT NULL AND json_type(confirmed_tags, '$.style') IS NOT NULL)",
        [],
    )?;

    conn.execute(
        "INSERT INTO settings (key, value) VALUES ('style_facet_removed_v1', '1')
         ON CONFLICT(key) DO UPDATE SET value='1'",
        [],
    )?;
    Ok(())
}

/// 将旧版内置的 purpose/technical 分类移出默认系统集合。
/// 该修复通过 is_system 状态幂等：只处理仍标记为系统的旧行，不触碰用户后来创建的同 key 分类。
pub(crate) fn migrate_remove_legacy_manual_system_facets(conn: &Connection) -> AppResult<()> {
    for (key, display_name, description, max_items, sort_order) in [
        ("purpose", "用途", "稳定的发布或设计用途", 3, 30),
        (
            "technical",
            "可用性/技术特征",
            "透明背景、可裁切等非文件格式属性",
            4,
            90,
        ),
    ] {
        let Some(facet) = crate::db::tag_facets::list_all(conn)?
            .into_iter()
            .find(|facet| facet.key == key && facet.is_system)
        else {
            continue;
        };

        let has_data: bool = conn.query_row(
            "SELECT
                EXISTS(SELECT 1 FROM tags WHERE facet_key = ?1)
                OR EXISTS(SELECT 1 FROM asset_facet_numbers WHERE facet_key = ?1)
                OR EXISTS(SELECT 1 FROM ai_suggestion_items WHERE facet_key = ?1)
                OR EXISTS(SELECT 1 FROM ai_suggestions WHERE
                    CASE WHEN json_valid(suggested_tags)
                         THEN json_type(suggested_tags, '$.' || ?1) IS NOT NULL ELSE 0 END
                    OR CASE WHEN json_valid(confirmed_tags)
                            THEN json_type(confirmed_tags, '$.' || ?1) IS NOT NULL ELSE 0 END)",
            [key],
            |row| row.get::<_, i64>(0).map(|value| value != 0),
        )?;
        let is_unchanged_default = facet.display_name == display_name
            && facet.description == description
            && facet.selection_mode == "multi"
            && facet.max_items == Some(max_items)
            && facet.sort_order == sort_order
            && facet.status == "active"
            && facet.applies_to == "all"
            && facet.input_mode == "manual_only"
            && facet.cfg_visible_in_navigation
            && facet.cfg_manual_assignable
            && !facet.cfg_ai_assignable
            && facet.cfg_searchable
            && facet.facet_kind == "tag"
            && facet.num_min.is_none()
            && facet.num_max.is_none()
            && facet.num_unit.is_empty()
            && facet.num_decimals == 0
            && facet.num_step == 1.0;

        if has_data || !is_unchanged_default {
            conn.execute(
                "UPDATE tag_facets SET is_system = 0, updated_at = ?1 WHERE key = ?2 AND is_system = 1",
                rusqlite::params![chrono::Utc::now().timestamp_millis(), key],
            )?;
            tracing::info!(
                facet_key = key,
                "旧系统分类包含用户数据或自定义配置，已保留为用户分类"
            );
        } else {
            crate::db::tag_facets::delete_facet_cascade(conn, key)?;
            tracing::info!(facet_key = key, "已移除未使用的旧系统默认分类");
        }
    }
    Ok(())
}

/// V23（C-1）：色板关系表 —— 色名分桶查询（rank/ratio 是字符串方案表达不了的维度）。
/// 幂等：CREATE TABLE IF NOT EXISTS；旧库首次启动从 palette_json 自动补齐。
pub(crate) fn migrate_v23(conn: &Connection) -> AppResult<()> {
    conn.execute_batch(
        r#"
CREATE TABLE IF NOT EXISTS asset_palette_colors (
  asset_id     INTEGER NOT NULL REFERENCES assets(id) ON DELETE CASCADE,
  rank         INTEGER NOT NULL,        -- 0 = 主色，按 ratio 降序
  color_bucket INTEGER NOT NULL,        -- 色名分桶，与 colorName.ts 分段一一对应（见 db/palette_bucket.rs）
  ratio        REAL    NOT NULL,        -- 该色占比 0..1
  PRIMARY KEY (asset_id, rank)
);
CREATE INDEX IF NOT EXISTS ix_apc_bucket ON asset_palette_colors(color_bucket, rank, asset_id);
"#,
    )?;
    // 旧库首次具备关系表时，从已有色板补齐；完成标记避免每次启动重复全量重建。
    let indexed: Option<String> = conn
        .query_row(
            "SELECT value FROM settings WHERE key='palette_colors_indexed_v1'",
            [],
            |row| row.get(0),
        )
        .optional()?;
    if indexed.as_deref() != Some("1") {
        crate::db::assets::rescan_palette_colors(conn)?;
        conn.execute(
            "INSERT INTO settings (key, value) VALUES ('palette_colors_indexed_v1', '1')
             ON CONFLICT(key) DO UPDATE SET value='1'",
            [],
        )?;
    }
    Ok(())
}
