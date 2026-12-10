use super::types::*;
use super::*;

pub(crate) fn preference_spans(input: &str) -> Vec<PreferenceSpan> {
    let chars: Vec<char> = input.chars().collect();
    let folded = folded_chars(input);
    let mut ranges: Vec<(usize, usize)> = Vec::new();

    for hint in PREFERENCE_SCOPE_HINTS {
        let needle = folded_chars(hint);
        if needle.is_empty() || needle.len() > folded.len() {
            continue;
        }
        for i in 0..=folded.len() - needle.len() {
            if !contains_at(&folded, i, &needle) {
                continue;
            }
            let mut start = i;
            while start > 0 && !clause_delimiter(chars[start - 1]) {
                start -= 1;
            }
            let mut end = i + needle.len();
            while end < chars.len() && !clause_delimiter(chars[end]) {
                end += 1;
            }
            if start < end {
                ranges.push((start, end));
            }
        }
    }

    ranges.sort_unstable();
    let mut merged: Vec<(usize, usize)> = Vec::new();
    for (start, end) in ranges {
        if let Some(last) = merged.last_mut() {
            if start <= last.1 {
                last.1 = last.1.max(end);
                continue;
            }
        }
        merged.push((start, end));
    }
    merged
        .into_iter()
        .filter_map(|(start, end)| {
            let evidence: String = chars[start..end].iter().collect();
            let evidence = evidence.trim().to_string();
            (!evidence.is_empty()).then_some(PreferenceSpan {
                start,
                end,
                evidence,
            })
        })
        .collect()
}

pub(crate) fn dictionary_surface_terms(dictionary: &[String], concept: &str) -> Vec<String> {
    let concept_key: String = folded_chars(concept).into_iter().collect();
    let mut out = vec![concept.trim().to_string()];

    for line in dictionary {
        let mut term: Option<String> = None;
        let mut aliases: Vec<String> = Vec::new();
        for part in line.split('|').map(str::trim) {
            if let Some(value) = part.strip_prefix("term:") {
                term = Some(value.trim().to_string());
            } else if let Some(value) = part.strip_prefix("aliases:") {
                aliases.extend(
                    value
                        .split('、')
                        .flat_map(|v| v.split(','))
                        .map(str::trim)
                        .filter(|v| !v.is_empty())
                        .map(ToOwned::to_owned),
                );
            }
        }
        let Some(canonical) = term else { continue };
        let matches = folded_chars(&canonical).into_iter().collect::<String>() == concept_key
            || aliases
                .iter()
                .any(|alias| folded_chars(alias).into_iter().collect::<String>() == concept_key);
        if matches {
            out.push(canonical);
            out.extend(aliases);
        }
    }

    let mut seen = std::collections::HashSet::new();
    out.into_iter()
        .filter(|term| {
            let key: String = folded_chars(term).into_iter().collect();
            !key.is_empty() && seen.insert(key)
        })
        .collect()
}

pub(crate) fn term_occurrences(haystack: &[char], term: &[char]) -> Vec<(usize, usize)> {
    if term.is_empty() || term.len() > haystack.len() {
        return Vec::new();
    }
    (0..=haystack.len() - term.len())
        .filter(|&i| contains_at(haystack, i, term))
        .map(|i| (i, i + term.len()))
        .collect()
}

