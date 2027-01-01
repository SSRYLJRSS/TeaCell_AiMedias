use super::*;
use super::{guards::*, types::*};

// ═══════════════ 词典（§9.2.1） ═══════════════

pub(crate) const DICT_MAX_PER_FACET: usize = 50;
pub(crate) const DICT_MAX_ALIASES: usize = 5;
pub(crate) const DICT_CHAR_CAP: usize = 6000;

/// 提取分面标签词典（§9.2.1）：只读 active 标签 + is_searchable=1 的别名；
/// 每分面最多 50 个规范标签、每标签最多 5 个别名；去除换行与控制字符；
/// 超字符上限时按分面公平截断（不让一个分面占满上下文）。
pub fn collect_tag_dictionary(
    conn: &Connection,
    facets: &[FacetPromptContext],
) -> AppResult<Vec<String>> {
    let mut per_facet: Vec<Vec<String>> = Vec::new();
    for f in facets {
        let mut stmt = conn.prepare(
            "SELECT t.id, t.name, p.name
               FROM tags t
              LEFT JOIN tags p ON p.id = t.parent_id
              WHERE t.facet_key = ?1 AND COALESCE(t.status,'active') = 'active'
              ORDER BY t.sort_order, t.id LIMIT ?2",
        )?;
        // 先收集行再读取别名，避免在同一个 SQLite statement 仍借用连接时
        // 重新查询 tag_terms/tag_aliases。
        let rows = stmt
            .query_map(
                rusqlite::params![f.key.as_str(), DICT_MAX_PER_FACET as i64],
                |r| {
                    Ok((
                        r.get::<_, i64>(0)?,
                        r.get::<_, String>(1)?,
                        r.get::<_, Option<String>>(2)?,
                    ))
                },
            )?
            .collect::<Result<Vec<_>, _>>()?;
        let mut lines = Vec::new();
        for (tag_id, name, parent) in rows {
            let name = sanitize_dict_text(&name);
            if name.is_empty() {
                continue;
            }
            let path = match parent
                .map(|value| sanitize_dict_text(&value))
                .filter(|value| !value.is_empty())
            {
                Some(parent) => format!("{parent} / {name}"),
                None => name.clone(),
            };
            let aliases = tags::searchable_aliases(conn, tag_id)?;
            let list: Vec<String> = aliases
                .into_iter()
                .take(DICT_MAX_ALIASES)
                .map(|s| sanitize_dict_text(s.trim()))
                .filter(|s| !s.is_empty())
                .collect();
            let line = if list.is_empty() {
                format!("{path} | term: {name}")
            } else {
                format!("{path} | term: {name} | aliases: {}", list.join(", "))
            };
            lines.push(line);
        }
        per_facet.push(lines);
    }

    // 公平截断：总字符超限时，迭代丢弃「当前最长的分面」的最后一行
    let mut total_chars: usize = per_facet.iter().flatten().map(|l| l.chars().count()).sum();
    while total_chars > DICT_CHAR_CAP {
        let mut longest = 0usize;
        for (i, lines) in per_facet.iter().enumerate() {
            if !lines.is_empty()
                && (longest == usize::MAX
                    || lines.iter().map(|l| l.chars().count()).sum::<usize>()
                        > per_facet[longest]
                            .iter()
                            .map(|l| l.chars().count())
                            .sum::<usize>())
            {
                longest = i;
            }
        }
        let Some(dropped) = per_facet[longest].pop() else {
            break;
        };
        total_chars -= dropped.chars().count();
    }
    Ok(per_facet.into_iter().flatten().collect())
}

pub(crate) fn sanitize_dict_text(s: &str) -> String {
    s.chars().filter(|c| !c.is_control()).collect()
}

// ═══════════════ 解析与网络请求 ═══════════════

/// 解析模型回复为 SearchIntentV2。兼容 {query:{...}} 包一层。
pub fn parse_intent(content: &str) -> AppResult<SearchIntentV2> {
    let trimmed = content.trim();
    let parsed: Option<serde_json::Value> = serde_json::from_str(trimmed).ok().or_else(|| {
        let start = trimmed.find('{')?;
        let end = trimmed.rfind('}')?;
        serde_json::from_str(&trimmed[start..=end]).ok()
    });
    let Some(v) = parsed else {
        return Err(AppError::msg("AI 未返回可解析的 JSON"));
    };
    let value = if v.get("query").is_some() && v.get("groups").is_none() {
        v.get("query").cloned().unwrap_or(v)
    } else {
        v
    };
    serde_json::from_value::<SearchIntentV2>(value)
        .map_err(|e| AppError::msg(format!("AI JSON 校验失败：{e}")))
}

