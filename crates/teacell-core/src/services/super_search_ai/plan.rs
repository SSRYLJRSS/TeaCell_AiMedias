use super::*;
use super::{guards::*, types::*};

/// §9.5：SearchIntentV2 → QueryExpr（AI 结果唯一执行事实源）。
/// 组内 leaf 独立生成（同一分面「树+花」绝不合并成 mode:any）；组间 OR；
/// exclusions 全局 NOT；最终 AND(positiveRoot, NOT...)。生成后统一 normalize + validate。
pub fn build_expr_from_v2(
    conn: &Connection,
    intent: &SearchIntentV2,
) -> AppResult<(Option<QueryExpr>, Vec<ResolvedTag>, Vec<String>)> {
    let mut warnings = Vec::new();
    let mut resolved_tags: Vec<ResolvedTag> = Vec::new();
    let mut group_exprs: Vec<QueryExpr> = Vec::new();

    for g in &intent.groups {
        let mut leaves: Vec<QueryExpr> = Vec::new();
        if g.asset_type != "all" {
            leaves.push(QueryExpr::Leaf {
                cond: LeafCond::AssetType {
                    value: g.asset_type.clone(),
                },
            });
        }
        if g.untagged_only {
            leaves.push(QueryExpr::Leaf {
                cond: LeafCond::Untagged,
            });
        }
        for m in &g.metadata {
            // 双保险：漏过 sanitize 的残缺/非法 metadata（如 gte 缺 value）在此就近跳过并提示，
            // 绝不让一条坏条件进入 filter 导致整次 AI 解析失败（与 sanitize_metadata 同一判定，不漂移）。
            if let Err(e) = search_query::compile_metadata(m) {
                warnings.push(format!("已忽略无效的元数据条件（{} {}）：{e}", m.key, m.op));
                continue;
            }
            leaves.push(QueryExpr::Leaf {
                cond: LeafCond::Metadata { filter: m.clone() },
            });
        }
        for tt in &g.text_terms {
            let scope = match tt.scope.as_str() {
                "content" => crate::db::query_expr::SearchScope::Content,
                "description" => crate::db::query_expr::SearchScope::Description,
                "fileName" => crate::db::query_expr::SearchScope::FileName,
                _ => crate::db::query_expr::SearchScope::All,
            };
            leaves.push(QueryExpr::Leaf {
                cond: LeafCond::Search {
                    value: tt.text.trim().to_string(),
                    scope,
                },
            });
        }
        for c in &g.concepts {
            match resolve_concept(conn, c, false)? {
                ConceptOutcome::Tag(r) => {
                    leaves.push(QueryExpr::Leaf {
                        cond: LeafCond::Tag {
                            term_query: None,
                            term_match: Default::default(),
                            facet_key: r.facet_key.clone(),
                            tag_ids: vec![r.tag_id],
                            mode: Some("any".into()),
                            include_descendants: true,
                        },
                    });
                    resolved_tags.push(r);
                }
                ConceptOutcome::Content(term) => {
                    // 显式硬条件：显示成可单独移除的「内容：xxx」chip（§9.4）
                    leaves.push(QueryExpr::Leaf {
                        cond: LeafCond::Search {
                            value: term,
                            scope: crate::db::query_expr::SearchScope::Content,
                        },
                    });
                }
                ConceptOutcome::Dropped(w) => warnings.push(w),
            }
        }
        if let Some(e) = pack_and(leaves) {
            group_exprs.push(e);
        }
    }

    // 组间 OR；无组 → 无正向 root
    let positive_root: Option<QueryExpr> = match group_exprs.len() {
        0 => None,
        1 => group_exprs.pop(),
        _ => Some(QueryExpr::Or {
            children: group_exprs,
        }),
    };

    // exclusions：各自 NOT(tag/content)，全局生效
    let mut nots: Vec<QueryExpr> = Vec::new();
    let mut excluded_tag_ids: std::collections::HashSet<i64> = std::collections::HashSet::new();
    for c in &intent.exclusions {
        match resolve_concept(conn, c, true)? {
            ConceptOutcome::Tag(r) => {
                excluded_tag_ids.insert(r.tag_id);
                nots.push(QueryExpr::Not {
                    child: Box::new(QueryExpr::Leaf {
                        cond: LeafCond::Tag {
                            term_query: None,
                            term_match: Default::default(),
                            facet_key: r.facet_key.clone(),
                            tag_ids: vec![r.tag_id],
                            mode: Some("any".into()),
                            include_descendants: true,
                        },
                    }),
                });
                resolved_tags.push(r);
            }
            ConceptOutcome::Content(term) => {
                nots.push(QueryExpr::Not {
                    child: Box::new(QueryExpr::Leaf {
                        cond: LeafCond::Search {
                            value: term,
                            scope: crate::db::query_expr::SearchScope::Content,
                        },
                    }),
                });
            }
            ConceptOutcome::Dropped(w) => warnings.push(w),
        }
    }

    // §9.3：exclusions 与正向概念解析到同一 tagId → 以 exclusion 为准，移除正向该 leaf
    let positive_root: Option<QueryExpr> = if excluded_tag_ids.is_empty() {
        positive_root
    } else {
        match positive_root {
            Some(p) => match without_tag_leaves(&p, &excluded_tag_ids) {
                Some(cleaned) => {
                    warnings.push("部分条件同时被包含与排除，已按排除处理。".into());
                    Some(cleaned)
                }
                None => {
                    warnings.push("部分条件同时被包含与排除，已按排除处理。".into());
                    None
                }
            },
            None => None,
        }
    };

    // §9.5.5：AND(positiveRoot, NOT...)；无正向 root 时可只由 NOT 组成
    let mut root_children: Vec<QueryExpr> = Vec::new();
    if let Some(p) = positive_root {
        root_children.push(p);
    }
    root_children.extend(nots);
    let expr = pack_and(root_children).and_then(normalize_expr);
    if let Some(e) = &expr {
        crate::db::query_expr::validate_expr(e)?;
    }
    Ok((expr, resolved_tags, warnings))
}