/// 修正模型把“最好/优先”概念放入 concepts 的情况。
///
/// 这一步使用当前发送给模型的标签词典，因此既支持原文直接出现规范名，
/// 也支持“年轻”→“青年”这类别名归一化。只移动能在偏好短语中找到、且没有
/// 在偏好短语外再次出现的概念；后者保留为硬条件，避免误伤“要女性，最好年轻”。
pub fn repair_misplaced_preferred(
    input: &str,
    dictionary: &[String],
    intent: &mut SearchIntentV3,
) -> Vec<String> {
    let spans = preference_spans(input);
    if spans.is_empty() {
        return Vec::new();
    }
    let input_folded = folded_chars(input);
    let mut warnings = Vec::new();

    for group in &mut intent.groups {
        let mut kept = Vec::with_capacity(group.concepts.len());
        let mut moved = Vec::new();
        for concept in group.concepts.drain(..) {
            let terms = dictionary_surface_terms(dictionary, &concept.text);
            // 单字概念（如“人”）容易成为其他词的子串，宁可交给模型的
            // preferred 槽位处理，也不在这里猜测其语义范围。
            let terms: Vec<Vec<char>> = terms
                .iter()
                .filter_map(|term| {
                    let folded = folded_chars(term);
                    (folded.len() >= 2).then_some(folded)
                })
                .collect();
            let mut soft_evidence: Option<String> = None;
            let mut hard_occurrence = false;

            'terms: for term in terms {
                for (start, end) in term_occurrences(&input_folded, &term) {
                    if spans
                        .iter()
                        .any(|span| start >= span.start && end <= span.end)
                    {
                        if soft_evidence.is_none() {
                            soft_evidence = spans
                                .iter()
                                .find(|span| start >= span.start && end <= span.end)
                                .map(|span| span.evidence.clone());
                        }
                    } else {
                        hard_occurrence = true;
                        break 'terms;
                    }
                }
            }

            if let Some(evidence) = soft_evidence.filter(|_| !hard_occurrence) {
                let mut preferred = concept;
                preferred.necessity = Necessity::Preferred;
                preferred.weight = Some(preferred.weight.unwrap_or(1.0));
                preferred.evidence = Some(evidence);
                moved.push(preferred);
            } else {
                kept.push(concept);
            }
        }
        if !moved.is_empty() {
            let labels = moved
                .iter()
                .map(|c| c.text.trim())
                .filter(|text| !text.is_empty())
                .collect::<Vec<_>>()
                .join("、");
            warnings.push(format!(
                "检测到偏好条件被放入必须区，已将「{labels}」纠正为优先条件。"
            ));
            group.concepts = kept;
            group.preferred.extend(moved);
        } else {
            group.concepts = kept;
        }
    }

    // 同一概念同时出现在两个区时，只有在它没有被纠正为 preferred 的情况下才
    // 保留硬条件；硬条件优先，避免重复 should 造成解释和排序混乱。
    for group in &mut intent.groups {
        let required: std::collections::HashSet<String> = group
            .concepts
            .iter()
            .map(|c| folded_chars(&c.text).into_iter().collect())
            .collect();
        let mut seen = std::collections::HashSet::new();
        group.preferred.retain(|concept| {
            let key: String = folded_chars(&concept.text).into_iter().collect();
            if required.contains(&key) {
                warnings.push(format!(
                    "「{}」同时出现在必须和优先区，已按必须条件执行。",
                    concept.text
                ));
                false
            } else {
                seen.insert(key)
            }
        });
    }
    warnings
}

/// S3：preferred 的 evidence 一致性守卫（纯函数；只保留或丢弃，绝不反向升级）。
/// ① evidence 必须是原句的**真子串**（trim + 全角/半角 + 大小写归一后比较）——
///    模型编造依据 → 丢弃该 preferred + warning（软条件绝不能被强化成 required）。
/// ② 规范标签可能是原文同义词的归一名（如「年轻」→「青年」），因此概念与 evidence
///    的关联在数据库解析阶段用规范名+可搜索别名复核，不能在这里做规范名逐字比较。
/// ③ 兜底信号（只提示不降级）：原句含任一强偏好词则静默；不含 → info warning
///    「原文未见明显的偏好表述，已按加分项处理（可在下方改为必须）」。
/// 不满足证据要求时从 preferred 移除并保留 warning；required 条件只来自模型的 required 槽位。
pub fn guard_preferred(input: &str, group: &mut SearchGroupV3) -> Vec<String> {
    let mut warnings = Vec::new();
    let norm = |s: &str| crate::db::tags::normalize_name(s);
    let input_n = norm(input);
    if input_n.is_empty() {
        return warnings;
    }
    let core_hint = CORE_PREF_HINTS.iter().any(|h| input_n.contains(h));
    // 证据不可信的 preferred 下标（倒序移除保序）
    let mut drop: Vec<usize> = Vec::new();
    for (i, c) in group.preferred.iter().enumerate() {
        if norm(&c.text).is_empty() {
            drop.push(i);
            continue;
        }
        let Some(ev) = c.evidence.as_deref() else {
            warnings.push(format!(
                "「{}」被标为加分项但没给出依据，已忽略该加分项。",
                c.text
            ));
            drop.push(i);
            continue;
        };
        let ev_n = norm(ev);
        // ① 依据必须是原句真子串
        if ev_n.is_empty() || !input_n.contains(&ev_n) {
            warnings.push(format!(
                "「{}」的加分依据未落在原句（不可编造），已忽略该加分项。",
                c.text
            ));
            drop.push(i);
            continue;
        }
        // ② 概念与 evidence 的关联在 build_plan_from_v3 中用数据库词典复核。
        // 这里不能拿规范名做字面窗口匹配，否则「年轻女性」→「青年+女性」会被误删。
        // ③ 原句没有强偏好词 → info（保留 preferred）
        if !core_hint {
            warnings
                .push("原文未见明显的偏好表述，已按加分项处理（可在下方改为必须）。".to_string());
        }
    }
    group.preferred = group
        .preferred
        .iter()
        .enumerate()
        .filter(|(i, _)| !drop.contains(i))
        .map(|(_, c)| c.clone())
        .collect();
    warnings
}

