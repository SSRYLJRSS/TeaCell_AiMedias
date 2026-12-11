use super::types::*;
use super::*;

/// 排序字段白名单（S0：单一事实源 = db/search_query.rs ALL_SORT_KEYS，与 assets VALID_SORT 一致）
pub fn is_valid_sort_by(s: &str) -> bool {
    crate::db::search_query::ALL_SORT_KEYS.contains(&s)
}

/// §9.2 Prompt 硬规则（停用词由 SEARCH_CONCEPT_STOPWORDS 生成，与本地清洗同一集合）。
pub fn build_system_prompt(facets: &[FacetPromptContext]) -> String {
    use chrono::Datelike;
    let today = chrono::Local::now().date_naive();
    let y = today.year();
    let today_iso = today.format("%Y-%m-%d").to_string();
    let this_year_start = format!("{y}-01-01");
    let this_year_end = format!("{y}-12-31");
    let last_year = y - 1;
    let stop = SEARCH_CONCEPT_STOPWORDS.join("、");
    let mut p = String::new();
    p.push_str("你是「茶馆」的搜索条件解析器，不是聊天助手。输入一句自然语言，输出严格 JSON。\n");
    p.push_str("结构：组内 AND、组间 OR。根对象字段 groups/exclusions/sortBy/sortDir。\n");
    p.push_str("每个 group 必填 assetType(all|image|video)/concepts/textTerms/metadata/preferredMetadata。metadata 是必须条件；preferredMetadata 是只影响排序的可选元数据条件。\n");
    p.push_str(&format!("硬规则：\n1. 每个 concept 是原子化规范名词或短名词短语（中文 1-6 字），禁止「晚上拍的树」「画面中有很多人」这类句子片段。\n2. 连接/方位/语法词不作 concept。共享停用词：{stop}。\n"));
    p.push_str("3. 同义概念只输出一次：如「多人、人群」按词典二选一，不同时输出。\n");
    p.push_str("3.1 分类只依据本次用户消息中的「分面说明」选择；不得从 key、旧分类惯例或示例推断固定业务含义。说明不足以判断时 facetHint 置 null。\n");
    p.push_str("3.2 role 是兼容字段，不决定分类，也不覆盖分面说明；只填写简短通用描述，不适用时填写空字符串。\n");
    p.push_str("4. assetType 只有用户明确说 图片/照片/相片/图像（image）或 视频/录像/片段/短片（video）时才填；「拍的」不算。\n");
    p.push_str("5. 时间、天气、光照等概念只按当前分面说明、词典和可用元数据处理；不得预设标签名或分类 key。\n");
    p.push_str("6. 同一个词只允许出现一次：凡是能映射为标签（concepts）或元数据（metadata）的词，绝不再写进 textTerms；禁止对同一概念既出标签又出全文（如「草地」已进 concepts，就不得再出 textTerms「草地」）。\n");
    p.push_str("7. 只有明确文件名片段、引号原文、专有名词或确实无法映射成任何标签/元数据的具体内容才进 textTerms；scope 取 content（搜描述或文件名），不得把整句放进 all 或 description。连接词、语气词、「拍了/画面/素材」这类泛词一律不进 textTerms。\n");
    p.push_str("8. 没有明确「或/或者/任一」时只输出一个 group；「或/或者/任一」连接的每个完整子句各输出一个 group，组内概念保持 AND。\n");
    p.push_str("9. 「不要/排除/除了」对应的原子概念放入全局 exclusions，不混入正向 group。\n");
    p.push_str("10. 不输出 tagId、SQL、分页、空字符串条件或 schema 之外字段。\n");
    p.push_str("11. confidence 0-1：能从词典精确命中给 0.9+；只能猜测给 0.6 左右；完全不确认给 0.5 以下。\n");
    // S3：必须 vs 加分的判断（§S3）—— 加分项必须带 evidence（原文摘句），
    // 证据不足时忽略加分项，绝不把软条件升级为硬条件。
    p.push_str("必须 vs 加分的判断：\n");
    p.push_str("- 「一定要有 / 只要 / 必须」→ concepts（必须）；「不要 / 排除 / 除了」→ 全局 exclusions（排除）。\n");
    p.push_str("- 「最好有 / 优先 / 尽量 / 更好 / 可有可无 / 倾向 / 接近 / 偏」→ 该 group 的 preferred（加分，不淘汰结果）。\n");
    p.push_str("- 互斥铁律：一个概念进了 preferred，就绝不能再出现在同一 group 的 concepts 里。preferred 是「可有可无、只影响排序」，concepts 是「必须有、不满足就不出现」；把同一个词两边都放等于把软偏好变成硬门槛，是错误。\n");
    p.push_str("- 同组铁律：一句话里的必须项和它的优先项必须放在**同一个 group**（必须项进 concepts、优先项进该组 preferred），绝不能为「优先/尽量」的词单独再建一个 group——没有「或」的句子永远只输出一个 group。例「草地，优先近景，尽量自然光」→ 只有一个 group：concepts=[草地]、preferred=[近景,自然光]。\n");
    p.push_str("- 组合偏好要按短语范围判断：偏好词后面的多个原子概念都属于 preferred，除非同一概念还在偏好短语外被明确要求必须。例如「最好要年轻女性」的「青年、女性」都只能加分；不要因为「青年」是规范名或因为拆成两个 concept，就把它放回 concepts。\n");
    p.push_str("- 加分项必须填 evidence：从原句中**逐字摘出**让你判断为「加分」的片段（如 evidence: \"有蓝天更好\"）。摘不出原文片段就忽略该加分项，绝不改成必须。\n");
    p.push_str("- concept 必须输出词典规范名；evidence 始终保留用户原词，即使它是规范名的可搜索别名（例如「年轻」对应规范名「青年」），不要把 evidence 改写成规范名。\n");
    p.push_str("- 权重只给三档：0.5（略微偏好）/ 1.0（一般偏好）/ 2.0（强偏好）。\n");
    p.push_str("- 不确定时只能保留为加分项或忽略，绝不能把可选条件升级为必须条件。\n");
    p.push_str("词匹配方式（termMatch，默认 alias = 精确匹配规范名或别名）：\n");
    p.push_str("- 用户给出完整词（「海边」「人像」）→ 不填，用默认 alias。\n");
    p.push_str("- 用户说「带…的」「关于…的」「跟…有关」→ contains。\n");
    p.push_str("- 用户明显打错字或用了近义词 → 仍用 alias。系统会在零结果时建议相近词。\n");
    p.push_str("- 不要主动用 prefix 或 fuzzy —— 那是零结果时的兜底，不是首选。\n");
    p.push_str("颜色是算法计算的文件属性，不写进 tags。必须颜色条件放 metadata；用户用「最好/优先/尽量/更好/倾向/偏好/希望」表达的颜色只放 preferredMetadata（只加分、不淘汰），并填写 evidence 原文和 weight。不得把颜色偏好放进 required metadata。颜色范围：dominant_hue 0-359（红色 min=345 max=15 表示跨 0°；橙 15-45、黄 45-70、绿 70-155、青 155-225、蓝 225-295、紫 295-345）；dominant_sat/dominant_lum 0-100；灰/黑/白用 dominant_sat lte 10。\n");
    p.push_str(
        "元数据条件（metadata 和 preferredMetadata）能力清单——key 与 op 只能从下面选，单位与格式必须严格遵守；metadata 是必须满足的硬条件，preferredMetadata 是只影响排序的软偏好：\n",
    );
    p.push_str("- file_size：文件大小，单位字节（1MB=1048576）。op 用 gt/gte/lt/lte/between。示例「10~105MB」→ {\"key\":\"file_size\",\"op\":\"between\",\"min\":10485760,\"max\":110100480}。\n");
    p.push_str("- file_size 注意：写区间必须换算成字节，禁止输出「5..10」这类 MB 原值（会查不到结果）。换算演示：5~10MB → min=5242880, max=10485760；50~100MB → min=52428800, max=104857600。\n");
    p.push_str(&format!("- taken_at：拍摄日期，值必须是严格 YYYY-MM-DD 的**真实日期**字符串，本地时区，区间左闭右开；op 只用 gte/lte/between。今天是 {today_iso}、今年是 {y} 年。禁止把「今年」「当年」「上月」这类中文/相对词原样写进 min/max，必须换算成真实日期：「今年」→ between min=\"{this_year_start}\" max=\"{this_year_end}\"；「去年」→ between min=\"{last_year}-01-01\" max=\"{last_year}-12-31\"；「今年8月」→ between min=\"{y}-08-01\" max=\"{y}-08-31\"；「最近一周/最近N天」以 {today_iso} 为基准往前回推。\n"));
    p.push_str("- duration_ms：视频时长，单位毫秒（1秒=1000）。op 用 gt/gte/lt/lte/between；仅对视频有意义。\n");
    p.push_str("- width/height：像素整数，op 用 gt/gte/lt/lte/between。分辨率档位按像素换算：「4K/UHD/超高清」→ {\"key\":\"width\",\"op\":\"gte\",\"value\":3840}；「2K」→ width gte 2048；「1080P/全高清」→ {\"key\":\"height\",\"op\":\"gte\",\"value\":1080}；「720P」→ height gte 720。resolution=宽×高总像素。\n");
    p.push_str("- aspect_ratio=宽÷高，用于横竖构图：「横图/横构图/横屏」→ {\"key\":\"aspect_ratio\",\"op\":\"gte\",\"value\":1}（宽≥高）；「竖图/竖构图/竖屏」→ aspect_ratio lte 1；「方图/正方形」→ between 0.95 1.05。禁止把「4K」「横构图」这类词只写文字而不给数值，更不许丢进 textTerms。\n");
    p.push_str("- dominant_sat/dominant_lum：0-100（饱和/明度），与颜色教学配合使用。\n");
    p.push_str("- latitude/longitude：拍摄定位，有符号十进制度（北纬/东经为正，南纬/西经为负；纬度 -90~90、经度 -180~180）。op 用 eq/gt/gte/lt/lte/between。示例「杭州附近」→ {\"key\":\"latitude\",\"op\":\"between\",\"min\":29.8,\"max\":30.6} 与 {\"key\":\"longitude\",\"op\":\"between\",\"min\":119.6,\"max\":120.7}。注意：城市名只有能映射到标签时才进 concepts，经纬度区间才进 metadata。\n");
    p.push_str("- has_location：只用于判断「有没有拍摄定位/GPS」，值是字符串 \"yes\"/\"no\"，op 只用 eq。「有定位/带GPS/有地理位置/开了定位」→ {\"key\":\"has_location\",\"op\":\"eq\",\"value\":\"yes\"}；「没定位/无GPS」→ value \"no\"。只有问「有无」定位才用 has_location；找「某地附近」才用上面的经纬度区间，不要用经纬度 gte 去表达「有没有定位」。\n");
    p.push_str("组级开关 untaggedOnly：用户说「没打标签/未打标/无标签/还没分类/没有任何标签」时，把该 group 的 untaggedOnly 设为 true（筛选没有任何标签的素材）。严禁编造 tags_count、tag_count 等不存在的 metadata key。它可与 assetType/metadata 共存，如「没打标签的视频」= assetType:\"video\" + untaggedOnly:true。\n");
    p.push_str("- 其他可用 key：iso、aperture、focal、camera、lens、shutter、file_ext、mime_type、video_codec、audio_codec、created_at、modified_at、folder、rating（按字段含义使用，不确定就不输出）。\n");
    p.push_str("- 不确定的数值/日期/坐标不要猜：宁可不出 metadata 条件，也不要编造。\n");
    p.push_str(&format!("相对时间一律以今天 {today_iso} 为基准换算成真实日期，禁止输出中文相对词。只生成查询，不创建标签。\n"));
    p.push_str("元数据输出示例 A：输入「大于100MB的视频」→ metadata:[{\"key\":\"file_size\",\"op\":\"gt\",\"value\":104857600,\"values\":null,\"min\":null,\"max\":null}]，assetType 为 video。\n");
    p.push_str(&format!("元数据输出示例 B：输入「今年拍的照片」（今年={y}）→ assetType image，metadata:[{{\"key\":\"taken_at\",\"op\":\"between\",\"value\":null,\"values\":null,\"min\":\"{this_year_start}\",\"max\":\"{this_year_end}\"}}]。\n"));
    p.push_str("元数据输出示例 C：输入「4K横图」→ assetType image，metadata:[{\"key\":\"width\",\"op\":\"gte\",\"value\":3840},{\"key\":\"aspect_ratio\",\"op\":\"gte\",\"value\":1}]。\n");
    p.push_str("元数据输出示例 D：输入「没打标签的视频」→ assetType video、untaggedOnly:true、concepts/textTerms/metadata 均为空。\n");
    p.push_str("元数据偏好示例：输入「单人女性，背景有路灯，不要男性，最好主要是绿色」→ 单人、女性、路灯进入 concepts，男性进入 exclusions；metadata 为空；preferredMetadata:[{\"key\":\"dominant_hue\",\"op\":\"between\",\"value\":null,\"values\":null,\"min\":70,\"max\":155,\"evidence\":\"最好主要是绿色\",\"weight\":1.0}]。绿色只能加分，不能筛掉非绿色素材。\n");
    p.push_str("示例 1：输入「草地，最好有蓝天」时，草地是必须条件，蓝天是同组 preferred；不为任何概念预设分类 key。\n");
    p.push_str("示例 2：输入「傍晚的树或者白天的建筑」→ 两个 group，分别保留各自的 AND 条件，再以 OR 连接；分类由当前分面说明决定。\n");
    p.push_str(
        "示例 3：输入「不要夜景」→ 将「夜景」放入全局 exclusions；分类由当前分面说明决定。\n",
    );
    p.push_str("示例 4：输入「IMG_1097」→ groups 里 textTerms=[{\"text\":\"IMG_1097\",\"scope\":\"fileName\"}]。\n");
    // W6-4（§W6-4）：显式约束句 —— 分面 key 只能从这里选，不要发明新 key。
    // 分面说明段（user prompt）里同样列出 key；schema 的 facetHint enum 同步收窄。
    let keys = facets.iter().map(|f| f.key.as_str()).collect::<Vec<_>>();
    if keys.is_empty() {
        p.push_str("当前库没有可用分类（facetHint 一律给 null，不要发明分类）。\n");
    } else {
        p.push_str(&format!(
            "可用分类 key（facetHint 只能填下面这些；选择时只按本次用户消息中的分面说明判断，不要推断 key 的业务含义）：{}\n",
            keys.join("、")
        ));
    }
    p
}