/// S3：V3 intent → SearchPlanV3（filter=required AND 组间 OR；should=preferred 加权；
/// must_not=exclusions 的 OR——编译层 NOT()，多排除即 NOT(A OR B) = 全不命中）。
/// ranking：存在 preferred 或用户显式要相关度 → Relevance；否则 Field(sort_by/dir)。
/// 返回 plan + resolved_tags + warnings。与 V2 expr 链路并存（前端 persist 波次切换）。
pub fn build_plan_from_v3(
    conn: &Connection,
    intent: &SearchIntentV3,
) -> AppResult<(
    crate::db::search_plan::SearchPlanV3,
    Vec<ResolvedTag>,
    Vec<String>,
)> {
    use crate::db::search_plan::{
        Ranking, RetrieverPlan, SearchPlanV3, ShouldClause, MAX_SHOULD_CLAUSES,
    };
    let mut warnings = Vec::new();
    let mut resolved_tags: Vec<ResolvedTag> = Vec::new();

    // 把 V3 概念转 V2 引用（resolve_concept 只读 text/role/facet/confidence）
    let as_v2 = |c: &SearchConceptV3| SearchConceptV2 {
        text: c.text.clone(),
        role: c.role.clone(),
        facet_hint: c.facet_hint.clone(),
        confidence: c.confidence,
    };
    // 概念解析为一个可编译 leaf 的 (QueryExpr, ResolvedTag[], warning[])；不捕获外部可变状态。
    let concept_leaf =
        |c: &SearchConceptV3| -> AppResult<(Option<QueryExpr>, Vec<ResolvedTag>, Option<String>)> {
            match resolve_concept(conn, &as_v2(c), false)? {
                ConceptOutcome::Tag(r) => Ok((
                    Some(QueryExpr::Leaf {
                        cond: LeafCond::Tag {
                            // S5 5-3：回填 term_query —— termMatch（contains/prefix/fuzzy）
                            // 只有在词查在场时才会被编译层扩展；恒发 None 会让五种匹配永远不可达。
                            term_query: {
                                let t = c.text.trim();
                                (!t.is_empty()).then(|| t.to_string())
                            },
                            term_match: c.term_match,
                            facet_key: r.facet_key.clone(),
                            tag_ids: vec![r.tag_id],
                            mode: Some("any".into()),
                            include_descendants: true,
                        },
                    }),
                    vec![r],
                    None,
                )),
                ConceptOutcome::Content(term) => Ok((
                    Some(QueryExpr::Leaf {
                        cond: LeafCond::Search {
                            value: term,
                            scope: crate::db::query_expr::SearchScope::Content,
                        },
                    }),
                    Vec::new(),
                    None,
                )),
                ConceptOutcome::Dropped(w) => Ok((None, Vec::new(), Some(w))),
            }
        };
    // 结果收集 helper：分离 warning
    fn collect(
        out_w: &mut Vec<String>,
        out_r: &mut Vec<ResolvedTag>,
        r: (Option<QueryExpr>, Vec<ResolvedTag>, Option<String>),
    ) -> Option<QueryExpr> {
        if let Some(w) = r.2 {
            out_w.push(w);
        }
        out_r.extend(r.1);
        r.0
    }

    // ── filter：每组 required（assetType/metadata/textTerms/concepts）AND，组间 OR ──
    let mut group_exprs: Vec<QueryExpr> = Vec::new();
    for g in &intent.groups {
        let mut leaves: Vec<QueryExpr> = Vec::new();
        if g.asset_type != "all" {
            leaves.push(QueryExpr::Leaf {
                cond: LeafCond::AssetType {
                    value: g.asset_type.clone(),
                },
            });
        }
        if g.untagged_only {
            leaves.push(QueryExpr::Leaf {
                cond: LeafCond::Untagged,
            });
        }
        for m in &g.metadata {
            // 双保险：漏过 sanitize 的残缺/非法 metadata（如 gte 缺 value）在此就近跳过并提示，
            // 绝不让一条坏条件进入 filter 导致整次 AI 解析失败（与 sanitize_metadata 同一判定，不漂移）。
            if let Err(e) = search_query::compile_metadata(m) {
                warnings.push(format!("已忽略无效的元数据条件（{} {}）：{e}", m.key, m.op));
                continue;
            }
            leaves.push(QueryExpr::Leaf {
                cond: LeafCond::Metadata { filter: m.clone() },
            });
        }
        for tt in &g.text_terms {
            let scope = match tt.scope.as_str() {
                "content" => crate::db::query_expr::SearchScope::Content,
                "description" => crate::db::query_expr::SearchScope::Description,
                "fileName" => crate::db::query_expr::SearchScope::FileName,
                _ => crate::db::query_expr::SearchScope::All,
            };
            leaves.push(QueryExpr::Leaf {
                cond: LeafCond::Search {
                    value: tt.text.trim().to_string(),
                    scope,
                },
            });
        }
        for c in &g.concepts {
            if let Some(leaf) = collect(&mut warnings, &mut resolved_tags, concept_leaf(c)?) {
                leaves.push(leaf);
            }
        }
        if let Some(e) = pack_and(leaves) {
            group_exprs.push(e);
        }
    }
    let filter = match group_exprs.len() {
        0 => None,
        1 => group_exprs.pop(),
        _ => Some(QueryExpr::Or {
            children: group_exprs,
        }),
    };

    // ── must_not：exclusions 的 OR（被排除条件命中即整组排除）──
    let mut excl_exprs: Vec<QueryExpr> = Vec::new();
    let mut excluded_ids: std::collections::HashSet<i64> = std::collections::HashSet::new();
    for c in &intent.exclusions {
        match resolve_concept(conn, &as_v2(c), true)? {
            ConceptOutcome::Tag(r) => {
                excluded_ids.insert(r.tag_id);
                excl_exprs.push(QueryExpr::Leaf {
                    cond: LeafCond::Tag {
                        // S5 5-3：排除路径同样回填词查（termMatch 语义一致）
                        term_query: {
                            let t = c.text.trim();
                            (!t.is_empty()).then(|| t.to_string())
                        },
                        term_match: c.term_match,
                        facet_key: r.facet_key.clone(),
                        tag_ids: vec![r.tag_id],
                        mode: Some("any".into()),
                        include_descendants: true,
                    },
                });
                resolved_tags.push(r);
            }
            ConceptOutcome::Content(term) => {
                excl_exprs.push(QueryExpr::Leaf {
                    cond: LeafCond::Search {
                        value: term,
                        scope: crate::db::query_expr::SearchScope::Content,
                    },
                });
            }
            ConceptOutcome::Dropped(w) => warnings.push(w),
        }
    }
    // filter 与排除撞同一 tagId → 以排除为准移除 filter 内该 leaf（沿用 §9.3 规则）
    let filter = if excluded_ids.is_empty() {
        filter
    } else {
        match filter {
            Some(f) => without_tag_leaves(&f, &excluded_ids),
            None => None,
        }
    };
    let must_not = match excl_exprs.len() {
        0 => None,
        1 => excl_exprs.pop(),
        _ => Some(QueryExpr::Or {
            children: excl_exprs,
        }),
    };

    // ── should：preferred 概念逐个 resolve（不命中不淘汰，只加分）──
    let mut should: Vec<ShouldClause> = Vec::new();
    for g in &intent.groups {
        for c in &g.preferred {
            // 规范名与用户原文可能是同义词；先按数据库词典复核 evidence，
            // 再进入 should，避免在解析阶段用规范名字面比较造成误删。
            let preferred_outcome = resolve_concept(conn, &as_v2(c), false)?;
            if c.evidence.is_some()
                && !matches!(&preferred_outcome, ConceptOutcome::Dropped(_))
                && !preferred_evidence_matches(conn, c, &preferred_outcome)?
            {
                warnings.push(format!(
                    "「{}」的加分依据与概念本身无关（应摘原文里围绕该词的片段），已忽略该加分项。",
                    c.text
                ));
                continue;
            }
            if let Some(leaf) = collect(&mut warnings, &mut resolved_tags, concept_leaf(c)?) {
                let label = format!("{}（加分项）", c.text.trim());
                // §4.3：权重收拢到三档 0.5/1.0/2.0（后端校验只认这三档）
                let weight = snap_to_allowed_weight(c.weight.unwrap_or(1.0));
                let cond = match leaf {
                    QueryExpr::Leaf { cond } => cond,
                    _ => continue,
                };
                should.push(ShouldClause {
                    cond,
                    weight,
                    label,
                    // §4.8：evidence 原文回显（不拼进 label 丢失）
                    evidence: c.evidence.clone(),
                });
            }
        }
        for preferred in &g.preferred_metadata {
            if let Err(e) = search_query::compile_metadata(&preferred.filter) {
                warnings.push(format!(
                    "已忽略无效的元数据加分项（{} {}）：{e}",
                    preferred.filter.key, preferred.filter.op
                ));
                continue;
            }
            should.push(ShouldClause {
                cond: LeafCond::Metadata {
                    filter: preferred.filter.clone(),
                },
                weight: snap_to_allowed_weight(preferred.weight.unwrap_or(1.0)),
                label: format!("{}（加分项）", preferred.filter.key),
                evidence: preferred.evidence.clone(),
            });
        }
    }

    if should.len() > MAX_SHOULD_CLAUSES {
        warnings.push(format!(
            "加分项超过 {MAX_SHOULD_CLAUSES} 条，已按当前优先顺序保留前 {MAX_SHOULD_CLAUSES} 条。"
        ));
        should.truncate(MAX_SHOULD_CLAUSES);
    }

    // ranking：有 preferred → 相关度（should 加权）；否则按意图 sort（命令层给默认）。
    // B10：Ranking::Relevance 无载荷 —— plan.retrievers 是唯一来源。
    let ranking = if !should.is_empty() {
        Ranking::Relevance
    } else {
        Ranking::Field {
            key: intent
                .sort_by
                .clone()
                .unwrap_or_else(|| "created_at".into()),
            dir: intent.sort_dir.clone().unwrap_or_else(|| "desc".into()),
        }
    };
    let plan = SearchPlanV3 {
        filter,
        must_not,
        should,
        minimum_should_match: 0,
        retrievers: RetrieverPlan::default(),
        ranking,
        ..Default::default()
    };
    crate::db::search_plan::validate_search_plan(&plan)?;
    Ok((plan, resolved_tags, warnings))
}