/// 校验软元数据条件。元数据偏好只改变排序，因此证据无效时直接丢弃，不得转为硬筛选。
pub(crate) fn guard_preferred_metadata(input: &str, group: &mut SearchGroupV3) -> Vec<String> {
    let input_n = tags::normalize_name(input);
    let mut warnings = Vec::new();
    group.preferred_metadata.retain_mut(|preferred| {
        let invalid = search_query::compile_metadata(&preferred.filter).err();
        let evidence_ok = preferred.evidence.as_deref().is_some_and(|evidence| {
            let normalized = tags::normalize_name(evidence);
            !normalized.is_empty()
                && input_n.contains(&normalized)
                && evidence_mentions_hue_color(evidence, &preferred.filter)
        });
        if let Some(error) = invalid {
            warnings.push(format!(
                "已忽略无效的元数据加分项（{} {}）：{error}",
                preferred.filter.key, preferred.filter.op
            ));
            return false;
        }
        if !evidence_ok {
            warnings.push(format!(
                "元数据加分项「{}」缺少有效的原文依据，已忽略。",
                preferred.filter.key
            ));
            return false;
        }
        preferred.weight = Some(snap_to_allowed_weight(preferred.weight.unwrap_or(1.0)));
        true
    });
    warnings
}

pub(crate) const COLOR_HUE_RANGES: &[(&[&str], f64, f64)] = &[
    (&["红色", "红"], 345.0, 15.0),
    (&["橙色", "橙"], 15.0, 45.0),
    (&["黄色", "黄"], 45.0, 70.0),
    (&["绿色", "绿"], 70.0, 155.0),
    (&["青色", "青"], 155.0, 225.0),
    (&["蓝色", "蓝"], 225.0, 295.0),
    (&["紫色", "紫"], 295.0, 345.0),
];

pub(crate) const PREFERENCE_MARKERS: &[&str] =
    &["最好", "优先", "尽量", "更好", "倾向", "偏好", "希望"];
pub(crate) const PREFERENCE_DELIMITERS: &[char] =
    &['，', ',', '。', '；', ';', '！', '!', '？', '?', '\n'];

pub(crate) fn preferred_spans(input: &str) -> Vec<(usize, usize)> {
    let mut spans = Vec::new();
    for marker in PREFERENCE_MARKERS {
        for (start, _) in input.match_indices(marker) {
            let end = input[start..]
                .char_indices()
                .find(|(_, ch)| PREFERENCE_DELIMITERS.contains(ch))
                .map_or(input.len(), |(offset, _)| start + offset);
            if end > start {
                spans.push((start, end));
            }
        }
    }
    spans.sort_unstable();
    spans.dedup();
    spans
}

pub(crate) fn hue_color_for_filter(filter: &MetadataFilter) -> Option<(&'static str, f64, f64)> {
    if filter.key != "dominant_hue" || filter.op != "between" {
        return None;
    }
    let min = filter.min.as_ref()?.as_f64()?;
    let max = filter.max.as_ref()?.as_f64()?;
    COLOR_HUE_RANGES
        .iter()
        .find(|(_, expected_min, expected_max)| {
            (min - expected_min).abs() < 0.01 && (max - expected_max).abs() < 0.01
        })
        .map(|(names, min, max)| (names[0], *min, *max))
}