/// S3：解析模型回复为 SearchIntentV3（含 preferred 加分项）。解包逻辑与 parse_intent 相同。
pub fn parse_intent_v3(content: &str) -> AppResult<SearchIntentV3> {
    let trimmed = content.trim();
    let parsed: Option<serde_json::Value> = serde_json::from_str(trimmed).ok().or_else(|| {
        let start = trimmed.find('{')?;
        let end = trimmed.rfind('}')?;
        serde_json::from_str(&trimmed[start..=end]).ok()
    });
    let Some(v) = parsed else {
        return Err(AppError::msg("AI 未返回可解析的 JSON"));
    };
    let value = if v.get("query").is_some() && v.get("groups").is_none() {
        v.get("query").cloned().unwrap_or(v)
    } else {
        v
    };
    serde_json::from_value::<SearchIntentV3>(value)
        .map_err(|e| AppError::msg(format!("AI JSON 校验失败：{e}")))
}

/// V3 → V2 视图：concepts 降为 V2（暂时丢弃 preferred；调用方在回写 V3 时保留它）。
/// 清洗/守卫复用 V2 全套函数。
pub fn v3_to_v2_view(intent: &SearchIntentV3) -> SearchIntentV2 {
    SearchIntentV2 {
        groups: intent
            .groups
            .iter()
            .map(|g| SearchGroupV2 {
                asset_type: g.asset_type.clone(),
                concepts: g
                    .concepts
                    .iter()
                    .map(|c| SearchConceptV2 {
                        text: c.text.clone(),
                        role: c.role.clone(),
                        facet_hint: c.facet_hint.clone(),
                        confidence: c.confidence,
                    })
                    .collect(),
                text_terms: g.text_terms.clone(),
                metadata: g.metadata.clone(),
                untagged_only: g.untagged_only,
            })
            .collect(),
        exclusions: intent
            .exclusions
            .iter()
            .map(|c| SearchConceptV2 {
                text: c.text.clone(),
                role: c.role.clone(),
                facet_hint: c.facet_hint.clone(),
                confidence: c.confidence,
            })
            .collect(),
        sort_by: intent.sort_by.clone(),
        sort_dir: intent.sort_dir.clone(),
    }
}

/// V2 → V3 组（concepts 提升为 V3 概念，necessity=Required；preferred 空）。
pub fn v2_group_to_v3(g: &SearchGroupV2) -> SearchGroupV3 {
    SearchGroupV3 {
        asset_type: g.asset_type.clone(),
        concepts: g
            .concepts
            .iter()
            .map(|c| SearchConceptV3 {
                text: c.text.clone(),
                role: c.role.clone(),
                facet_hint: c.facet_hint.clone(),
                confidence: c.confidence,
                necessity: Necessity::Required,
                weight: None,
                evidence: None,
                term_match: crate::db::tags::TermMatch::Alias,
            })
            .collect(),
        text_terms: g.text_terms.clone(),
        metadata: g.metadata.clone(),
        preferred_metadata: Vec::new(),
        untagged_only: g.untagged_only,
        preferred: Vec::new(),
    }
}

/// S3：V2 intent → V3 intent（不含 preferred；守卫后仍无加分项的路径用）。
pub fn v2_to_v3(intent: &SearchIntentV2) -> SearchIntentV3 {
    SearchIntentV3 {
        groups: intent.groups.iter().map(v2_group_to_v3).collect(),
        exclusions: intent
            .exclusions
            .iter()
            .map(|c| SearchConceptV3 {
                text: c.text.clone(),
                role: c.role.clone(),
                facet_hint: c.facet_hint.clone(),
                confidence: c.confidence,
                necessity: Necessity::Required,
                weight: None,
                evidence: None,
                term_match: crate::db::tags::TermMatch::Alias,
            })
            .collect(),
        sort_by: intent.sort_by.clone(),
        sort_dir: intent.sort_dir.clone(),
    }
}

/// S3 关键词兜底（V3 形态：整句进 textTerms scope=all）。
pub fn keyword_intent_v3(text: &str) -> SearchIntentV3 {
    SearchIntentV3 {
        groups: vec![SearchGroupV3 {
            asset_type: "all".into(),
            concepts: vec![],
            text_terms: vec![IntentTextTerm {
                text: text.trim().to_string(),
                scope: "all".into(),
            }],
            metadata: vec![],
            preferred_metadata: vec![],
            untagged_only: false,
            preferred: Vec::new(),
        }],
        exclusions: vec![],
        sort_by: None,
        sort_dir: None,
    }
}

// 网络 + 解析 + 校验：由调用方在短锁内收集 facets/dict 后，再在锁外调用本函数。
// 不持有 DB 锁；text 已由命令层校验长度。
//
// W6-2（§W6-2）三层降级：① strict 正常解析 → ② lenient 剔除非法项保留其余 + warning
// → ③ 关键词兜底（仅适用于已收到但无法使用的模型内容；服务请求错误在 request_intent 中返回）
// —— 已收到模型内容但无法解析时才使用关键词；服务请求失败必须如实反馈。
// ═══════════════ C-3：库能力注入（只告知，不改写） ═══════════════

