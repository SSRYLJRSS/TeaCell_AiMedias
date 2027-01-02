# B3 W3-C AI 打标页交付报告

## 交付范围

仅新增/修改以下自有路径：

- `flutter_app/lib/features/ai_tagging/ai_tagging_models.dart`
- `flutter_app/lib/features/ai_tagging/ai_tagging_gateway.dart`
- `flutter_app/lib/features/ai_tagging/ai_tagging_notifier.dart`
- `flutter_app/lib/features/ai_tagging/ai_tagging_page.dart`
- `flutter_app/test/features/ai_tagging/ai_tagging_test_support.dart`
- `flutter_app/test/features/ai_tagging/ai_tagging_notifier_test.dart`
- `flutter_app/test/features/ai_tagging/ai_tagging_page_test.dart`
- `flutter_app/test/features/ai_tagging/static_guard_test.dart`
- `drafts/b3-w3-c.md`（本报告）

未改动 `crates/**`、`frb_generated*`、`pubspec*`、`lib/core/theme/**`、`lib/core/contracts/**`、`lib/app/**`、其他 `features/**`、其他 `test/**`、`scripts/**`、`src/**`。

## 实现摘要

- `AiTaggingGateway` 仅通过 `BridgeClient` 的 `aiTaggingBridge` / `plansOpsBridge` / `tagsBridge` / `settingsBridge` 域适配器访问后端；`BridgeAiTaggingGateway` 对空返回与畸形 JSON 按 `INVALID_RESPONSE` 拒绝；`aiTaggingGatewayProvider` 仅在 `BridgeClientAdapter` 可用时创建生产网关，否则回退 `UnavailableAiTaggingGateway`（所有调用按 `INVALID_RESPONSE` 失败）。
- `AiTaggingNotifier` 实现冻结的 `AiTaggingContract`，状态包含审批计划、首 N 轮次、批次累计、服务绑定/分类、批次列表、建议与候选明细、错误码与恢复信息。
- 审批与启动严格分离：`prepare` 只准备计划；`approve` 先确认弹窗（页面层），调用 `approvePlan` 校验 `reviewStatus == 'approved'`，再以 `tagging_submit_<planRef>` 幂等提交，绝不自动 `startTagging`；未审批计划调用 `start` 以 `APPROVAL_REQUIRED` 阻断且不触达网关。
- 首 N 分母与批次累计分开：`processed/total` 为本轮首 N 进度，`cumulativeProcessed/cumulativeTotal` 为批次累计；仅接受 `batchId` 匹配当前运行、载荷合法、分母一致、单调不倒退的事件，超界夹紧；完成时以后端 `AiBatch` 计数为准。
- 迟到/断线隔离：订阅 `EventChannels.aiProgress` 与 `EventBusStatus`，断线展示重连提示，重连后继续接收并以静默重载恢复；其他批次/轮次事件、畸形帧、进度回退事件忽略。
- 审核动作：单条确认、编辑并确认（标签变化 `modified`，否则 `confirmed`，空内容拒绝）、拒绝（保留 AI 数据，仅状态转 `rejected`）、恢复（回 `pending` 并清除失败原因）、全部确认（仅 `pending` 且带 AI 输出的建议）、候选明细加载与接受/拒绝/修改决策；失败均保持原状态并展示错误码与恢复动作，不假装成功。
- 提示分支由设置回调与 `PlatformCapabilities` 驱动：未配置/未绑定/凭据缺失/无分类/分类全停用均给出明确提示与可用入口，不探测操作系统；备注按 `managedOllama` 区分平台。
- 页面使用 `context.tea` / `teaTextStyle` 语义 token，无硬编码颜色；关键按钮/开关带测试 key，分类开关带可读语义标签；`>=920` 双栏、小视口单栏滚动，浅色/深色均可构建。
- 错误横幅按 `TeaAppError.code` 分支：计划变更/过期/需审批/参数类给“重新准备计划”；授权/凭据/服务不可用给“打开服务设置”；其余给“刷新批次”，并支持关闭清除错误。

## 测试与命令结果

测试文件与用例数：`ai_tagging_notifier_test.dart` 49 条、`ai_tagging_page_test.dart` 22 条、`static_guard_test.dart` 6 条，合计 **77 条**。

### 1. 定向 analyze + test 门禁（exit 0）

命令：`node scripts/flutter-gate.mjs --only analyze,test --path test/features/ai_tagging/`

逐字输出（保留关键行与摘要）：

```text
== [analyze] ==
[flutter-gate] flutter analyze windows-default (C:\tools\flutter\bin\flutter.bat) analyze test/features/ai_tagging
Analyzing ai_tagging...
No issues found! (ran in 1.2s)
== [test] ==
[flutter-gate] flutter test windows-default (C:\tools\flutter\bin\flutter.bat) test test/features/ai_tagging
00:04 +77: All tests passed!
== flutter-gate 摘要 ==
PASS analyze
PASS test
SKIP colors
SKIP codegen
SKIP yaml
SKIP identity
flutter-gate 通过（analyze, test；path=test/features/ai_tagging）。
```