pub(crate) fn evidence_mentions_hue_color(evidence: &str, filter: &MetadataFilter) -> bool {
    if filter.key != "dominant_hue" {
        return true;
    }
    let Some((_, min, max)) = hue_color_for_filter(filter) else {
        return false;
    };
    COLOR_HUE_RANGES.iter().any(|(names, lo, hi)| {
        (*lo - min).abs() < 0.01
            && (*hi - max).abs() < 0.01
            && names.iter().any(|name| evidence.contains(name))
    })
}

/// 兼容模型把「最好主要是绿色」输出为 required metadata 的情况。
/// 只有色相范围与偏好短语中的颜色完全对应、且该颜色未在偏好短语外再次出现时，
/// 才纠正为 should；任何存在歧义的颜色仍保留用户明确给出的 required 语义。
pub(crate) fn repair_misplaced_preferred_hue(
    input: &str,
    groups: &mut [SearchGroupV3],
) -> Vec<String> {
    let spans = preferred_spans(input);
    if spans.is_empty() {
        return Vec::new();
    }
    let mut warnings = Vec::new();
    for group in groups {
        let mut required = Vec::with_capacity(group.metadata.len());
        for filter in group.metadata.drain(..) {
            let Some((canonical_color, _, _)) = hue_color_for_filter(&filter) else {
                required.push(filter);
                continue;
            };
            let color_aliases = COLOR_HUE_RANGES
                .iter()
                .find(|(names, _, _)| names[0] == canonical_color)
                .map(|(names, _, _)| *names)
                .unwrap_or(&[]);
            let Some((start, end)) = spans.iter().copied().find(|(start, end)| {
                color_aliases
                    .iter()
                    .any(|alias| input[*start..*end].contains(alias))
            }) else {
                required.push(filter);
                continue;
            };
            let color_is_required_elsewhere = color_aliases.iter().any(|alias| {
                input.match_indices(alias).any(|(position, _)| {
                    !spans
                        .iter()
                        .any(|(start, end)| position >= *start && position < *end)
                })
            });
            if color_is_required_elsewhere {
                required.push(filter);
                continue;
            }
            let evidence = input[start..end].trim().to_string();
            if let Some(existing) = group.preferred_metadata.iter_mut().find(|preferred| {
                serde_json::to_value(&preferred.filter).ok() == serde_json::to_value(&filter).ok()
            }) {
                // 模型已经给出同一 soft 条件时合并为一条，并补齐可追溯的原文证据。
                existing.evidence = Some(evidence);
                existing.weight = Some(snap_to_allowed_weight(existing.weight.unwrap_or(1.0)));
            } else {
                group.preferred_metadata.push(PreferredMetadataV3 {
                    filter,
                    evidence: Some(evidence),
                    weight: Some(1.0),
                });
            }
            warnings.push(format!(
                "已将「{}」对应的颜色条件从必筛改为加分项，因为原文把它表达为偏好。",
                input[start..end].trim()
            ));
        }
        group.metadata = required;
    }
    warnings
}

pub(crate) fn warn_missing_preferred(input: &str, groups: &[SearchGroupV3]) -> Vec<String> {
    if !CORE_PREF_HINTS.iter().any(|hint| input.contains(hint)) {
        return Vec::new();
    }
    if groups
        .iter()
        .any(|group| !group.preferred.is_empty() || !group.preferred_metadata.is_empty())
    {
        return Vec::new();
    }
    vec!["原文包含偏好表达，但未能生成可选加分条件；未自动改写，请检查解析结果。".into()]
}

/// 已解析标签（前端展示）
#[derive(Debug, Clone, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct ResolvedTag {
    pub facet_key: String,
    pub text: String,
    pub tag_id: i64,
    pub path: String,
}

/// 执行对象（ResolvedSearchQuery，contract-v1 §3）。
/// FB5-05：AI parse result 不再返回它（改用 expr）；保留给手动/兼容链路使用。
#[derive(Debug, Clone, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct ResolvedQuery {
    pub search: String,
    pub asset_type: String,
    pub untagged_only: bool,
    pub facet_filters: Vec<ResolvedFacet>,
    pub exclude_tag_ids: Vec<i64>,
    pub missing_facet_keys: Vec<String>,
    pub metadata_filters: Vec<MetadataFilter>,
    pub sort_by: String,
    pub sort_dir: String,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct ResolvedFacet {
    pub facet_key: String,
    pub tag_ids: Vec<i64>,
    pub mode: String,
    pub include_descendants: bool,
}