/// 库能力摘要缓存（60s TTL，全局单库）。措辞必须是陈述事实而非禁令。
pub(crate) static CAPS_CACHE: Mutex<Option<(Instant, String)>> = Mutex::new(None);

/// 实时库能力摘要 —— 注入 user prompt 让模型预判哪些条件可能 0 结果。
/// 后端绝不做基于库统计的条件剔除（P5）；用户明确搜无结果条件 → 如实输出，系统解释。
pub fn library_capabilities(conn: &Connection) -> AppResult<String> {
    // cfg!(test)：测试构建下不走全局缓存 —— 每个测试是独立内存库，
    // 共享 static 会把上一个测试库的统计泄漏给下一个测试（并行交错）。
    if !cfg!(test) {
        if let Ok(guard) = CAPS_CACHE.lock() {
            if let Some((at, cached)) = guard.as_ref() {
                if at.elapsed().as_secs() < 60 {
                    return Ok(cached.clone());
                }
            }
        }
    }
    let (total, imgs, vids): (i64, i64, i64) = conn.query_row(
        &format!(
            "SELECT COUNT(*),
                    SUM(CASE WHEN a.mime_type LIKE 'image/%' THEN 1 ELSE 0 END),
                    SUM(CASE WHEN a.mime_type LIKE 'video/%' THEN 1 ELSE 0 END)
               FROM assets a WHERE a.deleted_at IS NULL AND {VERIFIED_ASSET_SCOPE}"
        ),
        [],
        |r| Ok((r.get(0)?, r.get(1).unwrap_or(0), r.get(2).unwrap_or(0))),
    )?;
    let gps: i64 = conn.query_row(
        &format!(
            "SELECT COUNT(*) FROM assets a
              WHERE a.deleted_at IS NULL AND {VERIFIED_ASSET_SCOPE}
                AND a.latitude IS NOT NULL AND a.longitude IS NOT NULL"
        ),
        [],
        |r| r.get(0),
    )?;
    let (taken_n, min_d, max_d): (i64, Option<String>, Option<String>) = conn.query_row(
        &format!(
            "SELECT COUNT(*), MIN(strftime('%Y-%m-%d', a.taken_at/1000,'unixepoch','localtime')),
                    MAX(strftime('%Y-%m-%d', a.taken_at/1000,'unixepoch','localtime'))
               FROM assets a
              WHERE a.deleted_at IS NULL AND {VERIFIED_ASSET_SCOPE}
                AND a.taken_at IS NOT NULL"
        ),
        [],
        |r| Ok((r.get(0)?, r.get(1)?, r.get(2)?)),
    )?;
    let (sz_min, sz_max): (Option<i64>, Option<i64>) = conn.query_row(
        &format!(
            "SELECT MIN(a.file_size), MAX(a.file_size) FROM assets a
              WHERE a.deleted_at IS NULL AND {VERIFIED_ASSET_SCOPE}"
        ),
        [],
        |r| Ok((r.get(0)?, r.get(1)?)),
    )?;
    let mut line = String::new();
    line.push_str("本库现状（供你判断哪些条件可能无结果，但用户明确要求时仍应输出）：\n");
    line.push_str(&format!("- {total} 张，图片 {imgs} / 视频 {vids}\n"));
    line.push_str(&format!("- 定位：{gps} 张有 GPS\n"));
    match (taken_n, min_d, max_d) {
        (0, _, _) => line.push_str("拍摄时间：0 张有值\n"),
        (n, Some(a), Some(b)) => {
            line.push_str(&format!("- 拍摄时间：{n} 张有值，范围 {a} ~ {b}\n"))
        }
        _ => line.push_str("- 拍摄时间：少量有值\n"),
    }
    match (sz_min, sz_max) {
        (Some(mn), Some(mx)) => line.push_str(&format!(
            "- 文件大小：{:.2} MB ~ {:.2} MB（= {} ~ {} 字节）\n",
            mn as f64 / 1048576.0,
            mx as f64 / 1048576.0,
            mn,
            mx
        )),
        _ => line.push_str("- 文件大小：无样本\n"),
    }
    let exts: Vec<(String, i64)> = {
        let mut stmt = conn.prepare(&format!(
            "SELECT COALESCE(lower(a.file_ext),'?') AS e, COUNT(*) c FROM assets a
              WHERE a.deleted_at IS NULL AND {VERIFIED_ASSET_SCOPE}
              GROUP BY e ORDER BY c DESC LIMIT 3"
        ))?;
        let rows = stmt
            .query_map([], |r| Ok((r.get::<_, String>(0)?, r.get::<_, i64>(1)?)))?
            .filter_map(|r| r.ok())
            .collect();
        rows
    };
    if !exts.is_empty() {
        let fmt = exts
            .iter()
            .map(|(e, c)| format!("{e} {c}"))
            .collect::<Vec<_>>()
            .join("、");
        line.push_str(&format!("- 格式：{fmt}\n"));
    }
    let tag_rows: Vec<(String, i64)> = {
        let mut stmt = conn.prepare(
            "SELECT t.facet_key, COUNT(DISTINCT t.id) c FROM tags t
              WHERE COALESCE(t.status,'active')='active' GROUP BY t.facet_key ORDER BY c DESC",
        )?;
        let rows = stmt
            .query_map([], |r| Ok((r.get::<_, String>(0)?, r.get::<_, i64>(1)?)))?
            .filter_map(|r| r.ok())
            .collect();
        rows
    };
    if !tag_rows.is_empty() {
        let n: i64 = tag_rows.iter().map(|(_, c)| c).sum();
        let parts = tag_rows
            .iter()
            .map(|(k, c)| format!("{k} {c}"))
            .collect::<Vec<_>>()
            .join(" / ");
        line.push_str(&format!("- 标签 {n} 个：{parts}\n"));
    }
    line.push_str("如果用户的条件在本库必然无结果，仍要如实输出该条件 —— 系统会解释原因。");
    if !cfg!(test) {
        if let Ok(mut guard) = CAPS_CACHE.lock() {
            *guard = Some((Instant::now(), line.clone()));
        }
    }
    Ok(line)
}