### 2. 全量 analyze 门禁（exit 0）

命令：`node scripts/flutter-gate.mjs --only analyze`

```text
== [analyze] ==
[flutter-gate] flutter analyze windows-default (C:\tools\flutter\bin\flutter.bat) analyze
Analyzing flutter_app...
No issues found! (ran in 4.1s)
== flutter-gate 摘要 ==
PASS analyze
SKIP test
SKIP colors
SKIP codegen
SKIP yaml
SKIP identity
flutter-gate 通过（analyze）。
```

### 3. 颜色门禁（exit 0）

命令：`node scripts/flutter-gate.mjs --only colors`

```text
== [colors] ==
[flutter-gate] lib/ 零硬编码颜色：扫描 182 个 Dart 文件（放行 lib/core/theme/）
== flutter-gate 摘要 ==
SKIP analyze
SKIP test
PASS colors
SKIP codegen
SKIP yaml
SKIP identity
flutter-gate 通过（colors）。
```

## QA 模块 E P0 映射

| QA ID | 测试点 | 自动化证据（测试名） | 覆盖说明 / 未验证项 |
|---|---|---|---|
| E-01 | 一键送打标 | `创建批次选中新批次并重置累计；空素材校验失败不发网关`；`准备->审批弹窗取消不发请求；确认只审批提交，不自动启动；再单独开始并完成`；`进度事件更新本轮与累计；迟到/畸形/回退事件被忽略；取消显示 cancelling` | 验证批次创建网关调用、选中批次/累计重置、审批→提交→单独启动→进度可见及 `pending→processing→done` 的 UI 状态。真实后端批次状态迁移与“从素材库/筛选结果一键送入”属于 W3-B/app_shell 联动，未做真机联动验证。 |
| E-02 | 无配置跳转 | `未配置 AI 服务时展示服务设置提示，跳转回调生效且禁止准备计划`；`已绑定连接凭据缺失时提示不可用原因与恢复入口`；`UNAUTHORIZED 错误横幅走服务设置回调并清除错误`；`UNAUTHORIZED 恢复通过回调打开服务设置并清除错误；无回调时刷新服务` | 验证无配置/凭据缺失提示、准备按钮禁用、`onOpenSettings` 回调调用及 UNAUTHORIZED 错误恢复。真实设置页跳转并聚焦“AI 连接管理”由设置页实现，未在本卡验证。 |
| E-03 | 建议采纳 | `确认待确认建议：成功后本地转 confirmed 并写入标签/描述、批次计数 +1`；`确认无 AI 输出的 pending 建议时 description 为 null`；`确认失败不假装已确认：保持 pending 且写入错误码`；`编辑并确认：标签变化标记 modified，未变化标记 confirmed，空内容拒绝`；`全部确认只处理带 AI 输出的 pending 建议，成功后本地转 confirmed 并更新计数`；`确认待确认建议后从待确认列表移除并进入已确认列表`；`编辑弹窗保存并确认传入修改后的标签与描述，列表标记已修改确认`；`全部确认只确认带输出的待确认建议，失败保持待确认并展示错误码恢复` | 验证 `pending→confirmed/modified`、网关参数、失败保持 pending、全部确认过滤与计数更新。真实写入分面与标签树计数更新依赖 Rust 后端及标签树刷新，未做真实后端验证。 |
| E-04 | 建议拒绝（设计约束） | `拒绝建议保留 AI 候选与描述，仅状态转 rejected`；`拒绝失败保持 pending 并报错，忙碌标记清理`；`恢复被拒绝建议：回到 pending 且清除失败原因，不冒充 confirmed`；`恢复失败保持 rejected 状态并报错`；`拒绝建议保留 AI 数据，切到已拒绝列表可恢复回待确认` | 验证拒绝不物理删除 AI 候选/描述、仅状态迁移、失败保持原状态、恢复回 pending 不冒充 confirmed。重启后持久性由后端数据库保证，未做进程重启真机验证。 |
| E-12 | 自定义分类说明生效 | `QA E-12：页面展示分类固定语义结构约束说明`；`分类开关成功翻转本地状态；失败保持原值并报错`；`分类开关成功翻转状态；失败保持开关原值并展示可恢复错误横幅`；`分类开关失败：开关保持原值、错误横幅按码给恢复动作并可刷新清除` | 验证页面展示“固定标签结构/同类目同一语义”约束说明、分类开关调用仅提交 `{key}` 且失败不改值。真实请求是否只使用各自已保存说明、相同 key 不触发额外固定语义、历史结果不被重写属于后端 AI 外发行为，未做真实 AI 服务验证。 |

## W3-B 接线指引