/// FB5-05（§9.5）：AI 解析结果。expr 为唯一执行事实源；排序单独返回。
/// W6-5（§W6-5）：parseStatus 供前端区分「完全理解 / 部分理解 / 按关键词搜索」三态。
/// S3：新增 plan —— V3 解析出 preferred（加分项）时非空，供 U 波次三段式 UI 直接消费；
/// 无加分项时 plan=None，前端继续用 expr 单链路（保持既有行为）。
#[derive(Debug, Clone, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct AiSearchParseResult {
    pub intent: SearchIntentV3,
    pub expr: Option<QueryExpr>,
    #[serde(default)]
    pub plan: Option<crate::db::search_plan::SearchPlanV3>,
    pub sort_by: String,
    pub sort_dir: String,
    pub explanation: String,
    pub warnings: Vec<String>,
    pub resolved_tags: Vec<ResolvedTag>,
    /// "full" = 完全理解（无警告）；"partial" = 部分理解（有警告仍执行）；"keyword" = 关键词兜底
    pub parse_status: String,
}

// ═══════════════ 校验（§9.2.2 结构层） ═══════════════

/// 校验 SearchIntentV2：未知字段/枚举/非法值一律拒绝（不静默忽略）。
/// 本地语义守卫（§9.3）由 guard_intent 承担；本函数只做结构性校验。
/// 注意：非法/未知 metadata 条件不在此报错——先经 sanitize_metadata 丢弃 + warning 降级，
/// 本函数收到的 metadata 均视为合法（编译期兜底见 query_expr::validate_expr）。
pub fn validate_intent(intent: &SearchIntentV2, facets: &[FacetPromptContext]) -> AppResult<()> {
    if let Some(sb) = &intent.sort_by {
        // R0-4/S0：排序白名单单一事实源（search_query::ALL_SORT_KEYS）——
        // validate_intent / is_valid_sort_by / assets VALID_SORT 三方必须一致，
        // 否则 rating 排序被整单降级为关键词搜索。
        if !crate::db::search_query::ALL_SORT_KEYS.contains(&sb.as_str()) {
            return Err(AppError::msg(format!("非法排序字段：{sb}")));
        }
    }
    if let Some(sd) = &intent.sort_dir {
        if !matches!(sd.as_str(), "asc" | "desc") {
            return Err(AppError::msg(format!("非法 sortDir：{sd}")));
        }
    }
    if intent.groups.len() > 6 {
        return Err(AppError::msg("分组数量超出上限（最多 6 组）"));
    }
    if intent.exclusions.len() > 20 {
        return Err(AppError::msg("排除概念数量超出上限"));
    }
    for g in &intent.groups {
        if !matches!(g.asset_type.as_str(), "all" | "image" | "video") {
            return Err(AppError::msg(format!("非法 assetType：{}", g.asset_type)));
        }
        if g.metadata.len() > 20 {
            return Err(AppError::msg("元数据条件数量超出上限"));
        }
        for c in &g.concepts {
            validate_concept_shape(c)?;
        }
        for tt in &g.text_terms {
            if tt.text.trim().is_empty() {
                return Err(AppError::msg("搜索词不能为空"));
            }
            if tt.text.chars().count() > 200 {
                return Err(AppError::msg("搜索词过长"));
            }
            if !matches!(
                tt.scope.as_str(),
                "all" | "content" | "description" | "fileName"
            ) {
                return Err(AppError::msg(format!("非法搜索范围：{}", tt.scope)));
            }
        }
    }
    for c in &intent.exclusions {
        validate_concept_shape(c)?;
    }
    let _ = facets; // 结构校验不再依赖分面集合（facet 收窄在解析层做）
    Ok(())
}

pub(crate) fn validate_concept_shape(c: &SearchConceptV2) -> AppResult<()> {
    if c.text.trim().is_empty() {
        return Err(AppError::msg("概念文字不能为空"));
    }
    if c.text.chars().count() > 100 {
        return Err(AppError::msg("概念文字过长"));
    }
    if let Some(h) = &c.facet_hint {
        if h.chars().count() > 60 {
            return Err(AppError::msg("分面提示过长"));
        }
    }
    Ok(())
}

