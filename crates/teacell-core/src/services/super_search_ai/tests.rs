use super::*;
use crate::db::init_memory;
use std::io::{Read, Write};
use std::net::TcpListener;
use std::thread;

fn mock_http_response(status: u16, body: &'static str) -> (String, thread::JoinHandle<Vec<u8>>) {
    let listener = TcpListener::bind("127.0.0.1:0").unwrap();
    let address = listener.local_addr().unwrap();
    let handle = thread::spawn(move || {
        let (mut stream, _) = listener.accept().unwrap();
        stream
            .set_read_timeout(Some(std::time::Duration::from_secs(2)))
            .unwrap();
        let mut request = Vec::new();
        let mut chunk = [0u8; 4096];
        loop {
            let count = match stream.read(&mut chunk) {
                Ok(0) | Err(_) => break,
                Ok(count) => count,
            };
            request.extend_from_slice(&chunk[..count]);
            let Some(header_end) = request.windows(4).position(|window| window == b"\r\n\r\n")
            else {
                continue;
            };
            let headers = String::from_utf8_lossy(&request[..header_end]);
            let content_length = headers
                .lines()
                .find_map(|line| {
                    let (name, value) = line.split_once(':')?;
                    name.eq_ignore_ascii_case("content-length")
                        .then(|| value.trim().parse::<usize>().ok())
                        .flatten()
                })
                .unwrap_or(0);
            if request.len() >= header_end + 4 + content_length {
                break;
            }
        }
        let response = format!(
                "HTTP/1.1 {status} Mock\r\nContent-Type: application/json\r\nContent-Length: {}\r\nConnection: close\r\n\r\n{body}",
                body.len()
            );
        let _ = stream.write_all(response.as_bytes());
        request
    });
    (format!("http://{address}"), handle)
}

