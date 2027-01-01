import 'package:flutter/foundation.dart' show immutable;
import 'package:teacell_ai_media_manager/core/state/tea_app_error.dart';

import 'super_search_models.dart';
import 'super_search_plan.dart';

/// 归因分类：条件本身无匹配（selfEmpty）还是把整体结果筛空（zeroing）。
enum SuperSearchZeroKind { selfEmpty, zeroing }

/// 零结果诊断里的一条「肇事条件 + 放宽建议」。
@immutable
class SuperSearchDiagnosisItem {
  const SuperSearchDiagnosisItem({
    required this.zone,
    required this.path,
    required this.label,
    required this.kind,
    required this.message,
    required this.suggestion,
    required this.selfCount,
    required this.resultCount,
    required this.countWithoutLeaf,
    required this.delta,
  });

  final SuperSearchZone zone;
  final List<int> path;
  final String label;
  final SuperSearchZeroKind kind;
  final String message;
  final String suggestion;
  final int selfCount;
  final int resultCount;
  final int countWithoutLeaf;
  final int delta;

  String get pathKey => path.join('.');
}

/// QA C-11：把 `diagnoseSearchPlanCmd` 的返回归因为可执行的诊断条目。
///
/// 仅当整体结果确实为 0 时才产出条目（与 `resultCount == 0` 绑定，避免把
/// 正常收窄误报成「筛空」）；每条都给出可读的肇事条件与放宽建议。
List<SuperSearchDiagnosisItem> superSearchDiagnoseZero(
  PlanDiagnosticsModel diagnostics,
  SuperSearchPlan plan, {
  Map<int, String>? tagNames,
}) {
  final List<SuperSearchDiagnosisItem> out = <SuperSearchDiagnosisItem>[];
  for (final LeafDiagnosticModel leaf in diagnostics.leaves) {
    if (leaf.resultCount != 0) continue;
    // 只有「移除它就能恢复结果」的叶子才是肇事条件（与旧 Tauri
    // `delta > 0 && resultCount === 0` 的归零筛选、Rust 诊断语义一致）。
    if (leaf.delta <= 0) continue;
    final bool selfEmpty = leaf.selfCount == 0;
    final SuperSearchZone zone = SuperSearchZone.fromWire(leaf.zone);
    final SuperSearchLeaf? planLeaf = _leafAt(plan, zone, leaf.path);
    final String label = leaf.label.trim().isNotEmpty
        ? leaf.label.trim()
        : (planLeaf?.label(tagNames) ?? '条件');
    final SuperSearchZeroKind kind = selfEmpty
        ? SuperSearchZeroKind.selfEmpty
        : SuperSearchZeroKind.zeroing;
    out.add(
      SuperSearchDiagnosisItem(
        zone: zone,
        path: List<int>.unmodifiable(leaf.path),
        label: label,
        kind: kind,
        message: selfEmpty ? '这个条件本身就没有匹配项' : '这个条件把结果筛空了',
        suggestion: _suggestFor(
          planLeaf,
          zone: zone,
          fallbackLabel: label,
        ),
        selfCount: leaf.selfCount,
        resultCount: leaf.resultCount,
        countWithoutLeaf: leaf.countWithoutLeaf,
        delta: leaf.delta,
      ),
    );
  }
  out.sort((SuperSearchDiagnosisItem a, SuperSearchDiagnosisItem b) {
    final int zoneOrder = a.zone.index.compareTo(b.zone.index);
    if (zoneOrder != 0) return zoneOrder;
    return -a.delta.compareTo(b.delta);
  });
  return List<SuperSearchDiagnosisItem>.unmodifiable(out);
}

SuperSearchLeaf? _leafAt(
  SuperSearchPlan plan,
  SuperSearchZone zone,
  List<int> path,
) {
  final List<SuperSearchExprLeaf> leaves = switch (zone) {
    SuperSearchZone.filter => plan.mustLeaves,
    SuperSearchZone.mustNot => plan.excludeLeaves,
    SuperSearchZone.should => const <SuperSearchExprLeaf>[],
  };
  for (final SuperSearchExprLeaf item in leaves) {
    if (_samePath(item.path, path)) return item.leaf;
  }
  return null;
}

bool _samePath(List<int> a, List<int> b) {
  if (a.length != b.length) return false;
  for (int i = 0; i < a.length; i++) {
    if (a[i] != b[i]) return false;
  }
  return true;
}