/// 从表达式树移除包含指定 tagId 的 Tag leaf（排除优先）。返回 None 表示正向部分被清空。
pub(crate) fn without_tag_leaves(
    expr: &QueryExpr,
    excluded: &std::collections::HashSet<i64>,
) -> Option<QueryExpr> {
    match expr {
        QueryExpr::Leaf {
            cond: LeafCond::Tag { tag_ids, .. },
        } => {
            if tag_ids.iter().any(|t| excluded.contains(t)) {
                None
            } else {
                Some(expr.clone())
            }
        }
        QueryExpr::And { children } => {
            let kept: Vec<QueryExpr> = children
                .iter()
                .filter_map(|c| without_tag_leaves(c, excluded))
                .collect();
            pack_and(kept)
        }
        QueryExpr::Or { children } => {
            let kept: Vec<QueryExpr> = children
                .iter()
                .filter_map(|c| without_tag_leaves(c, excluded))
                .collect();
            match kept.len() {
                0 => None,
                1 => kept.into_iter().next(),
                _ => Some(QueryExpr::Or { children: kept }),
            }
        }
        QueryExpr::Not { child } => {
            without_tag_leaves(child, excluded).map(|c| QueryExpr::Not { child: Box::new(c) })
        }
        other => Some(other.clone()),
    }
}

pub(crate) fn pack_and(leaves: Vec<QueryExpr>) -> Option<QueryExpr> {
    match leaves.len() {
        0 => None,
        1 => leaves.into_iter().next(),
        _ => Some(QueryExpr::And { children: leaves }),
    }
}

/// §4.3：AI 权重收拢到三档（轻微 0.5 / 一般 1.0 / 强烈 2.0）。
/// 后端 validate_search_plan 只认这三档（0.5/1.0/2.0），非有限值回退 1.0。
pub(crate) fn snap_to_allowed_weight(w: f32) -> f32 {
    const ALLOWED: [f32; 3] = [0.5, 1.0, 2.0];
    if !w.is_finite() {
        return 1.0;
    }
    ALLOWED
        .iter()
        .copied()
        .min_by(|x, y| {
            (x - w)
                .abs()
                .partial_cmp(&(y - w).abs())
                .unwrap_or(std::cmp::Ordering::Equal)
        })
        .unwrap_or(1.0)
}