#[test]
fn search_request_propagates_rate_limit_instead_of_keyword_fallback() {
    let (base_url, server) =
        mock_http_response(429, r#"{"error":{"message":"RPM limit exceeded"}}"#);
    let profile_id = "super-search-429-test";
    let settings = crate::db::settings::AiSettings {
        active_profile: profile_id.into(),
        profiles: vec![crate::db::settings::ApiProfile {
            id: profile_id.into(),
            name: "mock".into(),
            api_mode: "openai".into(),
            kind: "cloud".into(),
            base_url,
            api_key: String::new(),
            model: "mock-model".into(),
            max_concurrency: 0,
            requests_per_minute: 0,
            requests_per_hour: 0,
        }],
        ..Default::default()
    };

    let error = request_intent(&settings, "找绿色照片", &[], &[], "")
        .expect_err("429 应作为服务失败返回，不应伪装为关键词搜索成功");
    assert_eq!(error.code(), "AI_RATE_LIMITED");
    let request = server.join().unwrap();
    assert!(String::from_utf8_lossy(&request).contains("POST /chat/completions"));
}

#[test]
fn search_request_reports_truncated_output_instead_of_keyword_fallback() {
    let (base_url, server) = mock_http_response(
        200,
        r#"{"choices":[{"finish_reason":"length","message":{"content":"{\\\"groups\\\":"}}]}"#,
    );
    let profile_id = "super-search-truncated-test";
    let settings = crate::db::settings::AiSettings {
        active_profile: profile_id.into(),
        profiles: vec![crate::db::settings::ApiProfile {
            id: profile_id.into(),
            name: "mock".into(),
            api_mode: "openai".into(),
            kind: "cloud".into(),
            base_url,
            api_key: String::new(),
            model: "mock-model".into(),
            max_concurrency: 0,
            requests_per_minute: 0,
            requests_per_hour: 0,
        }],
        ..Default::default()
    };

    let error = request_intent(&settings, "女孩照片", &[], &[], "")
        .expect_err("finish_reason=length 必须阻止关键词兜底");
    assert_eq!(error.code(), "AI_OUTPUT_TRUNCATED");
    assert!(String::from_utf8_lossy(&server.join().unwrap()).contains("POST /chat/completions"));
}

fn mk_concept(text: &str, hint: Option<&str>, conf: f32) -> SearchConceptV2 {
    SearchConceptV2 {
        text: text.into(),
        role: String::new(),
        facet_hint: hint.map(String::from),
        confidence: Some(conf),
    }
}

fn mk_group(concepts: Vec<SearchConceptV2>) -> SearchGroupV2 {
    SearchGroupV2 {
        asset_type: "all".into(),
        concepts,
        text_terms: vec![],
        metadata: vec![],
        untagged_only: false,
    }
}

// ── 解析 ──

#[test]
fn parses_clean_v2_json() {
    let intent = parse_intent(
            r#"{"groups":[{"assetType":"all","concepts":[{"text":"树","role":"subject","facetHint":"subject","confidence":0.95}],"textTerms":[],"metadata":[]}],"exclusions":[],"sortBy":"resolution","sortDir":"desc"}"#,
        )
        .unwrap();
    assert_eq!(intent.groups.len(), 1);
    assert_eq!(intent.groups[0].concepts[0].text, "树");
    assert_eq!(intent.sort_by.as_deref(), Some("resolution"));
}

#[test]
fn parses_noisy_reply_by_slicing() {
    let intent = parse_intent(
            "好的：\n{\"groups\":[{\"assetType\":\"video\",\"concepts\":[],\"textTerms\":[],\"metadata\":[]}],\"exclusions\":[],\"sortBy\":null,\"sortDir\":null}",
        )
        .unwrap();
    assert_eq!(intent.groups[0].asset_type, "video");
}

#[test]
fn rejects_garbage() {
    assert!(parse_intent("我无法理解").is_err());
}

// ── 校验 ──

#[test]
fn validates_rejects_bad_asset_type() {
    let mut i = SearchIntentV2::default();
    i.groups.push(SearchGroupV2 {
        asset_type: "banana".into(),
        ..Default::default()
    });
    assert!(validate_intent(&i, &[]).is_err());
}

#[test]
fn validates_rejects_bad_sort() {
    let i = SearchIntentV2 {
        sort_by: Some("magic".into()),
        ..SearchIntentV2::default()
    };
    assert!(validate_intent(&i, &[]).is_err());
}

/// R0-4：rating 是合法排序字段（assets.rs VALID_SORT 与 is_valid_sort_by 均含），
/// validate_intent 不得把它降级 —— 否则 rating 排序整个 intent 变关键词搜索。
#[test]
fn intent_with_rating_sort_is_not_degraded() {
    let i = SearchIntentV2 {
        sort_by: Some("rating".into()),
        sort_dir: Some("desc".into()),
        ..SearchIntentV2::default()
    };
    assert!(
        validate_intent(&i, &[]).is_ok(),
        "rating 排序必须通过校验（R0-4）"
    );
}

#[test]
fn validates_rejects_bad_text_scope() {
    let mut i = SearchIntentV2::default();
    i.groups.push(SearchGroupV2 {
        asset_type: "all".into(),
        text_terms: vec![IntentTextTerm {
            text: "x".into(),
            scope: "everything".into(),
        }],
        ..Default::default()
    });
    assert!(validate_intent(&i, &[]).is_err());
}

#[test]
fn schema_has_no_legacy_fields() {
    // §9.2.2：schema 必须断言旧字段不存在
    let s = intent_schema(&[]);
    let props = s["properties"].as_object().unwrap();
    for legacy in [
        "search",
        "tags",
        "excludeTags",
        "unresolved",
        "relation",
        "concepts",
        "metadata",
    ] {
        assert!(
            !props.contains_key(legacy),
            "旧字段 {legacy} 必须不存在于 V2 schema"
        );
    }
    assert!(props.contains_key("groups"));
    assert!(props.contains_key("exclusions"));
    // 根与嵌套 additionalProperties:false
    assert_eq!(s["additionalProperties"], false);
    let g = &s["properties"]["groups"]["items"];
    assert_eq!(g["additionalProperties"], false);
    let c = &g["properties"]["concepts"]["items"];
    assert_eq!(c["additionalProperties"], false);
    assert_eq!(c["properties"]["confidence"]["maximum"], 1.0);
}

#[test]
fn schema_requires_v2_fields() {
    let s = intent_schema(&[]);
    let req: Vec<String> = s["required"]
        .as_array()
        .unwrap()
        .iter()
        .map(|v| v.as_str().unwrap().to_string())
        .collect();
    assert!(req.contains(&"groups".into()));
    assert!(req.contains(&"exclusions".into()));
    assert!(req.contains(&"sortBy".into()));
    assert!(req.contains(&"sortDir".into()));
}

// ── §9.3 守卫 ──

#[test]
fn guard_merges_groups_without_or_word() {
    // 「晚上拍的然后有树还有多人」→ 模型多组 → 合并为单 AND 组 + warning
    let mut intent = SearchIntentV2 {
        groups: vec![
            mk_group(vec![mk_concept("夜间", None, 0.95)]),
            mk_group(vec![mk_concept("树", None, 0.95)]),
        ],
        ..Default::default()
    };
    let warnings = guard_intent("晚上拍的然后有树还有多人", &mut intent);
    assert_eq!(intent.groups.len(), 1);
    assert_eq!(intent.groups[0].concepts.len(), 2);
    assert!(warnings.iter().any(|w| w.contains("合并")));
}

#[test]
fn guard_keeps_groups_with_or_word() {
    // 「晚上拍的树或者白天拍的建筑」→ 保留 2 组（组内 AND、组间 OR）
    let mut intent = SearchIntentV2 {
        groups: vec![
            mk_group(vec![
                mk_concept("夜间", None, 0.95),
                mk_concept("树", None, 0.95),
            ]),
            mk_group(vec![
                mk_concept("白天", None, 0.95),
                mk_concept("建筑", None, 0.95),
            ]),
        ],
        ..Default::default()
    };
    let warnings = guard_intent("晚上拍的树或者白天拍的建筑", &mut intent);
    assert_eq!(intent.groups.len(), 2);
    assert!(!warnings.iter().any(|w| w.contains("合并")));
}

#[test]
fn guard_ungrounded_asset_type_reverts_to_all() {
    // 原文没提「图片/照片」→ 模型给 image → 改回 all + warning
    let mut intent = SearchIntentV2 {
        groups: vec![SearchGroupV2 {
            asset_type: "image".into(),
            concepts: vec![mk_concept("夜景", None, 0.9)],
            ..Default::default()
        }],
        ..Default::default()
    };
    let warnings = guard_intent("晚上拍的夜景", &mut intent);
    assert_eq!(intent.groups[0].asset_type, "all");
    assert!(warnings.iter().any(|w| w.contains("图片/照片")));
    // 原文明确「照片」→ 保留 image
    let mut intent2 = SearchIntentV2 {
        groups: vec![SearchGroupV2 {
            asset_type: "image".into(),
            concepts: vec![mk_concept("夜景", None, 0.9)],
            ..Default::default()
        }],
        ..Default::default()
    };
    let w2 = guard_intent("这张照片是夜景", &mut intent2);
    assert_eq!(intent2.groups[0].asset_type, "image");
    assert!(w2.is_empty());
}

#[test]
fn guard_cleans_stopwords_and_sentences() {
    let mut intent = SearchIntentV2 {
        groups: vec![mk_group(vec![
            mk_concept("然后", None, 0.9),                       // 停用词
            mk_concept("画面中", None, 0.9),                     // 停用词
            mk_concept("晚上拍的树还有很多人在一起", None, 0.9), // 句子化（>12 字）
            mk_concept(" 银杏树 ", None, 0.9),                   // trim
            mk_concept("银杏树", None, 0.8),                     // 去重
        ])],
        ..Default::default()
    };
    let warnings = guard_intent("银杏树下的老人", &mut intent);
    assert_eq!(intent.groups[0].concepts.len(), 1);
    assert_eq!(intent.groups[0].concepts[0].text, "银杏树");
    assert!(warnings.iter().any(|w| w.contains("句子而非原子概念")));
}

#[test]
fn guard_clamps_confidence() {
    let mut intent = SearchIntentV2 {
        exclusions: vec![mk_concept("夜景", None, 7.0)],
        ..Default::default()
    };
    let _ = guard_intent("不要夜景", &mut intent);
    assert_eq!(intent.exclusions[0].confidence, Some(1.0));
}

// ── §9.4/§9.5 expr 生成（真实 DB） ──

fn setup_facets_and_tags(conn: &rusqlite::Connection) {
    let now = 1_700_000_000_000i64;
    for (k, n) in [
        ("subject", "主体"),
        ("scene", "场景"),
        ("lighting", "光线"),
        ("people", "人物"),
    ] {
        conn.execute(
                "INSERT OR IGNORE INTO tag_facets
                 (key, display_name, description, selection_mode, max_items, sort_order, is_system, status, applies_to, created_at, updated_at)
                 VALUES (?1, ?2, '', 'multi', 5, 0, 1, 'active', 'all', ?3, ?3)",
                rusqlite::params![k, n, now],
            )
            .unwrap();
    }
    for (facet, name) in [
        ("subject", "树"),
        ("subject", "花"),
        ("subject", "老人"),
        ("people", "多人"),
        ("people", "人群"),
        ("lighting", "夜景"),
        ("lighting", "白天"),
        ("scene", "建筑"),
    ] {
        tags::create_in_facet(conn, name, None, Some(facet)).unwrap();
    }
    // 人群 → 多人 的可搜索别名（同 tagId 验证用）
    let duo = tags::search_candidates(conn, Some("people"), "多人").unwrap();
    let duo_id = duo.iter().find(|t| t.name == "多人").map(|t| t.id).unwrap();
    conn.execute(
        "INSERT INTO tag_aliases (tag_id, alias, normalized_alias, is_searchable, created_at)
             VALUES (?1, '人群', '人群', 1, ?2)",
        rusqlite::params![duo_id, now],
    )
    .unwrap();
}

#[test]
fn expr_group_and_or_not_shape() {
    let conn = init_memory().unwrap();
    setup_facets_and_tags(&conn);
    // 「晚上拍的树或者白天拍的建筑」→ (夜间∧树) OR (白天∧建筑)
    let intent = SearchIntentV2 {
        groups: vec![
            SearchGroupV2 {
                asset_type: "all".into(),
                concepts: vec![
                    mk_concept("夜景", Some("lighting"), 0.95),
                    mk_concept("树", Some("subject"), 0.95),
                ],
                ..Default::default()
            },
            SearchGroupV2 {
                asset_type: "all".into(),
                concepts: vec![
                    mk_concept("白天", Some("lighting"), 0.95),
                    mk_concept("建筑", Some("scene"), 0.95),
                ],
                ..Default::default()
            },
        ],
        ..Default::default()
    };
    let (expr, resolved, warnings) = build_expr_from_v2(&conn, &intent).unwrap();
    assert!(warnings.is_empty());
    let expr = expr.unwrap();
    match &expr {
        QueryExpr::Or { children } => {
            assert_eq!(children.len(), 2);
            match &children[0] {
                QueryExpr::And { children } => assert_eq!(children.len(), 2),
                _ => panic!("组内应为 AND"),
            }
        }
        _ => panic!("组间应为 OR"),
    }
    assert_eq!(resolved.len(), 4);
    crate::db::query_expr::validate_expr(&expr).unwrap();
}

#[test]
fn expr_same_facet_two_concepts_are_two_leaves_not_any() {
    let conn = init_memory().unwrap();
    setup_facets_and_tags(&conn);
    // 「有树还有花」→ 两个独立 tag leaf（同一分面 subject），禁止 mode:any 合并
    let intent = SearchIntentV2 {
        groups: vec![mk_group(vec![
            mk_concept("树", Some("subject"), 0.95),
            mk_concept("花", Some("subject"), 0.95),
        ])],
        ..Default::default()
    };
    let (expr, resolved, _) = build_expr_from_v2(&conn, &intent).unwrap();
    assert_eq!(resolved.len(), 2);
    let expr = expr.unwrap();
    match &expr {
        QueryExpr::And { children } => {
            let tag_leaves: Vec<_> = children
                .iter()
                .filter_map(|c| match c {
                    QueryExpr::Leaf {
                        cond: LeafCond::Tag { tag_ids, .. },
                    } => Some(tag_ids.clone()),
                    _ => None,
                })
                .collect();
            assert_eq!(tag_leaves.len(), 2, "树+花 必须是两个独立 tag leaf");
            assert!(tag_leaves.iter().all(|t| t.len() == 1));
        }
        _ => panic!("应组装为 AND"),
    }
}

#[test]
fn expr_unmapped_concept_becomes_content_search() {
    let conn = init_memory().unwrap();
    setup_facets_and_tags(&conn);
    // 「银杏树下的老人」：无「银杏树」标签 → 老人(tag) AND content(银杏树)
    let intent = SearchIntentV2 {
        groups: vec![mk_group(vec![
            mk_concept("银杏树", Some("subject"), 0.7), // 无标签 → content leaf
            mk_concept("老人", Some("subject"), 0.95),  // 有标签
        ])],
        ..Default::default()
    };
    let (expr, resolved, warnings) = build_expr_from_v2(&conn, &intent).unwrap();
    assert!(warnings.is_empty());
    assert_eq!(resolved.len(), 1);
    let expr = expr.unwrap();
    let mut has_content_leaf = false;
    let mut has_tag_leaf = false;
    if let QueryExpr::And { children } = &expr {
        for c in children {
            if let QueryExpr::Leaf { cond } = c {
                match cond {
                    LeafCond::Search { scope, .. } => {
                        has_content_leaf = *scope == crate::db::query_expr::SearchScope::Content;
                    }
                    LeafCond::Tag { .. } => has_tag_leaf = true,
                    _ => {}
                }
            }
        }
    }
    assert!(has_content_leaf, "银杏树 应转 content 搜索 leaf");
    assert!(has_tag_leaf, "老人 应为 tag leaf");
}

#[test]
fn expr_low_confidence_concept_is_dropped_with_warning() {
    let conn = init_memory().unwrap();
    setup_facets_and_tags(&conn);
    let intent = SearchIntentV2 {
        groups: vec![mk_group(vec![mk_concept("某种不确定的东西", None, 0.3)])],
        ..Default::default()
    };
    let (expr, _, warnings) = build_expr_from_v2(&conn, &intent).unwrap();
    assert!(expr.is_none(), "低置信不产生硬条件");
    assert!(warnings.iter().any(|w| w.contains("未采用概念")));
}

#[test]
fn expr_synonyms_resolve_to_same_tag_id_single_leaf() {
    let conn = init_memory().unwrap();
    setup_facets_and_tags(&conn);
    // 「人群」「多人」→ 同一 tagId（人群是 多人的可搜索别名）→ 只产生一个 leaf
    let intent = SearchIntentV2 {
        groups: vec![mk_group(vec![
            mk_concept("多人", Some("people"), 0.95),
            mk_concept("人群", Some("people"), 0.95),
        ])],
        ..Default::default()
    };
    let (expr, resolved, _) = build_expr_from_v2(&conn, &intent).unwrap();
    // 解析层分别命中同一 tagId：expr 归一化后按 tagId 去重 → 1 个 leaf
    let expr = expr.unwrap();
    let tag_ids: Vec<i64> = match &expr {
        QueryExpr::And { children } => children
            .iter()
            .filter_map(|c| match c {
                QueryExpr::Leaf {
                    cond: LeafCond::Tag { tag_ids, .. },
                } => Some(tag_ids.clone()),
                _ => None,
            })
            .flatten()
            .collect(),
        QueryExpr::Leaf {
            cond: LeafCond::Tag { tag_ids, .. },
        } => tag_ids.clone(),
        _ => vec![],
    };
    assert_eq!(resolved.len(), 2, "两个概念各自解析命中");
    let ids = resolved.iter().map(|r| r.tag_id).collect::<Vec<_>>();
    assert_eq!(ids[0], ids[1], "人群与多人应命中同一 tagId");
    assert_eq!(tag_ids.len(), 1, "同 tagId 只保留一个 leaf");
}

#[test]
fn expr_exclusion_wins_over_positive_same_tag() {
    let conn = init_memory().unwrap();
    setup_facets_and_tags(&conn);
    // 正向「夜景」+ 排除「夜景」→ 以排除为准，正向 leaf 被移除
    let intent = SearchIntentV2 {
        groups: vec![mk_group(vec![mk_concept("夜景", Some("lighting"), 0.95)])],
        exclusions: vec![mk_concept("夜景", Some("lighting"), 0.95)],
        ..Default::default()
    };
    let (expr, _, warnings) = build_expr_from_v2(&conn, &intent).unwrap();
    let expr = expr.unwrap();
    // 根 = AND(NOT(夜景)) 或直接 NOT(夜景) —— 正向被移除
    let mut tag_leaf_count = 0;
    collect_tag_leaves(&expr, &mut tag_leaf_count);
    assert_eq!(tag_leaf_count, 1, "只有排除的 tag leaf，正向被移除");
    assert!(warnings.iter().any(|w| w.contains("包含与排除")));
}

fn collect_tag_leaves(e: &QueryExpr, count: &mut usize) {
    match e {
        QueryExpr::Leaf {
            cond: LeafCond::Tag { .. },
        } => *count += 1,
        QueryExpr::And { children } | QueryExpr::Or { children } => {
            for c in children {
                collect_tag_leaves(c, count);
            }
        }
        QueryExpr::Not { child } => collect_tag_leaves(child, count),
        _ => {}
    }
}

#[test]
fn expr_file_name_text_term() {
    let conn = init_memory().unwrap();
    setup_facets_and_tags(&conn);
    // 「IMG_1097」→ fileName 范围 text term
    let intent = SearchIntentV2 {
        groups: vec![SearchGroupV2 {
            asset_type: "all".into(),
            text_terms: vec![IntentTextTerm {
                text: "IMG_1097".into(),
                scope: "fileName".into(),
            }],
            ..Default::default()
        }],
        ..Default::default()
    };
    let (expr, _, _) = build_expr_from_v2(&conn, &intent).unwrap();
    let expr = expr.unwrap();
    match &expr {
        QueryExpr::Leaf {
            cond: LeafCond::Search { value, scope },
        } => {
            assert_eq!(value, "IMG_1097");
            assert_eq!(*scope, crate::db::query_expr::SearchScope::FileName);
        }
        _ => panic!("应为 fileName 搜索 leaf"),
    }
}

#[test]
fn expr_exclusion_content_not_shape() {
    let conn = init_memory().unwrap();
    setup_facets_and_tags(&conn);
    // 排除未映射概念（conf ≥ 0.55）→ NOT(content)
    let intent = SearchIntentV2 {
        exclusions: vec![mk_concept("银幕", None, 0.7)],
        ..Default::default()
    };
    let (expr, _, _) = build_expr_from_v2(&conn, &intent).unwrap();
    let expr = expr.unwrap();
    match &expr {
        QueryExpr::Not { child } => match child.as_ref() {
            QueryExpr::Leaf {
                cond: LeafCond::Search { scope, .. },
            } => assert_eq!(*scope, crate::db::query_expr::SearchScope::Content),
            _ => panic!("排除应为 NOT(content)"),
        },
        _ => panic!("应为 NOT"),
    }
}

// ── 词典（§9.2.1） ──

#[test]
fn dictionary_includes_searchable_aliases_and_sanitizes() {
    let conn = init_memory().unwrap();
    setup_facets_and_tags(&conn);
    let facets = vec![FacetPromptContext {
        key: "people".into(),
        display_name: "人物".into(),
        description: String::new(),
        selection_mode: "multi".into(),
        max_items: Some(5),
        ..Default::default()
    }];
    let dict = collect_tag_dictionary(&conn, &facets).unwrap();
    let line = dict
        .iter()
        .find(|l| l.contains("多人"))
        .expect("词典应含 多人");
    assert!(line.contains("人群"), "可搜索别名应进词典：{line}");
    // 非可搜索别名不出现（未造，跳过）；控制字符被清除
    assert!(dict.iter().all(|l| !l.chars().any(|c| c.is_control())));
}

#[test]
fn core_taxonomy_paths_and_person_queries_resolve_to_people() {
    let conn = init_memory().unwrap();
    crate::db::ensure_default_taxonomy(&conn).unwrap();
    let facets = crate::db::tag_facets::build_prompt_context(&conn, "all").unwrap();
    let dict = collect_tag_dictionary(&conn, &facets).unwrap();
    assert!(
        dict.iter()
            .any(|line| line.contains("性别 / 女性") && line.contains("term: 女性")),
        "词典应包含父子路径与叶子名：{dict:?}"
    );

    match resolve_concept(&conn, &mk_concept("女性", Some("people"), 0.95), false).unwrap() {
        ConceptOutcome::Tag(tag) => {
            assert_eq!(tag.facet_key, "people");
            assert_eq!(tag.path, "性别 / 女性");
        }
        _ => panic!("女性应解析为 people 标签"),
    }
    match resolve_concept(&conn, &mk_concept("人像", Some("subject"), 0.95), false).unwrap() {
        ConceptOutcome::Tag(tag) => {
            assert_eq!(tag.facet_key, "subject");
            assert_eq!(tag.text, "人像");
        }
        _ => panic!("人像应通过别名解析为 subject「人」"),
    }
}

#[test]
fn confirmed_new_word_enters_dictionary_without_restart() {
    let conn = init_memory().unwrap();
    crate::db::ensure_default_taxonomy(&conn).unwrap();
    let tag_id = crate::db::tags::find_or_create_canonical(&conn, "subject", "蒲公英")
        .expect("确认新词应写入对应分面");
    let facets = crate::db::tag_facets::build_prompt_context(&conn, "all").unwrap();
    let dict = collect_tag_dictionary(&conn, &facets).unwrap();

    assert!(
        dict.iter().any(|line| line == "蒲公英 | term: 蒲公英"),
        "新词确认后应进入下一次搜索词典：{dict:?}"
    );
    match resolve_concept(&conn, &mk_concept("蒲公英", Some("subject"), 0.95), false).unwrap() {
        ConceptOutcome::Tag(tag) => {
            assert_eq!(tag.tag_id, tag_id);
            assert_eq!(tag.facet_key, "subject");
            assert_eq!(tag.path, "蒲公英");
        }
        _ => panic!("已确认新词应直接解析为标签"),
    }
}

// ── 元数据能力清单 / schema 收窄 / 容错降级（第六轮反馈） ──

fn mk_meta(
    key: &str,
    op: &str,
    value: Option<serde_json::Value>,
    values: Option<Vec<serde_json::Value>>,
    min: Option<serde_json::Value>,
    max: Option<serde_json::Value>,
) -> MetadataFilter {
    MetadataFilter {
        key: key.into(),
        op: op.into(),
        value,
        values,
        min,
        max,
    }
}

#[test]
fn prompt_teaches_metadata_capabilities() {
    let p = build_system_prompt(&[]);
    // key 名与单位/格式教学必须存在，模型不再靠猜
    for needle in [
        "file_size",
        "字节",
        "taken_at",
        "YYYY-MM-DD",
        "duration_ms",
        "毫秒",
        "width/height",
        "resolution",
        "dominant_sat",
        "latitude",
        "longitude",
        "有符号十进制度",
        "aspect_ratio",
        "has_location",
        "untaggedOnly",
    ] {
        assert!(p.contains(needle), "提示词应教学：{needle}");
    }
    // 关键换算示例：10~105MB → 字节区间
    assert!(p.contains("10485760"), "file_size 示例应含 10MB 字节数");
    assert!(p.contains("110100480"), "file_size 示例应含 105MB 字节数");
    // 四个 metadata 输出示例（file_size / taken_at / 4K横图 / 未打标）
    assert!(p.contains("元数据输出示例 A"));
    assert!(p.contains("元数据输出示例 B"));
    assert!(p.contains("元数据输出示例 C"));
    assert!(p.contains("元数据输出示例 D"));
    assert!(
        p.contains("preferredMetadata"),
        "模型需区分元数据软偏好与硬过滤"
    );
    assert!(p.contains("绿色只能加分，不能筛掉非绿色素材"));
    // 分辨率档位 → 像素；横竖图 → aspect_ratio；优先互斥；禁止编造 tags_count
    assert!(p.contains("3840"), "4K 应教学为 width gte 3840");
    assert!(p.contains("互斥铁律"), "preferred/concepts 互斥必须强调");
    assert!(p.contains("最好要年轻女性"), "必须覆盖组合偏好的回归示例");
    assert!(
        p.contains("concepts=[草地]、preferred=[近景,自然光]"),
        "必须覆盖同一组的硬条件与偏好结构"
    );
    assert!(p.contains("tags_count"), "必须明令禁止编造 tags_count");
    // 相对日期：注入真实当前年份，且不再出现「当年」占位字样
    let year = chrono::Local::now().format("%Y").to_string();
    assert!(p.contains(&year), "taken_at 教学应注入当前真实年份 {year}");
    // 不得再把「当年8月1日」这类占位中文当成 min/max 的值（禁令中可以提到「当年」这个词）
    assert!(
        !p.contains("当年8月1日"),
        "taken_at 示例值必须是真实日期，不得是占位中文"
    );
}

#[test]
fn search_prompt_uses_editable_facet_descriptions_without_key_semantics() {
    let facets = [FacetPromptContext {
        key: "brand_info".into(),
        display_name: "品牌信息".into(),
        description: "记录画面中可读出的品牌标识，不记录场景".into(),
        ..Default::default()
    }];
    let system = build_system_prompt(&facets);
    let user = build_user_prompt(&[], &facets, "找有品牌的照片", "");

    assert!(system.contains("brand_info"));
    assert!(system.contains("不要推断 key 的业务含义"));
    assert!(!system.contains("人物统一走 people"));
    assert!(!system.contains("people"));
    assert!(!system.contains("subject"));
    assert!(!system.contains("scene"));
    assert!(user.contains("记录画面中可读出的品牌标识，不记录场景"));
    assert!(user.contains("找有品牌的照片"));
}

#[test]
fn schema_metadata_enums_match_whitelist_contract() {
    let s = intent_schema(&[]);
    let m = &s["properties"]["groups"]["items"]["properties"]["metadata"]["items"];
    let keys: Vec<&str> = m["properties"]["key"]["enum"]
        .as_array()
        .expect("key 必须有 enum")
        .iter()
        .map(|v| v.as_str().unwrap())
        .collect();
    let ops: Vec<&str> = m["properties"]["op"]["enum"]
        .as_array()
        .expect("op 必须有 enum")
        .iter()
        .map(|v| v.as_str().unwrap())
        .collect();
    assert_eq!(keys, METADATA_KEYS, "enum 必须直接取自契约常量");
    assert_eq!(ops, METADATA_OPS, "enum 必须直接取自契约常量");
    // S0：单一事实源 —— METADATA_KEYS（= schema enum）= db/search_query.rs
    // ALL_METADATA_KEYS（= key_spec 全部分支，含 rating/has_location）。
    assert_eq!(
        METADATA_KEYS,
        crate::db::search_query::ALL_METADATA_KEYS,
        "本文件不得再维护一份会漂移的 key 列表"
    );
    // 白名单 key 必须个个能编译（加了 key 忘了 spec 由 whitelist_single_source 抓）
    for k in keys {
        assert!(
            crate::db::search_query::is_supported_metadata_key(k),
            "schema 枚举了无法编译的 key：{k}"
        );
    }
    // op 全集与白名单各 key allowed_ops 并集一致
    assert_eq!(
        ops,
        vec!["eq", "in", "gt", "gte", "lt", "lte", "between", "contains"]
    );
}

#[test]
fn sanitize_drops_invalid_metadata_and_keeps_valid() {
    let mut intent = SearchIntentV2 {
        groups: vec![SearchGroupV2 {
            asset_type: "all".into(),
            metadata: vec![
                // 未知 key → 丢弃
                mk_meta(
                    "magic_field",
                    "eq",
                    Some(serde_json::json!(1)),
                    None,
                    None,
                    None,
                ),
                // 白名单 key + 不支持的 op（taken_at 不支持 eq）→ 丢弃
                mk_meta(
                    "taken_at",
                    "eq",
                    Some(serde_json::json!("2026-08-01")),
                    None,
                    None,
                    None,
                ),
                // 白名单 key + 非法值（file_size 为负）→ 丢弃
                mk_meta(
                    "file_size",
                    "gte",
                    Some(serde_json::json!(-5)),
                    None,
                    None,
                    None,
                ),
                // 合法条件 → 保留
                mk_meta(
                    "width",
                    "gte",
                    Some(serde_json::json!(1920)),
                    None,
                    None,
                    None,
                ),
            ],
            ..Default::default()
        }],
        ..Default::default()
    };
    let warnings = sanitize_metadata(&mut intent);
    assert_eq!(warnings.len(), 3, "三条非法条件各产生一条 warning");
    assert!(warnings.iter().any(|w| w.contains("magic_field")));
    assert!(warnings.iter().any(|w| w.contains("taken_at")));
    let kept = &intent.groups[0].metadata;
    assert_eq!(kept.len(), 1, "合法条件保留");
    assert_eq!(kept[0].key, "width");
    // 降级后结构校验不再因 metadata 报错（其余合法条件可继续执行）
    validate_intent(&intent, &[]).unwrap();
}

#[test]
fn sanitize_keeps_file_size_between_and_taken_month_examples() {
    // 提示词教学的两个标杆示例必须能通过白名单编译（不被降级丢弃）
    let mut intent = SearchIntentV2 {
        groups: vec![SearchGroupV2 {
            asset_type: "all".into(),
            metadata: vec![
                // 「10~105MB」→ between 10485760..110100480
                mk_meta(
                    "file_size",
                    "between",
                    None,
                    None,
                    Some(serde_json::json!(10485760)),
                    Some(serde_json::json!(110100480)),
                ),
                // 「8月份」→ between 当月首末日（YYYY-MM-DD，左闭右开）
                mk_meta(
                    "taken_at",
                    "between",
                    None,
                    None,
                    Some(serde_json::json!("2026-08-01")),
                    Some(serde_json::json!("2026-08-31")),
                ),
            ],
            ..Default::default()
        }],
        ..Default::default()
    };
    let warnings = sanitize_metadata(&mut intent);
    assert!(warnings.is_empty(), "教学示例必须全部合法：{warnings:?}");
    assert_eq!(intent.groups[0].metadata.len(), 2);
    // 进一步确认能编译为 SQL 片段（与执行层同一入口）
    for f in &intent.groups[0].metadata {
        assert!(
            crate::db::search_query::compile_metadata(f)
                .unwrap()
                .is_some(),
            "{} {} 应可编译",
            f.key,
            f.op
        );
    }
}
// ── W6 搜索健壮化（§W6）──

/// W6-1：facetHint enum 收窄 —— 实时分面 key 必须出现在 schema enum 中
#[test]
fn intent_schema_enum_contains_user_facet() {
    let facets = vec![
        FacetPromptContext {
            key: "scene".into(),
            display_name: "场景".into(),
            selection_mode: "single".into(),
            max_items: Some(3),
            description: String::new(),
            ..Default::default()
        },
        FacetPromptContext {
            key: "mood".into(),
            display_name: "氛围".into(),
            selection_mode: "multi".into(),
            max_items: None,
            description: String::new(),
            ..Default::default()
        },
    ];
    let schema = intent_schema(&facets);
    let hint_enum = &schema["properties"]["groups"]["items"]["properties"]["concepts"]["items"]
        ["properties"]["facetHint"]["anyOf"][0]["enum"];
    let keys: Vec<&str> = hint_enum
        .as_array()
        .unwrap()
        .iter()
        .map(|v| v.as_str().unwrap())
        .collect();
    assert!(keys.contains(&"scene"));
    assert!(keys.contains(&"mood"));
    assert!(!keys.contains(&"不存在的分面"));
}

/// W6-2：8 种畸形 AI 返回 —— 全部降级为关键词搜索或部分理解，绝不 Err
#[test]
fn search_never_errors_on_malformed_ai() {
    let facets: Vec<FacetPromptContext> = vec![];
    let text = "海边日落";
    // 1. 空串
    let (i, w) = degrade_parse("", text, &facets);
    assert!(
        is_keyword_fallback(&i, text),
        "空串应关键词兜底；warnings={w:?}"
    );
    // 2. 非 JSON
    let (i, w) = degrade_parse("我觉得你搜不到", text, &facets);
    assert!(
        is_keyword_fallback(&i, text),
        "非 JSON 应关键词兜底；warnings={w:?}"
    );
    // 3. 未知 facet key → 保留 concept，清掉 hint（lenient）
    let (i, w) = degrade_parse(
        r#"{"groups":[{"assetType":"all","concepts":[{"text":"海边","role":"scene","facetHint":"not_a_facet","confidence":0.9}],"textTerms":[],"metadata":[]}],"exclusions":[],"sortBy":null,"sortDir":null}"#,
        text,
        &facets,
    );
    assert!(!is_keyword_fallback(&i, text), "未知 key 不应兜底");
    assert!(
        i.groups[0].concepts[0].facet_hint.is_none(),
        "未知 hint 应清空"
    );
    assert!(!w.is_empty(), "应有 warning");
    // 4. 非法 op → 剔除该条 metadata，保留其余
    let (i, w) = degrade_parse(
        r#"{"groups":[{"assetType":"all","concepts":[{"text":"海边","role":"scene","facetHint":null,"confidence":0.9}],"textTerms":[],"metadata":[{"key":"file_size","op":"mega","value":100,"values":null,"min":null,"max":null}]}],"exclusions":[],"sortBy":null,"sortDir":null}"#,
        text,
        &facets,
    );
    assert!(!is_keyword_fallback(&i, text));
    assert!(i.groups[0].metadata.is_empty(), "非法 metadata 应被剔除");
    assert!(!w.is_empty());
    // 5. 值类型错（字符串当数值）→ 剔除该条 metadata
    let (i, w) = degrade_parse(
        r#"{"groups":[{"assetType":"all","concepts":[{"text":"海边","role":"scene","facetHint":null,"confidence":0.9}],"textTerms":[],"metadata":[{"key":"file_size","op":"gt","value":"not-a-number","values":null,"min":null,"max":null}]}],"exclusions":[],"sortBy":null,"sortDir":null}"#,
        text,
        &facets,
    );
    assert!(i.groups[0].metadata.is_empty());
    assert!(!w.is_empty());
    // 6. 空 groups → 关键词兜底
    let (i, w) = degrade_parse(
        r#"{"groups":[],"exclusions":[],"sortBy":null,"sortDir":null}"#,
        text,
        &facets,
    );
    assert!(
        is_keyword_fallback(&i, text),
        "空 groups 应兜底；warnings={w:?}"
    );
    // 空主体 + 非空排除也必须关键词兜底，不能执行成纯 mustNot（近似全库）。
    let (i, w) = degrade_parse(
        r#"{"groups":[],"exclusions":[{"text":"夜景","role":"scene","facetHint":null,"confidence":0.9}],"sortBy":null,"sortDir":null}"#,
        text,
        &facets,
    );
    assert!(
        is_keyword_fallback(&i, text),
        "只有排除项时也应关键词兜底；warnings={w:?}"
    );
    // 7. 超长概念 → 结构校验失败 → 兜底
    let long = "很".repeat(200);
    let (i, w) = degrade_parse(
        &format!(
            r#"{{"groups":[{{"assetType":"all","concepts":[{{"text":"{long}","role":"scene","facetHint":null,"confidence":0.9}}],"textTerms":[],"metadata":[]}}],"exclusions":[],"sortBy":null,"sortDir":null}}"#
        ),
        text,
        &facets,
    );
    assert!(
        is_keyword_fallback(&i, text),
        "超长概念应兜底；warnings={w:?}"
    );
    // 8. 混入 markdown 围栏 → 剥围栏后正常解析（不兜底）
    let (i, w) = degrade_parse(
            "```json\n{\"groups\":[{\"assetType\":\"all\",\"concepts\":[{\"text\":\"海边\",\"role\":\"scene\",\"facetHint\":null,\"confidence\":0.9}],\"textTerms\":[],\"metadata\":[]}],\"exclusions\":[],\"sortBy\":null,\"sortDir\":null}\n```",
            text,
            &facets,
        );
    assert!(
        !is_keyword_fallback(&i, text),
        "围栏剥除后应正常解析；warnings={w:?}"
    );
}

/// W6-3：部分剔除规则 —— 非法 sortBy/sortDir/assetType → 默认；未知 hint → 全分面
#[test]
fn sanitize_all_corrects_known_keys() {
    let facets: Vec<FacetPromptContext> = vec![];
    let mut intent = serde_json::from_str::<SearchIntentV2>(
            r#"{"groups":[{"assetType":"whatever","concepts":[{"text":"海边","role":"scene","facetHint":"bogus","confidence":0.9}],"textTerms":[],"metadata":[]}],"exclusions":[],"sortBy":"rank","sortDir":"sideways"}"#,
        )
        .unwrap();
    let warnings = sanitize_all(&mut intent, &facets);
    assert!(intent.sort_by.is_none(), "非法 sortBy 应置默认");
    assert!(intent.sort_dir.is_none(), "非法 sortDir 应置默认");
    assert_eq!(
        intent.groups[0].asset_type, "all",
        "非法 assetType 应改 all"
    );
    assert!(intent.groups[0].concepts[0].facet_hint.is_none());
    assert!(!warnings.is_empty());
}

#[test]
fn warns_when_explicit_units_are_missing_from_metadata() {
    let intent = SearchIntentV2 {
        groups: vec![SearchGroupV2::default()],
        ..Default::default()
    };
    let warnings = warn_missing_explicit_metadata("横图，大于 5MB，时长 10 秒", &intent);
    assert!(warnings.iter().any(|w| w.contains("file_size")));
    assert!(warnings.iter().any(|w| w.contains("duration_ms")));
    assert!(warnings.iter().any(|w| w.contains("aspect_ratio")));
}

/// W6-3：全非法 group → 剔除；全部 group 被剔 → 落第 3 层
#[test]
fn sanitize_all_drops_empty_groups_and_falls_back() {
    let facets: Vec<FacetPromptContext> = vec![];
    // 两个 group：一个只有合法概念，一个全空
    let mut intent = serde_json::from_str::<SearchIntentV2>(
            r#"{"groups":[{"assetType":"all","concepts":[{"text":"海边","role":"scene","facetHint":null,"confidence":0.9}],"textTerms":[],"metadata":[]},{"assetType":"all","concepts":[],"textTerms":[],"metadata":[]}],"exclusions":[],"sortBy":null,"sortDir":null}"#,
        )
        .unwrap();
    let warnings = sanitize_all(&mut intent, &facets);
    assert_eq!(intent.groups.len(), 1, "全空 group 应被剔除");
    assert!(!warnings.is_empty());
    // 全空 → degrade_parse 落第 3 层
    let (i, _w) = degrade_parse(
        r#"{"groups":[{"assetType":"all","concepts":[],"textTerms":[],"metadata":[]}],"exclusions":[],"sortBy":null,"sortDir":null}"#,
        "海边日落",
        &facets,
    );
    assert!(is_keyword_fallback(&i, "海边日落"));
}

/// 回归：纯素材类型组（assetType=video/image，无 concept/term/metadata，如「视频素材」）
/// 绝不能被当空组剔除 —— 修复前 sanitize_all 漏算 asset_type 导致整组被删、expr=null。
#[test]
fn sanitize_keeps_pure_asset_type_group() {
    let facets: Vec<FacetPromptContext> = vec![];
    let mut intent = serde_json::from_str::<SearchIntentV2>(
            r#"{"groups":[{"assetType":"video","concepts":[],"textTerms":[],"metadata":[]}],"exclusions":[],"sortBy":null,"sortDir":null}"#,
        )
        .unwrap();
    let _ = sanitize_all(&mut intent, &facets);
    assert_eq!(intent.groups.len(), 1, "纯视频类型组必须保留");
    assert_eq!(intent.groups[0].asset_type, "video");
}

/// 回归：纯 untaggedOnly 组（无 concept/term/metadata/类型）也不能被当空组剔除。
#[test]
fn sanitize_keeps_pure_untagged_group() {
    let facets: Vec<FacetPromptContext> = vec![];
    let mut intent = serde_json::from_str::<SearchIntentV2>(
            r#"{"groups":[{"assetType":"all","concepts":[],"textTerms":[],"metadata":[],"untaggedOnly":true}],"exclusions":[],"sortBy":null,"sortDir":null}"#,
        )
        .unwrap();
    let _ = sanitize_all(&mut intent, &facets);
    assert_eq!(intent.groups.len(), 1, "纯未打标组必须保留");
    assert!(intent.groups[0].untagged_only);
}

/// 「没打标签」→ 单个 Untagged 叶子；「没打标签的视频」→ AssetType(video) AND Untagged。
#[test]
fn build_expr_emits_untagged_leaf() {
    use crate::db::query_expr::{LeafCond, QueryExpr};
    let conn = init_memory().unwrap();
    fn count_untagged(e: &QueryExpr) -> usize {
        match e {
            QueryExpr::And { children } | QueryExpr::Or { children } => {
                children.iter().map(count_untagged).sum()
            }
            QueryExpr::Not { child } => count_untagged(child),
            QueryExpr::Leaf { cond } => usize::from(matches!(cond, LeafCond::Untagged)),
        }
    }
    let pure = SearchIntentV2 {
        groups: vec![SearchGroupV2 {
            asset_type: "all".into(),
            untagged_only: true,
            ..Default::default()
        }],
        ..Default::default()
    };
    let (expr, _, w) = build_expr_from_v2(&conn, &pure).unwrap();
    let expr = expr.expect("纯未打标必须产出非空 expr");
    assert_eq!(count_untagged(&expr), 1, "应产出 1 个 Untagged 叶子：{w:?}");

    let vid = SearchIntentV2 {
        groups: vec![SearchGroupV2 {
            asset_type: "video".into(),
            untagged_only: true,
            ..Default::default()
        }],
        ..Default::default()
    };
    let (expr2, _, _) = build_expr_from_v2(&conn, &vid).unwrap();
    let expr2 = expr2.expect("未打标视频必须产出非空 expr");
    assert_eq!(count_untagged(&expr2), 1);
    match &expr2 {
        QueryExpr::And { children } => {
            let has_video = children.iter().any(|c| {
                    matches!(c, QueryExpr::Leaf { cond: LeafCond::AssetType { value } } if value == "video")
                });
            assert!(has_video, "未打标视频应同时含 AssetType(video) 叶子");
        }
        other => panic!("未打标视频应为 And 组，实际：{other:?}"),
    }
}

/// 回归（#14）：模型把「优先近景」误拆进独立 group 时，无 OR 词合并多组后，
/// 该优先项必须保留为 preferred（加分），而不是被 v2_to_v3 升级成硬必须 concepts。
#[test]
fn merge_groups_keeps_misplaced_preferred_soft() {
    let raw = r#"{"groups":[
          {"assetType":"all","concepts":[{"text":"草地","role":"scene","facetHint":"scene","confidence":0.95,"necessity":"required","evidence":null,"weight":null,"termMatch":"alias"}],"textTerms":[],"metadata":[],"untaggedOnly":false,"preferred":[]},
          {"assetType":"all","concepts":[],"textTerms":[],"metadata":[],"untaggedOnly":false,"preferred":[{"text":"近景","role":"composition","facetHint":"composition","confidence":0.9,"necessity":"preferred","evidence":"优先近景","weight":1.0,"termMatch":"alias"}]}
        ],"exclusions":[],"sortBy":null,"sortDir":null}"#;
    let (out, _w) = degrade_parse_v3(raw, "草地，优先近景", &[]);
    assert_eq!(out.groups.len(), 1, "无「或」词的多组应合并为一组");
    let g = &out.groups[0];
    assert!(
        g.concepts.iter().any(|c| c.text == "草地"),
        "必须项草地保留"
    );
    assert!(
        g.preferred.iter().any(|c| c.text == "近景"),
        "误拆到独立组的优先项应保留为 preferred"
    );
    assert!(
        !g.concepts.iter().any(|c| c.text == "近景"),
        "优先项近景不得被升级为硬必须"
    );
}