### 1. 标签页接入

在 `lib/app/app_shell.dart`（或 W3-B 的标签页路由/壳层）把 AI 打标标签页指向 `AiTaggingPage`：

```dart
import 'package:teacell_ai_media_manager/features/ai_tagging/ai_tagging_page.dart';

// 标签页内容：
AiTaggingPage(
  onOpenSettings: () => openSettingsPage(focusAiConnections: true),
  onOpenLibrary: () => switchToLibraryTab(),
)
```

- `onOpenSettings` 应由壳层/设置页实现“打开设置并聚焦 AI 连接管理”；页面本身只调用回调（无回调时错误恢复会走 `refreshService()`）。
- `onOpenLibrary` 用于空批次提示中的“前往素材库”。
- 页面已自带 `Scaffold`、头部与滚动容器，可直接作为整页/标签页内容；若壳层已有顶部栏需内嵌，请保持其 `Expanded` 约束（页面依赖外部高度）。
- 页面读取 `platformCapabilitiesProvider` 与 `eventBusProvider`；`ProviderScope` 中必须提供 `BridgeClientApi`（生产为 `BridgeClientAdapter`），否则 `aiTaggingGatewayProvider` 回退不可用网关并显示可恢复错误。

### 2. 共享 Riverpod Notifier（禁止复制状态）

W3-C 已导出以下共享入口，W3-B 助手右栏/其他联动必须复用同一 Notifier 实例，不得另建 provider 或本地复制进度/计划/审核状态：

- `aiTaggingProvider`：`NotifierProvider<AiTaggingNotifier, AiTaggingState>`，页面与助手右栏共享的单一事实源。
- `aiTaggingContractProvider`：`Provider<AiTaggingContract>`，返回 `ref.watch(aiTaggingProvider.notifier)`；供只依赖冻结契约的消费者调用 `initialize/prepare/approve/start/cancel/confirmSuggestion/rejectSuggestion`、读取 `snapshot` 与订阅 `changes`。
- `aiTaggingSnapshotProvider`：`Provider<AiTaggingSnapshot>`，从共享 Notifier 选择 `state.contractSnapshot` 投影，适合右栏只关心进度/阶段/错误摘要时 `ref.watch`。
- 直接调用动作时使用 `ref.read(aiTaggingProvider.notifier).start(...)` 等；`AiTaggingNotifier` 所有公有动作均内部捕获异常、不向 UI 抛错，失败写入 `errorCode/errorMessage` 并保留原状态。
- `initialize()` 幂等且并发合并：页面 `initState` 与壳层/右栏同时调用不会重复请求；共享 Notifier 生命周期跟随 `ProviderScope`。
- 测试中通过 `aiTaggingGatewayProvider.overrideWithValue(fake)` 注入无 FFI 网关；W3-B 可复用 `test/features/ai_tagging/ai_tagging_test_support.dart` 的 `FakeAiTaggingGateway` / `createAiTaggingContainer`。
- 页面私有 UI 状态（范围选择、建议筛选标签、候选明细展开集合、编辑弹窗控制器）不进入共享 Notifier；右栏若需“开始/取消/审批”动作，应直接调用共享 Notifier 方法并读取同一快照，避免双份状态漂移。

## 未验证项与剩余风险

- **真实 AI 服务/网络链路未验证**：所有测试使用 `FakeAiTaggingGateway`，未连接真实 Ollama/云端 AI，未验证真实外发、模型响应、费用与耗时、连续失败熔断（E-06）和断线重试策略。
- **真实 FRB Bridge 未联调**：`BridgeAiTaggingGateway` 的桥接方法名与参数形状依据既有 Rust 命令/桥映射静态核对，并仅由静态守则断言域适配器调用；未在真实 Rust 后端上执行端到端 FFI 调用，真实返回 JSON 形态（尤其 `void`/审批 `reviewStatus`/批次计数）需联调复核。
- **三平台真机未验证**：Windows/macOS/Linux 真机窗口内的布局、深浅色、字体/滚动、焦点与语义树未做真机记录；仅通过 Flutter 测试渲染（含 1280x800、960x640、深浅色）验证无布局异常。
- **E-01/E-02 全链路依赖 W3-B/app_shell/设置页**：从素材库一键送打标、跳转设置页并聚焦 AI 连接管理、标签树计数刷新等跨模块联动未在本卡完成。
- **E-04/E-12 持久化与后端语义**：拒绝状态跨重启持久性、分类说明自定义语义是否影响真实请求与历史结果，由后端与真机/UAT 验证。
- **未运行全量 Flutter 测试/冒烟脚本**：仅执行上述定向 `ai_tagging` 测试、全量 `analyze` 与 `colors` 门禁；未执行 `flutter test` 全量套件、`scripts/smoke.ps1` 或 Rust/Cargo 门禁（本卡未改动 Rust 代码）。