/// §9.2.2 V2 严格 JSON Schema：根与嵌套全部 additionalProperties:false；旧字段必须不存在。
/// W6-1（§W6-1）：facetHint 的 enum = 实时分面 key（新建分面后自动包含），
/// 支持 json_schema 的服务商在服务端就拒绝非法 key，根本到不了本地校验层。
pub(crate) fn intent_schema(facets: &[FacetPromptContext]) -> serde_json::Value {
    let nullable_string = serde_json::json!({
        "anyOf": [{"type": "string"}, {"type": "null"}]
    });
    let nullable_number_or_string = serde_json::json!({
        "anyOf": [{"type": "string"}, {"type": "number"}, {"type": "null"}]
    });
    // W6-1：facetHint enum = 实时分面 keys + null（无分面时空 enum，模型只能给 null）
    let facet_key_enum: Vec<serde_json::Value> = facets
        .iter()
        .map(|f| serde_json::Value::String(f.key.clone()))
        .collect();
    let facet_hint = serde_json::json!({
        "anyOf": [{"type": "string", "enum": facet_key_enum}, {"type": "null"}]
    });
    let concept = serde_json::json!({
        "type": "object",
        "additionalProperties": false,
        "properties": {
            "text": {"type": "string", "minLength": 1, "maxLength": 12},
            "role": {"type": "string", "maxLength": 40},
            "facetHint": facet_hint,
            "confidence": {"type": "number", "minimum": 0.0, "maximum": 1.0}
        },
        "required": ["text", "role", "facetHint", "confidence"]
    });
    // S3：加分项概念 —— concepts 同构 + evidence/weight/termMatch（模型可省略 → null）。
    // 服务端 strict 模式下 required 字段齐全（V2 模型不输出 preferred 数组 → 掉到 JsonObject 层，
    // 本地解析仍兼容：preferred 缺省为空 = V2 语义）。见 S3「V3→V2→关键词」三层降级。
    let preferred_concept = serde_json::json!({
        "type": "object",
        "additionalProperties": false,
        "properties": {
            "text": {"type": "string", "minLength": 1, "maxLength": 12},
            "role": {"type": "string", "maxLength": 40},
            "facetHint": facet_hint,
            "confidence": {"type": "number", "minimum": 0.0, "maximum": 1.0},
            "evidence": {"anyOf": [{"type": "string", "minLength": 1, "maxLength": 40}, {"type": "null"}]},
            "weight": {"anyOf": [{"type": "number", "enum": [0.5, 1.0, 2.0]}, {"type": "null"}]},
            "termMatch": {"anyOf": [
                {"type": "string", "enum": ["exact", "alias", "prefix", "contains", "fuzzy"]},
                {"type": "null"}
            ]}
        },
        "required": ["text", "role", "facetHint", "confidence", "evidence", "weight", "termMatch"]
    });
    let text_term = serde_json::json!({
        "type": "object",
        "additionalProperties": false,
        "properties": {
            "text": {"type": "string", "minLength": 1, "maxLength": 200},
            "scope": {"type": "string", "enum": ["all", "content", "description", "fileName"]}
        },
        "required": ["text", "scope"]
    });
    let metadata_item = serde_json::json!({
        "type": "object",
        "additionalProperties": false,
        "properties": {
            "key": {"type": "string", "enum": METADATA_KEYS},
            "op": {"type": "string", "enum": METADATA_OPS},
            "value": nullable_number_or_string,
            "values": {"anyOf": [
                {"type": "array", "items": {"anyOf": [{"type": "string"}, {"type": "number"}]}},
                {"type": "null"}
            ]},
            "min": nullable_number_or_string,
            "max": nullable_number_or_string
        },
        "required": ["key", "op", "value", "values", "min", "max"]
    });
    // C-3 单位约束强化：仅当 key=file_size 时数值下限拦截「5..10」这类 MB 原值。
    // 阈值以 NumericDomain.suspicious_below 为单一事实源（§5.3 ④），此处不再写死 1024。
    // 用条件子 schema（if/then），不影响 latitude 等负值/小数 key；支持 json_schema 的服务商在服务端即拒绝。
    let file_size_floor = crate::db::search_query::numeric_domain("file_size")
        .and_then(|d| d.suspicious_below)
        .unwrap_or(1024.0);
    let file_size_numeric = serde_json::json!({
        "anyOf": [
            {"type": "number", "minimum": file_size_floor},
            {"type": "string"},
            {"type": "null"}
        ]
    });
    let metadata_item = {
        let mut base = metadata_item;
        base["allOf"] = serde_json::json!([{
            "if": {"properties": {"key": {"const": "file_size"}}, "required": ["key"]},
            "then": {
                "properties": {
                    "value": file_size_numeric,
                    "min": file_size_numeric,
                    "max": file_size_numeric
                }
            }
        }]);
        base
    };
    let preferred_metadata_item = {
        let mut base = metadata_item.clone();
        base["properties"]["evidence"] = serde_json::json!({
            "anyOf": [
                {"type": "string", "minLength": 1, "maxLength": 40},
                {"type": "null"}
            ]
        });
        base["properties"]["weight"] = serde_json::json!({
            "anyOf": [
                {"type": "number", "enum": [0.5, 1.0, 2.0]},
                {"type": "null"}
            ]
        });
        if let Some(required) = base["required"].as_array_mut() {
            required.push(serde_json::json!("evidence"));
            required.push(serde_json::json!("weight"));
        }
        base
    };
    let group = serde_json::json!({
        "type": "object",
        "additionalProperties": false,
        "properties": {
            "assetType": {"type": "string", "enum": ["all", "image", "video"]},
            "concepts": {"type": "array", "maxItems": 20, "items": concept},
            "textTerms": {"type": "array", "maxItems": 10, "items": text_term},
            "metadata": {"type": "array", "maxItems": 20, "items": metadata_item},
            "preferredMetadata": {"type": "array", "maxItems": 12, "items": preferred_metadata_item},
            "untaggedOnly": {"type": "boolean"},
            "preferred": {"type": "array", "maxItems": 12, "items": preferred_concept}
        },
        "required": ["assetType", "concepts", "textTerms", "metadata", "preferredMetadata", "untaggedOnly", "preferred"]
    });
    serde_json::json!({
        "type": "object",
        "additionalProperties": false,
        "properties": {
            "groups": {"type": "array", "minItems": 0, "maxItems": 6, "items": group},
            "exclusions": {"type": "array", "maxItems": 20, "items": concept},
            "sortBy": nullable_string,
            "sortDir": {"anyOf": [{"type": "string", "enum": ["asc", "desc"]}, {"type": "null"}]}
        },
        "required": ["groups", "exclusions", "sortBy", "sortDir"]
    })
}