#[test]
fn repair_moves_alias_concepts_from_preferred_clause() {
    let mut intent = SearchIntentV3 {
        groups: vec![SearchGroupV3 {
            asset_type: "all".into(),
            concepts: vec![
                SearchConceptV3 {
                    text: "青年".into(),
                    role: "people".into(),
                    facet_hint: Some("people".into()),
                    confidence: Some(0.95),
                    necessity: Necessity::Required,
                    weight: None,
                    evidence: None,
                    term_match: crate::db::tags::TermMatch::Alias,
                },
                SearchConceptV3 {
                    text: "女性".into(),
                    role: "people".into(),
                    facet_hint: Some("people".into()),
                    confidence: Some(0.95),
                    necessity: Necessity::Required,
                    weight: None,
                    evidence: None,
                    term_match: crate::db::tags::TermMatch::Alias,
                },
            ],
            ..Default::default()
        }],
        ..Default::default()
    };
    let warnings = repair_misplaced_preferred(
        "最好要年轻女性",
        &[
            "性别 / 女性 | term: 女性".into(),
            "年龄 / 青年 | term: 青年 | aliases: 年轻".into(),
        ],
        &mut intent,
    );
    let group = &intent.groups[0];
    assert!(group.concepts.is_empty(), "整段偏好不能留在必须区");
    assert_eq!(
        group
            .preferred
            .iter()
            .map(|c| c.text.as_str())
            .collect::<Vec<_>>(),
        vec!["青年", "女性"]
    );
    assert!(group
        .preferred
        .iter()
        .all(|c| c.evidence.as_deref() == Some("最好要年轻女性")));
    assert!(warnings.iter().any(|w| w.contains("纠正为优先")));
}