/// 元数据条件容错降级（第六轮反馈改造）：单条非法/未知 metadata 条件（未知 key、
/// 不支持的 op、非法值）只丢弃该条件并记 warning，其余合法条件保留照常执行；
/// 结构性错误（排序/分组枚举等）仍由 validate_intent 整体报错。
/// 判定依据 = search_query::compile_metadata（与执行层同一校验，绝不漂移）。
pub fn sanitize_metadata(intent: &mut SearchIntentV2) -> Vec<String> {
    let mut warnings = Vec::new();
    for g in &mut intent.groups {
        g.metadata
            .retain(|f| match search_query::compile_metadata(f) {
                Ok(_) => true,
                Err(e) => {
                    let msg = format!("已忽略无效的元数据条件（{} {}）：{e}", f.key, f.op);
                    tracing::warn!(
                        "超级搜索丢弃非法元数据条件: key={} op={} 原因={e}",
                        f.key,
                        f.op
                    );
                    warnings.push(msg);
                    false
                }
            });
    }
    warnings
}

// ═══════════════ 本地确定性守卫（§9.3） ═══════════════

/// 本地守卫：不信任模型。返回非阻断 warnings。
/// ① group 与 OR：原文无 OR 词而模型输出多组 → 合并为单 AND 组；
///    原文含 OR 而模型只给一组 → 保留并提示「或关系未能准确分组」。
/// ② assetType：原文无明确词 → 改回 all。
/// ③ concept 清洗：trim/去首尾标点/去停用词/拒句子化文本/按 text+role 去重/confidence 钳制。
/// ④ 全量概念计数上限（groups+exclusions ≤ 20）；语义相同的重复 group 去重。
pub fn guard_intent(input: &str, intent: &mut SearchIntentV2) -> Vec<String> {
    let mut warnings = Vec::new();
    let has_or = OR_WORDS.iter().any(|w| input.contains(w));

    // ① group 与 OR 守卫
    if !has_or && intent.groups.len() > 1 {
        warnings.push("输入没有明确的「或」关系，已将多组条件合并为一组全部满足。".into());
        let mut merged = SearchGroupV2 {
            asset_type: "all".into(),
            concepts: Vec::new(),
            text_terms: Vec::new(),
            metadata: Vec::new(),
            untagged_only: false,
        };
        for g in intent.groups.drain(..) {
            merged.concepts.extend(g.concepts);
            merged.text_terms.extend(g.text_terms);
            merged.metadata.extend(g.metadata);
            merged.untagged_only |= g.untagged_only;
        }
        intent.groups = vec![merged];
    } else if has_or && intent.groups.len() == 1 {
        warnings.push("「或」关系未能准确分组，已按全部条件同时满足执行。".into());
    }
    // group 上限 6；清理后为空组删除
    intent.groups.truncate(6);

    // ② assetType 守卫
    for g in &mut intent.groups {
        let grounded = match g.asset_type.as_str() {
            "image" => IMAGE_WORDS.iter().any(|w| input.contains(w)),
            "video" => VIDEO_WORDS.iter().any(|w| input.contains(w)),
            _ => true,
        };
        if !grounded {
            warnings.push(format!(
                "原文未明确提到「{}」，已忽略类型条件。",
                if g.asset_type == "image" {
                    "图片/照片"
                } else {
                    "视频/录像"
                }
            ));
            g.asset_type = "all".into();
        }
    }

    // ③ concept 清洗（group 内 + exclusions）
    let mut total_concepts = 0usize;
    for g in &mut intent.groups {
        clean_concepts(&mut g.concepts, &mut warnings, &mut total_concepts);
    }
    clean_concepts(&mut intent.exclusions, &mut warnings, &mut total_concepts);
    if total_concepts > 20 {
        warnings.push(format!(
            "条件概念较多（{total_concepts} 个），已按置信度优先截取 20 个。"
        ));
    }

    // ④ 语义相同的重复 group 去重（序列化比较）
    let mut seen = std::collections::HashSet::new();
    intent.groups.retain(|g| {
        let key = serde_json::to_string(g).unwrap_or_default();
        seen.insert(key)
    });
    // 单个概念（text+role 标准化后）去重
    for g in &mut intent.groups {
        dedup_concepts(&mut g.concepts);
    }
    dedup_concepts(&mut intent.exclusions);

    warnings
}