/// C-3：组装 user prompt（标签词典 + 分面说明 + 查询 + 库能力摘要）。
/// 抽成纯函数便于断言注入；capabilities 为空时不注入（短锁失败的静默降级路径）。
pub fn build_user_prompt(
    dict: &[String],
    facets: &[FacetPromptContext],
    text: &str,
    capabilities: &str,
) -> String {
    let mut user = String::from(
        "标签词典（父类 / 叶子 | term: 规范叶子名 | aliases: 可搜索别名）\n\
         路径仅用于判断语义归类；输出 concept.text 时只写 term 对应的叶子名。\n",
    );
    for t in dict {
        user.push_str(&format!("- {t}\n"));
    }
    user.push_str("\n分面说明\n");
    for f in facets {
        // P1：max_items=None = 数量不限 —— 必须与打标侧（ai_cloud build_user_prompt 的
        // 「数量不限」）同语义，绝不能把「不限」渲染成 max=3（模型会照抄成硬上限）。
        let max_desc = match f.max_items {
            Some(n) => format!("max={n}"),
            None => "max=不限（无数量上限）".to_string(),
        };
        user.push_str(&format!(
            "- {}(key={}) selection={} {max_desc}: {}\n",
            f.display_name,
            f.key,
            f.selection_mode,
            f.description // W2-1：hint 已并入 description（V20 合表）
        ));
    }
    user.push_str("\n用户查询：<query>");
    user.push_str(text);
    user.push_str("</query>\n请输出解析结果。");
    // C-3：库能力注入 —— 放在 prompt 末尾作为独立小节（只告知，不改写）
    if !capabilities.trim().is_empty() {
        user.push('\n');
        user.push_str(capabilities);
    }
    user
}

pub fn request_intent(
    cfg: &AiSettings,
    text: &str,
    facets: &[FacetPromptContext],
    dict: &[String],
    capabilities: &str,
) -> AppResult<(SearchIntentV3, Vec<String>)> {
    let cancel = AtomicBool::new(false);
    let deadline = Instant::now() + ai_cloud::AI_SEARCH_TOTAL_TIMEOUT;
    request_intent_with_control(
        cfg,
        text,
        facets,
        dict,
        capabilities,
        &cancel,
        deadline,
        &|_| {},
    )
}