#[test]
fn repair_keeps_explicit_required_concept_outside_preference_clause() {
    let mut intent = SearchIntentV3 {
        groups: vec![SearchGroupV3 {
            asset_type: "all".into(),
            concepts: vec![
                SearchConceptV3 {
                    text: "女性".into(),
                    role: "people".into(),
                    facet_hint: Some("people".into()),
                    confidence: Some(0.95),
                    necessity: Necessity::Required,
                    weight: None,
                    evidence: None,
                    term_match: crate::db::tags::TermMatch::Alias,
                },
                SearchConceptV3 {
                    text: "青年".into(),
                    role: "people".into(),
                    facet_hint: Some("people".into()),
                    confidence: Some(0.95),
                    necessity: Necessity::Required,
                    weight: None,
                    evidence: None,
                    term_match: crate::db::tags::TermMatch::Alias,
                },
            ],
            ..Default::default()
        }],
        ..Default::default()
    };
    repair_misplaced_preferred(
        "要女性，最好年轻",
        &[
            "性别 / 女性 | term: 女性".into(),
            "年龄 / 青年 | term: 青年 | aliases: 年轻".into(),
        ],
        &mut intent,
    );
    let group = &intent.groups[0];
    assert_eq!(
        group
            .concepts
            .iter()
            .map(|c| c.text.as_str())
            .collect::<Vec<_>>(),
        vec!["女性"]
    );
    assert_eq!(
        group
            .preferred
            .iter()
            .map(|c| c.text.as_str())
            .collect::<Vec<_>>(),
        vec!["青年"]
    );
}

