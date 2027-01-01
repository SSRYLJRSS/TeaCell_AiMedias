use super::*;

fn mem() -> rusqlite::Connection {
    let c = rusqlite::Connection::open_in_memory().unwrap();
    c.pragma_update(None, "journal_mode", "WAL").unwrap();
    c
}

#[test]
fn v25_adds_connection_rate_limit_columns_idempotently() {
    let c = mem();
    c.execute_batch(
        "CREATE TABLE ai_connections (
               id TEXT PRIMARY KEY, name TEXT NOT NULL,
               deployment TEXT NOT NULL, protocol TEXT NOT NULL,
               base_url TEXT NOT NULL, model TEXT NOT NULL,
               api_key_ref TEXT, enabled INTEGER NOT NULL DEFAULT 1,
               created_at INTEGER NOT NULL, updated_at INTEGER NOT NULL
             );",
    )
    .unwrap();
    migrate_v25(&c).unwrap();
    migrate_v25(&c).unwrap();
    for column in [
        "max_concurrency",
        "requests_per_minute",
        "requests_per_hour",
    ] {
        assert!(has_column(&c, "ai_connections", column).unwrap());
    }
    c.execute(
        "INSERT INTO ai_connections
             (id, name, deployment, protocol, base_url, model, created_at, updated_at)
             VALUES ('c', 'C', 'cloud', 'openai_chat', 'u', 'm', 1, 1)",
        [],
    )
    .unwrap();
    let limits: (i64, i64, i64) = c
        .query_row(
            "SELECT max_concurrency, requests_per_minute, requests_per_hour
                 FROM ai_connections WHERE id='c'",
            [],
            |row| Ok((row.get(0)?, row.get(1)?, row.get(2)?)),
        )
        .unwrap();
    assert_eq!(limits, (0, 0, 0));
}

/// WF-2：新增的 Agent 模型预算列必须幂等追加，且旧连接沿用保守默认（32768/4096/0）。
#[test]
fn agent_model_budget_columns_are_idempotent_and_default_conservatively() {
    let c = mem();
    c.execute_batch(
        "CREATE TABLE ai_connections (
               id TEXT PRIMARY KEY, name TEXT NOT NULL,
               deployment TEXT NOT NULL, protocol TEXT NOT NULL,
               base_url TEXT NOT NULL, model TEXT NOT NULL,
               api_key_ref TEXT, enabled INTEGER NOT NULL DEFAULT 1,
               created_at INTEGER NOT NULL, updated_at INTEGER NOT NULL
             );",
    )
    .unwrap();
    migrate_agent_model_budget_columns(&c).unwrap();
    // 重复执行应无副作用（列已存在则跳过）。
    migrate_agent_model_budget_columns(&c).unwrap();
    for column in ["context_window", "max_output_tokens", "reasoning_supported"] {
        assert!(has_column(&c, "ai_connections", column).unwrap());
    }
    c.execute(
        "INSERT INTO ai_connections
             (id, name, deployment, protocol, base_url, model, created_at, updated_at)
             VALUES ('c', 'C', 'cloud', 'openai_chat', 'u', 'm', 1, 1)",
        [],
    )
    .unwrap();
    let defaults: (i64, i64, i64) = c
        .query_row(
            "SELECT context_window, max_output_tokens, reasoning_supported
                 FROM ai_connections WHERE id='c'",
            [],
            |row| Ok((row.get(0)?, row.get(1)?, row.get(2)?)),
        )
        .unwrap();
    assert_eq!(defaults, (32768, 4096, 0));
}

#[test]
fn v26_adds_video_proxy_fingerprints_idempotently_and_leaves_old_rows_stale() -> AppResult<()> {
    let c = mem();
    c.execute_batch(
        "CREATE TABLE assets (id INTEGER PRIMARY KEY, file_path TEXT);
             CREATE TABLE video_proxies (
               asset_id INTEGER NOT NULL,
               variant TEXT NOT NULL DEFAULT 'h264_mp4',
               status TEXT NOT NULL DEFAULT 'queued',
               path TEXT,
               error TEXT,
               created_at INTEGER NOT NULL,
               updated_at INTEGER NOT NULL,
               PRIMARY KEY (asset_id, variant));
             INSERT INTO assets (id, file_path) VALUES (1, '/v.mp4');
             INSERT INTO video_proxies
               (asset_id, variant, status, path, created_at, updated_at)
               VALUES (1, 'h264_mp4', 'ready', '/proxy/1.mp4', 1, 1);",
    )?;

    migrate_v26_video_proxy_fingerprints(&c)?;
    migrate_v26_video_proxy_fingerprints(&c)?;

    for column in [
        "source_fingerprint",
        "encoder_version",
        "tool_fingerprint",
        "source_path",
    ] {
        assert!(has_column(&c, "video_proxies", column)?);
    }
    let fingerprints: (Option<String>, Option<i64>, Option<String>, Option<String>) = c.query_row(
        "SELECT source_fingerprint, encoder_version, tool_fingerprint, source_path
                 FROM video_proxies WHERE asset_id=1 AND variant='h264_mp4'",
        [],
        |row| Ok((row.get(0)?, row.get(1)?, row.get(2)?, row.get(3)?)),
    )?;
    assert_eq!(fingerprints, (None, None, None, None));
    Ok(())
}

#[test]
fn agent_usage_migration_preserves_legacy_bindings_and_is_idempotent() -> AppResult<()> {
    let c = mem();
    c.pragma_update(None, "foreign_keys", true)?;
    c.execute_batch(
            "CREATE TABLE ai_connections (
               id TEXT PRIMARY KEY, name TEXT NOT NULL,
               deployment TEXT NOT NULL, protocol TEXT NOT NULL,
               base_url TEXT NOT NULL, model TEXT NOT NULL,
               api_key_ref TEXT, enabled INTEGER NOT NULL DEFAULT 1,
               created_at INTEGER NOT NULL, updated_at INTEGER NOT NULL
             );
             CREATE TABLE ai_usage_bindings (
               usage TEXT PRIMARY KEY CHECK (usage IN ('super_search','tagging')),
               connection_id TEXT NOT NULL REFERENCES ai_connections(id),
               updated_at INTEGER NOT NULL
             );
             INSERT INTO ai_connections
               (id, name, deployment, protocol, base_url, model, created_at, updated_at)
               VALUES ('search', 'Search', 'cloud', 'openai_chat', 'https://search.invalid/v1', 'm1', 1, 1),
                      ('tags', 'Tags', 'cloud', 'openai_chat', 'https://tags.invalid/v1', 'm2', 2, 2);
             INSERT INTO ai_usage_bindings (usage, connection_id, updated_at)
               VALUES ('super_search', 'search', 11), ('tagging', 'tags', 12);",
        )?;

    migrate_agent_usage_binding(&c)?;
    migrate_agent_usage_binding(&c)?;

    let preserved: Vec<(String, String, i64)> = {
        let mut statement = c.prepare(
            "SELECT usage, connection_id, updated_at FROM ai_usage_bindings ORDER BY usage",
        )?;
        let rows = statement
            .query_map([], |row| Ok((row.get(0)?, row.get(1)?, row.get(2)?)))?
            .collect::<Result<_, _>>()?;
        rows
    };
    assert_eq!(
        preserved,
        vec![
            ("super_search".to_string(), "search".to_string(), 11),
            ("tagging".to_string(), "tags".to_string(), 12),
        ]
    );
    assert_eq!(
        c.query_row(
            "SELECT COUNT(*) FROM ai_usage_bindings WHERE usage='agent'",
            [],
            |row| row.get::<_, i64>(0),
        )?,
        0,
        "Agent must not inherit a legacy binding"
    );

    crate::db::ai_connections::bind_usage(&c, "agent", "search")?;
    let foreign_key_errors: i64 =
        c.query_row("SELECT COUNT(*) FROM pragma_foreign_key_check", [], |row| {
            row.get(0)
        })?;
    assert_eq!(foreign_key_errors, 0);
    Ok(())
}

