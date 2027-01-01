use super::*;

pub const MAX_INPUT_LEN: usize = 200;

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum AiSearchStage {
    Queued,
    Requesting,
    Validating,
}

pub(crate) fn ensure_search_active(cancel: &AtomicBool, deadline: Instant) -> AppResult<()> {
    if cancel.load(Ordering::Relaxed) {
        return Err(AppError::cancelled("AI 搜索请求已取消"));
    }
    if Instant::now() >= deadline {
        return Err(AppError::timeout("AI 搜索解析超过 180 秒总时限"));
    }
    Ok(())
}

/// §9.2-2：共享停用词（单一常量）。Prompt 文本由本常量生成，本地清洗复用同一集合——
/// 禁止维护两份会漂移的列表。
pub const SEARCH_CONCEPT_STOPWORDS: &[&str] = &[
    "然后",
    "还有",
    "有",
    "和",
    "与",
    "并且",
    "再",
    "里面",
    "画面中",
    "上面",
    "中间",
    "旁边",
    "拍的",
    "一个",
    "一些",
];

/// §9.3：OR 触发词（本地 group 守卫用）
pub(crate) const OR_WORDS: &[&str] = &["或者", "或", "任一", "二选一"];

/// §9.3 assetType 守卫：只有原文含明确词才接受
pub(crate) const IMAGE_WORDS: &[&str] = &["图片", "照片", "相片", "图像"];
pub(crate) const VIDEO_WORDS: &[&str] = &["视频", "录像", "片段", "短片"];

/// §9.2.2：元数据 key 契约集 —— **单一事实源 = db/search_query.rs ALL_METADATA_KEYS**
/// （S0：提示词教学段与 schema enum 均引用它，禁止漂移；禁止本文件再维护一份列表）。
pub const METADATA_KEYS: &[&str] = crate::db::search_query::ALL_METADATA_KEYS;

/// 元数据操作符全集（= search_query.rs 各 key allowed_ops 的并集）
pub const METADATA_OPS: &[&str] = &["eq", "in", "gt", "gte", "lt", "lte", "between", "contains"];

/// concept 过长判定（§9.3：超过 12 个 Unicode 字符即句子化）
pub const MAX_CONCEPT_CHARS: usize = 12;
/// concept 清理后的首尾标点（本地清洗）
pub(crate) const CONCEPT_EDGE_PUNCT: &[char] = &[
    '。', '！', '？', '，', ',', '.', '!', '?', '；', ';', '：', ':', '、', '"', '"', '\'', '（',
    '）', '(', ')', '…', '·',
];

// ═══════════════ SearchIntent V2 结构（§9.1） ═══════════════

/// FB5-05：V2 单一概念协议。旧字段 search/tags/excludeTags/unresolved/relation 全部删除。
#[derive(Debug, Clone, Default, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct SearchIntentV2 {
    /// 组间 OR；每个 group 内全部条件 AND（§9.1）
    #[serde(default)]
    pub groups: Vec<SearchGroupV2>,
    /// 全局排除（对整个正向结果 NOT）
    #[serde(default)]
    pub exclusions: Vec<SearchConceptV2>,
    #[serde(default)]
    pub sort_by: Option<String>,
    #[serde(default)]
    pub sort_dir: Option<String>,
}

#[derive(Debug, Clone, Default, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct SearchGroupV2 {
    /// all | image | video（§9.3：本地守卫校验依据）
    #[serde(default = "default_asset_type")]
    pub asset_type: String,
    #[serde(default)]
    pub concepts: Vec<SearchConceptV2>,
    #[serde(default)]
    pub text_terms: Vec<IntentTextTerm>,
    #[serde(default)]
    pub metadata: Vec<MetadataFilter>,
    /// 「没打标签 / 未分类 / 无标签」→ true，编译为 LeafCond::Untagged（硬条件：没有任何标签）
    #[serde(default)]
    pub untagged_only: bool,
}

pub(crate) fn default_asset_type() -> String {
    "all".into()
}

#[derive(Debug, Clone, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct SearchConceptV2 {
    pub text: String,
    #[serde(default)]
    pub role: String,
    #[serde(default)]
    pub facet_hint: Option<String>,
    /// 0~1；缺省（fallback 路径）按 0 处理 → 不进入硬筛选（§9.4）
    #[serde(default)]
    pub confidence: Option<f32>,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct IntentTextTerm {
    pub text: String,
    /// all | content | description | fileName（映射到 SearchScope，列名只能由此枚举出）
    #[serde(default = "default_text_scope")]
    pub scope: String,
}

pub(crate) fn default_text_scope() -> String {
    "all".into()
}

// ═══════════════ S3：SearchIntentV3 —— preferred 加分项 + evidence 一致性守卫 ═══════════════

/// 概念必要性（V3）。Required = V2 concept 语义（全部进 filter，默认，兼容 V2）；
/// Preferred = 加分项（最好有/优先…，不进 filter，只影响相关度排序）。
#[derive(Debug, Clone, Copy, PartialEq, Eq, Default, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub enum Necessity {
    #[default]
    Required,
    Preferred,
}