#[test]
fn v3_parse_preserves_pure_preferred_group() {
    let raw = r#"{"groups":[{"assetType":"all","concepts":[],"preferred":[{"text":"蓝天","role":"scene","facetHint":null,"confidence":0.8,"evidence":"最好有蓝天","weight":1.0,"termMatch":null}],"textTerms":[],"metadata":[]}],"exclusions":[],"sortBy":null,"sortDir":null}"#;
    let (intent, warnings) = degrade_parse_v3(raw, "最好有蓝天", &[]);
    assert_eq!(intent.groups.len(), 1, "纯偏好仍需保留占位 group");
    assert!(intent.groups[0].concepts.is_empty());
    assert_eq!(intent.groups[0].preferred.len(), 1);
    assert!(!is_keyword_fallback_v3(&intent, "最好有蓝天"));
    assert!(warnings.is_empty(), "合法纯偏好不应告警：{warnings:?}");
}

#[test]
fn v3_color_preference_stays_soft_and_legacy_hard_output_is_repaired() {
    let preferred_json = r#"{"groups":[{"assetType":"all","concepts":[],"textTerms":[],"metadata":[],"preferredMetadata":[{"key":"dominant_hue","op":"between","value":null,"values":null,"min":70,"max":155,"evidence":"最好主要是绿色","weight":1.0}],"untaggedOnly":false,"preferred":[]}],"exclusions":[],"sortBy":null,"sortDir":null}"#;
    let (preferred, preferred_warnings) = degrade_parse_v3(preferred_json, "最好主要是绿色", &[]);
    assert_eq!(preferred.groups[0].metadata.len(), 0);
    assert_eq!(preferred.groups[0].preferred_metadata.len(), 1);
    assert!(!is_keyword_fallback_v3(&preferred, "最好主要是绿色"));
    assert!(
        preferred_warnings.is_empty(),
        "合法软颜色条件不告警：{preferred_warnings:?}"
    );

    // 兼容旧模型错误地把颜色偏好写进必筛 metadata 的输出。
    let misplaced_json = r#"{"groups":[{"assetType":"all","concepts":[],"textTerms":[],"metadata":[{"key":"dominant_hue","op":"between","value":null,"values":null,"min":70,"max":155}],"preferredMetadata":[],"untaggedOnly":false,"preferred":[]}],"exclusions":[],"sortBy":null,"sortDir":null}"#;
    let (repaired, repair_warnings) = degrade_parse_v3(misplaced_json, "最好主要是绿色", &[]);
    assert!(repaired.groups[0].metadata.is_empty());
    assert_eq!(repaired.groups[0].preferred_metadata.len(), 1);
    assert!(repair_warnings
        .iter()
        .any(|warning| warning.contains("从必筛改为加分项")));
    assert!(!is_keyword_fallback_v3(&repaired, "最好主要是绿色"));
}

#[test]
fn explicit_color_requirement_is_not_downgraded_by_another_color_preference() {
    let raw = r#"{"groups":[{"assetType":"all","concepts":[],"textTerms":[],"metadata":[{"key":"dominant_hue","op":"between","value":null,"values":null,"min":70,"max":155}],"preferredMetadata":[{"key":"dominant_hue","op":"between","value":null,"values":null,"min":225,"max":295,"evidence":"最好有蓝色","weight":1.0}],"untaggedOnly":false,"preferred":[]}],"exclusions":[],"sortBy":null,"sortDir":null}"#;
    let (intent, warnings) = degrade_parse_v3(raw, "绿色素材，最好有蓝色", &[]);
    assert_eq!(
        intent.groups[0].metadata.len(),
        1,
        "明确要求的绿色须保留为硬条件"
    );
    assert_eq!(
        intent.groups[0].preferred_metadata.len(),
        1,
        "蓝色仍是软偏好"
    );
    assert!(
        warnings.is_empty(),
        "两个不同语义的颜色条件均合法：{warnings:?}"
    );
}

#[test]
fn v3_empty_group_without_preferred_still_falls_back() {
    let raw = r#"{"groups":[{"assetType":"all","concepts":[],"preferred":[],"textTerms":[],"metadata":[]}],"exclusions":[],"sortBy":null,"sortDir":null}"#;
    let (intent, warnings) = degrade_parse_v3(raw, "海边", &[]);
    assert!(
        is_keyword_fallback_v3(&intent, "海边"),
        "没有 preferred 的空 group 不得变成全库查询：{warnings:?}"
    );
}

// ═══════════════ S3：preferred evidence 守卫与词典关联 ═══════════════

fn v3_group(input: &str, pref_text: &str, evidence: &str) -> (SearchGroupV3, Vec<String>) {
    let mut g = SearchGroupV3 {
        asset_type: "all".into(),
        preferred: vec![SearchConceptV3 {
            text: pref_text.into(),
            role: "scene".into(),
            facet_hint: Some("scene".into()),
            confidence: Some(0.8),
            necessity: Necessity::Preferred,
            weight: Some(1.0),
            evidence: Some(evidence.into()),
            term_match: crate::db::tags::TermMatch::Alias,
        }],
        ..Default::default()
    };
    let warns = guard_preferred(input, &mut g);
    (g, warns)
}

/// S3 真值表：原句引用由纯解析守卫校验，规范名/别名关联在 plan 构建时校验。
#[test]
fn guard_preferred_accepts_six_chinese_expressions() {
    // ① ② 都过 + 强偏好词命中 → 静默（保留 preferred）
    for (input, pref, ev) in [
        ("最好有蓝天", "蓝天", "最好有蓝天"),
        ("有蓝天更好", "蓝天", "有蓝天更好"),
        ("尽量有蓝天", "蓝天", "尽量有蓝天"),
    ] {
        let (g, warns) = v3_group(input, pref, ev);
        assert!(
            g.preferred
                .iter()
                .any(|c| c.text == pref && c.necessity == Necessity::Preferred),
            "{input} 应保留为加分项（preferred={:?} concepts={:?}）",
            g.preferred.iter().map(|c| &c.text).collect::<Vec<_>>(),
            g.concepts.iter().map(|c| &c.text).collect::<Vec<_>>()
        );
        assert!(
            !warns.iter().any(|w| w.contains("已忽略该加分项")),
            "{input} warns={warns:?}"
        );
    }
    // 「蓝天可有可无」：①② 过，原句无强偏好词（可有可无不在 CORE）→ info 但不降级
    let (g2, w2) = v3_group("蓝天可有可无", "蓝天", "蓝天可有可无");
    assert!(
        g2.preferred.iter().any(|c| c.text == "蓝天"),
        "可有可无不得降级"
    );
    assert!(
        w2.iter().any(|w| w.contains("未见明显的偏好表述")),
        "应记 info：{w2:?}"
    );
}