/// 生成一份「已到 v14」的旧库 fixture：直接建必要表 + settings JSON + user_version=14。
/// 凭据后端：不强制 mock（避免与 credentials 测试竞态全局 builder）——
/// 迁移行为按「keyring 可用/不可用」两种情形分别断言（下同）。
fn legacy_v14_fixture() -> rusqlite::Connection {
    let c = mem();
    // 只需 settings 表 + 旧 app_settings JSON；迁移只依赖这两者
    c.execute_batch(
        "CREATE TABLE settings (key TEXT PRIMARY KEY, value TEXT NOT NULL);
             CREATE TABLE ai_connections (
               id TEXT PRIMARY KEY, name TEXT NOT NULL,
               deployment TEXT NOT NULL CHECK (deployment IN ('cloud','local')),
               protocol TEXT NOT NULL CHECK (protocol IN ('openai_chat','anthropic_messages')),
               base_url TEXT NOT NULL, model TEXT NOT NULL,
               api_key_ref TEXT, enabled INTEGER NOT NULL DEFAULT 1,
               created_at INTEGER NOT NULL, updated_at INTEGER NOT NULL);
             CREATE TABLE ai_usage_bindings (
               usage TEXT PRIMARY KEY CHECK (usage IN ('super_search','tagging')),
               connection_id TEXT NOT NULL REFERENCES ai_connections(id),
               updated_at INTEGER NOT NULL);",
    )
    .unwrap();
    c.pragma_update(None, "user_version", 14).unwrap();
    c
}

/// v15 迁移：每个 profile 迁入连接表、apiMode→protocol 映射正确、active 绑定两用途。
/// keyring 行为分两种合法结果并分别断言：
///  - 可用：api_key_ref 有值，旧 JSON 明文被清除，备份副本保留；
///  - 不可用：api_key_ref 空，旧 JSON 明文保留（不丢 key）。
#[test]
fn v15_migrates_old_profiles_into_connections_and_preserves_keys() {
    let c = legacy_v14_fixture();
    let old_json = r#"{
          "ai": {
            "profiles": [
              {"id":"p1","name":"通义","apiMode":"openai","kind":"cloud","baseUrl":"https://a/v1","apiKey":"sk-a","model":"qwen-max"},
              {"id":"p2","name":"本地Ollama","apiMode":"openai","kind":"local","baseUrl":"http://localhost:11434/v1","apiKey":"","model":"llama3.2-vision"},
              {"id":"p3","name":"Claude","apiMode":"anthropic","kind":"cloud","baseUrl":"https://api.anthropic.com","apiKey":"sk-b","model":"claude-3"}
            ],
            "activeProfile": "p1"
          }
        }"#;
    c.execute(
        "INSERT INTO settings (key, value) VALUES ('app_settings', ?1)",
        [old_json],
    )
    .unwrap();

    migrate_v15(&c).unwrap();

    // p1: cloud + openai→openai_chat
    let (deploy, proto) = c
        .query_row(
            "SELECT deployment, protocol FROM ai_connections WHERE id='p1'",
            [],
            |r| Ok((r.get::<_, String>(0)?, r.get::<_, String>(1)?)),
        )
        .unwrap();
    assert_eq!(deploy, "cloud");
    assert_eq!(proto, "openai_chat");
    // p2: local
    let deploy2: String = c
        .query_row(
            "SELECT deployment FROM ai_connections WHERE id='p2'",
            [],
            |r| r.get(0),
        )
        .unwrap();
    assert_eq!(deploy2, "local");
    // p3: anthropic→anthropic_messages
    let proto3: String = c
        .query_row(
            "SELECT protocol FROM ai_connections WHERE id='p3'",
            [],
            |r| r.get(0),
        )
        .unwrap();
    assert_eq!(proto3, "anthropic_messages");

    // active profile 绑定两个用途（与 keyring 可用性无关）
    let usages: Vec<String> = c
        .prepare("SELECT usage FROM ai_usage_bindings ORDER BY usage")
        .unwrap()
        .query_map([], |r| r.get(0))
        .unwrap()
        .map(|r| r.unwrap())
        .collect();
    assert_eq!(usages, vec!["super_search", "tagging"]);
    let count: i64 = c
        .query_row("SELECT COUNT(*) FROM ai_connections", [], |r| r.get(0))
        .unwrap();
    assert_eq!(count, 3);

    // 分情形断言密钥迁移结果（二选一，均合法）
    let ref1: Option<String> = c
        .query_row(
            "SELECT api_key_ref FROM ai_connections WHERE id='p1'",
            [],
            |r| r.get(0),
        )
        .unwrap();
    let kept: String = c
        .query_row(
            "SELECT value FROM settings WHERE key='app_settings'",
            [],
            |r| r.get(0),
        )
        .unwrap();
    let backup: Option<String> = c
        .query_row(
            "SELECT value FROM settings WHERE key='app_settings_backup_v15'",
            [],
            |r| r.get(0),
        )
        .ok();
    if ref1.is_some() {
        // keyring 可用：明文清除 + 备份副本保留
        assert!(
            !kept.contains("sk-a"),
            "迁移成功后 settings JSON 不得再含明文 API Key"
        );
        assert!(!kept.contains("sk-b"));
        assert!(
            backup.is_some() && backup.unwrap().contains("sk-a"),
            "备份副本应保留原始明文"
        );
    } else {
        // keyring 不可用：旧明文保留（不丢 key），迁移仍完成
        assert!(kept.contains("sk-a"), "keyring 写失败时旧明文 key 必须保留");
        assert!(kept.contains("sk-b"));
    }
}

/// 幂等：重复执行无副作用（连接表非空即跳过）。
#[test]
fn v15_is_idempotent() {
    let c = legacy_v14_fixture();
    let old_json = r#"{"ai":{"profiles":[{"id":"p1","name":"A","apiMode":"openai","kind":"cloud","baseUrl":"u","model":"m"}],"activeProfile":"p1"}}"#;
    c.execute(
        "INSERT INTO settings (key, value) VALUES ('app_settings', ?1)",
        [old_json],
    )
    .unwrap();
    migrate_v15(&c).unwrap();
    migrate_v15(&c).unwrap();
    let count: i64 = c
        .query_row("SELECT COUNT(*) FROM ai_connections", [], |r| r.get(0))
        .unwrap();
    assert_eq!(count, 1, "重复执行不得重复插入连接");
}

/// 空 settings（无 app_settings 行）不报错。
#[test]
fn v15_no_settings_is_noop() {
    let c = legacy_v14_fixture();
    migrate_v15(&c).unwrap();
    let count: i64 = c
        .query_row("SELECT COUNT(*) FROM ai_connections", [], |r| r.get(0))
        .unwrap();
    assert_eq!(count, 0);
}

/// 迁移后 foreign_key_check 无错误（表结构约束合法）。
#[test]
fn v15_passes_foreign_key_check() {
    let c = legacy_v14_fixture();
    let old_json = r#"{"ai":{"profiles":[{"id":"p1","name":"A","apiMode":"openai","kind":"cloud","baseUrl":"u","model":"m"}],"activeProfile":"p1"}}"#;
    c.execute(
        "INSERT INTO settings (key, value) VALUES ('app_settings', ?1)",
        [old_json],
    )
    .unwrap();
    migrate_v15(&c).unwrap();
    let mut stmt = c.prepare("PRAGMA foreign_key_check").unwrap();
    let rows = stmt.query_map([], |r| r.get::<_, String>(0)).unwrap();
    assert_eq!(rows.count(), 0, "foreign_key_check 应无错误");
}