#[allow(clippy::too_many_arguments)] // Preserve the single request snapshot and its cancellation/progress controls.
pub fn request_intent_with_control(
    cfg: &AiSettings,
    text: &str,
    facets: &[FacetPromptContext],
    dict: &[String],
    capabilities: &str,
    cancel: &AtomicBool,
    deadline: Instant,
    on_stage: &dyn Fn(AiSearchStage),
) -> AppResult<(SearchIntentV3, Vec<String>)> {
    ensure_search_active(cancel, deadline)?;
    let started = std::time::Instant::now();
    let profile = cfg
        .active()
        .ok_or_else(|| AppError::msg("请先在设置页添加 API 配置"))?;
    if profile.base_url.trim().is_empty() {
        return Err(AppError::msg("当前 API 配置缺少 base_url"));
    }
    tracing::info!(
        operation = "super_search_ai",
        stage = "request_start",
        model = %profile.model,
        query_chars = text.chars().count(),
        "AI 搜索解析开始"
    );

    let schema = intent_schema(facets);
    // SearchIntentV2 是机器协议；旧版用户覆盖字段只为读取兼容，不参与请求。
    let system = build_system_prompt(facets);
    let user = build_user_prompt(dict, facets, text, capabilities);

    // ① 请求层只对明确不支持的输出格式尝试下一协议层级；其余服务错误如实返回。
    // 只有 HTTP 成功后收到的空、非 JSON 或不合规模型内容才进入内容降级。
    let map_request_stage = |stage| match stage {
        ai_cloud::AiRequestStage::Queued => on_stage(AiSearchStage::Queued),
        ai_cloud::AiRequestStage::Requesting => on_stage(AiSearchStage::Requesting),
    };
    let (tier, raw) = match ai_cloud::request_text_json_with_control(
        profile,
        &system,
        &user,
        Some(schema.clone()),
        TextJsonTier::Structured,
        cancel,
        deadline,
        &map_request_stage,
    ) {
        Ok(v) => v,
        Err(e) => {
            tracing::warn!(
                operation = "super_search_ai",
                stage = "request_error",
                error_code = e.code(),
                duration_ms = started.elapsed().as_millis() as u64,
                "AI 搜索解析请求失败"
            );
            return Err(e);
        }
    };
    tracing::info!(
        operation = "super_search_ai",
        stage = "response_received",
        tier = ?tier,
        response_chars = raw.chars().count(),
        duration_ms = started.elapsed().as_millis() as u64,
        "AI 搜索解析响应已收到"
    );
    ensure_search_active(cancel, deadline)?;
    on_stage(AiSearchStage::Validating);
    if ai_cloud::is_degenerate_text(&raw) {
        // 持续乱码/复读：属模型能力问题而非配置问题 → 关键词兜底
        tracing::warn!(
            operation = "super_search_ai",
            stage = "degenerate_fallback",
            duration_ms = started.elapsed().as_millis() as u64,
            "AI 搜索解析返回异常文本，已降级为关键词"
        );
        return Ok(keyword_fallback_v3(text));
    }
    // ②/③/④：V3 解析（含 preferred evidence 守卫）+ lenient + 结构校验，全部失败落第 3 层
    let (mut intent, mut warnings) = degrade_parse_v3(&raw, text, facets);
    // 模型偶尔会把“最好/优先”短语里的规范标签放进 concepts。
    // 解析阶段拿不到数据库连接，但这里的 dictionary 正是同一轮请求读取的当前标签词典，
    // 可用于把“年轻”→“青年”这类别名安全地归回 preferred。
    warnings.retain(|warning| {
        warning != "原文包含偏好表达，但未能生成可选加分条件；未自动改写，请检查解析结果。"
    });
    warnings.extend(repair_misplaced_preferred(text, dict, &mut intent));
    warnings.extend(warn_missing_preferred(text, &intent.groups));
    tracing::info!(
        operation = "super_search_ai",
        stage = "request_done",
        warnings = warnings.len(),
        duration_ms = started.elapsed().as_millis() as u64,
        "AI 搜索解析完成"
    );
    Ok((intent, warnings))
}

pub(crate) fn keyword_fallback_v3(text: &str) -> (SearchIntentV3, Vec<String>) {
    (
        keyword_intent_v3(text),
        vec!["未能理解搜索条件，已按关键词搜索。".into()],
    )
}

/// W6-2：解析层三层降级的纯函数（不触网，单测直接打）。
/// ① strict 解析 → ② lenient 剔除非法项（sanitize_all）→ ③ 关键词兜底。
pub fn degrade_parse(
    raw: &str,
    text: &str,
    facets: &[FacetPromptContext],
) -> (SearchIntentV2, Vec<String>) {
    let mut intent = match parse_intent(raw) {
        Ok(i) => i,
        Err(_) => return keyword_fallback(text),
    };
    // lenient：部分剔除规则（W6-3），原则「能救一条算一条」
    let mut warnings = sanitize_all(&mut intent, facets);
    warnings.extend(warn_missing_explicit_metadata(text, &intent));
    // 只有排除项没有正向主体时，无法形成用户期望的搜索集合；按整句关键词兜底，
    // 避免「乱码 + 不要 X」退化成几乎全库的纯 mustNot 查询。
    if intent.groups.is_empty() {
        warnings.push("未能理解搜索条件，已按关键词搜索。".into());
        return (keyword_intent(text), warnings);
    }
    if let Err(e) = validate_intent(&intent, facets) {
        warnings.push(format!("解析结果不合规（{e}），已按关键词搜索。"));
        return (keyword_intent(text), warnings);
    }
    (intent, warnings)
}