/// S3：evidence 编造（不是原句子串）→ 丢弃该 preferred，不能升级 required。
#[test]
fn guard_rejects_fabricated_evidence() {
    // 原句「必须有蓝天」没有「最好」；模型编造 evidence「最好有蓝天」→ 忽略加分项
    let (g, warns) = v3_group("必须有蓝天", "蓝天", "最好有蓝天");
    assert!(g.preferred.is_empty(), "编造依据必须忽略：{warns:?}");
    assert!(!g.concepts.iter().any(|c| c.text == "蓝天"));
    assert!(
        warns.iter().any(|w| w.contains("已忽略该加分项")),
        "{warns:?}"
    );
}

/// S3：evidence 是原句子串但与 concept 无关 → plan 构建时丢弃该 preferred。
#[test]
fn plan_rejects_unrelated_evidence_after_term_resolution() {
    // 原句「横图，最好清新」；concept=蓝天 evidence=最好清新（在原文，但离蓝天很远）
    let conn = init_memory().unwrap();
    setup_facets_and_tags(&conn);
    tags::create_in_facet(&conn, "蓝天", None, Some("scene")).unwrap();
    let input = "横图，最好清新";
    let mut g = SearchGroupV3 {
        asset_type: "all".into(),
        preferred: vec![SearchConceptV3 {
            text: "蓝天".into(),
            role: "scene".into(),
            facet_hint: None,
            confidence: None,
            necessity: Necessity::Preferred,
            weight: None,
            evidence: Some("最好清新".into()),
            term_match: crate::db::tags::TermMatch::Alias,
        }],
        ..Default::default()
    };
    let warns = guard_preferred(input, &mut g);
    assert_eq!(
        g.preferred.len(),
        1,
        "原句引用本身有效，应留到词典复核：{warns:?}"
    );
    let intent = SearchIntentV3 {
        groups: vec![g],
        ..Default::default()
    };
    let (plan, _resolved, plan_warnings) = build_plan_from_v3(&conn, &intent).unwrap();
    assert!(
        plan.should.is_empty(),
        "无关依据不得进入 should: {plan_warnings:?}"
    );
    assert!(
        plan_warnings.iter().any(|w| w.contains("已忽略该加分项")),
        "{plan_warnings:?}"
    );
}

#[test]
fn preferred_canonical_term_accepts_surface_alias_in_evidence() {
    let conn = init_memory().unwrap();
    setup_facets_and_tags(&conn);
    let youth = tags::create_in_facet(&conn, "青年", None, Some("people"))
        .unwrap()
        .id;
    tags::add_alias(&conn, youth, "年轻", None, "synonym").unwrap();
    let mut group = SearchGroupV3 {
        asset_type: "all".into(),
        preferred: vec![SearchConceptV3 {
            text: "青年".into(),
            role: "people".into(),
            facet_hint: Some("people".into()),
            confidence: Some(0.95),
            necessity: Necessity::Preferred,
            weight: Some(1.0),
            evidence: Some("最好是年轻女性".into()),
            term_match: crate::db::tags::TermMatch::Alias,
        }],
        ..Default::default()
    };
    let parse_warnings = guard_preferred("要女生人像，在室内，最好是年轻女性", &mut group);
    assert!(
        parse_warnings.is_empty(),
        "原句证据合法: {parse_warnings:?}"
    );
    let intent = SearchIntentV3 {
        groups: vec![group],
        ..Default::default()
    };
    let (plan, resolved, warnings) = build_plan_from_v3(&conn, &intent).unwrap();
    assert_eq!(plan.should.len(), 1, "青年应进入 should: {warnings:?}");
    assert!(resolved.iter().any(|r| r.tag_id == youth));
    assert!(
        warnings.is_empty(),
        "规范名/别名 evidence 不应告警: {warnings:?}"
    );
}

#[test]
fn dictionary_and_candidates_follow_tag_terms_when_feature_enabled() {
    let conn = init_memory().unwrap();
    setup_facets_and_tags(&conn);
    crate::db::migrations::create_tag_terms_table_for_test(&conn).unwrap();
    crate::db::schema_features::set_feature(&conn, "tag_unique_terms", true, None).unwrap();
    let youth = tags::create_in_facet(&conn, "青年", None, Some("people"))
        .unwrap()
        .id;
    tags::add_alias(&conn, youth, "年轻", None, "synonym").unwrap();
    let facets = vec![FacetPromptContext {
        key: "people".into(),
        display_name: "人物".into(),
        description: String::new(),
        selection_mode: "multi".into(),
        max_items: Some(5),
        ..Default::default()
    }];
    let dict = collect_tag_dictionary(&conn, &facets).unwrap();
    let youth_line = dict.iter().find(|line| line.contains("term: 青年"));
    assert!(
        youth_line.is_some_and(|line| line.contains("年轻")),
        "tag_terms 别名必须进入 AI 词典: {dict:?}"
    );
    let candidates = tags::search_candidates(&conn, Some("people"), "年轻").unwrap();
    assert!(
        candidates.iter().any(|tag| tag.id == youth),
        "tag_terms 别名必须参与候选解析: {candidates:?}"
    );
}

/// S3：required 概念绝不反向升级为 preferred；invalid preferred 也绝不升级为 required。
#[test]
fn preferred_never_upgraded_to_required() {
    let mut g = SearchGroupV3 {
        asset_type: "all".into(),
        concepts: vec![SearchConceptV3 {
            text: "夜景".into(),
            role: "scene".into(),
            facet_hint: None,
            confidence: Some(0.9),
            necessity: Necessity::Required,
            weight: None,
            evidence: Some("排除夜景".into()), // 即便给了 evidence，也必须保持 required
            term_match: crate::db::tags::TermMatch::Alias,
        }],
        preferred: vec![SearchConceptV3 {
            text: "蓝天".into(),
            role: "scene".into(),
            facet_hint: None,
            confidence: Some(0.8),
            necessity: Necessity::Preferred,
            weight: Some(1.0),
            evidence: Some("最好有蓝天".into()),
            term_match: crate::db::tags::TermMatch::Alias,
        }],
        ..Default::default()
    };
    let _warns = guard_preferred("不要夜景，最好有蓝天", &mut g);
    // 夜景（required）仍在 concepts 且 necessity=Required
    assert!(g
        .concepts
        .iter()
        .any(|c| c.text == "夜景" && c.necessity == Necessity::Required));
    assert!(
        !g.preferred.iter().any(|c| c.text == "夜景"),
        "required 不得升级为 preferred"
    );
    // 蓝天（证据合法）保留加分
    assert!(g.preferred.iter().any(|c| c.text == "蓝天"));
}

// ── C-3：库能力注入（只告知，不改写） ──

fn insert_asset_row(
    conn: &rusqlite::Connection,
    path: &str,
    mime: &str,
    size: i64,
    taken: Option<i64>,
    lat: Option<f64>,
    lon: Option<f64>,
) {
    let asset_id = conn
            .query_row(
            "INSERT INTO assets (file_path, file_name, file_ext, file_size, mime_type, created_at, modified_at, taken_at, latitude, longitude)
             VALUES (?1, ?2, ?3, ?4, ?5, 1700000000000, 1700000000000, ?6, ?7, ?8)
             RETURNING id",
            rusqlite::params![path, path.rsplit('/').next().unwrap(), "jpg", size, mime, taken, lat, lon],
            |row| row.get::<_, i64>(0),
        )
        .unwrap();
    conn.execute(
        "UPDATE libraries
                SET health='ready',root_path='C:/fixture-root',root_identity='fixture-root',
                    library_epoch=lower(hex(randomblob(16)))
              WHERE singleton=1 AND (health!='ready' OR root_identity IS NULL)",
        [],
    )
    .unwrap();
    let library = crate::db::libraries::current(conn).unwrap().unwrap();
    conn.execute(
        "UPDATE managed_asset_locations
                SET status='verified',reason='verified',library_id=?1,library_epoch=?2,
                    relative_path=printf('asset-%d.jpg',asset_id),
                    file_identity='fixture-file',content_sha256=?3,
                    ownership_receipt='fixture-receipt'
              WHERE asset_id=?4",
        rusqlite::params![
            library.library_id,
            library.library_epoch,
            "a".repeat(64),
            asset_id
        ],
    )
    .unwrap();
}

/// C-3：schema 对 file_size 设 minimum:1024（服务端拦截「5..10」这类 MB 原值）。
#[test]
fn schema_file_size_has_minimum() {
    let s = intent_schema(&[]);
    let m = &s["properties"]["groups"]["items"]["properties"]["metadata"]["items"];
    // allOf[0] = if key==file_size then value/min/max number 需 >= 1024
    let cond = &m["allOf"][0];
    assert_eq!(
        cond["if"]["properties"]["key"]["const"], "file_size",
        "条件分支必须锁 file_size"
    );
    let then_props = &cond["then"]["properties"];
    for field in ["value", "min", "max"] {
        let anyof = &then_props[field]["anyOf"];
        let nums = anyof
            .as_array()
            .unwrap()
            .iter()
            .filter(|v| v["type"] == "number")
            .collect::<Vec<_>>();
        assert!(!nums.is_empty(), "file_size 的 {field} 必须允许数值类型");
        for n in nums {
            assert_eq!(
                n["minimum"], 1024.0,
                "file_size 的 {field} 数值下限必须 1024 字节"
            );
        }
    }
    // 非 file_size 的 key 不应被该条件误伤（latitude 允许负值/小数）
    let s2 = intent_schema(&[]);
    let m2 = &s2["properties"]["groups"]["items"]["properties"]["metadata"]["items"];
    let cond2 = &m2["allOf"][0];
    assert_eq!(cond2["if"]["properties"]["key"]["const"], "file_size");
}

/// C-3：库能力摘要是「陈述事实」，不含「不要输出」这类禁令措辞。
/// 措辞是给模型判断 0 结果的背景，不是让它删条件的命令。
#[test]
fn library_stats_injected_as_facts_not_prohibitions() {
    let conn = init_memory().unwrap();
    // 小库：2 图 + 1 视频，含 GPS 与时间，验证聚合数字确实进文本
    insert_asset_row(
        &conn,
        "d:/a/1.jpg",
        "image/jpeg",
        6_272_000,
        Some(1_760_000_000_000),
        Some(31.2),
        Some(121.5),
    );
    insert_asset_row(
        &conn,
        "d:/a/2.jpg",
        "image/jpeg",
        36_200_000,
        Some(1_760_000_000_000),
        None,
        None,
    );
    insert_asset_row(
        &conn,
        "d:/a/3.mp4",
        "video/mp4",
        12_000_000,
        None,
        None,
        None,
    );
    let caps = library_capabilities(&conn).unwrap();
    // 陈述事实而非禁令：允许「该条件无结果仍输出」，不允许「不要输出 xxx」
    for banned in ["不要输出", "不要生成", "禁止输出", "绝不能", "只能"] {
        assert!(
            !caps.contains(banned),
            "库能力摘要不得含禁令措辞「{banned}」：\n{caps}"
        );
    }
    // 事实数字在文本中
    assert!(caps.contains("3 张"), "应聚合出总数：{caps}");
    assert!(caps.contains("图片 2"), "应聚合出图片数：{caps}");
    assert!(caps.contains("视频 1"), "应聚合出视频数：{caps}");
    assert!(caps.contains("1 张有 GPS"), "应聚合出 GPS 数：{caps}");
    assert!(
        caps.contains("如果用户的条件在本库必然无结果，仍要如实输出该条件"),
        "{caps}"
    );
}