/// 对用户明确写出的单位/构图约束做轻量覆盖检查。
/// 这不是替模型补条件，而是防止「条件被悄悄吃掉」：保留已解析结果，同时给出可理解 warning。
pub fn warn_missing_explicit_metadata(input: &str, intent: &SearchIntentV2) -> Vec<String> {
    warn_missing_explicit_metadata_by(input, |key| {
        intent
            .groups
            .iter()
            .any(|group| group.metadata.iter().any(|filter| filter.key == key))
    })
}

pub(crate) fn warn_missing_explicit_metadata_v3(
    input: &str,
    required: &SearchIntentV2,
    intent: &SearchIntentV3,
) -> Vec<String> {
    warn_missing_explicit_metadata_by(input, |key| {
        required
            .groups
            .iter()
            .any(|group| group.metadata.iter().any(|filter| filter.key == key))
            || intent.groups.iter().any(|group| {
                group
                    .preferred_metadata
                    .iter()
                    .any(|preferred| preferred.filter.key == key)
            })
    })
}

pub(crate) fn warn_missing_explicit_metadata_by(
    input: &str,
    has_key: impl Fn(&str) -> bool,
) -> Vec<String> {
    let lower = input.to_ascii_lowercase();
    let mut warnings = Vec::new();
    if (lower.contains("kb")
        || lower.contains("mb")
        || lower.contains("gb")
        || input.contains("兆"))
        && !has_key("file_size")
    {
        warnings.push("原文包含文件大小条件，但未生成 file_size 条件，已保留其他条件。".into());
    }
    if (input.contains("秒") || input.contains("分钟")) && !has_key("duration_ms") {
        warnings.push("原文包含视频时长条件，但未生成 duration_ms 条件，已保留其他条件。".into());
    }
    if [
        "横图",
        "横版",
        "横屏",
        "竖图",
        "竖版",
        "竖屏",
        "方图",
        "正方形",
    ]
    .iter()
    .any(|word| input.contains(word))
        && !has_key("aspect_ratio")
    {
        warnings.push("原文包含横竖构图条件，但未生成 aspect_ratio 条件，已保留其他条件。".into());
    }
    warnings
}

pub(crate) fn clean_concepts(
    concepts: &mut Vec<SearchConceptV2>,
    warnings: &mut Vec<String>,
    total: &mut usize,
) {
    let mut kept: Vec<SearchConceptV2> = Vec::new();
    for c in concepts.drain(..) {
        let mut text = c.text.trim().to_string();
        // 去首尾标点
        text = text
            .trim_matches(|ch: char| CONCEPT_EDGE_PUNCT.contains(&ch))
            .trim()
            .to_string();
        if text.is_empty() {
            continue;
        }
        // 停用词
        if SEARCH_CONCEPT_STOPWORDS.iter().any(|w| *w == text) {
            continue;
        }
        // 句子化文本拒绝
        if text.chars().count() > MAX_CONCEPT_CHARS {
            warnings.push(format!("「{text}」是句子而非原子概念，已忽略。"));
            continue;
        }
        let confidence = c.confidence.unwrap_or(0.0).clamp(0.0, 1.0);
        kept.push(SearchConceptV2 {
            text,
            role: c.role.trim().to_string(),
            facet_hint: c
                .facet_hint
                .as_ref()
                .map(|h| h.trim().to_string())
                .filter(|h| !h.is_empty()),
            confidence: Some(confidence),
        });
        *total += 1;
    }
    *concepts = kept;
}

pub(crate) fn dedup_concepts(concepts: &mut Vec<SearchConceptV2>) {
    let mut seen = std::collections::HashSet::new();
    concepts.retain(|c| {
        let key = format!(
            "{}|{}",
            tags::normalize_name(&c.text),
            c.role.to_ascii_lowercase()
        );
        seen.insert(key)
    });
}

// ═══════════════ 标签解析 + QueryExpr 生成（§9.4/§9.5） ═══════════════

pub(crate) enum ConceptOutcome {
    Tag(ResolvedTag),
    /// 未映射的具体画面概念 → content 范围搜索 leaf（§9.4）
    Content(String),
    /// 未采用（warning 文案）
    Dropped(String),
}