/// V3 概念：V2 字段 + necessity/weight/evidence/term_match。
#[derive(Debug, Clone, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct SearchConceptV3 {
    pub text: String,
    #[serde(default)]
    pub role: String,
    #[serde(default)]
    pub facet_hint: Option<String>,
    #[serde(default)]
    pub confidence: Option<f32>,
    /// Required（默认，兼容 V2）| Preferred
    #[serde(default)]
    pub necessity: Necessity,
    /// 只给三档 0.5 / 1.0 / 2.0
    #[serde(default)]
    pub weight: Option<f32>,
    /// 模型对「为什么判为加分」的**原文依据**。守卫用它做一致性校验。
    #[serde(default)]
    pub evidence: Option<String>,
    /// 【S5】词匹配方式（默认 Alias；Prefix/Contains/Fuzzy 只在零结果兜底用）。
    /// schema 允许 null（模型可省略）；本地以 default = Alias 兜底。
    #[serde(default, deserialize_with = "de_term_match_nullable")]
    pub term_match: crate::db::tags::TermMatch,
}

/// serde helper：termMatch 为 null/缺失时按 default（Alias）处理。
pub(crate) fn de_term_match_nullable<'de, D>(d: D) -> Result<crate::db::tags::TermMatch, D::Error>
where
    D: serde::Deserializer<'de>,
{
    let v = Option::<crate::db::tags::TermMatch>::deserialize(d)?;
    Ok(v.unwrap_or_default())
}

/// V3 组：V2 硬条件语义不变；`preferred` 与 `preferred_metadata` 只进入 should。
#[derive(Debug, Clone, Default, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct SearchGroupV3 {
    #[serde(default = "default_asset_type")]
    pub asset_type: String,
    #[serde(default)]
    pub concepts: Vec<SearchConceptV3>,
    #[serde(default)]
    pub text_terms: Vec<IntentTextTerm>,
    #[serde(default)]
    pub metadata: Vec<MetadataFilter>,
    /// 算法元数据的可选偏好；不满足时只影响排序，不淘汰素材。
    #[serde(default)]
    pub preferred_metadata: Vec<PreferredMetadataV3>,
    /// 「没打标签 / 未分类」→ true，编译为 LeafCond::Untagged
    #[serde(default)]
    pub untagged_only: bool,
    /// V3 新增：最好有 / 优先 / 尽量 / 更好 … → should（加分，不淘汰）
    #[serde(default)]
    pub preferred: Vec<SearchConceptV3>,
}

/// 软元数据条件。字段在 JSON 中与 MetadataFilter 平铺，便于模型复用同一条件格式。
#[derive(Debug, Clone, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct PreferredMetadataV3 {
    #[serde(flatten)]
    pub filter: MetadataFilter,
    #[serde(default)]
    pub evidence: Option<String>,
    #[serde(default)]
    pub weight: Option<f32>,
}

/// S3：V3 顶层意图 —— 与 V2 同构（组间 OR、组内 AND、全局 exclusions），
/// 只是组用 V3（required metadata/concepts 进 filter，preferred 与 preferred_metadata 进 should）。
#[derive(Debug, Clone, Default, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct SearchIntentV3 {
    #[serde(default)]
    pub groups: Vec<SearchGroupV3>,
    #[serde(default)]
    pub exclusions: Vec<SearchConceptV3>,
    #[serde(default)]
    pub sort_by: Option<String>,
    #[serde(default)]
    pub sort_dir: Option<String>,
}

/// ③ 兜底用的「强偏好信号词」：只提示不降级。
/// 注意故意**不含**「可有可无」——那是弱表达，原句只含它时记 info（见指南真值表）。
pub const CORE_PREF_HINTS: &[&str] = &["最好", "优先", "尽量", "更好", "倾向", "接近", "偏"];

/// 用于判断“偏好短语覆盖范围”的弱表达。它不能单独触发缺失偏好告警，
/// 但如果模型把相应概念放进了 concepts，仍应阻止它被当成硬条件。
pub(crate) const PREFERENCE_SCOPE_HINTS: &[&str] = &[
    "最好",
    "优先",
    "尽量",
    "更好",
    "倾向",
    "接近",
    "偏",
    "可有可无",
];

#[derive(Debug, Clone)]
pub(crate) struct PreferenceSpan {
    pub(super) start: usize,
    pub(super) end: usize,
    pub(super) evidence: String,
}

pub(crate) fn fold_match_char(c: char) -> char {
    match c {
        'Ａ'..='Ｚ' => ((c as u32 - 'Ａ' as u32) as u8 + b'a') as char,
        'ａ'..='ｚ' => ((c as u32 - 'ａ' as u32) as u8 + b'a') as char,
        _ => c.to_ascii_lowercase(),
    }
}

pub(crate) fn folded_chars(text: &str) -> Vec<char> {
    text.chars().map(fold_match_char).collect()
}

pub(crate) fn clause_delimiter(c: char) -> bool {
    matches!(
        c,
        '，' | ',' | '。' | '.' | '；' | ';' | '！' | '!' | '？' | '?' | '\n'
    )
}

pub(crate) fn contains_at(haystack: &[char], start: usize, needle: &[char]) -> bool {
    !needle.is_empty()
        && start.saturating_add(needle.len()) <= haystack.len()
        && haystack[start..start + needle.len()] == *needle
}