/// S3：V3 解析层（V3→V2→关键词 三层降级）。
/// ① strict V3：parse SearchIntentV3（含 preferred/preferredMetadata）→ 每组跑软条件 evidence 守卫
///    → V3 侧清洗（concepts/preferred 都过 clean_concepts_v3）→ 转 V2 视图跑
///    sanitize_all_preserving_preferred + guard_intent + validate_intent（复用既有确定性守卫）
///    → 通过则保留 preferred 返回 V3。模型把偏好放进 concepts 的纠偏在 request_intent
///    中结合本轮标签词典执行，避免把规范名/别名误判为硬条件。
/// ② V3 解析失败 → 试 V2（把 preferred 当 concepts 的语义 = V2 JSON 无 preferred 字段）→ v2_to_v3。
/// ③ 都失败 → 关键词兜底（V3 形态）。永不 Err。
pub fn degrade_parse_v3(
    raw: &str,
    text: &str,
    facets: &[FacetPromptContext],
) -> (SearchIntentV3, Vec<String>) {
    let mut intent = match parse_intent_v3(raw) {
        Ok(i) => i,
        Err(_) => {
            // ② V3 失败 → V2（V2 JSON 本身无 preferred；degrade_parse 内部再落关键词）
            let (v2, w) = degrade_parse(raw, text, facets);
            return (v2_to_v3(&v2), w);
        }
    };
    // ① strict V3 路径
    let mut warnings: Vec<String> = Vec::new();
    // evidence 守卫（无效 preferred 只丢弃；绝不反向升级为 required）
    for g in &mut intent.groups {
        warnings.extend(guard_preferred(text, g));
    }
    // V3 侧概念清洗（preferred 与 concepts 同规则；空/句子化/停用词剔除）
    let mut total = 0usize;
    for g in &mut intent.groups {
        clean_concepts_v3(&mut g.concepts, &mut warnings, &mut total);
        clean_concepts_v3(&mut g.preferred, &mut warnings, &mut total);
    }
    clean_concepts_v3(&mut intent.exclusions, &mut warnings, &mut total);
    if total > 20 {
        warnings.push(format!(
            "条件概念较多（{total} 个），已按置信度优先截取 20 个。"
        ));
    }
    if intent.groups.is_empty() {
        warnings.push("未能理解搜索条件，已按关键词搜索。".into());
        return (keyword_intent_v3(text), warnings);
    }
    // 防止算法颜色的可选表达被模型误放进 required metadata。
    warnings.extend(repair_misplaced_preferred_hue(text, &mut intent.groups));
    for group in &mut intent.groups {
        warnings.extend(guard_preferred_metadata(text, group));
    }
    warnings.extend(warn_missing_preferred(text, &intent.groups));
    // V2 视图确定性守卫（assetType / OR 合并 / 组去重 / metadata 白名单编译）
    let mut v2_view = v3_to_v2_view(&intent);
    // V2 视图看不到 preferred；纯“最好有 X”查询虽然 filter 为空，仍必须保留
    // 这个占位 group，才能把 preferred 继续带到 SearchPlanV3.should。没有任何
    // preferred 时仍使用普通空组清理，避免畸形空 JSON 退化成全库查询。
    if intent
        .groups
        .iter()
        .any(|g| !g.preferred.is_empty() || !g.preferred_metadata.is_empty())
    {
        warnings.extend(sanitize_all_preserving_preferred(&mut v2_view, facets));
    } else {
        warnings.extend(sanitize_all(&mut v2_view, facets));
    }
    warnings.extend(guard_intent(text, &mut v2_view));
    warnings.extend(warn_missing_explicit_metadata_v3(text, &v2_view, &intent));
    if v2_view.groups.is_empty() {
        warnings.push("未能理解搜索条件，已按关键词搜索。".into());
        return (keyword_intent_v3(text), warnings);
    }
    if let Err(e) = validate_intent(&v2_view, facets) {
        warnings.push(format!("解析结果不合规（{e}），已按关键词搜索。"));
        return (keyword_intent_v3(text), warnings);
    }
    // 把 V2 视图的清洗结果（组数/assetType/组顺序）映射回 V3，保留 preferred
    // （sanitize_all 只剔 metadata/组；guard_intent 可能合并 OR 组 —— 按组序映射 concepts）
    if intent.groups.len() == v2_view.groups.len() {
        for (g3, g2) in intent.groups.iter_mut().zip(v2_view.groups.iter()) {
            g3.asset_type = g2.asset_type.clone();
            // 关键：sanitize_all 在 V2 视图上丢弃了编译不过的 metadata（如 gte 缺 value、
            // 未知 key、非法值），必须把清洗后的 metadata 回写 V3 —— 否则残缺条件仍留在 V3，
            // build_plan_from_v3 编译时会以「字段 x 的 op 需要 value」整体报错，拖垮整次 AI 解析。
            g3.metadata = g2.metadata.clone();
            // concepts 的 text/facet 已在 V2 清洗中 trim/去停用/去重 —— 直接替换
            //（preferred 不进 V2 视图，保留原 V3 值）
            g3.concepts = g2
                .concepts
                .iter()
                .map(|c| SearchConceptV3 {
                    text: c.text.clone(),
                    role: c.role.clone(),
                    facet_hint: c.facet_hint.clone(),
                    confidence: c.confidence,
                    necessity: Necessity::Required,
                    weight: None,
                    evidence: None,
                    term_match: crate::db::tags::TermMatch::Alias,
                })
                .collect();
        }
        intent.exclusions = v2_view
            .exclusions
            .iter()
            .map(|c| SearchConceptV3 {
                text: c.text.clone(),
                role: c.role.clone(),
                facet_hint: c.facet_hint.clone(),
                confidence: c.confidence,
                necessity: Necessity::Required,
                weight: None,
                evidence: None,
                term_match: crate::db::tags::TermMatch::Alias,
            })
            .collect();
    } else {
        // guard_intent 合并了组（无 OR 词多组 → 单 AND 组）。
        // 旧实现直接 v2_to_v3 重建，会把模型误拆到独立组里的 preferred 加分项全部丢弃、
        // 并经 concepts 通道升级成硬必须（「优先近景」被错误当成「必须近景」）。
        // 这里改为：合并必须条件的同时，把原各组 preferred 汇总保留为加分项。
        warnings.push("多组条件已合并为同时满足，其中的优先项仍按加分（不淘汰结果）处理。".into());
        let rescued_preferred: Vec<SearchConceptV3> =
            intent.groups.drain(..).flat_map(|g| g.preferred).collect();
        let mut merged = v2_to_v3(&v2_view);
        if !rescued_preferred.is_empty() {
            if let Some(g0) = merged.groups.get_mut(0) {
                // 互斥：已作为必须条件的同名概念不再重复加分
                let required: std::collections::HashSet<String> =
                    g0.concepts.iter().map(|c| c.text.clone()).collect();
                for c in rescued_preferred {
                    if !required.contains(&c.text) {
                        g0.preferred.push(c);
                    }
                }
            }
        }
        intent = merged;
    }
    (intent, warnings)
}

