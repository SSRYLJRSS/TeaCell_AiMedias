use super::*;

// ════════════════════════════════════════════════════════════════════
// V22a（F1）无条件迁移段：分面能力矩阵 + 环/深度触发器 + review_state
// + AI 溯源列 + schema_features。不依赖数据干净，任何库都能安全推进。
//  ⚠ 新列一律 ALTER 追加；FACET_COLS / from_row 的索引跟着追加（铁律 2）
// ════════════════════════════════════════════════════════════════════

/// V22a 入口。推进 user_version=22 前必须完整成功；失败重启可重跑（幂等）。
pub(crate) fn migrate_v22a(conn: &Connection) -> AppResult<()> {
    let now = chrono::Utc::now().timestamp_millis();

    // ── F1-a：tag_facets 配置值列（记录用户意图，生命周期状态永不覆盖它们）──
    add_column_if_missing(
        conn,
        "tag_facets",
        "cfg_visible_in_navigation",
        "INTEGER NOT NULL DEFAULT 1",
    )?;
    add_column_if_missing(
        conn,
        "tag_facets",
        "cfg_manual_assignable",
        "INTEGER NOT NULL DEFAULT 1",
    )?;
    add_column_if_missing(
        conn,
        "tag_facets",
        "cfg_ai_assignable",
        "INTEGER NOT NULL DEFAULT 1",
    )?;
    add_column_if_missing(
        conn,
        "tag_facets",
        "cfg_searchable",
        "INTEGER NOT NULL DEFAULT 1",
    )?;
    add_column_if_missing(
        conn,
        "tag_facets",
        "facet_kind",
        "TEXT NOT NULL DEFAULT 'tag'",
    )?;

    // 回填：manual_only → 不参与 AI（active 或 inactive 都算，保留用户原配置）
    conn.execute(
        "UPDATE tag_facets SET cfg_ai_assignable = 0 WHERE input_mode = 'manual_only'",
        [],
    )?;

    // ── F1-c：环检测 + 深度上限 + 父子同分面触发器 ──
    conn.execute_batch(
        r#"
-- 环检测（UPDATE parent_id）
CREATE TRIGGER IF NOT EXISTS trg_tags_no_cycle
  BEFORE UPDATE OF parent_id ON tags
  WHEN new.parent_id IS NOT NULL AND EXISTS (
    WITH RECURSIVE anc(id, d) AS (
      SELECT new.parent_id, 0
      UNION ALL
      SELECT t.parent_id, a.d + 1 FROM tags t JOIN anc a ON t.id = a.id
       WHERE t.parent_id IS NOT NULL AND a.d < 12
    ) SELECT 1 FROM anc WHERE id = new.id
  )
BEGIN SELECT RAISE(ABORT, '不能把标签挂到自己的子标签下（会形成循环）'); END;

-- 深度检查（UPDATE）：新父深度 + 被移动子树高度（不能只查新父深度）
CREATE TRIGGER IF NOT EXISTS trg_tags_max_depth_au
  BEFORE UPDATE OF parent_id ON tags
  WHEN new.parent_id IS NOT NULL
   AND (
     (WITH RECURSIVE anc(id, d) AS (
        SELECT new.parent_id, 1
        UNION ALL SELECT t.parent_id, a.d + 1 FROM tags t JOIN anc a ON t.id = a.id
         WHERE t.parent_id IS NOT NULL AND a.d < 12
      ) SELECT MAX(d) FROM anc)
     +
     (WITH RECURSIVE des(id, d) AS (
        SELECT new.id, 0
        UNION ALL SELECT t.id, s.d + 1 FROM tags t JOIN des s ON t.parent_id = s.id
         WHERE s.d < 12
      ) SELECT MAX(d) FROM des)
   ) > 8
BEGIN SELECT RAISE(ABORT, '移动后标签层级会超过 8 层（含其下所有子标签）'); END;

-- 深度检查（INSERT）：新节点无子树，只查新父深度 + 1
CREATE TRIGGER IF NOT EXISTS trg_tags_max_depth_ai
  BEFORE INSERT ON tags
  WHEN new.parent_id IS NOT NULL
   AND (WITH RECURSIVE anc(id, d) AS (
          SELECT new.parent_id, 1
          UNION ALL SELECT t.parent_id, a.d + 1 FROM tags t JOIN anc a ON t.id = a.id
           WHERE t.parent_id IS NOT NULL AND a.d < 12
        ) SELECT MAX(d) FROM anc) >= 8
BEGIN SELECT RAISE(ABORT, '标签层级不能超过 8 层'); END;

-- 父子同分面（INSERT + UPDATE 双向）
CREATE TRIGGER IF NOT EXISTS trg_tags_parent_facet_ai
  BEFORE INSERT ON tags
  WHEN new.parent_id IS NOT NULL
   AND (SELECT facet_key FROM tags WHERE id = new.parent_id) != new.facet_key
BEGIN SELECT RAISE(ABORT, '子标签必须与父标签属于同一分面'); END;

CREATE TRIGGER IF NOT EXISTS trg_tags_parent_facet_au
  BEFORE UPDATE OF parent_id, facet_key ON tags
  WHEN new.parent_id IS NOT NULL
   AND (SELECT facet_key FROM tags WHERE id = new.parent_id) != new.facet_key
BEGIN SELECT RAISE(ABORT, '子标签必须与父标签属于同一分面'); END;
"#,
    )?;

    // ── F1-e：schema_features 能力表 ──
    conn.execute_batch(
        r#"
CREATE TABLE IF NOT EXISTS schema_features (
  feature     TEXT PRIMARY KEY,
  enabled     INTEGER NOT NULL,
  applied_at  INTEGER,
  blocked_by  TEXT
);
"#,
    )?;
    conn.execute(
        "INSERT OR REPLACE INTO schema_features VALUES ('tag_cycle_guard', 1, ?1, NULL)",
        [now],
    )?;
    conn.execute(
        "INSERT OR IGNORE INTO schema_features VALUES ('tag_unique_terms', 0, NULL, 'pending')",
        [],
    )?;
    conn.execute(
        "INSERT OR IGNORE INTO schema_features VALUES ('tag_facet_fk', 0, NULL, 'pending')",
        [],
    )?;
    conn.execute(
        "INSERT OR IGNORE INTO schema_features VALUES ('tag_facet_restrict_delete', 0, NULL, 'pending')",
        [],
    )?;

    // ── F1-f：asset_tags.review_state 三态（保守回填：把已确认的当已确认）──
    add_column_if_missing(
        conn,
        "asset_tags",
        "review_state",
        "TEXT NOT NULL DEFAULT 'ai_unreviewed'",
    )?;
    conn.execute_batch(
        "CREATE INDEX IF NOT EXISTS ix_at_review ON asset_tags(review_state, tag_id, asset_id);",
    )?;
    // ① 手工的（source='manual' 只在用户确认/手工打标时写，历史也如此）
    conn.execute(
        "UPDATE asset_tags SET review_state = 'manual' WHERE source = 'manual'",
        [],
    )?;
    // ② AI 的但有 accepted/modified 的 suggestion item → 用户确认过
    conn.execute(
        "UPDATE asset_tags SET review_state = 'ai_reviewed'
          WHERE source != 'manual' AND review_state = 'ai_unreviewed' AND EXISTS (
            SELECT 1 FROM ai_suggestion_items i
              JOIN ai_suggestions s ON s.id = i.suggestion_id
             WHERE s.asset_id = asset_tags.asset_id AND i.tag_id = asset_tags.tag_id
               AND i.decision IN ('accepted','modified'))",
        [],
    )?;

    // ── F1-g：AI 溯源列（数据层，A2 接线用）──
    add_column_if_missing(conn, "ai_batches", "model_id", "TEXT NOT NULL DEFAULT ''")?;
    add_column_if_missing(conn, "ai_batches", "model_version", "TEXT")?;
    add_column_if_missing(conn, "ai_batches", "profile_id", "TEXT NOT NULL DEFAULT ''")?;
    add_column_if_missing(
        conn,
        "ai_batches",
        "prompt_version",
        "TEXT NOT NULL DEFAULT ''",
    )?;
    add_column_if_missing(
        conn,
        "ai_batches",
        "request_config_hash",
        "TEXT NOT NULL DEFAULT ''",
    )?;
    add_column_if_missing(conn, "ai_batches", "request_config_json", "TEXT")?;
    add_column_if_missing(conn, "ai_suggestions", "raw_response", "TEXT")?;
    add_column_if_missing(conn, "ai_suggestions", "analysis_json", "TEXT")?;
    add_column_if_missing(
        conn,
        "ai_suggestions",
        "analysis_schema_version",
        "INTEGER NOT NULL DEFAULT 1",
    )?;

    // F4（与 F1 同文件，并入 V22a 执行）：FTS 触发器条件从 status 换成
    // cfg_searchable（停用分面的标签仍可搜 —— 语义变更），改完立即 rebuild（铁律 3）
    rebuild_fts_triggers_with_cond(
        conn,
        "AND EXISTS (SELECT 1 FROM tag_facets f WHERE f.key = t.facet_key AND f.cfg_searchable = 1)",
        "cfg_searchable",
    )?;
    conn.execute_batch("INSERT INTO assets_fts(assets_fts) VALUES('rebuild');")?;
    Ok(())
}