/// FB2-08：V16 —— 6 列 + 3 索引、color 分面停用、settings 里 color 关 AI / style hint 追加；幂等。
/// 用 init_memory()（跑完整 migrate 链）而不是手写 fixture：手写 fixture 与真实 schema 漂移，
/// 正是 FX-01（migrate_v16 写不存在的 tag_facets.hint）逃过测试的原因。
#[test]
fn v16_adds_palette_columns_and_deactivates_color_facet() {
    let c = crate::db::init_memory().unwrap(); // 已跑到最新版本（V16 → V17 链上）
    let v: i64 = c
        .query_row("PRAGMA user_version", [], |r| r.get(0))
        .unwrap();
    assert!(v >= 16, "全新库应至少迁移到 V16，实际 {v}");

    for col in [
        "palette_json",
        "palette_version",
        "palette_scanned_at",
        "dominant_hue",
        "dominant_sat",
        "dominant_lum",
    ] {
        assert!(has_column(&c, "assets", col).unwrap(), "列 {col} 应存在");
    }
    for idx in [
        "idx_assets_dominant_hue",
        "idx_assets_dominant_sat",
        "idx_assets_dominant_lum",
    ] {
        let n: i64 = c
            .query_row(
                "SELECT COUNT(*) FROM sqlite_master WHERE type='index' AND name=?1",
                [idx],
                |r| r.get(0),
            )
            .unwrap();
        assert_eq!(n, 1, "索引 {idx} 应存在");
    }
    let st: String = c
        .query_row("SELECT status FROM tag_facets WHERE key='color'", [], |r| {
            r.get(0)
        })
        .unwrap();
    assert_eq!(st, "inactive");

    // 幂等：重复执行不报错、不改变现状、hint 不重复追加
    migrate_v16(&c).unwrap();
    migrate_v16(&c).unwrap();
    let st2: String = c
        .query_row("SELECT status FROM tag_facets WHERE key='color'", [], |r| {
            r.get(0)
        })
        .unwrap();
    assert_eq!(st2, "inactive");
}

/// FX-01 回归：存量库（V15 + 已有 aiFacetConfigs）跑 V16 后，
/// settings 里 color 关 AI、style hint 追加一次且仅一次。
#[test]
fn v16_patches_settings_json_not_tag_facets_table() {
    let c = crate::db::init_memory().unwrap();
    let json = r#"{"aiFacetConfigs":[
            {"facetKey":"color","enabledForAi":true,"hint":"主色"},
            {"facetKey":"style","enabledForAi":true,"hint":"如胶片感"}]}"#;
    c.execute(
        "INSERT OR REPLACE INTO settings (key, value) VALUES ('app_settings', ?1)",
        [json],
    )
    .unwrap();

    migrate_v16(&c).unwrap();
    migrate_v16(&c).unwrap(); // 跑两次验幂等

    let raw: String = c
        .query_row(
            "SELECT value FROM settings WHERE key='app_settings'",
            [],
            |r| r.get(0),
        )
        .unwrap();
    let v: serde_json::Value = serde_json::from_str(&raw).unwrap();
    let arr = v["aiFacetConfigs"].as_array().unwrap();
    let color = arr.iter().find(|x| x["facetKey"] == "color").unwrap();
    assert_eq!(color["enabledForAi"], serde_json::Value::Bool(false));
    assert_eq!(color["visibleInWorkbench"], serde_json::Value::Bool(false));
    let style_hint = arr.iter().find(|x| x["facetKey"] == "style").unwrap()["hint"]
        .as_str()
        .unwrap();
    assert!(
        style_hint.contains("不包含颜色"),
        "style hint 应追加消歧说明，实际：{style_hint}"
    );
    assert_eq!(
        style_hint.matches("不包含颜色").count(),
        1,
        "重复执行不得重复追加"
    );
    // tag_facets 表不得因此长出 hint 列
    assert!(
        !has_column(&c, "tag_facets", "hint").unwrap(),
        "hint 属于 settings JSON，不是表列"
    );
}

/// FX-01 回归：无 app_settings 行（全新库尚未存过设置）时 V16 不报错。
#[test]
fn v16_no_settings_row_is_noop() {
    let c = crate::db::init_memory().unwrap();
    c.execute("DELETE FROM settings WHERE key='app_settings'", [])
        .unwrap();
    migrate_v16(&c).unwrap();
}

// ── FB5-05（§13.6）：V17 与一句话描述 ──

/// V17：三实体列 + FTS 三列 + trg_assets_au 升级为 UPDATE OF file_name, content_description；
/// 全新库迁移链直达 V17。
#[test]
fn v17_migrates_fresh_db_to_17() {
    let c = crate::db::init_memory().unwrap();
    let v: i64 = c
        .query_row("PRAGMA user_version", [], |r| r.get(0))
        .unwrap();
    assert!(v >= 17, "全新库应至少迁移到 V17，实际 {v}");

    assert!(has_column(&c, "assets", "content_description").unwrap());
    assert!(has_column(&c, "ai_suggestions", "suggested_description").unwrap());
    assert!(has_column(&c, "ai_suggestions", "confirmed_description").unwrap());
    assert!(has_column(&c, "fts_content", "content_description").unwrap());

    // FTS 虚表三列（+ rowid）
    let cols: Vec<String> = c
        .prepare("SELECT name FROM pragma_table_info('assets_fts')")
        .unwrap()
        .query_map([], |r| r.get(0))
        .unwrap()
        .map(|r| r.unwrap())
        .collect();
    assert_eq!(cols, vec!["file_name", "tag_names", "content_description"]);

    // trg_assets_au 明确包含 UPDATE OF file_name, content_description
    let sql: String = c
        .query_row(
            "SELECT sql FROM sqlite_master WHERE type='trigger' AND name='trg_assets_au'",
            [],
            |r| r.get(0),
        )
        .unwrap();
    assert!(
        sql.contains("UPDATE OF file_name, content_description"),
        "trg_assets_au 应为两列触发：{sql}"
    );
}

/// V17：描述写入 assets → 触发器同步 fts_content（bigram）→ FTS 可命中；
/// file_name 更新仍触发（回归）。
#[test]
fn v17_description_flows_into_fts() {
    let c = crate::db::init_memory().unwrap();
    // 插入素材（assets 触发器写 fts_content）
    c.execute(
            "INSERT INTO assets (file_path, file_name, content_description, file_ext, file_size, mime_type, created_at, modified_at) VALUES ('/a/1.jpg', 'IMG_1001.jpg', '夜晚树下多人合影', '.jpg', 100, 'image/jpeg', 1, 1)",
            [],
        )
        .unwrap();
    let fts_desc: String = c
        .query_row("SELECT content_description FROM fts_content", [], |r| {
            r.get(0)
        })
        .unwrap();
    assert_eq!(
        fts_desc, "夜 晚 树 下 多 人 合 影",
        "fts_content 应存 bigram 描述"
    );
    // FTS 命中
    let n: i64 = c
        .query_row(
            "SELECT COUNT(*) FROM assets_fts WHERE assets_fts MATCH '\"夜 晚\"'",
            [],
            |r| r.get(0),
        )
        .unwrap();
    assert_eq!(n, 1, "描述词应可被 FTS 命中");

    // 更新描述 → 触发器刷新
    c.execute(
        "UPDATE assets SET content_description = '白天海边合影' WHERE file_name = 'IMG_1001.jpg'",
        [],
    )
    .unwrap();
    let fts_desc2: String = c
        .query_row("SELECT content_description FROM fts_content", [], |r| {
            r.get(0)
        })
        .unwrap();
    assert_eq!(fts_desc2, "白 天 海 边 合 影");
    let n2: i64 = c
        .query_row(
            "SELECT COUNT(*) FROM assets_fts WHERE assets_fts MATCH '\"海 边\"'",
            [],
            |r| r.get(0),
        )
        .unwrap();
    assert_eq!(n2, 1);

    // 描述为空 → 回退空串，不报错
    c.execute(
        "UPDATE assets SET content_description = '' WHERE file_name = 'IMG_1001.jpg'",
        [],
    )
    .unwrap();
    let fts_desc3: String = c
        .query_row("SELECT content_description FROM fts_content", [], |r| {
            r.get(0)
        })
        .unwrap();
    assert_eq!(fts_desc3, "");
}