/// V3 概念清洗：与 clean_concepts（V2）同规则，保留 V3 特有字段（evidence/weight/term_match）。
pub(crate) fn clean_concepts_v3(
    concepts: &mut Vec<SearchConceptV3>,
    warnings: &mut Vec<String>,
    total: &mut usize,
) {
    let mut kept: Vec<SearchConceptV3> = Vec::new();
    for c in concepts.drain(..) {
        let mut text = c.text.trim().to_string();
        text = text
            .trim_matches(|ch: char| CONCEPT_EDGE_PUNCT.contains(&ch))
            .trim()
            .to_string();
        if text.is_empty() {
            continue;
        }
        if SEARCH_CONCEPT_STOPWORDS.iter().any(|w| *w == text) {
            continue;
        }
        if text.chars().count() > MAX_CONCEPT_CHARS {
            warnings.push(format!("「{text}」是句子而非原子概念，已忽略。"));
            continue;
        }
        let confidence = c.confidence.unwrap_or(0.0).clamp(0.0, 1.0);
        kept.push(SearchConceptV3 {
            text,
            role: c.role.trim().to_string(),
            facet_hint: c
                .facet_hint
                .as_ref()
                .map(|h| h.trim().to_string())
                .filter(|h| !h.is_empty()),
            confidence: Some(confidence),
            necessity: c.necessity,
            weight: c.weight.map(|w| w.clamp(0.5, 2.0)),
            evidence: c
                .evidence
                .as_ref()
                .map(|e| e.trim().to_string())
                .filter(|e| !e.is_empty()),
            term_match: c.term_match,
        });
        *total += 1;
    }
    *concepts = kept;
}

/// W6-2 第 3 层：关键词兜底 intent —— 整句进 textTerms(scope=all)，永不失败。
/// pub：命令层在 validate_expr 失败回退时也会构造兜底 intent 重新生成 expr。
pub fn keyword_intent(text: &str) -> SearchIntentV2 {
    SearchIntentV2 {
        groups: vec![SearchGroupV2 {
            asset_type: "all".into(),
            concepts: vec![],
            text_terms: vec![IntentTextTerm {
                text: text.trim().to_string(),
                scope: "all".into(),
            }],
            metadata: vec![],
            untagged_only: false,
        }],
        exclusions: vec![],
        sort_by: None,
        sort_dir: None,
    }
}

pub(crate) fn keyword_fallback(text: &str) -> (SearchIntentV2, Vec<String>) {
    (
        keyword_intent(text),
        vec!["未能理解搜索条件，已按关键词搜索。".into()],
    )
}