// ════════════════════════════════════════════════════════════════════
// V22b（F2）条件迁移段：tag_terms 统一词条表 + facet_key 四道防线 +
// facet_key 引用完整性 + 分面删除 RESTRICT。
//   ⚠ 不随 migrate() 自动执行 —— 依赖数据干净，由 apply_tag_constraints
//     命令在预检通过后调用；全部幂等可重入。
// ════════════════════════════════════════════════════════════════════

/// F2-b：tag_terms 建表 + 唯一约束 + 索引。
/// ⚠ normalized_term 必须是默认 BINARY 排序，不许加 COLLATE（next_prefix 依赖字节序）。
pub(crate) fn create_tag_terms_table(conn: &Connection) -> AppResult<()> {
    conn.execute_batch(
        r#"
CREATE TABLE IF NOT EXISTS tag_terms (
  tag_id          INTEGER NOT NULL REFERENCES tags(id) ON DELETE CASCADE,
  facet_key       TEXT    NOT NULL,
  normalized_term TEXT    NOT NULL,
  term            TEXT    NOT NULL,
  locale          TEXT    NOT NULL DEFAULT '',
  term_kind       TEXT    NOT NULL,
  is_searchable   INTEGER NOT NULL DEFAULT 1,
  created_at      INTEGER NOT NULL,
  PRIMARY KEY (tag_id, normalized_term, locale),
  CHECK (term_kind IN ('canonical','synonym','old_name','translation','typo'))
);
CREATE UNIQUE INDEX IF NOT EXISTS ux_terms ON tag_terms(facet_key, normalized_term, locale);
CREATE UNIQUE INDEX IF NOT EXISTS ux_terms_canonical
  ON tag_terms(tag_id, term_kind) WHERE term_kind = 'canonical';
CREATE INDEX IF NOT EXISTS ix_terms_lookup
  ON tag_terms(normalized_term, locale, facet_key);
"#,
    )?;
    Ok(())
}