String _suggestFor(
  SuperSearchLeaf? leaf, {
  required SuperSearchZone zone,
  required String fallbackLabel,
}) {
  if (zone == SuperSearchZone.mustNot) {
    return '放宽排除范围：删除这条排除条件，或减少排除的标签 / 值（当前排除项把命中结果全部排除了）。';
  }
  if (leaf == null) {
    return '放宽「$fallbackLabel」的范围，或删除该条件。';
  }
  switch (leaf.type) {
    case 'tag':
      final bool allMode = leaf.cond['mode'] == 'all';
      if (leaf.termQuery != null && leaf.tagIds.isEmpty) {
        return '放宽按词查：检查关键词「${leaf.termQuery}」的拼写，或改用更宽的关键词 / 关闭按词查。';
      }
      if (allMode && leaf.tagIds.length > 1) {
        return '放宽匹配方式：把「全部命中」改为「任一命中」，或减少所选标签。';
      }
      return '放宽标签条件：减少所选标签，或把命中方式改为「任一命中」；也可以删除该条件。';
    case 'excludeTag':
      return '放宽排除范围：减少排除的标签，或删除这条排除条件。';
    case 'assetType':
      return '放宽素材类型为「全部」（删除该条件），或检查库里是否确有该类型素材。';
    case 'untagged':
      return '放宽条件：删除「未打标」条件，或先给素材补打标签。';
    case 'metadata':
      final String op = leaf.metadataFilter?.op ?? '';
      if (op == 'between' || op == 'gt' || op == 'gte' || op == 'lt' || op == 'lte') {
        return '放宽数值范围（扩大下限 / 上限或改用「介于」），或删除该条件。';
      }
      return '放宽元数据条件：减少限定值 / 改用「包含」等更宽的操作符，或删除该条件。';
    case 'search':
      return '放宽关键词：缩短关键词，或删除该条件后改用标签 / 元数据条件。';
    case 'facetHasAny':
      return '放宽或删除条件：检查分面「${leaf.facetKey}」下是否已有标签。';
    case 'facetMissing':
      return '放宽条件：删除该条件，或先确认分面「${leaf.facetKey}」的标签分布。';
    case 'facetNumber':
      return '放宽数值分面区间（调整上下限或操作符），或删除该条件。';
    default:
      return '放宽该条件的范围，或删除它。';
  }
}

/// 最近使用字段（`superSearchRecentFields` 偏好）的显示名。
String superSearchFieldLabel(String field) {
  return switch (field) {
    'metadata' => '元数据',
    'facetNumber' => '数值分面',
    'tag' => '标签',
    'facetHasAny' => '分面有标签',
    'facetMissing' => '分面无标签',
    'assetType' => '素材类型',
    'untagged' => '未打标',
    'search' => '关键词',
    _ => field,
  };
}

/// 把「最近使用字段」并入偏好：最多 3 个、去重、最新在前、排除 excludeTag。
List<String> superSearchPushRecentField(
  List<String> current,
  String field, {
  int max = 3,
}) {
  final String value = field.trim();
  if (value.isEmpty || value == 'excludeTag') return current;
  final List<String> out = <String>[value];
  for (final String item in current) {
    if (out.length >= max) break;
    if (item == value || item == 'excludeTag' || item.trim().isEmpty) continue;
    out.add(item);
  }
  return List<String>.unmodifiable(out);
}

String superSearchPhaseLabel(String? phase) {
  return switch (phase) {
    'queued' => '排队中',
    'requesting' => '请求 AI 服务',
    'validating' => '校验返回条件',
    'cancelling' => '正在取消',
    'cancelled' => '已取消',
    'completed' => '已完成',
    'failed' => '失败',
    _ => '准备中',
  };
}

/// AI 解析失败语义分类（QA C-20 / C-24 / C-25）。
enum SuperSearchAiFailureKind {
  truncated,
  unauthorized,
  rateLimited,
  timeout,
  notConfigured,
  cancelled,
  service,
  unknown,
}

@immutable
class SuperSearchAiFailure {
  const SuperSearchAiFailure({
    required this.kind,
    required this.code,
    required this.title,
    required this.detail,
    required this.canOfferRawSearch,
  });

  final SuperSearchAiFailureKind kind;
  final String code;
  final String title;
  final String detail;
  final bool canOfferRawSearch;

  bool get isCancelled => kind == SuperSearchAiFailureKind.cancelled;

  String get displayText => '$title：$detail';
}

// `TeaErrorCodes` 尚无 AI 专属错误码（core 不在本卡允许面），先收敛为文件内
// 命名常量供分类与输出共用，避免码表漂移。
const String _aiOutputTruncatedCode = 'AI_OUTPUT_TRUNCATED';
const String _aiRateLimitedCode = 'AI_RATE_LIMITED';