/// 判断 intent 是否处于关键词兜底态（命令层据此输出「按关键词搜索」解释文案）。
pub fn is_keyword_fallback(intent: &SearchIntentV2, text: &str) -> bool {
    intent.groups.len() == 1
        && intent.exclusions.is_empty()
        && intent.groups[0].asset_type == "all"
        && intent.groups[0].concepts.is_empty()
        && intent.groups[0].metadata.is_empty()
        && intent.groups[0].text_terms.len() == 1
        && intent.groups[0].text_terms[0].scope == "all"
        && intent.groups[0].text_terms[0].text.trim() == text.trim()
}

/// S3：V3 intent 的关键词兜底判定（V3 形态 —— 判断逻辑与 V2 相同，组可带空 preferred）。
pub fn is_keyword_fallback_v3(intent: &SearchIntentV3, text: &str) -> bool {
    is_keyword_fallback(&v3_to_v2_view(intent), text)
}

/// W6-3 部分解析剔除规则：能救一条算一条，全部不合法才落第 3 层。
/// 覆盖：sortBy / sortDir / assetType 非法→默认；单条 metadata 非法→剔除（复用 sanitize_metadata）；
/// concept.facetHint 未知→降级全分面搜索；空概念剔除；全空 group 剔除。
pub fn sanitize_all(intent: &mut SearchIntentV2, facets: &[FacetPromptContext]) -> Vec<String> {
    sanitize_all_with_options(intent, facets, false)
}

/// V3 解析专用清洗：V2 视图可能只有一个由 preferred 支撑的空 group，不能在
/// 丢失 preferred 的视图阶段把它删掉。普通 V2 调用仍使用 `sanitize_all` 的旧语义。
pub(crate) fn sanitize_all_preserving_preferred(
    intent: &mut SearchIntentV2,
    facets: &[FacetPromptContext],
) -> Vec<String> {
    sanitize_all_with_options(intent, facets, true)
}

pub(crate) fn sanitize_all_with_options(
    intent: &mut SearchIntentV2,
    facets: &[FacetPromptContext],
    preserve_empty_groups: bool,
) -> Vec<String> {
    let mut warnings = Vec::new();
    // sortBy 非法 → 默认（由命令层 sort_by unwrap_or created_at 兜底）
    if let Some(sb) = &intent.sort_by {
        if !is_valid_sort_by(sb) {
            warnings.push(format!("不支持的排序字段「{sb}」，已用默认排序。"));
            intent.sort_by = None;
        }
    }
    // sortDir 非法 → 默认 desc
    if let Some(sd) = &intent.sort_dir {
        if !matches!(sd.as_str(), "asc" | "desc") {
            warnings.push(format!("不支持的排序方向「{sd}」，已用默认排序。"));
            intent.sort_dir = None;
        }
    }
    // 每组的 assetType 非法 → all
    for g in &mut intent.groups {
        if !matches!(g.asset_type.as_str(), "all" | "image" | "video") {
            warnings.push(format!("不认识的类型「{}」，已改为全部。", g.asset_type));
            g.asset_type = "all".into();
        }
        // concept.facetHint 未知 → 清掉（降级全分面搜索），保留 concept 本体
        let known_keys: Vec<&str> = facets.iter().map(|f| f.key.as_str()).collect();
        for c in &mut g.concepts {
            if let Some(h) = &c.facet_hint {
                if !known_keys.contains(&h.as_str()) {
                    warnings.push(format!(
                        "「{}」的分类提示不在当前分类列表中，已按全部分类搜索。",
                        c.text
                    ));
                    c.facet_hint = None;
                }
            }
        }
    }
    // 单条 metadata 非法 → 剔除该条（已有逻辑）
    warnings.extend(sanitize_metadata(intent));
    // 空概念 text / 空 textTerm 剔除；清空后的 group（concepts+textTerms+metadata 全空）剔除。
    // 注意：纯素材类型组（assetType=image/video，如「视频素材」「照片」）必须保留 ——
    // 漏算 asset_type 会把最基础的类型查询误判为空组删掉，导致 expr=null。
    let before = intent.groups.len();
    intent.groups.retain(|g| {
        let has_concept = g.concepts.iter().any(|c| !c.text.trim().is_empty());
        let has_term = g.text_terms.iter().any(|t| !t.text.trim().is_empty());
        let has_meta = !g.metadata.is_empty();
        let has_type = g.asset_type != "all";
        let has_untagged = g.untagged_only;
        if !has_concept && !has_term && !has_meta && !has_type && !has_untagged {
            if preserve_empty_groups {
                return true;
            }
            warnings.push("一组条件为空，已忽略。".into());
        }
        has_concept || has_term || has_meta || has_type || has_untagged
    });
    if intent.groups.len() < before {
        warnings.push(format!(
            "已忽略 {} 组无法识别的条件。",
            before - intent.groups.len()
        ));
    }
    warnings
}