/// F2-b：把现有 tags（canonical）与 tag_aliases 灌进 tag_terms。
/// 单事务。只在 tag_terms 为空（首次 apply）时执行 —— 已有数据说明之前成功过，
/// 重跑直接跳过（避免与「新写入的词条」混淆；也保证冲突时 INSERT 会真实报错，
/// 不因 OR IGNORE 静默吞掉 —— 冲突必须让预检拦住，而不是靠 IGNORE 掩盖）。
pub(crate) fn backfill_tag_terms(conn: &Connection) -> AppResult<()> {
    let existing: i64 = conn.query_row("SELECT COUNT(*) FROM tag_terms", [], |r| r.get(0))?;
    if existing > 0 {
        return Ok(());
    }
    let now = chrono::Utc::now().timestamp_millis();
    let tx = conn.unchecked_transaction()?;
    tx.execute(
        "INSERT INTO tag_terms
           (tag_id, facet_key, normalized_term, term, locale, term_kind, is_searchable, created_at)
         SELECT id, facet_key, COALESCE(normalized_name, lower(trim(name))),
                COALESCE(canonical_name, name), '', 'canonical', 1, ?1
           FROM tags WHERE status = 'active'",
        [now],
    )?;
    tx.execute(
        "INSERT INTO tag_terms
           (tag_id, facet_key, normalized_term, term, locale, term_kind, is_searchable, created_at)
         SELECT ta.tag_id, t.facet_key, ta.normalized_alias, ta.alias, ta.locale,
                ta.alias_type, ta.is_searchable, ta.created_at
           FROM tag_aliases ta JOIN tags t ON t.id = ta.tag_id
          WHERE t.status = 'active'",
        [],
    )?;
    tx.commit()?;
    Ok(())
}