/// 按 `TeaAppError.code` 判别（禁止按 message 猜）；未知错误不伪装成功。
SuperSearchAiFailure classifySuperSearchAiFailure(TeaAppError error) {
  final String code = error.code;
  switch (code) {
    case _aiOutputTruncatedCode:
      return const SuperSearchAiFailure(
        kind: SuperSearchAiFailureKind.truncated,
        code: _aiOutputTruncatedCode,
        title: 'AI 输出被截断',
        detail: '模型返回不完整，本次解析结果未应用；请缩短查询或更换模型后重试。当前条件与结果保持不变。',
        canOfferRawSearch: true,
      );
    case TeaErrorCodes.unauthorized:
      return const SuperSearchAiFailure(
        kind: SuperSearchAiFailureKind.unauthorized,
        code: TeaErrorCodes.unauthorized,
        title: 'AI 服务认证失败',
        detail: '服务凭据无效或权限不足，本次解析未应用；请到设置中检查 AI 服务凭据。当前条件与结果保持不变。',
        canOfferRawSearch: true,
      );
    case _aiRateLimitedCode:
      return const SuperSearchAiFailure(
        kind: SuperSearchAiFailureKind.rateLimited,
        code: _aiRateLimitedCode,
        title: 'AI 服务请求受限（429）',
        detail: '请求过于频繁或额度不足，本次解析未应用；请稍后再试。当前条件与结果保持不变。',
        canOfferRawSearch: true,
      );
    case TeaErrorCodes.timeout:
      return const SuperSearchAiFailure(
        kind: SuperSearchAiFailureKind.timeout,
        code: TeaErrorCodes.timeout,
        title: 'AI 服务请求超时',
        detail: '本次解析未应用；请稍后重试或缩短查询。当前条件与结果保持不变。',
        canOfferRawSearch: true,
      );
    case TeaErrorCodes.notFound:
      return const SuperSearchAiFailure(
        kind: SuperSearchAiFailureKind.notConfigured,
        code: TeaErrorCodes.notFound,
        title: '尚未配置可用的 AI 服务',
        detail: '请到设置中配置或绑定在线 AI 服务后重试；本次解析未应用。当前条件与结果保持不变。',
        canOfferRawSearch: true,
      );
    case TeaErrorCodes.cancelled:
      return const SuperSearchAiFailure(
        kind: SuperSearchAiFailureKind.cancelled,
        code: TeaErrorCodes.cancelled,
        title: '已取消 AI 解析',
        detail: '已取消，本次解析结果未应用。',
        canOfferRawSearch: false,
      );
    case TeaErrorCodes.conflict:
      return const SuperSearchAiFailure(
        kind: SuperSearchAiFailureKind.service,
        code: TeaErrorCodes.conflict,
        title: 'AI 请求冲突',
        detail: '同一请求仍在进行，本次解析未应用；请稍后重试。当前条件与结果保持不变。',
        canOfferRawSearch: true,
      );
    case TeaErrorCodes.invalidArg:
      return const SuperSearchAiFailure(
        kind: SuperSearchAiFailureKind.unknown,
        code: TeaErrorCodes.invalidArg,
        title: '查询内容无效',
        detail: '请检查输入（不能为空且不超过 200 字）后重试；当前条件与结果保持不变。',
        canOfferRawSearch: false,
      );
    default:
      return SuperSearchAiFailure(
        kind: SuperSearchAiFailureKind.service,
        code: code,
        title: 'AI 服务请求失败',
        detail: '服务异常或网络错误（${code.isEmpty ? '未知错误' : code}），'
            '本次解析未应用；当前条件与结果保持不变。',
        canOfferRawSearch: true,
      );
  }
}

/// 可执行诊断涉及的字段模型（供 UI 测试/调试引用）。
@immutable
class SuperSearchDiagnosticContext {
  const SuperSearchDiagnosticContext({
    required this.plan,
    required this.diagnostics,
    required this.items,
    this.tagNames = const <int, String>{},
  });

  final SuperSearchPlan plan;
  final PlanDiagnosticsModel diagnostics;
  final List<SuperSearchDiagnosisItem> items;
  final Map<int, String> tagNames;
}

/// 便捷入口：控制器只保留原始诊断，展示期再与当前计划合并分类。
SuperSearchDiagnosticContext superSearchBuildDiagnosticContext({
  required SuperSearchPlan plan,
  required PlanDiagnosticsModel diagnostics,
  Map<int, String>? tagNames,
}) {
  return SuperSearchDiagnosticContext(
    plan: plan,
    diagnostics: diagnostics,
    items: superSearchDiagnoseZero(diagnostics, plan, tagNames: tagNames),
    tagNames: tagNames ?? const <int, String>{},
  );
}

/// `should` 诊断命中情况（C-11 辅助信息：优先项没有命中任何结果时提示）。
List<ShouldDiagnosticModel> superSearchEmptyShouldHits(
  PlanDiagnosticsModel diagnostics,
) {
  return diagnostics.should
      .where(
        (ShouldDiagnosticModel item) =>
            item.totalCount == 0 || item.hitCount == 0,
      )
      .toList(growable: false);
}

/// 测试/调试便利：列出网关返回但未归类的叶子诊断。
List<LeafDiagnosticModel> superSearchNonZeroLeaves(
  PlanDiagnosticsModel diagnostics,
) {
  return diagnostics.leaves
      .where((LeafDiagnosticModel leaf) => leaf.resultCount != 0)
      .toList(growable: false);
}