/// C-3：用户明确搜无 GPS 条件 → 后端绝不因库统计剔除该条件（原则 P5）。
/// 库一张 GPS 都没有，用户搜「有定位的照片」仍保留条件并如实返回 0 命中，
/// 而不是删掉条件返回全库。
#[test]
fn gps_condition_survives_when_library_has_none() {
    let conn = init_memory().unwrap();
    // 库中没有任何 GPS 数据
    insert_asset_row(
        &conn,
        "d:/a/1.jpg",
        "image/jpeg",
        6_272_000,
        Some(1_760_000_000_000),
        None,
        None,
    );
    insert_asset_row(
        &conn,
        "d:/a/2.jpg",
        "image/jpeg",
        36_200_000,
        Some(1_760_000_000_000),
        None,
        None,
    );
    let caps = library_capabilities(&conn).unwrap();
    assert!(
        caps.contains("0 张有 GPS"),
        "库能力摘要应如实说明 0 GPS：{caps}"
    );
    // AI 明确输出「有定位」条件 → 解析层不得剔除（has_location 值域 yes/no）
    let text = "有定位的照片";
    let raw = r#"{"groups":[{"assetType":"all","concepts":[],"textTerms":[],"metadata":[{"key":"has_location","op":"eq","value":"yes","values":null,"min":null,"max":null}]}],"exclusions":[],"sortBy":null,"sortDir":null}"#;
    let (intent, warnings) = degrade_parse(raw, text, &[]);
    assert!(
        !is_keyword_fallback(&intent, text),
        "明确 GPS 条件不应被兜底：{warnings:?}"
    );
    assert_eq!(
        intent.groups[0].metadata.len(),
        1,
        "GPS 条件必须保留（绝不做库统计剔除）"
    );
    assert_eq!(intent.groups[0].metadata[0].key, "has_location");
    // 该条件真实执行后应为 0 命中 —— 由编译层自然得出，这里验证 key 合法
    assert!(
        crate::db::search_query::is_supported_metadata_key("has_location"),
        "has_location 必须在白名单内"
    );
}

/// C-3：build_user_prompt 把库能力摘要作为独立小节拼到查询之后（注入路径可测）。
#[test]
fn user_prompt_appends_capabilities_after_query() {
    let dict = vec!["海边 | aliases: 海滩".to_string()];
    let facets: Vec<FacetPromptContext> = vec![];
    let caps = "本库现状：\n- 3 张，图片 2 / 视频 1\n如果用户的条件在本库必然无结果，仍要如实输出该条件 —— 系统会解释原因。";
    let p = build_user_prompt(&dict, &facets, "海边", caps);
    assert!(
        p.contains("用户查询：<query>海边</query>"),
        "查询块保持完整：{p}"
    );
    assert!(p.ends_with(caps), "能力摘要应拼在 prompt 最末尾：{p}");
    // 空 capabilities → 不注入（命令层短锁失败静默降级路径）
    let p2 = build_user_prompt(&dict, &facets, "海边", "");
    assert!(!p2.contains("本库现状"), "空能力摘要不应注入：{p2}");
}

/// P1：搜索侧与打标侧同语义 —— max_items=None（不限）渲染成「不限」而非 max=3，
/// 否则模型会照抄硬上限（与 ai_cloud 的「数量不限」对着干）。
#[test]
fn search_prompt_renders_unlimited_not_max3() {
    let dict: Vec<String> = vec![];
    let unlimited = FacetPromptContext {
        key: "people".into(),
        display_name: "人物".into(),
        description: "画面里的人".into(),
        selection_mode: "multi".into(),
        max_items: None,
        ..Default::default()
    };
    let capped = FacetPromptContext {
        max_items: Some(5),
        ..unlimited.clone()
    };
    let facets = vec![capped, unlimited];
    let p = build_user_prompt(&dict, &facets, "人", "");
    assert!(p.contains("max=5"), "有上限要如实写 max=5：{p}");
    assert!(!p.contains("max=3"), "None 不限绝不能渲染成 max=3：{p}");
    assert!(p.contains("max=不限（无数量上限）"), "不限要写明：{p}");
}

// ═══════════════ S3 解析层接线（V3→V2→关键词 三层） ═══════════════

/// S3：V3 解析成功且含合法 preferred → 保留加分项，返回 V3 结构。
#[test]
fn v3_parse_keeps_valid_preferred() {
    let facets: Vec<FacetPromptContext> = vec![];
    let raw = r#"{"groups":[{"assetType":"all","concepts":[{"text":"草地","role":"scene","facetHint":null,"confidence":0.9}],"preferred":[{"text":"蓝天","role":"scene","facetHint":null,"confidence":0.8,"evidence":"最好有蓝天","weight":1.0,"termMatch":null}],"textTerms":[],"metadata":[]}],"exclusions":[],"sortBy":null,"sortDir":null}"#;
    let (intent, warnings) = degrade_parse_v3(raw, "草地，最好有蓝天", &facets);
    assert_eq!(intent.groups.len(), 1, "应保留单组：{warnings:?}");
    assert!(
        intent.groups[0].preferred.iter().any(|c| c.text == "蓝天"),
        "合法加分项应保留：preferred={:?} warnings={warnings:?}",
        intent.groups[0]
            .preferred
            .iter()
            .map(|c| &c.text)
            .collect::<Vec<_>>()
    );
}

/// S3：V3 解析失败（JSON 结构 V2 合法但 V3 非法，如 preferred 类型错）→ 落 V2 语义。
/// 模拟旧模型输出 —— 无 preferred 字段的 V2 JSON 也能被 V3 解析（serde default），
/// 真正的「V3 解析失败」= 顶层结构 V3 无法读取 → 降级路径由 request_intent 兜底；
/// 本测试验证 V2 JSON 进 V3 管线不炸、结果语义与 V2 一致。
#[test]
fn v3_parse_failure_falls_back_to_v2() {
    let facets: Vec<FacetPromptContext> = vec![];
    // ① 畸形输入（非 JSON）→ V3 管线落关键词（V3 形态）
    let (i1, w1) = degrade_parse_v3("模型在胡言乱语", "草地", &facets);
    assert!(
        i1.groups[0]
            .text_terms
            .iter()
            .any(|t| t.text.contains("草地")),
        "应关键词兜底（整句进 textTerms）：{w1:?}"
    );
    // ② V2 合法 JSON（无 preferred）→ V3 管线解析出与 V2 相同的概念集
    let v2_raw = r#"{"groups":[{"assetType":"all","concepts":[{"text":"草地","role":"scene","facetHint":null,"confidence":0.9}],"textTerms":[],"metadata":[]}],"exclusions":[],"sortBy":null,"sortDir":null}"#;
    let (v3i, _) = degrade_parse_v3(v2_raw, "草地", &facets);
    let v2i = v3_to_v2_view(&v3i);
    assert_eq!(
        v2i.groups[0].concepts[0].text, "草地",
        "V2 JSON 应保持原语义"
    );
    assert!(v3i.groups[0].preferred.is_empty(), "V2 无加分项");
}

/// 回归：V3 strict 路径里 metadata「file_size gte 缺 value」必须在 sanitize 后正确回写 V3，
/// 残缺条件被就近剔除、其余概念保留 —— 修复前漏回写 metadata，残缺条件留到 build_plan 整体报「需要 value」。
#[test]
fn v3_strict_drops_incomplete_metadata_after_sanitize() {
    let facets: Vec<FacetPromptContext> = vec![];
    let raw = r#"{"groups":[{"assetType":"all","concepts":[{"text":"海边","role":"scene","facetHint":null,"confidence":0.9}],"preferred":[],"textTerms":[],"metadata":[{"key":"file_size","op":"gte","value":null,"values":null,"min":null,"max":null}]}],"exclusions":[],"sortBy":null,"sortDir":null}"#;
    let (intent, _warnings) = degrade_parse_v3(raw, "海边，大于5MB", &facets);
    assert_eq!(intent.groups.len(), 1, "组应保留");
    assert!(
        intent.groups[0].metadata.is_empty(),
        "残缺的 file_size gte（缺 value）必须被剔除，不能留到 build_plan 报错：{:?}",
        intent.groups[0].metadata
    );
    assert!(
        intent.groups[0].concepts.iter().any(|c| c.text == "海边"),
        "其余合法概念必须保留"
    );
}

/// S3：schema 已扩展 V3 字段 —— group.preferred 与 evidence/weight/termMatch 可被 json_schema 服务商接受。
#[test]
fn schema_supports_v3_preferred_field() {
    let s = intent_schema(&[]);
    let g = &s["properties"]["groups"]["items"];
    assert!(
        g["properties"]["preferred"].is_object(),
        "group schema 必须声明 preferred 数组"
    );
    let pref_items = &g["properties"]["preferred"]["items"];
    for field in ["evidence", "weight", "termMatch"] {
        assert!(
            pref_items["properties"][field].is_object(),
            "加分项 schema 缺 {field}"
        );
    }
    let preferred_metadata = &g["properties"]["preferredMetadata"];
    assert!(
        preferred_metadata.is_object(),
        "group schema 必须声明 preferredMetadata"
    );
    for field in ["key", "op", "min", "max", "evidence", "weight"] {
        assert!(
            preferred_metadata["items"]["properties"][field].is_object(),
            "软元数据 schema 缺 {field}"
        );
    }
}

/// S3：V3 概念清洗复用 V2 规则（句子化/停用词/空文本剔除），同时保留 V3 特有字段。
#[test]
fn v3_clean_concepts_keeps_v3_fields() {
    let mut warns = Vec::new();
    let mut total = 0usize;
    let mut cs = vec![SearchConceptV3 {
        text: " 最好有蓝天 ".into(),
        role: "scene".into(),
        facet_hint: Some("scene".into()),
        confidence: Some(0.9),
        necessity: Necessity::Preferred,
        weight: Some(2.0),
        evidence: Some("最好有蓝天".into()),
        term_match: crate::db::tags::TermMatch::Alias,
    }];
    clean_concepts_v3(&mut cs, &mut warns, &mut total);
    assert_eq!(cs.len(), 1);
    assert_eq!(cs[0].text, "最好有蓝天", "首尾空白应去除");
    assert_eq!(cs[0].necessity, Necessity::Preferred, "V3 字段不因清洗丢失");
    assert_eq!(cs[0].weight, Some(2.0));
    assert_eq!(cs[0].evidence.as_deref(), Some("最好有蓝天"));
    // 句子化文本剔除（沿用 V2 规则：超过 12 字）
    let mut long = vec![SearchConceptV3 {
        text: "这是一个非常长的句子描述画面".into(),
        role: String::new(),
        facet_hint: None,
        confidence: None,
        necessity: Necessity::Required,
        weight: None,
        evidence: None,
        term_match: crate::db::tags::TermMatch::Alias,
    }];
    clean_concepts_v3(&mut long, &mut warns, &mut total);
    assert!(long.is_empty(), "句子化概念应剔除");
    assert!(warns.iter().any(|w| w.contains("句子而非原子概念")));
}

// ═══════════════ S3：V3 intent → SearchPlanV3（build_plan_from_v3，真实 DB） ═══════════════