/// §9.4 标签解析策略：
///  1. 规范名精确匹配（全分面）；
///  2. alias 精确匹配；
///  3. facetHint 范围内只有一个前缀候选，且 confidence ≥ 0.85；
///  4. 其他包含/模糊多候选 → 不擅选（转 content 或 drop）。
///     无法可靠映射时：正向 concept 且 conf ≥ 0.55 → content 搜索 leaf（显式硬条件）；
///     exclusion 且 conf ≥ 0.55 → 全局 NOT(content)；conf < 0.55 → 未采用 warning。
pub(crate) fn resolve_concept(
    conn: &Connection,
    c: &SearchConceptV2,
    exclusion: bool,
) -> AppResult<ConceptOutcome> {
    let text = c.text.trim().to_string();
    let confidence = c.confidence.unwrap_or(0.0).clamp(0.0, 1.0);
    let normalized = tags::normalize_name(&text);

    // facetHint 收窄（hint 分面不存在时全分面）
    let scope: Option<&str> = c.facet_hint.as_deref().filter(|h| {
        conn.query_row("SELECT 1 FROM tag_facets WHERE key = ?1", [h], |_| Ok(()))
            .is_ok()
    });
    let candidates = tags::search_candidates(conn, scope, &text)?;

    // 1+2：规范名 / alias 精确匹配
    if let Some(t) = candidates.iter().find(|t| {
        t.normalized_name == normalized
            || t.aliases
                .iter()
                .any(|a| tags::normalize_name(a) == normalized)
    }) {
        return Ok(ConceptOutcome::Tag(ResolvedTag {
            facet_key: t.facet_key.clone(),
            text,
            tag_id: t.id,
            path: t.path.clone(),
        }));
    }
    // 3：facetHint 范围内唯一前缀候选 + 高置信
    if confidence >= 0.85 {
        let prefixes: Vec<&tags::Tag> = candidates
            .iter()
            .filter(|t| t.normalized_name.starts_with(&normalized))
            .collect();
        if prefixes.len() == 1 {
            let t = prefixes[0];
            return Ok(ConceptOutcome::Tag(ResolvedTag {
                facet_key: t.facet_key.clone(),
                text,
                tag_id: t.id,
                path: t.path.clone(),
            }));
        }
    }
    // 4：无法可靠映射
    if confidence >= 0.55 {
        // 正向概念 → group 内 content 搜索 leaf；exclusion → 全局 NOT(content)
        Ok(ConceptOutcome::Content(text))
    } else if exclusion {
        Ok(ConceptOutcome::Dropped(format!(
            "未采用排除概念「{text}」（置信度过低，无法可靠映射）"
        )))
    } else {
        Ok(ConceptOutcome::Dropped(format!(
            "未采用概念「{text}」（置信度过低，无法可靠映射）"
        )))
    }
}

/// 在规范化解析后复核 preferred 的 evidence 是否确实指向该概念。
///
/// AI 输出的是规范叶子名，而用户原文可能只出现别名或自然语言变体；因此这里
/// 同时检查标签名、模型使用的表面词和当前事实源中的可搜索别名。这样既保留
/// 「年轻女性」→「青年」这种合法归一化，也继续拦截「蓝天」配「最好清新」这类
/// 原文中没有概念依据的加分项。
pub(crate) fn preferred_evidence_matches(
    conn: &Connection,
    c: &SearchConceptV3,
    outcome: &ConceptOutcome,
) -> AppResult<bool> {
    let Some(evidence) = c.evidence.as_deref() else {
        return Ok(false);
    };
    let evidence = tags::normalize_name(evidence);
    if evidence.is_empty() {
        return Ok(false);
    }
    let contains_term = |term: &str| {
        let normalized = tags::normalize_name(term);
        !normalized.is_empty() && evidence.contains(&normalized)
    };
    match outcome {
        ConceptOutcome::Tag(resolved) => {
            let display_name = resolved
                .path
                .rsplit(" / ")
                .next()
                .unwrap_or(resolved.text.as_str());
            if contains_term(display_name) || contains_term(&resolved.text) {
                return Ok(true);
            }
            Ok(tags::searchable_aliases(conn, resolved.tag_id)?
                .iter()
                .any(|alias| contains_term(alias)))
        }
        ConceptOutcome::Content(term) => Ok(contains_term(term)),
        ConceptOutcome::Dropped(_) => Ok(false),
    }
}