/// F2-c：facet_key 一致性四道防线（触发器 ①②③；④ check 在 tags.rs 校验层）。
/// ⚠ 触发器 ① 与 ③ 的交互：① 是 AFTER UPDATE ON tags，它执行的 UPDATE tag_terms
///    会触发 ③ 的 BEFORE UPDATE —— 此时 tags.facet_key 已是新值，③ 校验通过，顺序安全。
///    若日后把 ① 改成 BEFORE 就会死锁式互斥（建表 SQL 上写明，防后人调整时机）。
pub(crate) fn create_terms_facet_defenses(conn: &Connection) -> AppResult<()> {
    conn.execute_batch(
        r#"
-- ① tags.facet_key 改动时自动同步 tag_terms（AFTER）
CREATE TRIGGER IF NOT EXISTS trg_terms_sync_facet
  AFTER UPDATE OF facet_key ON tags
BEGIN UPDATE tag_terms SET facet_key = new.facet_key WHERE tag_id = new.id; END;

-- ② 插入时校验（BEFORE INSERT）
CREATE TRIGGER IF NOT EXISTS trg_terms_facet_match_ai
  BEFORE INSERT ON tag_terms
  WHEN new.facet_key != (SELECT facet_key FROM tags WHERE id = new.tag_id)
BEGIN SELECT RAISE(ABORT, 'tag_terms.facet_key 必须与 tags.facet_key 一致'); END;

-- ③ 直接改 tag_terms.facet_key 时校验（BEFORE UPDATE）
CREATE TRIGGER IF NOT EXISTS trg_terms_facet_match_au
  BEFORE UPDATE OF facet_key ON tag_terms
  WHEN new.facet_key != (SELECT facet_key FROM tags WHERE id = new.tag_id)
BEGIN SELECT RAISE(ABORT, 'tag_terms.facet_key 必须与 tags.facet_key 一致'); END;
"#,
    )?;
    Ok(())
}

/// F2-d：facet_key 引用完整性 + 分面删除 RESTRICT。
/// ⚠ delete_facet 的级联必须在同一事务内先删 tags 再删 tag_facets（现有顺序已正确），
///   否则会被 trg_facets_restrict_delete 拦住。
pub(crate) fn create_facet_fk_guards(conn: &Connection) -> AppResult<()> {
    conn.execute_batch(
        r#"
CREATE TRIGGER IF NOT EXISTS trg_tags_facet_fk_ai
  BEFORE INSERT ON tags
  WHEN NOT EXISTS (SELECT 1 FROM tag_facets WHERE key = new.facet_key)
BEGIN SELECT RAISE(ABORT, '标签的 facet_key 指向不存在的分面'); END;

CREATE TRIGGER IF NOT EXISTS trg_tags_facet_fk_au
  BEFORE UPDATE OF facet_key ON tags
  WHEN NOT EXISTS (SELECT 1 FROM tag_facets WHERE key = new.facet_key)
BEGIN SELECT RAISE(ABORT, '标签的 facet_key 指向不存在的分面'); END;

CREATE TRIGGER IF NOT EXISTS trg_facets_restrict_delete
  BEFORE DELETE ON tag_facets
  WHEN EXISTS (SELECT 1 FROM tags WHERE facet_key = old.key)
     OR EXISTS (SELECT 1 FROM asset_facet_numbers WHERE facet_key = old.key)
BEGIN SELECT RAISE(ABORT, '该分面下还有标签或数值，请用 delete_tag_facet 命令'); END;
"#,
    )?;
    Ok(())
}

/// V22b 全套（F2-b/c/d）。调用方必须先跑预检（tags::detect_tag_conflicts）确认干净。
/// 幂等：全部 IF NOT EXISTS + INSERT OR IGNORE，可安全重跑。
/// 注：各子步骤内部自带事务（backfill_tag_terms），此处不再包外层事务防嵌套。
pub fn apply_v22b_constraints(conn: &Connection) -> AppResult<()> {
    create_tag_terms_table(conn)?;
    backfill_tag_terms(conn)?;
    create_terms_facet_defenses(conn)?;
    create_facet_fk_guards(conn)?;
    Ok(())
}

/// P0-4：gate 开启后重建 FTS 触发器与索引 —— 别名词源从 tag_aliases 切到 tag_terms，
/// 并全量 rebuild 对齐内容表。调用方必须在 set_feature("tag_unique_terms", true) 之后调用
/// （rebuild_fts_triggers_with_cond 按 feature 开关决定词源）。幂等可重跑。
pub fn rebuild_fts_triggers_for_gated_terms(conn: &Connection) -> AppResult<()> {
    rebuild_fts_triggers_with_cond(
        conn,
        "AND EXISTS (SELECT 1 FROM tag_facets f WHERE f.key = t.facet_key AND f.cfg_searchable = 1)",
        "cfg_searchable",
    )?;
    conn.execute_batch("INSERT INTO assets_fts(assets_fts) VALUES('rebuild');")?;
    Ok(())
}

/// 测试辅助：只建 tag_terms 表（不灌数据、不加防御触发器）。
pub fn create_tag_terms_table_for_test(conn: &Connection) -> AppResult<()> {
    create_tag_terms_table(conn)
}

/// 测试辅助：只建 facet_key 防御触发器。
pub fn create_terms_facet_defenses_for_test(conn: &Connection) -> AppResult<()> {
    create_terms_facet_defenses(conn)
}