fn v3_insert_asset(conn: &rusqlite::Connection, path: &str) -> i64 {
    let asset_id = conn
            .query_row(
            "INSERT INTO assets (file_path, file_name, file_ext, file_size, mime_type, created_at, modified_at)
             VALUES (?1, ?2, 'jpg', 1000, 'image/jpeg', 1700000000000, 1700000000000) RETURNING id",
            rusqlite::params![path, path.rsplit('/').next().unwrap()],
            |r| r.get(0),
        )
            .unwrap();
    conn.execute(
        "UPDATE libraries
                SET health='ready',root_path='C:/fixture-root',root_identity='fixture-root',
                    library_epoch=lower(hex(randomblob(16)))
              WHERE singleton=1 AND (health!='ready' OR root_identity IS NULL)",
        [],
    )
    .unwrap();
    let library = crate::db::libraries::current(conn).unwrap().unwrap();
    conn.execute(
        "UPDATE managed_asset_locations
                SET status='verified',reason='verified',library_id=?1,library_epoch=?2,
                    relative_path=printf('asset-%d.jpg',asset_id),
                    file_identity='fixture-file',content_sha256=?3,
                    ownership_receipt='fixture-receipt'
              WHERE asset_id=?4",
        rusqlite::params![
            library.library_id,
            library.library_epoch,
            "a".repeat(64),
            asset_id
        ],
    )
    .unwrap();
    asset_id
}

/// S3：required（filter）∧ preferred（should，不淘汰）∧ exclusions（must_not）
/// 经 build_plan_from_v3 正确拆分，run_search_plan 可执行且加分不淘汰。
#[test]
fn build_plan_from_v3_splits_required_preferred_excluded() {
    use crate::db::query_expr::QueryExpr;
    use crate::db::search_plan::run_search_plan;
    use crate::db::tags;
    let conn = init_memory().unwrap();
    let grass = tags::create_in_facet(&conn, "草地", None, Some("scene")).unwrap();
    let sky = tags::create_in_facet(&conn, "蓝天", None, Some("scene")).unwrap();
    let night = tags::create_in_facet(&conn, "夜景", None, Some("scene")).unwrap();
    let a = v3_insert_asset(&conn, "d:/s3/grass_sky.jpg");
    let b = v3_insert_asset(&conn, "d:/s3/grass_only.jpg");
    let e = v3_insert_asset(&conn, "d:/s3/grass_night.jpg");
    crate::db::asset_tags::assign(&conn, &[a], &[grass.id, sky.id], "manual").unwrap();
    crate::db::asset_tags::assign(&conn, &[b], &[grass.id], "manual").unwrap();
    crate::db::asset_tags::assign(&conn, &[e], &[grass.id, night.id], "manual").unwrap();
    let c3 = |text: &str, role: &str, necessity: Necessity, ev: Option<&str>, w: Option<f32>| {
        SearchConceptV3 {
            text: text.into(),
            role: role.into(),
            facet_hint: Some("scene".into()),
            confidence: Some(0.95),
            necessity,
            weight: w,
            evidence: ev.map(String::from),
            term_match: crate::db::tags::TermMatch::Alias,
        }
    };
    let intent = SearchIntentV3 {
        groups: vec![SearchGroupV3 {
            asset_type: "all".into(),
            concepts: vec![c3("草地", "scene", Necessity::Required, None, None)],
            preferred: vec![c3(
                "蓝天",
                "scene",
                Necessity::Preferred,
                Some("最好有蓝天"),
                Some(1.0),
            )],
            text_terms: vec![],
            metadata: vec![],
            preferred_metadata: vec![],
            untagged_only: false,
        }],
        exclusions: vec![c3("夜景", "scene", Necessity::Required, None, None)],
        sort_by: None,
        sort_dir: None,
    };
    let (plan, resolved, warns) = build_plan_from_v3(&conn, &intent).unwrap();
    // filter = 草地（required）；must_not = 夜景；should = 蓝天 加分
    let leaf_ids = |e: &Option<QueryExpr>| -> Vec<i64> {
        let mut out = Vec::new();
        if let Some(QueryExpr::Leaf {
            cond: crate::db::query_expr::LeafCond::Tag { tag_ids, .. },
        }) = e
        {
            out.extend(tag_ids);
        }
        out
    };
    assert_eq!(
        leaf_ids(&plan.filter),
        vec![grass.id],
        "filter 应只含草地（required）"
    );
    assert_eq!(plan.should.len(), 1, "蓝天应是唯一加分项：{warns:?}");
    assert_eq!(
        leaf_ids(&plan.must_not),
        vec![night.id],
        "must_not 应含夜景"
    );
    assert!(resolved.iter().any(|r| r.tag_id == grass.id));
    assert!(resolved.iter().any(|r| r.tag_id == sky.id));
    // 执行：草地照都在（含无蓝天），夜景照被排除，蓝天加分排最前
    let out = run_search_plan(&conn, &plan, None, 0).unwrap();
    let ids: Vec<i64> = out.iter().map(|r| r.0).collect();
    assert!(ids.contains(&b), "无蓝天的草地不得被淘汰：{ids:?}");
    assert!(!ids.contains(&e), "草地+夜景必须排除");
    assert_eq!(ids[0], a, "有蓝天应排最前：{ids:?}");
}

#[test]
fn build_plan_from_v3_caps_preferred_clauses_with_warning() {
    use crate::db::search_plan::MAX_SHOULD_CLAUSES;
    use crate::db::tags;
    let conn = init_memory().unwrap();
    let mut preferred = Vec::new();
    for i in 0..(MAX_SHOULD_CLAUSES + 1) {
        let name = format!("偏好{i}");
        tags::create_in_facet(&conn, &name, None, Some("scene")).unwrap();
        preferred.push(SearchConceptV3 {
            text: name,
            role: "scene".into(),
            facet_hint: Some("scene".into()),
            confidence: Some(0.95),
            necessity: Necessity::Preferred,
            weight: Some(1.0),
            evidence: None,
            term_match: crate::db::tags::TermMatch::Alias,
        });
    }
    let intent = SearchIntentV3 {
        groups: vec![SearchGroupV3 {
            asset_type: "all".into(),
            concepts: vec![],
            preferred,
            text_terms: vec![],
            metadata: vec![],
            preferred_metadata: vec![],
            untagged_only: false,
        }],
        exclusions: vec![],
        sort_by: None,
        sort_dir: None,
    };
    let (plan, _, warnings) = build_plan_from_v3(&conn, &intent).unwrap();
    assert_eq!(plan.should.len(), MAX_SHOULD_CLAUSES);
    assert!(warnings.iter().any(|w| w.contains("加分项超过")));
}

/// S3：keyword 兜底形态转 plan 后 filter 含整句 content 搜索（可执行、不 panic）。
#[test]
fn build_plan_from_v3_keyword_fallback_runs() {
    use crate::db::search_plan::run_search_plan;
    let conn = init_memory().unwrap();
    let v3 = keyword_intent_v3("海边日落");
    let (plan, _, _) = build_plan_from_v3(&conn, &v3).unwrap();
    assert!(plan.should.is_empty(), "关键词兜底无加分项");
    let _ = run_search_plan(&conn, &plan, Some(10), 0).unwrap();
}

/// S5 5-3：concept_leaf 必须回填 term_query（c.text），不得恒发 None ——
/// 否则 termMatch（contains/prefix/fuzzy）永远不可达，AI 端「带…的」措辞失效。
/// 同时验证：模型 termMatch=contains 时，同一概念经扩展命中多个标签并执行成功。
#[test]
fn concept_leaf_fills_term_query_for_term_match() {
    use crate::db::query_expr::{LeafCond, QueryExpr};
    use crate::db::search_plan::run_search_plan;
    use crate::db::tags;
    let conn = init_memory().unwrap();
    // contains 扩展需 tag_terms 事实源（S5 前提：V22b 约束 + feature gate）
    crate::db::migrations::apply_v22b_constraints(&conn).unwrap();
    crate::db::schema_features::set_feature(&conn, "tag_unique_terms", true, None).unwrap();
    let forest = tags::create_in_facet(&conn, "森林", None, Some("scene")).unwrap();
    let person = tags::create_in_facet(&conn, "人物", None, Some("subject")).unwrap();
    let single = tags::create_in_facet(&conn, "单人", None, Some("subject")).unwrap();
    let a = v3_insert_asset(&conn, "d:/s5/forest.jpg");
    let b = v3_insert_asset(&conn, "d:/s5/person.jpg");
    let c_img = v3_insert_asset(&conn, "d:/s5/single.jpg");
    crate::db::asset_tags::assign(&conn, &[a], &[forest.id], "manual").unwrap();
    crate::db::asset_tags::assign(&conn, &[b], &[person.id], "manual").unwrap();
    crate::db::asset_tags::assign(&conn, &[c_img], &[single.id], "manual").unwrap();
    let mk = |text: &str, m: crate::db::tags::TermMatch| SearchConceptV3 {
        text: text.into(),
        role: "scene".into(),
        facet_hint: None,
        confidence: Some(0.9),
        necessity: Necessity::Required,
        weight: None,
        evidence: None,
        term_match: m,
    };
    // contains「人」→ 命中「人物」+「单人」（多命中，cap 内）；termQuery 回填原文
    let intent = SearchIntentV3 {
        groups: vec![SearchGroupV3 {
            asset_type: "all".into(),
            concepts: vec![mk("人", crate::db::tags::TermMatch::Contains)],
            preferred: vec![],
            text_terms: vec![],
            metadata: vec![],
            preferred_metadata: vec![],
            untagged_only: false,
        }],
        exclusions: vec![],
        sort_by: None,
        sort_dir: None,
    };
    let (plan, _resolved, warns) = build_plan_from_v3(&conn, &intent).unwrap();
    match &plan.filter {
        Some(QueryExpr::Leaf {
            cond:
                LeafCond::Tag {
                    term_query,
                    term_match,
                    ..
                },
        }) => {
            assert_eq!(
                term_query.as_deref(),
                Some("人"),
                "concept_leaf 必须回填 term_query"
            );
            assert_eq!(*term_match, crate::db::tags::TermMatch::Contains);
        }
        other => panic!("filter 应为 Tag leaf：{other:?}"),
    }
    // 扩展发生在编译层：contains「人」应命中 人物+单人两张照，森林不命中
    let out = run_search_plan(&conn, &plan, None, 0).unwrap();
    let ids: Vec<i64> = out.iter().map(|r| r.0).collect();
    assert!(
        ids.contains(&b) && ids.contains(&c_img),
        "contains 应命中 人物+单人：{ids:?} {warns:?}"
    );
    assert!(!ids.contains(&a), "森林不得命中");

    // 对照：默认 alias 时同概念走精确解析（resolve_concept 直接映射不到 → content 搜索），
    // 但只要落到 Tag leaf 就必须带 term_query（这是本条锁定的不变式）。
    let intent2 = SearchIntentV3 {
        groups: vec![SearchGroupV3 {
            asset_type: "all".into(),
            concepts: vec![mk("人", crate::db::tags::TermMatch::Alias)],
            preferred: vec![],
            text_terms: vec![],
            metadata: vec![],
            preferred_metadata: vec![],
            untagged_only: false,
        }],
        exclusions: vec![],
        sort_by: None,
        sort_dir: None,
    };
    let (plan2, _, _) = build_plan_from_v3(&conn, &intent2).unwrap();
    if let Some(QueryExpr::Leaf {
        cond: LeafCond::Tag { term_query, .. },
    }) = &plan2.filter
    {
        assert_eq!(term_query.as_deref(), Some("人"), "alias 也回填 term_query");
    }
}