/// V17：重复跑迁移幂等；模拟「写完数据但未写 user_version=17」的中断 →
/// 重跑 migrate() 后虚表/触发器恢复、业务数据不丢。
#[test]
fn v17_idempotent_and_crash_recoverable() {
    let c = crate::db::init_memory().unwrap();
    c.execute(
            "INSERT INTO assets (file_path, file_name, content_description, file_ext, file_size, mime_type, created_at, modified_at) VALUES ('/a/2.jpg', 'keep.jpg', '保留描述', '.jpg', 100, 'image/jpeg', 1, 1)",
            [],
        )
        .unwrap();

    // 幂等：直接再跑两次（FTS5 外部内容表：重建后先 rebuild 一次，保证回填 UPDATE
    // 的 delete 命令命中既有行，否则 SQLITE_CORRUPT_VTAB(267)）
    migrate_v17(&c).unwrap();
    migrate_v17(&c).unwrap();

    // 模拟中断：数据已完成但 user_version 未写 17 → 下次启动重跑整条 migrate 链
    c.pragma_update(None, "user_version", 16).unwrap();
    crate::db::migrations::migrate(&c).unwrap();

    let v: i64 = c
        .query_row("PRAGMA user_version", [], |r| r.get(0))
        .unwrap();
    assert!(v >= 17, "重跑后应至少补写到 V17，实际 {v}");
    // 业务数据不丢
    let (keep, desc): (String, String) = c
        .query_row(
            "SELECT file_name, content_description FROM assets WHERE file_name='keep.jpg'",
            [],
            |r| Ok((r.get(0)?, r.get(1)?)),
        )
        .unwrap();
    assert_eq!(keep, "keep.jpg");
    assert_eq!(desc, "保留描述");
    // 虚表与触发器恢复（FTS 仍可命中）
    let n: i64 = c
        .query_row(
            "SELECT COUNT(*) FROM assets_fts WHERE assets_fts MATCH '\"保 留\"'",
            [],
            |r| r.get(0),
        )
        .unwrap();
    assert_eq!(n, 1, "重跑后 FTS 应可命中描述");
}

// ── GPS 定位属性：V18 ──

/// V18：全新库迁移链直达 V18，assets 有 latitude/longitude 两列与各自索引；
/// 重复执行幂等。
#[test]
fn v18_adds_geo_columns_and_indexes() {
    let c = crate::db::init_memory().unwrap();
    let v: i64 = c
        .query_row("PRAGMA user_version", [], |r| r.get(0))
        .unwrap();
    assert!(v >= 18, "全新库应至少迁移到 V18（实际 {v}）");

    assert!(
        has_column(&c, "assets", "latitude").unwrap(),
        "latitude 列应存在"
    );
    assert!(
        has_column(&c, "assets", "longitude").unwrap(),
        "longitude 列应存在"
    );
    for idx in ["idx_assets_latitude", "idx_assets_longitude"] {
        let n: i64 = c
            .query_row(
                "SELECT COUNT(*) FROM sqlite_master WHERE type='index' AND name=?1",
                [idx],
                |r| r.get(0),
            )
            .unwrap();
        assert_eq!(n, 1, "索引 {idx} 应存在");
    }

    // 幂等：重复执行不报错、不重复建索引
    migrate_v18(&c).unwrap();
    migrate_v18(&c).unwrap();
    let n: i64 = c
        .query_row(
            "SELECT COUNT(*) FROM sqlite_master WHERE type='index' AND name='idx_assets_latitude'",
            [],
            |r| r.get(0),
        )
        .unwrap();
    assert_eq!(n, 1, "重复执行不得重复建索引");
}

/// V18：老素材无定位时两列为 NULL（向后兼容契约），可正常读写。
#[test]
fn v18_geo_columns_default_null_and_writable() {
    let c = crate::db::init_memory().unwrap();
    c.execute(
            "INSERT INTO assets (file_path, file_name, file_ext, file_size, mime_type, created_at, modified_at)
             VALUES ('/a/geo.jpg', 'geo.jpg', '.jpg', 100, 'image/jpeg', 1, 1)",
            [],
        )
        .unwrap();
    let (lat, lng): (Option<f64>, Option<f64>) = c
        .query_row(
            "SELECT latitude, longitude FROM assets WHERE file_name='geo.jpg'",
            [],
            |r| Ok((r.get(0)?, r.get(1)?)),
        )
        .unwrap();
    assert!(lat.is_none() && lng.is_none(), "老素材无定位时应为 NULL");
    c.execute(
        "UPDATE assets SET latitude = 30.25, longitude = 120.167 WHERE file_name='geo.jpg'",
        [],
    )
    .unwrap();
    let lat: f64 = c
        .query_row(
            "SELECT latitude FROM assets WHERE file_name='geo.jpg'",
            [],
            |r| r.get(0),
        )
        .unwrap();
    assert_eq!(lat, 30.25);
}

/// W0-8：V1 建库包事务 —— 首装失败可重跑，不得报 "table already exists" 永久阻断。
/// 模拟方式：先建一个只被 SCHEMA_V1 前段创建、且会与后续语句冲突的对象不可行（batch 非事务
/// 时中途失败依赖具体失败点），这里验证两个必要属性：
/// ① 全新库 migrate 成功且 user_version>=1；② SCHEMA_V1 整体以事务提交——
/// 用故意截断的 batch 在同款连接上验证「失败不落任何表」。
#[test]
fn fresh_install_is_transactional() {
    // ① 全新库正常建库
    let c = crate::db::init_memory().unwrap();
    let v: i64 = c
        .query_row("PRAGMA user_version", [], |r| r.get(0))
        .unwrap();
    assert!(v >= 1);
    let tables: i64 = c
        .query_row(
            "SELECT COUNT(*) FROM sqlite_master WHERE type='table'",
            [],
            |r| r.get(0),
        )
        .unwrap();
    assert!(tables > 1, "全新库应有完整表结构");

    // ② 半截 SQL 在事务里回滚后不留任何残留表（对照 V1 的建库方式）
    let c2 = mem();
    let tx = c2.unchecked_transaction().unwrap();
    let broken =
        "CREATE TABLE w0_t1 (id INTEGER PRIMARY KEY); CREATE TABLE w0_t1 (id INTEGER PRIMARY KEY);";
    assert!(tx.execute_batch(broken).is_err(), "重复建表必须报错");
    tx.rollback().unwrap_or(());
    let leftover: i64 = c2
        .query_row(
            "SELECT COUNT(*) FROM sqlite_master WHERE name LIKE 'w0_t%'",
            [],
            |r| r.get(0),
        )
        .unwrap();
    assert_eq!(leftover, 0, "事务失败后不得残留半截建表结果");
}