pub fn build_explanation(intent: &SearchIntentV2) -> String {
    let mut parts = Vec::new();
    for (i, g) in intent.groups.iter().enumerate() {
        let mut inner = Vec::new();
        match g.asset_type.as_str() {
            "image" => inner.push("图片".into()),
            "video" => inner.push("视频".into()),
            _ => {}
        }
        for c in &g.concepts {
            inner.push(format!("「{}」", c.text));
        }
        for tt in &g.text_terms {
            inner.push(format!("内容「{}」", tt.text));
        }
        for m in &g.metadata {
            inner.push(format!("{} {}", m.key, m.op));
        }
        if !inner.is_empty() {
            parts.push(if intent.groups.len() > 1 {
                format!("任一组 {}：{}", i + 1, inner.join(" 且 "))
            } else {
                inner.join(" 且 ")
            });
        }
    }
    for c in &intent.exclusions {
        parts.push(format!("排除「{}」", c.text));
    }
    if parts.is_empty() {
        "未解析出明确条件".into()
    } else {
        format!("筛选{}", parts.join("；"))
    }
}

/// S3：V3 解释文案 —— V2 语义 + 加分项以「可加分」呈现（与 UI 三段式措辞一致）。
pub fn build_explanation_v3(intent: &SearchIntentV3) -> String {
    let mut parts = Vec::new();
    for (i, g) in intent.groups.iter().enumerate() {
        let mut inner = Vec::new();
        match g.asset_type.as_str() {
            "image" => inner.push("图片".into()),
            "video" => inner.push("视频".into()),
            _ => {}
        }
        for c in &g.concepts {
            inner.push(format!("「{}」", c.text));
        }
        for tt in &g.text_terms {
            inner.push(format!("内容「{}」", tt.text));
        }
        for m in &g.metadata {
            inner.push(format!("{} {}", m.key, m.op));
        }
        for preferred in &g.preferred_metadata {
            inner.push(format!(
                "{} {}（可加分）",
                preferred.filter.key, preferred.filter.op
            ));
        }
        for c in &g.preferred {
            inner.push(format!("「{}」(可加分)", c.text));
        }
        if !inner.is_empty() {
            parts.push(if intent.groups.len() > 1 {
                format!("任一组 {}：{}", i + 1, inner.join(" 且 "))
            } else {
                inner.join(" 且 ")
            });
        }
    }
    for c in &intent.exclusions {
        parts.push(format!("排除「{}」", c.text));
    }
    if parts.is_empty() {
        "未解析出明确条件".into()
    } else {
        format!("筛选{}", parts.join("；"))
    }
}