/// W1-1（V19）：四列 + 三索引幂等；新列有默认值不破坏旧行。
#[test]
fn v19_adds_columns_idempotent() {
    let c = crate::db::init_memory().unwrap();
    let v: i64 = c
        .query_row("PRAGMA user_version", [], |r| r.get(0))
        .unwrap();
    assert!(v >= 19);
    // 幂等：重复执行不报错、不重复建列
    migrate_v19(&c).unwrap();
    migrate_v19(&c).unwrap();
    let cols: Vec<String> = c
        .prepare("SELECT name FROM pragma_table_info('assets')")
        .unwrap()
        .query_map([], |r| r.get(0))
        .unwrap()
        .filter_map(|r| r.ok())
        .collect();
    for col in ["favorite", "rating", "user_rotation", "phash"] {
        assert!(cols.iter().any(|c| c == col), "缺少列 {col}");
    }
    // 索引存在
    let idx: i64 = c
        .query_row(
            "SELECT COUNT(*) FROM sqlite_master WHERE type='index' AND name IN
                 ('idx_assets_favorite','idx_assets_rating','idx_assets_phash')",
            [],
            |r| r.get(0),
        )
        .unwrap();
    assert_eq!(idx, 3);
}

/// W1-2（V20）：分面合表 —— input_mode 回填按 enabledForAi 映射、
/// hint 并入 description、purpose/technical 0 标签修正为 manual_only、JSON 侧清空。幂等。
#[test]
fn v20_facet_merge_idempotent_and_maps_correctly() {
    let c = crate::db::init_memory().unwrap();
    // 当前建库默认不再播种这两个分类；在此显式造出 V20 前的旧系统行，
    // 继续覆盖旧库迁移行为，而不依赖新库带有已移除的默认分类。
    insert_legacy_manual_system_facet(&c, "purpose", "用途", "稳定的发布或设计用途", 3, 30);
    insert_legacy_manual_system_facet(
        &c,
        "technical",
        "可用性/技术特征",
        "透明背景、可裁切等非文件格式属性",
        4,
        90,
    );
    c.execute(
        "UPDATE tag_facets SET cfg_ai_assignable=1, input_mode='ai_and_manual'
              WHERE key IN ('purpose', 'technical')",
        [],
    )
    .unwrap();
    // init_memory 已跑到最新版本（V20 已应用）。构造旧 JSON 侧再手动重跑 migrate_v20 验证幂等。
    // 注意 get_settings 会自动充实默认 ai_facet_configs（normalize_ai_facet_defaults），
    // save_settings 已 skip_serializing 该字段 → 直接写原始 JSON 才能模拟老库。
    // color 的 description 在建库链路（ensure_color_facet_config）已含默认 hint，
    // 重置为短版以验证 migrate_v20 的 hint 拼接逻辑。
    c.execute(
        "UPDATE tag_facets SET description = '主色、色调与色彩关系' WHERE key = 'color'",
        [],
    )
    .unwrap();
    let old_json =
        r#"{"aiFacetConfigs":[{"facetKey":"color","hint":"主色由算法呈现","enabledForAi":false}]}"#;
    c.execute(
        "INSERT INTO settings (key, value) VALUES ('app_settings', ?1)
             ON CONFLICT(key) DO UPDATE SET value = excluded.value",
        [old_json],
    )
    .unwrap();
    migrate_v20(&c).unwrap();
    migrate_v20(&c).unwrap(); // 幂等：description 不重复拼接
                              // color → manual_only；description 含 hint
    let (mode, desc): (String, String) = c
        .query_row(
            "SELECT input_mode, description FROM tag_facets WHERE key='color'",
            [],
            |r| Ok((r.get(0)?, r.get(1)?)),
        )
        .unwrap();
    assert_eq!(mode, "manual_only");
    assert!(
        desc.contains("主色由算法呈现"),
        "hint 应并入 description: {desc}"
    );
    let count = desc.matches("主色由算法呈现").count();
    assert_eq!(count, 1, "重跑不得重复拼接 hint");
    // purpose/technical（系统 + 0 标签）→ manual_only；custom 保持列默认 ai_and_manual
    for key in ["purpose", "technical"] {
        let m: String = c
            .query_row(
                "SELECT input_mode FROM tag_facets WHERE key=?1",
                [key],
                |r| r.get(0),
            )
            .unwrap();
        assert_eq!(m, "manual_only", "{key} 应为 manual_only");
    }
    let custom: String = c
        .query_row(
            "SELECT input_mode FROM tag_facets WHERE key='custom'",
            [],
            |r| r.get(0),
        )
        .unwrap();
    assert_eq!(
        custom, "ai_and_manual",
        "custom 是 AI 未知词落脚点，保持默认"
    );
    // JSON 侧已清空（直接读原始 JSON：get_settings 会自动重建默认配置，不适合断言持久化状态）
    let raw: String = c
        .query_row(
            "SELECT value FROM settings WHERE key='app_settings'",
            [],
            |r| r.get(0),
        )
        .unwrap();
    assert!(
        !raw.contains("aiFacetConfigs") || raw.contains(r#""aiFacetConfigs":[]"#),
        "aiFacetConfigs 应回填后清空，实际 JSON: {raw}"
    );
}

// ═══════════════ F1：V22a 无条件迁移段 ═══════════════

/// V22a 跑两遍结果一致（幂等可重入）。
#[test]
fn v22a_adds_columns_idempotent() {
    let c = crate::db::init_memory().unwrap();
    // 首次已由 migrate() 完成；再跑一次迁移（幂等：列已存在、触发器 IF NOT EXISTS）
    migrate_v22a(&c).unwrap();
    // 五列齐备
    for col in [
        "cfg_visible_in_navigation",
        "cfg_manual_assignable",
        "cfg_ai_assignable",
        "cfg_searchable",
        "facet_kind",
    ] {
        assert!(has_column(&c, "tag_facets", col).unwrap(), "{col} 应存在");
    }
    // asset_tags.review_state + ai_batches/ai_suggestions 溯源列
    assert!(has_column(&c, "asset_tags", "review_state").unwrap());
    assert!(has_column(&c, "ai_batches", "model_id").unwrap());
    assert!(has_column(&c, "ai_suggestions", "raw_response").unwrap());
    // 触发器存在（环/深度）
    let n: i64 = c
            .query_row(
                "SELECT COUNT(*) FROM sqlite_master WHERE type='trigger'
                  AND name IN ('trg_tags_no_cycle','trg_tags_max_depth_au','trg_tags_max_depth_ai')",
                [],
                |r| r.get(0),
            )
            .unwrap();
    assert_eq!(n, 3, "三个约束触发器应存在");
    // schema_features 登记
    let guard: i64 = c
        .query_row(
            "SELECT enabled FROM schema_features WHERE feature='tag_cycle_guard'",
            [],
            |r| r.get(0),
        )
        .unwrap();
    assert_eq!(guard, 1, "tag_cycle_guard 应登记为启用");
}

/// V22a 回填：input_mode='manual_only' → cfg_ai_assignable=0（active/inactive 都算）。
#[test]
fn v22a_backfills_cfg_from_input_mode() {
    let c = crate::db::init_memory().unwrap();
    // 实测库语义：color 是 inactive + manual_only → cfg_ai_assignable=0
    let (mode, status, ai): (String, String, i64) = c
        .query_row(
            "SELECT input_mode, status, cfg_ai_assignable FROM tag_facets WHERE key='color'",
            [],
            |r| Ok((r.get(0)?, r.get(1)?, r.get(2)?)),
        )
        .unwrap();
    assert_eq!(mode, "manual_only");
    assert_eq!(status, "inactive");
    assert_eq!(ai, 0, "manual_only 分面 cfg_ai_assignable 应为 0");
    // active + ai_and_manual 保持 1
    let custom_ai: i64 = c
        .query_row(
            "SELECT cfg_ai_assignable FROM tag_facets WHERE key='custom'",
            [],
            |r| r.get(0),
        )
        .unwrap();
    assert_eq!(custom_ai, 1);
}

/// F1-c：环创建被拒绝（UPDATE parent_id 到自己的后代）。
#[test]
fn cycle_creation_rejected() {
    let c = crate::db::init_memory().unwrap();
    let id_a: i64 = c
        .query_row(
            "INSERT INTO tags (name, facet_key) VALUES ('A','custom') RETURNING id",
            [],
            |r| r.get(0),
        )
        .unwrap();
    let id_b: i64 = c
        .query_row(
            "INSERT INTO tags (name, parent_id, facet_key) VALUES ('B',?1,'custom') RETURNING id",
            [id_a],
            |r| r.get(0),
        )
        .unwrap();
    let id_c: i64 = c
        .query_row(
            "INSERT INTO tags (name, parent_id, facet_key) VALUES ('C',?1,'custom') RETURNING id",
            [id_b],
            |r| r.get(0),
        )
        .unwrap();
    // 把 A 挂到 C 下 → 环
    let err = c
        .execute(
            "UPDATE tags SET parent_id=?1 WHERE id=?2",
            rusqlite::params![id_c, id_a],
        )
        .unwrap_err();
    assert!(err.to_string().contains("循环"), "应报环错误：{err}");
}

/// F1-c：新父深度 6 + 被移动子树高度 4 = 10 层 → 拒绝（不能只查新父深度）。
#[test]
fn move_subtree_respects_max_depth() {
    let c = crate::db::init_memory().unwrap();
    // 深链 6 层（0..=5，anchor0 是根，anchor5 深度 5）作新父的锚
    let mut anchor: i64 = 0;
    for i in 0..6 {
        anchor = c
                .query_row(
                    "INSERT INTO tags (name, parent_id, facet_key) VALUES (?1, ?2, 'custom') RETURNING id",
                    rusqlite::params![format!("anchor{i}"), if i == 0 { Option::<i64>::None } else { Some(anchor) }],
                    |r| r.get(0),
                )
                .unwrap();
    }
    // 另起 4 层子树：sub_root（顶部）→ sub1 → sub2 → sub3
    let sub_root: i64 = c
        .query_row(
            "INSERT INTO tags (name, facet_key) VALUES ('sub_root','custom') RETURNING id",
            [],
            |r| r.get(0),
        )
        .unwrap();
    let mut child = sub_root;
    for i in 1..4 {
        child = c
                .query_row(
                    "INSERT INTO tags (name, parent_id, facet_key) VALUES (?1, ?2, 'custom') RETURNING id",
                    rusqlite::params![format!("sub{i}"), child],
                    |r| r.get(0),
                )
                .unwrap();
    }
    // 把子树**顶部**（sub_root，高 4 含自身）挂到 anchor5（深 6）下
    // → anc(新父)=6 + des(sub_root 子树)=3 → 6+3=9 > 8 → 拒绝
    let err = c
        .execute(
            "UPDATE tags SET parent_id=?1 WHERE id=?2",
            rusqlite::params![anchor, sub_root],
        )
        .unwrap_err();
    assert!(
        err.to_string().contains("层级") || err.to_string().contains("8 层"),
        "应报深度错误：{err}"
    );
}

/// F1-c：新节点插到深 8 的父下 → 拒绝。
#[test]
fn insert_at_max_depth_rejected() {
    let c = crate::db::init_memory().unwrap();
    let mut parent: i64 = 0;
    for i in 0..8 {
        parent = c
                .query_row(
                    "INSERT INTO tags (name, parent_id, facet_key) VALUES (?1, ?2, 'custom') RETURNING id",
                    rusqlite::params![format!("n{i}"), if i == 0 { Option::<i64>::None } else { Some(parent) }],
                    |r| r.get(0),
                )
                .unwrap();
    }
    // parent 深 8（0..=7 = 8 层，最深的那个 depth=7），子节点 depth=8 ≥ 8 → 拒绝
    let err = c
        .execute(
            "INSERT INTO tags (name, parent_id, facet_key) VALUES ('too_deep', ?1, 'custom')",
            [parent],
        )
        .unwrap_err();
    assert!(
        err.to_string().contains("8 层") || err.to_string().contains("层级"),
        "应报深度错误：{err}"
    );
}

/// F1-c：跨分面挂父被拒绝（INSERT）。
#[test]
fn parent_facet_mismatch_rejected_on_insert() {
    let c = crate::db::init_memory().unwrap();
    let scene_id: i64 = c
            .query_row("SELECT id FROM tags WHERE facet_key='scene' AND name='scene' OR facet_key='scene' LIMIT 1", [], |r| r.get(0))
            .ok()
            .unwrap_or_else(|| {
                c.query_row(
                    "INSERT INTO tags (name, facet_key) VALUES ('场景根','scene') RETURNING id",
                    [],
                    |r| r.get(0),
                )
                .unwrap()
            });
    // 用 people 分面的标签挂到 scene 下
    let err = c
        .execute(
            "INSERT INTO tags (name, parent_id, facet_key) VALUES ('错面', ?1, 'people')",
            [scene_id],
        )
        .unwrap_err();
    assert!(
        err.to_string().contains("同一分面"),
        "应报同分面错误：{err}"
    );
}

/// F1-d 兜底：手工造环（绕过触发器）后 list_tree / total_count 不挂死。
#[test]
fn recursive_cte_terminates_on_existing_cycle() {
    let c = crate::db::init_memory().unwrap();
    let id_a: i64 = c
        .query_row(
            "INSERT INTO tags (name, facet_key) VALUES ('CA','custom') RETURNING id",
            [],
            |r| r.get(0),
        )
        .unwrap();
    let id_b: i64 = c
        .query_row(
            "INSERT INTO tags (name, parent_id, facet_key) VALUES ('CB',?1,'custom') RETURNING id",
            [id_a],
            |r| r.get(0),
        )
        .unwrap();
    // 直接改 SQL 造环：B 的父已是 A，再把 A 的父改成 B（绕过触发器：先删触发器）
    c.execute_batch("DROP TRIGGER trg_tags_no_cycle; DROP TRIGGER trg_tags_max_depth_au;")
        .unwrap();
    c.execute(
        "UPDATE tags SET parent_id=?1 WHERE id=?2",
        rusqlite::params![id_b, id_a],
    )
    .unwrap();
    // 另加一个正常根，保证 list_tree 顶层有内容（环节点成对互为父子，无根）
    c.execute(
        "INSERT INTO tags (name, facet_key) VALUES ('正常根','custom')",
        [],
    )
    .unwrap();
    // list_tree 不应挂死（深度上限让递归终止）
    let tree = super::super::tags::list_tree(&c).unwrap();
    assert!(!tree.is_empty(), "至少应有正常根节点");
    // total_count 也不挂死
    let _ = super::super::tags::total_count(&c, id_a).unwrap();
}

/// V22a 回填守护：ai_suggestion_items decision in (accepted,modified) 的关联
/// → review_state='ai_reviewed'（ReplaceAiOnly 不误删）。
#[test]
fn v22_backfill_marks_existing_confirmed_as_reviewed() {
    let c = crate::db::init_memory().unwrap();
    // 素材 + 标签
    let asset_id: i64 = c
            .query_row(
                "INSERT INTO assets (file_path, file_name, file_ext, file_size, mime_type, created_at, modified_at) VALUES ('/x/1.jpg','1.jpg','jpg',1,'image/jpeg',1,1) RETURNING id",
                [],
                |r| r.get(0),
            )
            .unwrap();
    let tag_id: i64 = c
            .query_row("INSERT INTO tags (name, normalized_name, facet_key) VALUES ('海边','海边','scene') RETURNING id", [], |r| r.get(0))
            .unwrap();
    // 构造「已确认」的 AI 链路：batch + suggestion + item(accepted)
    let batch: i64 = c
            .query_row(
                "INSERT INTO ai_batches (status, mode, total, processed, confirmed, created_at) VALUES ('done','cloud',1,1,1,1) RETURNING id",
                [],
                |r| r.get(0),
            )
            .unwrap();
    let sugg: i64 = c
            .query_row(
                "INSERT INTO ai_suggestions (batch_id, asset_id, suggested_tags, status, created_at) VALUES (?1,?2,'[]','confirmed',1) RETURNING id",
                rusqlite::params![batch, asset_id],
                |r| r.get(0),
            )
            .unwrap();
    c.execute(
            "INSERT INTO ai_suggestion_items (suggestion_id, facet_key, raw_name, normalized_name, tag_id, decision, created_at) VALUES (?1,'scene','海边','海边',?2,'accepted',1)",
            rusqlite::params![sugg, tag_id],
        )
        .unwrap();
    // AI 来源关联（review_state 默认 ai_unreviewed）
    c.execute(
            "INSERT INTO asset_tags (asset_id, tag_id, source, created_at, source_batch_id) VALUES (?1,?2,'ai_cloud',1,?3)",
            rusqlite::params![asset_id, tag_id, batch],
        )
        .unwrap();
    // 手工来源另一条 → manual
    let tag_manual: i64 = c
            .query_row("INSERT INTO tags (name, normalized_name, facet_key) VALUES ('人像','人像','subject') RETURNING id", [], |r| r.get(0))
            .unwrap();
    c.execute(
        "INSERT INTO asset_tags (asset_id, tag_id, source, created_at) VALUES (?1,?2,'manual',1)",
        rusqlite::params![asset_id, tag_manual],
    )
    .unwrap();
    // 再跑一次 V22a（幂等）触发回填 UPDATE
    migrate_v22a(&c).unwrap();
    let state: String = c
        .query_row(
            "SELECT review_state FROM asset_tags WHERE tag_id=?1",
            [tag_id],
            |r| r.get(0),
        )
        .unwrap();
    assert_eq!(state, "ai_reviewed", "已确认的 AI 标签应回填为 ai_reviewed");
    let manual_state: String = c
        .query_row(
            "SELECT review_state FROM asset_tags WHERE tag_id=?1",
            [tag_manual],
            |r| r.get(0),
        )
        .unwrap();
    assert_eq!(manual_state, "manual");
}

#[test]
fn legacy_manual_only_migration_remains_one_time_for_existing_rows() {
    let c = crate::db::init_memory().unwrap();
    for (key, name, description, max_items, sort_order) in [
        ("purpose", "用途", "稳定的发布或设计用途", 3, 30),
        (
            "technical",
            "可用性/技术特征",
            "透明背景、可裁切等非文件格式属性",
            4,
            90,
        ),
    ] {
        c.execute(
                "INSERT INTO tag_facets
                   (key, display_name, description, selection_mode, max_items, sort_order,
                    is_system, status, applies_to, created_at, updated_at, cfg_ai_assignable, input_mode)
                 VALUES (?1, ?2, ?3, 'multi', ?4, ?5, 1, 'active', 'all', 1, 1, 1, 'ai_and_manual')",
                rusqlite::params![key, name, description, max_items, sort_order],
            )
            .unwrap();
    }
    c.execute(
        "DELETE FROM settings WHERE key='manual_only_system_facets_v1'",
        [],
    )
    .unwrap();
    for key in ["purpose", "technical"] {
        assert_eq!(
            crate::db::tag_facets::get(&c, key).unwrap().input_mode,
            "ai_and_manual"
        );
    }
    migrate_manual_only_system_facets(&c).unwrap();
    for key in ["purpose", "technical"] {
        let ai: i64 = c
            .query_row(
                "SELECT cfg_ai_assignable FROM tag_facets WHERE key=?1",
                [key],
                |r| r.get(0),
            )
            .unwrap();
        assert_eq!(ai, 0, "{key} 首次迁移后应为人工填写");
    }

    // 用户后来主动移回 AI 组；启动时重跑无条件迁移段不得覆盖用户选择。
    c.execute(
        "UPDATE tag_facets SET cfg_ai_assignable=1, input_mode='ai_and_manual' WHERE key='purpose'",
        [],
    )
    .unwrap();
    migrate_manual_only_system_facets(&c).unwrap();
    let ai: i64 = c
        .query_row(
            "SELECT cfg_ai_assignable FROM tag_facets WHERE key='purpose'",
            [],
            |r| r.get(0),
        )
        .unwrap();
    assert_eq!(ai, 1, "一次性迁移不得在后续启动覆盖用户设置");
}

fn insert_legacy_manual_system_facet(
    conn: &Connection,
    key: &str,
    display_name: &str,
    description: &str,
    max_items: i64,
    sort_order: i64,
) {
    conn.execute(
            "INSERT INTO tag_facets
               (key, display_name, description, selection_mode, max_items, sort_order,
                is_system, status, applies_to, created_at, updated_at,
                cfg_visible_in_navigation, cfg_manual_assignable, cfg_ai_assignable,
                cfg_searchable, facet_kind, input_mode)
             VALUES (?1, ?2, ?3, 'multi', ?4, ?5, 1, 'active', 'all', 1, 1, 1, 1, 0, 1, 'tag', 'manual_only')",
            rusqlite::params![key, display_name, description, max_items, sort_order],
        )
        .unwrap();
}

#[test]
fn legacy_manual_system_facets_are_removed_or_preserved_as_user_facets_idempotently() {
    let c = crate::db::init_memory().unwrap();
    insert_legacy_manual_system_facet(&c, "purpose", "用途", "稳定的发布或设计用途", 3, 30);
    insert_legacy_manual_system_facet(
        &c,
        "technical",
        "技术特征（已自定义）",
        "用户修改过的说明",
        4,
        90,
    );
    c.execute(
            "INSERT INTO tags (name, normalized_name, canonical_name, facet_key, is_system, status, sort_order)
             VALUES ('透明背景', '透明背景', '透明背景', 'technical', 0, 'active', 0)",
            [],
        )
        .unwrap();

    migrate_remove_legacy_manual_system_facets(&c).unwrap();
    assert!(crate::db::tag_facets::get(&c, "purpose").is_err());
    let technical = crate::db::tag_facets::get(&c, "technical").unwrap();
    assert!(!technical.is_system);
    assert_eq!(technical.display_name, "技术特征（已自定义）");
    assert_eq!(technical.description, "用户修改过的说明");
    let tag_count: i64 = c
        .query_row(
            "SELECT COUNT(*) FROM tags WHERE facet_key='technical'",
            [],
            |row| row.get(0),
        )
        .unwrap();
    assert_eq!(tag_count, 1, "迁移不得丢失用户已有标签");

    // 相同 key 后续由用户新建后，重复启动迁移不能再影响它。
    let purpose =
        crate::db::tag_facets::create(&c, "purpose", "我的用途", "自建说明", "multi", None, "all")
            .unwrap();
    migrate_remove_legacy_manual_system_facets(&c).unwrap();
    assert!(!crate::db::tag_facets::get(&c, "purpose").unwrap().is_system);
    assert!(
        !crate::db::tag_facets::get(&c, "technical")
            .unwrap()
            .is_system
    );
    assert_eq!(purpose.display_name, "我的用途");
}

#[test]
fn style_system_facet_removed_once_but_user_facet_is_preserved() {
    let c = crate::db::init_memory().unwrap();
    c.execute(
            "INSERT INTO tag_facets
               (key, display_name, description, selection_mode, sort_order, is_system, status, created_at, updated_at)
             VALUES ('style', '风格/氛围', '视觉风格与整体情绪', 'multi', 40, 1, 'active', 1, 1)",
            [],
        )
        .unwrap();
    c.execute(
            "INSERT INTO tags (name, normalized_name, canonical_name, facet_key, is_system, status, sort_order)
             VALUES ('未知', '未知', '未知', 'style', 0, 'active', 0)",
            [],
        )
        .unwrap();
    let asset_id: i64 = c
            .query_row(
                "INSERT INTO assets (file_path, file_name, file_ext, file_size, mime_type, created_at, modified_at)
                 VALUES ('/style.jpg', 'style.jpg', 'jpg', 1, 'image/jpeg', 1, 1) RETURNING id",
                [],
                |r| r.get(0),
            )
            .unwrap();
    let batch_id: i64 = c
        .query_row(
            "INSERT INTO ai_batches (status, mode, total, created_at)
                 VALUES ('done', 'cloud', 1, 1) RETURNING id",
            [],
            |r| r.get(0),
        )
        .unwrap();
    let suggestion_id: i64 = c
        .query_row(
            "INSERT INTO ai_suggestions
                   (batch_id, asset_id, suggested_tags, confirmed_tags, status, created_at)
                 VALUES (?1, ?2, '{\"style\":[\"未知\"],\"scene\":[\"海边\"]}',
                                      '{\"style\":[\"未知\"],\"scene\":[\"海边\"]}', 'confirmed', 1)
                 RETURNING id",
            rusqlite::params![batch_id, asset_id],
            |r| r.get(0),
        )
        .unwrap();
    // init_memory 已跑过全新库迁移；移除标记以模拟尚未执行本次清理的存量库。
    c.execute(
        "DELETE FROM settings WHERE key='style_facet_removed_v1'",
        [],
    )
    .unwrap();

    migrate_remove_style_facet(&c).unwrap();
    let count: i64 = c
        .query_row(
            "SELECT COUNT(*) FROM tag_facets WHERE key='style'",
            [],
            |r| r.get(0),
        )
        .unwrap();
    assert_eq!(count, 0, "历史系统 style 分面应被删除");
    let tag_count: i64 = c
        .query_row(
            "SELECT COUNT(*) FROM tags WHERE facet_key='style'",
            [],
            |r| r.get(0),
        )
        .unwrap();
    assert_eq!(tag_count, 0, "style 标签应随分面级联删除");
    let remaining: (Option<String>, Option<String>) = c
        .query_row(
            "SELECT json_extract(suggested_tags, '$.style'),
                        json_extract(confirmed_tags, '$.style')
                   FROM ai_suggestions WHERE id=?1",
            [suggestion_id],
            |r| Ok((r.get(0)?, r.get(1)?)),
        )
        .unwrap();
    assert_eq!(remaining, (None, None), "旧建议 JSON 中的 style 必须清理");
    let scene: String = c
        .query_row(
            "SELECT json_extract(suggested_tags, '$.scene[0]') FROM ai_suggestions WHERE id=?1",
            [suggestion_id],
            |r| r.get(0),
        )
        .unwrap();
    assert_eq!(scene, "海边", "清理 style 不得影响其他建议标签");

    // 迁移标记写入后，用户主动创建的同名自定义分面不得被后续启动再次删除。
    crate::db::tag_facets::create(&c, "style", "我的风格", "", "multi", None, "all").unwrap();
    migrate_remove_style_facet(&c).unwrap();
    let is_system: i64 = c
        .query_row(
            "SELECT is_system FROM tag_facets WHERE key='style'",
            [],
            |r| r.get(0),
        )
        .unwrap();
    assert_eq!(is_system, 0, "用户自定义 style 分面应保留");
}

// ── A6-03：任务队列认领索引 ──

/// 认领查询 `WHERE state='queued' AND phase='ready' ORDER BY created_at,operation_id LIMIT 1`
/// 必须有复合索引支撑；否则每次认领扫描整张 operations 并建临时 B 树，
/// backlog 越大越慢（a6_agent_performance 的 max 预算会因此抖动）。
#[test]
fn operations_ready_queue_index_exists_and_drives_claim_plan() {
    let c = crate::db::init_memory().unwrap();

    let count_index = |c: &rusqlite::Connection| -> i64 {
        c.query_row(
            "SELECT COUNT(*) FROM sqlite_master
              WHERE type='index' AND name='idx_operations_ready_queue'",
            [],
            |r| r.get(0),
        )
        .unwrap()
    };
    assert_eq!(count_index(&c), 1, "认领复合索引应存在");

    // 幂等：重复跑结构迁移不报错、不重复建索引。
    crate::db::plans::migrate_structure(&c).unwrap();
    crate::db::plans::migrate_structure(&c).unwrap();
    assert_eq!(count_index(&c), 1, "重复迁移不得重复建索引");

    // 造出足够多的排队行让优化器选择索引，再用 EXPLAIN QUERY PLAN 锁住计划。
    c.execute_batch(
        "WITH RECURSIVE n(i) AS (SELECT 0 UNION ALL SELECT i+1 FROM n WHERE i<199)
         INSERT INTO operations(operation_id,plan_id,principal_id,capability,
             idempotency_key,library_id,library_epoch,state,phase,revision,total,
             completed,failed,created_at,updated_at)
         SELECT 'op_'||i,'plan_'||i,'p','exports.submit','idem_'||i,'lib','epoch',
             'queued','ready',1,1,0,0,1700000000000+i,0 FROM n;
         WITH RECURSIVE n(i) AS (SELECT 0 UNION ALL SELECT i+1 FROM n WHERE i<199)
         INSERT INTO operation_steps(operation_id,step_id,ordinal,capability,state,
             phase,revision,total,completed,failed,created_at,updated_at)
         SELECT 'op_'||i,'step_'||i,0,'exports.submit','queued','ready',1,1,0,0,
             1700000000000+i,0 FROM n;
         ANALYZE;",
    )
    .unwrap();

    let mut statement = c
        .prepare(
            "EXPLAIN QUERY PLAN
             SELECT o.operation_id,o.capability
               FROM operations o
              WHERE o.state='queued' AND o.phase='ready'
                AND o.capability != 'tagging.submit'
                AND EXISTS (SELECT 1 FROM operation_steps s
                             WHERE s.operation_id=o.operation_id AND s.state='queued')
              ORDER BY o.created_at,o.operation_id
              LIMIT 1",
        )
        .unwrap();
    let plan: Vec<String> = statement
        .query_map([], |row| row.get::<_, String>(3))
        .unwrap()
        .collect::<Result<_, _>>()
        .unwrap();
    let joined = plan.join("\n");
    assert!(
        joined.contains("idx_operations_ready_queue"),
        "认领查询应使用复合索引，实际计划：\n{joined}"
    );
    assert!(
        !joined.contains("USE TEMP B-TREE FOR ORDER BY"),
        "有索引后不应再为 ORDER BY 建临时 B 树，实际计划：\n{joined}"
    );
}
