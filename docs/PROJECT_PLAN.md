# 项目计划

> 更新日期：2026-12-31
>
> 本文档记录当前阶段、交付状态和下一阶段范围。产品行为见 [PRD.md](PRD.md)，技术结构见 [ARCHITECTURE.md](ARCHITECTURE.md)。
>
> **进度只在本文档维护。** 本文档是唯一进度事实源：`plans/` 下的方案与任务卡只定义“要做什么”和验收边界，不承载第二份当前进度；`tests/acceptance/requirements.json` 只维护需求与证据的对应关系，不写完成勾选。此声明由 `node scripts/acceptance-evidence.mjs check` 校验（R60）。

用户现已明确授权按照 [开发指导书](../plans/v2/11-execution-guide.md) 完成2.0代码开发与验收。按任务卡逐项推进，保留工作区已有改动，提交、推送和发布仍需另外明确授权。实际进度见 [第9节](#9-20-agent开发状态)，既有发布/平台/数据安全门禁继续有效。

2026-11-03 起，用户另行授权按只读审计整改路线图逐步完成项目优化；整改范围、批次与验收建议见 `artifacts/audit-2026-11-03/final/06-整改路线图与目标重写.md`（未入库）。优化只按该路线图的小步验证推进，不改变发布、真实凭据、跨平台真机和对外发送所需的单独授权。

**接续入口：[§9.1 当前纠偏计划与接续入口](#91-当前纠偏计划与接续入口)。** 原指导书继续定义执行方法和任务依赖；本节记录当前阻断、修复顺序和证据。下方先前切片中的“当前”“已收口”“下一张”不替代该入口。整理本节的当轮只更新了计划文档；其后各修复包的代码状态与实跑证据见 §9.1 表格逐行记录，不新增外发、提交、推送或发布授权。

## 1. 项目目标

构建一个能在数万级本地素材上长期使用、维护成本可控的个人素材管理系统：

- 入库可托管、可追踪、可取消。
- 浏览和搜索在大数据量下仍稳定、可解释。
- 标签和 AI 打标形成可治理、可撤销的闭环。
- 删除、移动、导出和备份不产生静默数据风险。
- 代码结构和文档上下文足够稳定，便于持续迭代和 AI 协作。

## 2. 当前交付状态

### 2.0 v1.0.2 品牌迁移与发布状态

本轮 v1.0.2 更新按项目负责人明确授权，以 GPL-3.0-or-later 公开发布公测包并覆盖同版本附件；原 MIT 授权继续有效。修复包括入库设置提示布局、Windows 后台控制台闪现、安装器英文产品身份和许可证显示。媒体依赖改为固定源码自建，对应源码包包含应用、Cargo/npm 运行时依赖、前端上游源码和十个原生媒体组件的实际源码及构建脚本，具体流程见 [OPERATIONS.md](OPERATIONS.md#52-三端候选构建)。Windows 新 HEIF 静态库已通过严格 Rust 检查，12 个真实 8/10 位 HEIC 样本经应用 imaging 入口验证为 12 个出图、0 个黑图。逐平台构建记录、源码与安装包摘要以 [Release 附件](https://github.com/SSRYLJRSS/TeaCell_AiMedias/releases/tag/v1.0.2) 为准。

本次公开公测授权不代表 §2.2 的人工 UAT 已通过：macOS/Linux 尚无真机验收，macOS 安装包没有签名/公证；完整用户旅程、隔离账户安装升级及性能验收仍须按原门禁完成。不得将此次公开上传记作这些验收完成。

GitHub 仓库已更名为 [`SSRYLJRSS/TeaCell_AiMedias`](https://github.com/SSRYLJRSS/TeaCell_AiMedias)。v1.0.2 将产品英文全名统一为 `TeaCell AI Media Manager`，中文全名为“茶馆AI素材管理”；桌面短名称继续为“茶馆”。设置页项目、反馈和许可证链接，以及安装器元数据均指向新仓库。Windows 安装界面提供英文和简体中文；各平台包描述和 Release 附件标签采用中英双语。

桌面应用标识符、应用数据目录和系统凭据 service 名继续保留旧值，以便原安装能够读取既有数据库和凭据；这些属于迁移兼容标识，不是面向用户的产品名称。Rust library crate 是源码/build 名称，已随品牌更名为 `teacell_ai_media_manager_lib`，避免新编译日志和测试目标显示旧品牌。v1.0.2 已于 2026-09-30 从提交 `d7f1dc328684457a07be257eb0d3ad8ded5e46b0` 发布：[Release 页面](https://github.com/SSRYLJRSS/TeaCell_AiMedias/releases/tag/v1.0.2)，包含 Windows x64（NSIS 和中英双语 MSI）、macOS Apple Silicon DMG、Linux x64（AppImage 和 DEB）、构建/许可证证据及 SHA-256 清单。旧 v1.0.1 Release 已删除，`v1.0.1` 源码标签保留作历史定位。三端候选 manifest、依赖许可证材料、文件摘要和提交号经 `scripts/verify-candidates.mjs` 通过；同提交 [code-gate](https://github.com/SSRYLJRSS/TeaCell_AiMedias/actions/runs/36662296905) 和 [smoke](https://github.com/SSRYLJRSS/TeaCell_AiMedias/actions/runs/36662296889) 通过。候选工作流 [run 36662320517](https://github.com/SSRYLJRSS/TeaCell_AiMedias/actions/runs/36662320517) 的 Windows 原生打包成功，但 runner 在构建后因工作区状态检查未能收集 artifact；Windows 候选由干净 checkout 的本机同提交构建和收集，与 macOS/Linux runner 候选合并后完成上述三端校验。真实素材 UAT、macOS/Linux 真机验收和媒体依赖再分发许可复核仍未完成，不因发布动作或自动校验通过而视为完成。

### 2.1 已完成的功能基线

下表的“已完成”仅指已有实现，不代表可发布。三端代码治理已完成，集成基线 `f2f4a1f` 已快进合入本地 `main`；代码验证与发布验收分别记录于 §2.3 和 §2.2。当前收尾不新增功能，后续开发边界见第 4 节。

| 领域 | 状态 |
|---|---|
| 核心桌面壳、数据库迁移、日志、主题、错误隔离 | 已完成 |
| 两段式入库、总库/分库托管、改名、任务反馈 | 已完成 |
| 虚拟网格、批量选择、排序筛选、分面标签、查看器 | 已完成 |
| 双层缩略图、全局 imaging、多格式与 RAW/HEIC 解码 | 已完成，真实样本仍需持续验证 |
| 普通中文搜索、超级搜索 SearchPlanV3、AI 搜索 | 已完成 |
| 标签分面 V2、治理、别名、合并、撤销、数值分面 | 已完成 |
| 云端 AI、手动打标、Ollama 本地模型和视频抽帧 | 已完成 |
| 回收站、双策略删除、哈希去重、感知去重、同源组 | 已完成 |
| 本地导出、CSV、数据库备份恢复、运行日志 | 已完成 |

### 2.2 当前发布阻塞

以下项目完成前，不能把当前版本标记为“可放行”：

1. **真实素材 UAT**：超级搜索 relevance 排序、mustNot 排除、should 全不命中仍保留、位置权重和 hydrate 后 plan JSON 需要真实数据证据。
2. **核心用户旅程**：使用真实素材走通导入、浏览、AI 打标、搜索、查看器、评级、导出、删除恢复和备份恢复。
3. **格式与性能**：在目标机器上复测 RAW/HEIC、视频播放、3 万级搜索和网格滚动。
4. **工作区交付边界**：所有应发布改动必须完成审查、测试并形成可回退提交。
5. **发布门禁**：`scripts/smoke.ps1`、严格 Rust 门禁、前端门禁和人工 UAT 必须全部有结果记录。
6. **三端远端门禁**：GitHub `main` 已启用 strict Required checks，要求 `frontend`、三个目标平台 Rust 检查及 `smoke`，并对管理员生效。远端 `main` SHA `d10507925a834a87e2c6816e395940b66b81ee0d` 的最近 `code-gate` 与 `smoke` 通过；当前工作区改动未提交到该 SHA，仍需在干净提交上完成远端门禁。
7. **macOS/Linux 真机验收**：当前没有这两类目标设备的验收证据；自动构建成功也不能标记为支持。
8. **媒体依赖分发材料**：项目负责人已明确授权按 GPL-3.0-or-later 发布；原 MIT 授权保留。HEIF/FFmpeg 已改为固定源码自建，Rust、前端和原生媒体对应源码及构建材料已收集，三端运行时摘要固定在 manifest。Windows HEIF 使用本机 MSVC 构建并完成真实样本验证；macOS 单独重建以排除 runner 自动发现的 libsharpyuv；FFmpeg 三端通过编码、探测和解码验证。安装包与完整对应源码、逐平台构建证据及 SHA256 必须配套发布，不能仅更新许可证文字后分发。流程见 [OPERATIONS.md](OPERATIONS.md#52-三端候选构建)。

当前项目计划不把“自动化全绿”等同于“产品可发布”。真实素材验收仍是独立门禁。

### 2.3 三端统一开发收口状态

| 范围 | 当前状态 | 完成证据/剩余动作 |
|---|---|---|
| 平台契约、AI 协作入口、路径与能力边界 | 集成基线 `f2f4a1f` 已快进合入本地 `main` | 产品代码和工作流与已通过三端 code-gate 及 Windows smoke 的 `b5c25b2` 一致；GitHub `main` 已启用 strict Required checks，当前远端最新成功门禁位于 SHA `d10507925a834a87e2c6816e395940b66b81ee0d`；当前工作区改动尚无远端门禁证据 |
| Windows/macOS/Linux 平台能力、UTF-8 路径告警、视频代理变体 | 工作分支已有实现与回归测试 | 最新提交在三端 clippy、全量 Rust 测试及原生 Tauri 构建通过；目标设备人工验收仍未完成 |
| Rust 1.98.1、统一桌面构建入口、SHA256 sidecar/HEIF manifest | 工作分支已配置 | 三端 HEIF 资源准备及原生应用构建通过；当前提交 `1c33ba899b3db186835667907bd9bc7ee5ada7ec` 的 Windows strict media check 通过，并在本机用 `npm run desktop:build -- --target x86_64-pc-windows-msvc --bundles msi,nsis --ci --no-sign` 成功生成 Windows MSI（110,690,304 bytes，SHA256 `69C464DC2057FBAB72EB7630E229BFFBA0F4DD31B810447E4683417D8A70D9DB`）和 NSIS（81,144,151 bytes，SHA256 `F434373FDB742D0EAB9995EFA1FFF09D42D67BF71890D0ADF2630BF0256DDB72`）；构建日志 SHA256 `6BDB2E3EC65FC782216300990FA8F14262CCBDFEBE2C74687C2A441996768C96`。构建仅用于本地链路验证；未签名、未安装、未启动、未上传、未分发，不是发布候选包。构建结束后原有 `dist/` 已恢复，临时生成内容保留在临时目录且未进入版本控制。三端同提交候选和真实产物 manifest 仍未生成 |
| 三目标 code-gate 与手动候选包 workflow | 代码/工作流验证基线 `b5c25b2` 的 code-gate 与同 SHA Windows smoke 均已通过；GitHub `main` Required checks 已配置 | 近期候选 workflow [run 36662320517](https://github.com/SSRYLJRSS/TeaCell_AiMedias/actions/runs/36662320517) 的 macOS/Linux 打包成功，Windows 打包成功但收集步骤因 runner 工作树不干净而拒绝登记 artifact；当前改动仍需在同一干净提交上重跑三端候选 workflow。`smoke.yml` 的 push/PR 自动触发限于 `main` |
| 三端版本/提交/安装包摘要一致性校验 | manifest 包含 runner OS/架构、逐包大小/SHA256、必需包类型、HEIF 来源/许可证材料及逐目标构建日志 SHA256；本地合成三端产物的聚合校验测试通过，真实三端候选尚未生成 | 需在同一提交的三端 runner 生成并验证真实产物 |
| 固定五步人工验收 | 操作脚本已纳入 QA 手册 | 仍需 Windows、Apple Silicon、Ubuntu 目标设备逐一执行 |
| 候选包交付给熟人测试 | 暂不允许 | 完成媒体许可复核，且目标平台核心五步通过后再发知情测试者 |

代码/工作流验证基线 `b5c25b2fc786cee3ba6a8e417f8423f9f686114c` 的 [code-gate run 36105870606](https://github.com/SSRYLJRSS/TeaCell_AiMedias/actions/runs/36105870606) 四个 jobs 及同 SHA 的 Windows [smoke run 36105890701](https://github.com/SSRYLJRSS/TeaCell_AiMedias/actions/runs/36105890701) 全部通过。后续 `f2f4a1f` 和本次收尾只改项目计划，没有修改产品代码、依赖、测试或工作流，不手动重复派发全套测试；push 自动触发的运行独立保留结果，不以旧 SHA 的通过冒充新 SHA 已验证。Windows MSI/NSIS 仍来自 `1c33ba8`，不是当前三端候选包；尚无三端候选 manifest，也未安装、启动或分发。

合并前直接查询 GitHub 确认远端与本地 `main` 均为 `683628ae25feb610fdd84aeb37b036e18187a5fe`，集成基线 `f2f4a1f79923beb51ebb65a87cc011b53bc0bbca` 领先 21 个提交、不落后，可无冲突快进。本次已按用户授权快进本地 `main`，随后提交本文修正并正常推送主线；实际远端完成状态以 `git ls-remote origin refs/heads/main` 为准。旧记录中的 `c989912` 是未刷新的本地远端跟踪引用，不是当时实时远端主线，所谓领先 78/79 个提交的结论无效。

### 2.4 当前审计结论与证据边界

- 范围审计以 `main` `683628a`、Windows 快照 `4c2e140` 和平台快照 `b59188a` 为基线。收尾已核实远端主线与该审计基线一致，没有另一个遗漏的 58 提交差异范围。逐路径核对结论：差异属于既有 Windows 行为、平台兼容、缺陷修复、回归测试、文档与门禁；未发现无来源的新增产品入口、AI 能力、搜索语法或数据含义。Windows 快照中已有的 SearchIntent V3、AI 图像输入规范化、V25、AI 连接限流和帮助入口不得误判为本轮新增或擅自删除。此结论不等于逐行无缺陷或真机验收通过。
- 源码清理提交 `36a5d352af85490f8dc37ed02e3b321be573c208` 的本机门禁和三端 code-gate 已通过：前端 709 passed/2 skipped、lint 无 warning；Rust all-features 788 passed/8 ignored；完整 smoke 和 Windows strict media check 通过。远端证据：[code-gate run 35986278018](https://github.com/SSRYLJRSS/TeaCell_AiMedias/actions/runs/35986278018)。本批未新增产品功能。
- workflow run `35969019646` attempt 1 的 `SettingsPage.test.tsx` 失败发生在“初始未修改时不显示未保存状态”断言；日志实际显示该提示元素存在。它紧随本文件内的色条设置测试，而该测试曾留下 800ms 防抖 timer。`36a5d35` 将该前置测试改为假时钟、在本测试中完成防抖保存/回读，并在 `afterEach` 恢复真实时钟；这与失败路径构成具体的跨测试 timer 泄漏解释。修复版该测试文件顺序运行 3 次，均为 37 passed/2 skipped；后续完整前端及三端 run `35992128310` 通过。结论：timer 泄漏是有代码路径支持的根因判断并已做针对性隔离，但历史 attempt 本身未能在修复前稳定重现；若未来复发仍需重新诊断。
- 本次进一步发现同一测试文件的另一个异步测试隔离问题：AI 自动打标测试切页后未等待 `UsageBindingLine` 的绑定加载，单项运行出现 3 条 React `act` 警告。测试现等待已有的“此功能使用的服务”行，不更改生产组件；单项通过、整份文件连续 3 次均 37 passed/2 skipped 且无该警告。`typecheck`、`lint`、`test:tooling`（15/15）、完整前端单测（709 passed/2 skipped）和 `npm run build` 均通过；build 仍有既有约 664 kB JS chunk 体积提示，未做无关拆包。对应源码提交 `fd319ebcfc551b791664fa69eccfc1512faf7be3` 的 [三端 code-gate run 36000987683](https://github.com/SSRYLJRSS/TeaCell_AiMedias/actions/runs/36000987683) 已全部通过。
- 工作分支 SHA `7474d48e7af2c4d48b922538d8956acd5496d9e7` 的首次手动 Windows smoke [run 36094987343 attempt 1](https://github.com/SSRYLJRSS/TeaCell_AiMedias/actions/runs/36094987343) 在 `ViewerPage.test.tsx` 的“fallback 沉浸按 Esc 返回查看器”用例失败：Escape 后未在 waitFor 时限内恢复“返回素材库”按钮。相同 SHA 的 attempt 2 通过；本机单文件 14/14 和完整前端单测 709 passed/2 skipped 也通过，故原失败未能稳定复现。检查到键盘监听器在 passive `useEffect` 中随 `immersiveMode` 重绑，沉浸 portal 出现与新监听器生效之间存在事件空档。`0aa1039` 将监听器改为 `useLayoutEffect`，让处理器在提交后的绘制前更新；修复后本机该文件 14/14、全量前端单测 709/2、lint、typecheck 通过，且该 SHA 的 Windows smoke `36096765334` 与四 job code-gate `36096755139` 均全绿。结论：原始失败为一次真实但未复现的异步时序失败；修复针对代码中可确认的监听器空档，不把 attempt 2 当成覆盖 attempt 1 的证据。
- 本次采用快进方式将集成基线纳入 `main`，保留全部原始提交，不 squash、不强推、不删除恢复分支，也不覆盖快照工作区中的用户改动。代码/工作流验证基线仍为 `b5c25b2`。该次合入当时未创建 PR、未改保护规则、未发布；后续发布准备已为 `main` 配置 Required checks。分支与门禁当前状态见 §2.3；候选包、三端真机 UAT 与许可复核等未关闭项见 §2.2。自动化通过和主线合并都不等于可发布或平台支持等级已升级。

### 2.5 安装测试问题修复状态（2026-09-28）

用户反馈对应的 D1–D8 代码实现、自动化回归和契约文档已在独立工作区完成。复核 D2 时发现原用户句回归夹具把绿色建模成普通标签，未覆盖真实 `dominant_hue` 元数据路径；现已为 AI 协议增加 `preferredMetadata` 软条件，映射到既有 `SearchPlanV3.should`，并对旧模型误把“最好绿色”输出成硬色相筛选的响应做窄范围纠正，同时保护明确要求的颜色条件。软元数据筛选条件在界面使用自然语言 evidence 展示，避免向用户暴露内部字段与区间。协议、Rust/TypeScript 类型、Prompt、QA 和合成库回归已同步。复核用户产品名时发现当前工作树仍配置旧名；现已统一面向用户的应用标题、启动/教程/关于文案及 README 为“茶馆”，保留稳定的 Tauri identifier 与现有数据目录。前端 typecheck/lint/unit（730 passed、2 skipped）/tooling（15 passed）/build、Rust fmt/clippy/all-features tests、完整 smoke、Windows strict media check 均通过；本轮名称与展示修正后的 typecheck/lint、定向组件测试（9 passed）和生产构建也通过。最新 Windows x64 本地 MSI（110,731,264 bytes，SHA256 `A618ACB9CDB4F0951E3BAD8F71838C2EC3938186A2B5D86330C5DBDFFC0C1391`）和 NSIS（81,150,804 bytes，SHA256 `BE28A886C560FC6D92205441829D56A7A5500D9634B928BBEEFB9598588D6580`）已从当前工作树重建，产物名均为“茶馆”；两者均未签名，属于本地验证包，不是可分发候选包。未在当前用户配置安装，未提交或发布。

D9 的 Windows 全新配置、保留数据升级、卸载重装和独立配置验收尚未执行：当前没有可用的隔离 Windows 用户账户或虚拟机，且应用使用系统已知用户数据目录，不能通过改环境变量隔离。系统浏览器/剪贴板、多尺寸/主题/键盘的桌面检查和真实素材旅程也尚未验收。没有安装或触碰当前用户数据；目标平台真机验收、真实素材验收和媒体依赖许可复核仍按 §2.2 阻止发布。该项是安装/产品环境验收限制，不代表 D1–D8 自动化实现未完成。

### 2.6 新一轮安装测试优化状态（2026-09-29）

本轮优化已在集成工作区完成源码修改和自动化验证，等待用户使用开发版走查；未生成安装包、未安装或发布。AI 打标进度已区分本次执行数量与批次累计，系统级 AI 协议固定、分类业务说明可编辑；导入确认流程复用后端预检候选清单，减少服务层重复展开路径；入库提示同宽；关于页、项目/许可证链接与 GitHub Issue 反馈入口已更新。

后续复核补齐了关于页全名“茶馆AI素材管理”、选择器返回后先让左侧既有进度区绘制“正在检查文件与缩略图”，并在超级搜索服务绑定解析后再检查有效 AI 配置。当前本轮继续收紧服务选择：未绑定时只自动选择可用在线服务，绝不读取旧版默认档案或自动切换本机模型；超级搜索设置页显示后端实际解析结果，用户仍可显式绑定本机服务。关于页增加作者主页入口并复用外链失败后的可复制地址提示。分类管理明确为五个公开内置 AI 分类可编辑说明/显式规则、可停用恢复但不可删除；画面摘要与内部兼容 key 不开放管理；用户自建分类可编辑、停用、恢复和删除；旧 `purpose`/`technical` 数据按有无用户数据或自定义配置迁移保留。针对已实测到的 OpenAI 兼容 `finish_reason=length` 与 Anthropic `stop_reason=max_tokens`，请求层返回 `AI_OUTPUT_TRUNCATED`，显示可执行的重试建议并保留现有搜索条件/结果，不把不完整 JSON 降级成整句关键词。真实服务表现、真实素材结果与 200 张混合样本的桌面时序仍待用户走查。

最新本机验证：`npm run typecheck`、`npm run lint`、`npm run test:unit`（736 passed、2 skipped）、`npm run test:tooling`（15/15）、`cargo fmt --check`、`cargo clippy --all-targets --all-features -- -D warnings`、`cargo test --all-features`（523 个库测试与全部集成测试通过）及完整 `pwsh ./scripts/smoke.ps1` 均通过。smoke 的前端生产构建成功，主 JS chunk 为 678.50 kB（gzip 200.70 kB），仍提示超过 500 kB 的体积告警。Rust 链接器输出一条工具链 warning，但所有门禁退出码均为 0。设置页服务解析、作者链接和分类生命周期已通过自动化验证；用户桌面验收需先退出旧实例，再从最新集成工作树启动开发版，并用真实在线连接验证超级搜索。没有生成安装包、安装、发布、提交或推送。导入性能对照、诊断页黑色控制台窗口复现、真实服务/素材表现与桌面外链仍属于待验收项；本轮不等同于发布验收。

## 3. 里程碑

### M1 基础闭环

状态：已完成。

范围：

- 入库、素材库、查看器、标签、搜索、AI 打标、导出、删除、设置。
- 数据库迁移、日志、错误处理和基础自动化测试。

### M2 检索与标签成熟

状态：已完成，等待发布级 UAT。

范围：

- FTS5 中文搜索强化。
- 超级搜索条件树、AI 意图解析、诊断和筛选持久化。
- 分面 V2、标签治理、数值分面和打标撤销。

### M3 媒体与工作流增强

状态：已完成，等待真实媒体验证。

范围：

- RAW/HEIC/TIFF 等格式链路。
- 视频播放代理、悬浮预览、视频 AI 抽帧。
- 感知去重、同源文件组、颜色属性、评级和查看器。

### M4 本地 AI 与数据安全

状态：已完成，等待目标机器验证。

范围：

- Ollama 检测、安装、启动、模型推荐、拉取和配置。
- 数据库备份恢复、运行日志、缓存和本地模型占用管理。

### M5 1.0 发布收口

状态：进行中。

出口条件：

- 真实素材 UAT 完成。
- P0/P1 缺陷清零。
- 性能、格式、视频和备份恢复复测通过。
- 文档、版本号、安装包和恢复流程一致。

### M6 三端统一候选

状态：实施中，尚未完成平台验收。

范围：

- 只以 `main` 为长期主线，用 Rust 平台能力、target 依赖和跨端测试管理差异。
- Windows 10/11 x64 为首发完整功能目标；Apple Silicon macOS 与 Ubuntu 24.04 x64 为知情测试预览目标，须先在目标设备完成核心五步闭环。
- 同一候选版本的各平台包必须来自同一 Git 提交；安装包可分日生成，但不得混用版本和提交。
- App 管理的 Ollama 只在 Windows；macOS/Linux 保留外部兼容 AI 连接，不提供托管安装/启动入口。
- 第一阶段不承诺跨系统搬迁素材库。

该里程碑的 workflow 文件和本地实现不等于发布验收完成；GitHub `main` Required checks 已配置，媒体依赖再分发复核、三端候选包和真实真机 UAT 仍未完成。

## 4. 治理收尾与后续开发边界

### 4.1 本阶段授权和边界

本轮代码范围：**不新增功能，只优化、规范已有代码，修复适配与可靠性问题。** 用户已授权将验证过的集成改动合入主线，并另行明确要求替换上传 v1.0.2 Release。GitHub `main` Required checks 已按发布门禁启用；公开分发仍受 §2.2 的许可、三端候选和真机验收条件约束。文档中的未来方向不是开发授权。

产品基线是 `main` 已有行为加 Windows 恢复快照中既有行为，不是把所有平台分支或旧计划内容无条件搬入。平台差异按 [PLATFORM.md](PLATFORM.md) 收敛；相对 Windows 的行为改变必须能对应既定能力限制或可复现缺陷。

允许：修复现有行为、补回归测试、必要的局部解耦、移出锁内阻塞工作、统一已有平台边界、修正文档与构建门禁。默认保持现有页面、设置项、搜索语义和数据含义。优化需有实际问题和前后证据。

本阶段不开发新入口、新 AI 能力、新搜索语法、网盘、音频、语义搜索、同步、跨系统搬库或批量治理工具；也不进行全仓重构、无关依赖升级或设计系统重做。大组件拆分只在阻碍本次缺陷修复且能证明行为不变时局部实施。自动化先保留固定五步人工脚本；桌面 E2E 框架建设不作为本次收口前置。

### 4.2 每批共同约束

1. 先读取 AGENTS 与相关权威文档，并核对工作树、分支、HEAD、暂存/未暂存/未跟踪项。只在集成工作树施工，两个恢复快照仅作证据。
2. 开工列出一个具体问题、预期行为、文件白名单、三端影响、回归测试和不改项。新增文件或迁移须说明其如何服务现有行为，而非扩展产品。
3. 一次只处理一批；如果发现另一问题，记录后排队，不顺手修复。需要改变产品含义时暂停并请求决策。
4. 保留用户所有既有改动和暂存区；不用 reset/checkout/clean。本次提交、推送与主线合并按 §4.1 的明确授权执行；发布门禁范围内的 `main` Required checks 已设置，安装或公开分发须先关闭 §2.2 阻塞。恢复快照仅保留，不删除、不覆盖。
5. 回改已发布迁移、减少测试断言、跳过失败测试、全局串行化来掩盖失败、放宽三端门禁均不属于可接受修复。
6. 每批交付：实际 diff、基线来源、验证命令及退出码、未执行项、剩余风险。失败结果不得被之后一次成功覆盖。

### 4.3 收口状态

执行过程和历史诊断不在项目计划中重复保存；稳定测试要求见 [TEST_STRATEGY.md](TEST_STRATEGY.md)，操作规范见 [DEVELOPMENT.md](DEVELOPMENT.md)。本阶段当前状态如下：

| 批次 | 状态 | 证据 / 尚未关闭事项 |
|---|---|---|
| P0 范围与来源复核 | 已完成 | 未发现无来源的新功能；结论见 §2.4。 |
| P1 429 批处理状态 | 已修复（故障路径已确认；旧实例未复现） | 基线 `683628a` 虽已将 HTTP 429 映射为 `AI_RATE_LIMITED`，但批处理仍把它和普通请求错误共用退避重试及 rejected 路径；`2e62273` 在首次/重试响应处新增该错误码的提前中断处理，记录错误并保留 pending。`http_429_stops_batch_and_preserves_pending` 覆盖不重试、当前与后续建议均保留 pending；Windows 精确用例 10/10 通过，源码 SHA `fd319eb` 的三端 code-gate 全绿。历史原始运行的随机触发条件未复现，不声称可稳定复现。 |
| P2 平台与数据安全 | 代码复核完成 | 既有平台差异、安全路径和回归修正已纳入当前集成；目标设备人工验收仍按 §2.2 未关闭。 |
| P3 规范和文档收口 | 已完成 | 本地 lint 无 warning；权威文档只记录当前行为、证据和开放门禁。 |
| P4 同一源码验证 | `b5c25b2` 的四个 code-gate jobs 与同 SHA Windows smoke 全绿；本机 MSI/NSIS 构建证据来自各自记录的工作区 | checkout/setup-node 的 Node 24 迁移已验证；候选 workflow 仍需在当前干净提交上通过。当前 Windows Release 包仅是本机未签名验证包，尚未安装验收，也不满足当前 SHA 的三端候选要求。完整证据和未完成发布项见 §2.3。 |
| P5 主线合并与候选验收 | 集成基线 `f2f4a1f` 已快进合入本地 `main`；发布验收仍未完成 | `main` Required checks 已配置；三端候选包 manifest、三端真机 UAT 和媒体许可复核仍需分别完成。当前工作区改动尚未形成对应的远端干净提交，不得把旧 SHA 的门禁结果视为本次发布准入。 |

本阶段结束不代表项目可发布。主线同步完成后，可以从最新 `main` 创建短期功能分支开展用户明确指定的新需求，不再向历史集成分支叠加新功能。每项需求先限定范围、平台行为和验收标准，再执行定向验证与合并门禁。代码、依赖、配置或风险未变时，不为文档收尾手动重复跑全套测试；已有证据必须标明对应 SHA，自动触发的新运行不得被隐瞒或冒称通过。§2.2 的安装包、真机与许可事项继续约束发布，不自动冻结所有后续开发；未经用户明确要求，AI 不得自行挑选新功能、修改保护规则或安装/分发。
## 5. 交付流程

每个功能按以下顺序推进：

1. 确认 PRD 和协议，不接受口头隐含需求。
2. 写清验收标准、失败路径和数据不变量。
3. 实现代码和测试。
4. 跑定向测试与完整门禁。
5. 真实桌面环境走查。
6. 更新权威文档、版本和发布说明。
7. 形成可独立回退的提交。

## 6. 质量目标

| 维度 | 目标 |
|---|---|
| 正确性 | 数据层、文件系统和 UI 状态保持一致 |
| 稳定性 | 长任务可取消/恢复；重启不留下永久 processing |
| 性能 | 3 万素材可浏览；搜索目标 ≤500ms；图像解码有限流 |
| 安全 | 本地优先、凭据进 keyring、路径防穿越、SQL 参数绑定 |
| 可维护性 | commands/services/db 分层；契约集中；无历史文档冲突 |
| 可交付性 | smoke、Rust/前端门禁、真实 UAT 全部可复验 |

## 7. 风险登记

| 风险 | 影响 | 控制 |
|---|---|---|
| 真实素材样本不足 | 自动化通过但产品语义未验收 | 把真实 UAT 作为独立发布门禁 |
| 搜索协议多入口漂移 | 列表、总数、诊断结果不一致 | SearchPlanV3 作为唯一执行计划 |
| 分面双事实源 | AI、手工和筛选结果不同步 | tag_facets 唯一事实源 |
| 长任务和脏工作区 | 出错后难以回滚 | 小批提交、幂等迁移、备份保底 |
| RAW/HEIC 许可和分发 | 对外发布存在合规风险 | 分发前法务复核并保留替换方案 |
| 本地模型环境差异 | 安装成功但推理不可用 | 检测、就绪复检、推荐模型和错误引导 |
| 大组件持续膨胀 | 修改风险和维护成本增加 | 独立治理批次拆分，不与功能混改 |

## 8. 文档维护

- 产品范围变化改 [PRD.md](PRD.md)。
- 阶段状态和排期变化改本文。
- 架构或机制变化改 [ARCHITECTURE.md](ARCHITECTURE.md)。
- 机器协议变化改 [contracts](contracts/)。
- 日期化任务说明不新增长期文档，提交和 PR 即为过程记录。

## 9. 2.0 Agent开发状态

### 9.1 当前纠偏计划与接续入口

本节是当前2.0接续计划，不是第二份指导书或新的产品规格。执行方法仍遵循 [11 开发指导书](../plans/v2/11-execution-guide.md)，单卡范围与依赖仍遵循 [任务索引](../plans/v2/execution/README.md)，验收、依赖补验与授权仍遵循 [14 任务验收与交接](../plans/v2/14-review-and-handoff.md)。修复后直接更新本节对应状态与证据，不另建“最终计划”“最新复盘”或第二份看板。

#### 2026-11-03 审计整改执行状态

- **G1-1 构建缓存脚本**：`scripts/build-cache.mjs` 已按 inode/device 去重硬链接，递归发现并清理 `target/*/incremental`，dry-run 列出 7 天保留期删除项；`scripts/build-cache.test.mjs` 新增硬链接、嵌套 incremental 与路径测试；`npm run test:tooling` 72/72 通过。
- **G1-6 打包证据**：`artifacts/agent-runtime/a6-03-packaging-budget.json`（未入库） 的 withAgentInstaller path 已指向 `artifacts/a6-03-input/a6-03-nsis-with-agent.exe`（未入库）；`scripts/a6-packaging-budget.mjs` 新增路径/bytes/SHA 校验；`npm run test:packaging-budget` 8/8 通过。
- **G2 文档唯一事实源**：`docs/README.md` 与 `docs/CONTRACTS.md` 已补 `agent-v1.md`、`agent-v1.json`、`agent-v1.schema.json`、`mcp-bridge-v1.md` 索引，日期改为 2026-11-03；`docs/PROJECT_PLAN.md` 的失效相对链接与 `plans/v2/12-implementation-contracts.md` 的失效锚点已修复；`docs/ARCHITECTURE.md` §9.18/9.19/9.21/9.22 与 A3-04/05/07/08 收口记录对齐，A5-01 改为“已落地，待真实客户端与平台证据”，A5-02 改为“已收口，待独立复核与真机复验”；`docs/PRD.md` §8 去掉“待实现”与重复 `### 8.`，改为 8.1–8.7，并把实现状态句改为“实施注记（状态以项目计划为准）”；`docs/OPERATIONS.md` 发布包口径与 v1.0.2 实际附件（Windows NSIS+MSI、macOS DMG、Linux AppImage+DEB）对齐。
- **G3 代码质量（本轮）**：`services/library_move.rs` 拒绝符号链接/重解析点；`db/migrations.rs` 将 V1 的 `user_version` 与 DDL 放入同一事务；`services/agent_runtime/gateway.rs` 黑名单补充 `xapikey/openaiapikey/anthropicapikey`；`db/operations.rs` 支持 `failed` 结算并由 `services/operations.rs::fail_open_items` 调用，`import_execute.rs` 的早退路径不再遗留 pending/running item；`db/backup.rs::backup_database_file` 使用独立连接、30s busy_timeout 和 `VACUUM INTO`，`commands/settings_cmd.rs::backup_db` 不再持主连接锁；`db/tags.rs::hydrate_metadata_batch` 与 `db/assets.rs::fill_tags` 改为批量查询，消除标签 N+1/O(n²)。`db/dedup.rs` 改用 `services/perceptual.rs::similar_candidate_pairs` 的 pigeonhole 候选，修复高 16 位前缀不同但汉明距离达标时漏检；`db/assets.rs::list_managed_file_paths` 与 `db/diagnostics.rs` 将删除路径和诊断查询收进数据层；`services/library_move.rs::terminal_state/finish_operation` 与 `services/export_local.rs::terminal_state/finish_operation` 承接命令层终态判定，`commands/move_cmd.rs` 与 `commands/export_cmd.rs` 不再在命令层本地判定操作状态。`services/agent_runtime/gateway.rs` 在上游请求开始、响应与失败处记录 route/model/attempt/status/elapsed_ms 的结构化 debug/warn 日志，不输出凭据或端点，补齐 G3-11 请求级可观测性。新增 `hydrate_metadata_batch_matches_single_hydration`、`backup_database_file_creates_restorable_snapshot`、`band_candidates_cover_distance_across_high_prefix`、`similar_group_merges_hashes_that_differ_in_high_prefix`、`move_terminal_state_prioritizes_unknown_then_partial`、`export_terminal_state_maps_counts_to_operation_state` 测试。
- **G3 前端治理（本轮）**：新增 `src/utils/errorMessage.ts` 并替换 6 处重复实现；`AssetCard` 复用 `src/utils/mediaMeta.ts::formatDuration`；`theme.css` 增加舞台/蒙层/评分/视频控件语义色并替换 StageFrame、ViewerPage、AssetCard、VideoControls、index.css 的硬编码 `#fff/#000/rgba`；`tauri.conf.json` 生产 CSP 去掉 `ws://localhost:1420`，`capabilities/default.json` 移除未使用的 `fs:default`/`shell:default`。
- **G3-8 巨型模块拆分（2026-11-03）**：`db/migrations.rs` 拆为 `db/migrations/{legacy,facets,recent}.rs`（父文件保留 `SCHEMA_V1`/`SCHEMA_V2_COLUMNS`/`migrate` 与模块声明）；`services/super_search_ai.rs` 拆为 `services/super_search_ai/{types,guards,plan,parse,prompt}.rs`；`services/agent_runtime/gateway.rs` 拆为 `gateway/{frames,usage,validation,broker}.rs`；`services/agent_runtime/mod.rs` 拆为 `agent_runtime/{model,paths,runtime,host,pin,validation,spawn}.rs`，测试分别外移到同目录 `tests.rs`（`agent_runtime` 另含 `windows_integration_tests.rs`）。父模块只保留声明、受控 re-export 与 `#[cfg(test)] mod tests;`，业务逻辑与公开路径未改。拆分后全量 `cargo test --all-features -- --test-threads=2` 退出 0，lib 1006 passed/0 failed/20 ignored，全部集成 target 0 failed；`cargo clippy --all-targets --all-features -- -D warnings` 与 `cargo fmt --check` 通过。
- **验证**：`python artifacts/audit-2026-11-03/logs/scan_md_links.py`（未入库）：46 files / 1032 links，missing_file=0、missing_anchor=0；`cargo fmt --check`、`cargo clippy --all-targets --all-features -- -D warnings`、`cargo test --all-features --lib`（1006 passed、0 failed、20 ignored）、`npm run typecheck`、`npm run lint`、`npm run test:unit`（124 文件/1207 通过）、`npm run test:tooling`（72/72）、`npm run test:packaging-budget`（8/8）均通过。
- **最终全量门禁（2026-11-03）**：全量 25-target `cargo test --all-features -- --test-threads=2` 退出 0，lib 1006 passed/0 failed/20 ignored，各集成 target 全部 0 failed（含 a4 move/operation/purge/restore、a6 agent performance/manual import/upgrade restore、ai adversarial/service、architecture、db、dev maintenance、format、foundation、mcp interop、ollama、perf、qa edge、search sim、services、v24、w7 与 doc-tests）。`npm run test:unit`（124 文件/1207 通过）、`npm run test:tooling`（72/72）、`npm run test:packaging-budget`（8/8）同轮通过。
- **配套门禁（2026-11-03）**：`npm run test:agent-host` 42/42 通过；`npm run test:mcp-bridge` 51/51、`npm run test:mcp-interop` 4/4 通过；`npm run test:acceptance`（非严格）退出0（批次 3b 范围裁决后）：2.0 共57项/57 covered/0 gap/0 deferred、2.5 共2项 deferred、engineering 共2项 gap（R59/R60），引用校验与进度来源校验均通过。
- **待办**：`test:agent-host-staged` 仅在改动 Host 资源映射时需跑，本轮未改故未执行；G3-8 巨型模块拆分已完成，剩余 G3-7 的 ai/super_search 命令下沉与 G3-11 残余可观测性。

#### 会话权限档位纠偏（2026-11-01 追加）

产品方向调整：用户要求 Agent 具备「配置完成即可直接对话，能力由会话权限档位控制」的行为，对齐主流 Agent 的使用直觉。本纠正不降低既有安全要求，只重新划分「体验门」与「安全门」的职责。

- **新增卡**：A3-10（Agent 会话权限档位）与 A3-11（网关外发安全证据与对话准入），已写入[任务卡](../plans/v2/execution/A3.md)，索引见[执行总入口](../plans/v2/execution/README.md)。2.0 卡数由 42 增至 44。
- **语义权威**：三档 `AgentPermission::{Read, Standard, Full}` 及两道门的职责划分只在[实现契约 §6.2](../plans/v2/12-implementation-contracts.md)定义，本节与[平台文档](PLATFORM.md)、[架构](ARCHITECTURE.md)只链接，不复制。
- **与既有阻断的关系**：A3-10 不涉及外发，可在 A3-02 之后独立推进。A3-11 原被表述为「配置好即可对话」的硬前置，但按下方「联网开关移除纠偏」（2026-11-01 后续裁决）已改为**开着对话、事后补齐证据与预算政策**：它不是先取证据才准开的前置卡，生产网关 capability 也不再以「保持关闭」为默认。本纠正的重点是把「能否外发」从「产品未设计/被开关挡住」变为「由绑定+启用+密钥推导，证据与预算由 A3-11 补齐」。
- **既有审批链不变**：`plans.approve`、`operations.resume`、`trash.empty.*` 与打标开始在任何档位下都保持 GUI 专属，`Full` 不等于自动批准。
- **待补齐项（非准入前置）**：A3-11 的六项 SSRF 负向证据与 run/费用预算用户可配置默认值仍待补齐；按 2026-11-01 后续裁决，它们不再阻断「配置好即可对话」，而是外发开放后必须完成的证据与预算政策。A3-10 只解决「能用哪层工具」，「能否外发」由 A3-11 的开放后证据与预算负责。
- **A3-10 实现状态（2026-11-01）**：三档档位已在源码落地并通过定向验证，尚未提交、尚无独立复核与真机走查。①Rust：新增 `src-tauri/src/services/agent_runtime/permission.rs`（`AgentPermission` 枚举、唯一判据 `allows`、`tool_names`、`accepts_tool_names`）；`capabilities::execute` 增加 `permission` 参数并在解码载荷前调用 `ensure_permission_allows`（无档位或描述符缺项一律 `Unauthorized`）；`ManagedHost` 持有会话→档位内存表，`open_conversation` 在帧里下发 `permission` + 裁剪后的 `tools` 并回读校验，档位不同时以 `Conflict` 拒绝，`close_conversation` 删表项。②协议升级 schema v5（`protocol.rs`、`packages/agent-host/src/protocol.mjs`），`conversation.open` 新增 `permission`/`tools`，open ack 新增回读的 `tools`；`ready` 仍声明 16 项全集（握手早于任何会话，按档位裁剪发生在 `conversation.open`）。③Node Host 只校验 `tools` 是那 16 项的非空去重子集并照单注册，不复制档位表。④前端新增 `src/constants/agentPermission.ts`、`src/components/assistant/PermissionPicker.tsx`（默认 `standard`，升到「完全权限」菜单内二次确认），`agentSessionStore.setPermission` 在回答进行中拒绝换档、换档时先 `close` 再 `open` 并保留已显示记录。验证：`cargo test --all-features --lib -- --test-threads=2 agent_runtime` 70 passed、`npm run test:agent-host` 42 passed、`PermissionPicker` 7 个用例与 `agentSessionStore` 30 passed。**未做**：真实模型外发（属 A3-11）、真机桌面旅程、独立复核。

#### 联网开关移除纠偏（2026-11-01 追加）

- **用户裁决**：要与其他 Agent 一致——配置好 API 即可直接对话；「允许 Agent 联网」这道用户可见开关被判定为多余限制，要求删除。权限分级只用于控制文件操作档位（见上「会话权限档位纠偏」），不再兼作联网门槛。
- **与既有阻断的关系**：[实现契约 §6.1](../plans/v2/12-implementation-contracts.md#61-a3-02-agent-模型网关接线) 原先以「生产 capability 必须保持关闭」挡住正向外发。该条款已按本裁决改写，并把未关闭项（真实 provider 证据、DNS/TUN 结论、run 与费用预算的用户可配置默认值）整体移交 [A3-11](../plans/v2/execution/A3.md#a3-11)。**A3-11 不再是「先拿证据才准开」的前置卡，而是开了之后必须补齐的证据与预算政策。**
- **实现状态（2026-11-01）**：`settings.agent_model_network_enabled` 字段、`get/set_agent_model_network` 命令、「设置 → AI 服务 → Agent 联网」开关全部删除；`SwitchableGatewayTransport` 去掉 `enabled` 原子标记，只保留代理（`settings.agent_model_proxy`，命令 `get/set_agent_model_proxy`，`apply_model_proxy` 就地重建）；`GatewayBroker::preflight` 保留三码失败关闭，其中 `AGENT_MODEL_NETWORK_DISABLED` 语义改为「网络出口未就绪」。前端设置组改名「Agent 服务」，`Composer` 不再有「联网未开」的禁用分支。验证：`cargo test --all-features --lib -- --test-threads=2 agent_runtime` 70 passed、`AgentNetworkPanel` 7 个用例（含「不再渲染开关」断言）、`agentSessionStore` 30 passed、`tsc`/`lint` 0 问题。**未做**：真实 provider 实测、真机复验、独立复核。
- **历史留痕不删**：本节上文「收口：Agent 联网出口与 Host 可用性」里关于开关、`apply_model_network`、`TEACELL_AGENT_MODEL_NETWORK` 的记录属于当时基线的过程证据，按规则保留，不回改。

#### 当前定位与证据边界

- **当前合并基线（2026-12-31）**：工作分支 `feat/v2-agent` HEAD `0d45ae32b6fc130ea4c51b0135f08aca7b4d9866` 已随 PR #8 合入 `main`（merge `06859144faea01179c1901df4981f8db82e21f82`，2026-12-11）；PR #8 的 code-gate（frontend + 三目标 rust）与 smoke 均为 SUCCESS。
- **状态口径**：上述合并与门禁不代表 2.0 已验收或已发布；未闭合项仍以 §9.1 后续表格和需求矩阵为准。以下 2026-11-03 审查及“当前工作树”记录为历史证据，不覆盖当前基线。
- **历史审查基线（2026-11-03）**：2.0实现起点 `aeba1776061d8aa176c77274695194ba6d6a3696`；审查时分支 `feat/v2-agent`，HEAD `52c0eeff554d429e3484b5b604f9424d91023daf`。审查包含129个已跟踪改动文件与120个未跟踪文件，不仅是提交差异；审查结束788个文件内容快照零变化。
- **审查时工作树（历史）**：在 HEAD `52c0eef` 之上已有本轮两批修复（尚未提交，也不代表其它卡已改）。①A3-04/A3-09 ACK投影：`src/stores/agentSessionStore.ts`、`src/components/assistant/Composer.tsx`、`src/components/assistant/FloatingAssistant.tsx`、`src/pages/AssistantPage.tsx`、`src/stores/agentSessionStore.test.ts`、`src/pages/AssistantPage.test.tsx`，并按rustfmt修正 `src-tauri/tests/a4_operation_dispatch.rs`。②A4-02移动证据与未知效果收敛：`src-tauri/src/services/library_move.rs`、`src-tauri/src/services/agent_tools.rs`、`src-tauri/src/services/workflow_run.rs`、`src-tauri/src/services/operation_dispatch.rs`、`src-tauri/src/commands/move_cmd.rs`、`src/api/move.ts`、`src/components/dialogs/MoveDialog.tsx`、`src/components/dialogs/MoveDialog.test.tsx`，并新增 `src-tauri/tests/a4_move_safety.rs`。③A4-03恢复原子性和对账：`src-tauri/src/services/trash.rs`、`src-tauri/src/services/operations.rs`、`src-tauri/src/db/assets.rs`、`src-tauri/src/services/operation_dispatch.rs`、`src-tauri/src/commands/trash_cmd.rs`、`src/api/trash.ts`、`src/components/library/GridToolbar.tsx`、`src/components/library/GridToolbar.restore.test.tsx`，并新增 `src-tauri/tests/a4_restore_safety.rs`。④A4-04删除归属复检：`src-tauri/src/services/trash.rs`（新增`verify_ownership`，`delete_target`在写日志后、任何文件动作前逐项复检总仓根与父目录链），并新增 `src-tauri/tests/a4_purge_safety.rs`。下游卡的阻断项未因这四批修复而改变。
- **2026-11-03 审查结论（历史）**：实现范围已经延伸至A6，不能说仍只开发到A3-02，也不能说2.0已验收完成。A3部分交互、A4文件效果与恢复、A5真实审批闭环存在当前源码阻断；A6证据矩阵不替代这些问题的关闭。
- **复核性质**：独立规范轴与规格轴追踪了生产入口、服务、数据库及恢复路径。ACK投影缺陷已在 `src/stores/agentSessionStore.ts` 修正并建立回归；A4-02的移动源/目标身份与未知效果收敛已在源码落地，并用真实临时文件建立了隔离回归。A4-03的恢复原子性与对账同样已在源码落地并建立隔离回归。A4-04的删除归属复检（总仓根+父目录链）也已在源码落地并用真实临时的junction/符号链接夹具建立回归。四者都还没有独立复核与真机桌面旅程。A4-05及之后的卡仍只有源码调用链与故障窗口确认，没有新增隔离故障回归。执行者先核实并建立回归，不把审查文字当作已经修复或已完成故障验收。
- **保留范围**：A0/A1/A2及此前各卡的历史实现、测试与复核证据保留；当前受影响卡的“验收通过”不能沿用。下游已有代码全部保留，先补最早未闭合的前置和受影响验证，不回滚用户工作，也不重建另一套授权、队列或工作台。
- **授权边界**：本次请求只整理文档。后续执行仍核实负责人当前任务授权和已明确允许的分段推进范围；已有代码开发授权不自动提供真实素材、隔离凭据、收费模型、代理/TUN、提交或发布授权。

| 阶段 | 当前可确认的实现范围 | 接续判断 |
|---|---|---|
| A0 | 生命周期、网关、恢复、总仓、交互及流程原型/设计已有证据 | 原型不代替当前生产验收；设计变化时补受影响复核 |
| A1/A2 | 授权、计划/批准、队列/收据、会话、可靠导入、历史库外治理与手动工作台已有实现 | 保留基础；按本轮修复核查共享不变量及受影响手动链路 |
| A3 | Host、聊天、底栏、引导、右栏、交接和浮层大体接通；Pi当前注册16项能力 | ACK投影缺陷已修复并建立回归（见下表A3-04/A3-09行）；`imports.*`缺口已由A5-03设计复核裁决为2.0不发布（不是待补项），模型/平台子门仍未闭合，不声明整段完成 |
| A4 | 复制导出、移动、回收站、迁仓、流程存储与实例化均已有生产代码 | A4-02的源身份贯穿与未知效果收敛、A4-03的恢复原子性与按证据对账、A4-04的删除归属复检、A4-05的维护门排他性与迁仓证据核验均已修复并建立回归（见下表）；A4-06/A4-07已按新的门与核验口径复验通过并补了维护占用的可等待呈现；A4-08的依赖门控与「受理即返回+运行期精确取消」已修复并建立回归（见下表），其卡面第4条约30–50条中文评估用例仍需可运行runner（已落地一层：16 条可驱动用例，见§9.1第2条），不声明整卡完成 |
| A5 | stdio桥接、配对、能力裁剪及Node/Python SDK互操作已有实现 | A5-02的「外部计划进不了可信界面」已修复并补了经真实UI数据入口的回归（见下表）；A5-03的`imports.*`工具表冲突已由设计复核收口为「2.0不向MCP发布」并冻结进契约，导入/导出仍由本机可信界面驱动（见下表） |
| A6 | 需求证据矩阵、升级恢复、性能及打包验收设施已有建设；本轮已补 R19/R34/R35 三条产品缺口的实现与证据、清理 act 噪声与死 skip、交付 OPERATIONS.md 的常用流程/外部 MCP/平台与模型实测范围三节说明；**已取得独立复核结论（有条件通过）并修复其报出的 2 个真缺陷**（MCP 错误码误映射、入库任务条终态假「准备中」），删除 README 明令不入库的带日期审查报告；**R59 的「未被跳过的必要测试」清点与 R60 的「进度只在 PROJECT_PLAN 维护」都已从文档承诺变成机器门禁**（`collectIgnoredTests()` 要求每处 `#[ignore]` 写明环境或安全前置，当前 35 处逐条核对成立；`collectSpecificationProgressClaims()` 禁止 `plans/` 出现肯定式交付状态并强制本文档自证归属，当前 0 处宣称；两处注入反例均已证明门禁会真失败）；要求②的失效引用清理已收口（契约清单 9 处失效用例名、本文档 1 处指错用例名、TROUBLESHOOTING 1 处指向从未存在的函数）；要求①的**断言削弱审计已逐处判定**（11 处收紧为精确断言、4 处保留并写明理由，`weakened` 类 0） | 完整门禁与 smoke 已在本工作树实跑全绿（见本节「A6-04 复核轮门禁实跑结果」「独立复核后修复轮」「跳过清点轮」「进度来源门禁轮」与「断言削弱审计轮」）；R54 表述已按复核意见降级为「Windows Sandbox 干净容器实测通过」；`--strict` 口径已书面声明。**A6-04 已具备阶段关闭条件（2026-10-28 负责人采信独立复核结论）**：R59 的唯一剩余条件「独立复核结论待负责人采信」已于 2026-10-28 由负责人采信归档的第三方复核结论（`artifacts/v2-review/a6-04-independent-review.json`（未入库），有条件通过、2 个真缺陷已修）而满足（L-01 主链路闭环已于 2026-10-28 在真实安装包上六环节分别通过）；R60 的文档清理与阶段关闭最终核对已完成（含本例基线数字勘误与本裁决记录）；R21「2.0 不向 MCP/Pi 发布 `imports.*`」经负责人 2026-10-28 确认保持冻结，属被冻结的产品范围、不计为交付缺口。以下真实环境遗留如实登记、不当作已验收——M-01~M-13 与 M-14 的主要路径已在真实安装包上走查（M-05 第二页子项、M-13 多任务轮播与 hover 视觉、M-14 纯键盘全链路与断网/拔盘尚未覆盖，M-06/M-08/M-09/M-10 需 Agent 会话仍未走查）、三端候选制品与 macOS/Linux 实测未做 |

下表分两栏：**修复后门禁**是在 2026-11-03 工作树上（含A3-04/A3-09 ACK修复与A4-02/A4-03/A4-04修复）实跑的结果；**原复盘门禁**是纠偏前只读复盘的结果，用于说明起点。两者绑定不同基线，不能混用。未重跑的项明确标注，不得当作通过。

| 验证 | 修复后门禁（2026-11-03 工作树实跑） | 原复盘门禁（起点） |
|---|---|---|
| `npm run typecheck`、`npm run lint` | 分别退出0 | 分别退出0 |
| `npm run test:unit` | 退出0；124文件，1207通过、0跳过（2026-11-03 实测；历史数字见 Git） | 退出0；106文件，1016通过、2跳过 |
| `npm run test:tooling` | 退出0；72通过（2026-11-03 实测；含 build-cache 与 a6-packaging-budget 新增用例） | 退出0；54通过 |
| `npm run test:agent-host` | 退出0；42通过；与Cargo验证串行 | 退出0；40通过 |
| `npm run test:mcp-bridge`、`npm run test:mcp-interop` | 退出0；51与4通过；后者是客户端自身测试，不冒充完整GUI旅程 | 分别退出0；51与4通过（2026-11-02 实跑：mcp-bridge 51/51、mcp-interop 4/4）；后者是客户端自身测试，不冒充完整GUI旅程 |
| `cargo fmt --manifest-path src-tauri/Cargo.toml --check` | 退出0；`src-tauri/tests/a4_operation_dispatch.rs:357`与`src-tauri/src/services/library_move.rs`的格式差异均已按rustfmt修正 | 退出1；`a4_operation_dispatch.rs:357`存在格式差异 |
| `cargo clippy --manifest-path src-tauri/Cargo.toml --all-targets --all-features -- -D warnings` | 退出0；使用已验证的Windows x64 HEIF目录 | 退出0；使用已校验的HEIF目录 |
| `cargo test --manifest-path src-tauri/Cargo.toml --all-features -- --test-threads=2` | 退出0；合计1366通过、28忽略（25 个 target，2026-11-03 实测；新增 20 通过、16 忽略） | 退出0；合计1296通过、12忽略 |
| `npm run test:acceptance` / `npm run test:acceptance -- --strict` | 2026-11-03 实测（批次 3b 范围裁决后）：非严格与严格均退出0；2.0 共57项全部 covered；2.5 共2项 deferred（R21 已归入 2.5 的 B2-03，另有既有 2.5 项）；engineering 共2项 gap（R59/R60，流程/门禁约束）。R21 的 2.0 冻结结论不变，重启路径见 [B2-03](../plans/v2/execution/B.md#b2-03) | 非严格退出0，严格退出1；2.0共59项，57 covered、2 gap（R59/R60）；矩阵人工证据关联27项pending、1项executed，不按关联数计算真机完成率 |
| `npm run test:evals` | 退出0；42条E用例都有覆盖行，引用的Rust用例全部存在（新加，见§9.1第2条） | 未执行（当时无此门禁） |
| 隔离Vite生产构建 | 未重跑 | 退出0；输出至系统临时目录；主JS 889.55 kB，有chunk体积提示，不等同于NSIS构建或安装验收 |
| `git diff --check` / Markdown本地目标路径核验 | `git diff --check`通过 | 通过 / 未发现缺失；不代表外网链接或全部锚点已验证 |
| 完整smoke、当前制品重建/安装、真实模型外发、真实素材UAT、macOS/Linux真机、当前远端CI | 均未执行或未查询 | 同左；此前记录仅支持其对应历史基线与实测范围 |

**2026-11-02 本次工作树复核补充（A6-04 事实校准）**：`npm run test:unit` 实测 **116 文件/1162 通过/0 跳过，退出 0**（上表 112/1117 为旧值）；`npm run test:tooling` 实测 **68 通过，退出 0**（旧值 54）；`cargo test --all-features -- --test-threads=2` 在本机因 **Windows 无法创建 junction**（`src-tauri/tests/a4_purge_safety.rs:97` 报 `junction 创建失败（…→…）；本用例不允许静默跳过`，底层 `Access is denied`）导致 `dispatcher_entry_shares_the_same_ownership_rules`、`expiry_purge_refuses_a_parent_link_that_points_outside_the_library`、`manual_empty_refuses_a_parent_link_that_points_outside_the_library` 3 项 FAILED，其余 target 全绿——**与阶段 0 基线记录的 Windows junction 权限环境限制完全一致，属环境限制、非代码回归**；该 3 项需在允许创建 junction 的 Windows 会话（管理员/开发者模式）复跑。A4-08 定向复核另实跑：`services::workflow_run` 10/10、`services::operations` 9/9、`services::trash` 3/3 全通过。另已用 `cmd /c mklink /J` 直接验证：普通路径与 `\\?\` verbatim 路径创建 junction **均返回 `Access is denied`**，确证是**当前环境无法创建 reparse point（junction/符号链接）**，非测试/产品代码缺陷；该 3 项仅能在允许创建 reparse point 的 Windows 会话复跑取证。另：`npm run test:acceptance`（非严格）此前有 18 处证据不一致（16 处为 A4-08 离线 runner 的 `#[ignore]` 理由未写明「环境/安全前置」，2 处为 TitleBar 证据期望短语与 PRD 第 8 节/实际行为不符），本轮已逐一修正——16 条 ignore 理由补「需要独立进程/环境前置」表述，TitleBar 证据短语按 PRD 第 8 节（左上角工作状态区 + 设置入口，无品牌标志）对齐 `tests/acceptance/requirements.json` 与 `src/components/layout/TitleBar.test.tsx` 注释；现非严格 0 不一致；本轮进一步把 R61（Agent 权限档位只收窄不放宽 + A3-11 外发拒绝项负向测试 + run 预算）的自动化证据补齐：A3-10 的 `tier_tool_sets_are_exact`、`tiers_are_strictly_monotonic_subsets`、`full_tier_cannot_widen_the_host_surface`、`read_tier_rejects_writes_and_keeps_queries`、`standard_excludes_only_move_and_trash` 与 A3-11 的 `redirect_and_cancel_are_terminal_and_drop_buffered_request_data`、`validate_agent_proxy_url_rejects_credentials_path_query_fragment_and_socks`、`endpoint_appends_route_path_to_the_user_base_url_verbatim`、`disabled_production_transport_rejects_before_reading_credentials`、`lease_issue_fails_closed_for_disabled_and_unlisted_connection_protocols`、三个 `preflight_reports_*`、`run_budget_only_consumes_eight_attempts_before_its_fixed_deadline` 共 17 条定向测试均实跑通过（`cargo test --lib --all-features services::agent_runtime` = 76 passed/0 failed/20 ignored），故 `tests/acceptance/requirements.json` 的 R61 由 gap 改为 covered（note 明确其自动化证据，同时注明 A3-11 卡自身真实 provider 出网实测待用户授权、不计为通过）；严格模式未覆盖降至 3 条（R21 deferred + R59/R60 gap，均属 A5-03 冻结范围或 A6-04 独立复核采信）。另：A3-11 ③ 真实 provider 出网实测于 2026-11-02 用本机回环网关（http://127.0.0.1:3425，opencode-zen-free/mimo-v2.6-flash-free，本地 dummy key，无真实凭据/无外网/无费用）实跑 4 项 `real_provider` `--ignored`（egress 流式 / 结构化错误 / 飞行中取消 / 本地限流门）全部通过（耗时 83.7s，证据 `artifacts/agent-runtime/a3-11-real-egress/real-egress-result.json`（未入库））；A3-11 ② 独立复核仍待第三方采信，故 A3-11 卡不声明整卡通过。另：A5 真实客户端互操作于 2026-11-02 在本工作树复跑——`npm run test:mcp-bridge` 51/51、`npm run test:mcp-interop` 4/4（Node SDK 1.32.1 + Python `mcp` 客户端脚本级）、`cargo test --test mcp_interop -- --test-threads=1` 12/12（82.23s，真子进程 客户端→stdio→`packages/mcp-bridge`→命名管道→本进程 `McpBridge`→`dispatch_capability` 全链路无 mock，含 `two_independent_clients_agree_on_protocol_and_tool_table`、`node_client_prepares_then_only_writes_after_the_gui_approves`、`python_client_prepares_and_gui_rejection_keeps_the_library_untouched`）；A5-02/A5-03 结论仍以既有设计冻结为准，此仅刷新真实客户端证据。另：A6 性能与打包预算于 2026-11-02 在本工作树复跑——`cargo test --all-features --test a6_agent_performance -- --test-threads=1` 4/4（16.55s，bulk_import_keeps_library_responsive / concurrent_reads_have_bounded_tail_latency / conversation_switching_scales_to_many_conversations / task_queue_claiming_stays_cheap_with_a_long_backlog）；`node scripts/a6-packaging-budget.mjs check` 8/8（nsis-delta 39.13 MiB/128.23%、agent-unpacked 214.42 MiB、host-idle 130.45 MiB、host-single-stream 192.21 MiB、gateway-delta 8.98 MiB、READY 1046 ms、exit 24 ms）。另：当前制品重建（2026-11-02）——`node scripts/desktop.mjs build` 成功（Rust release 编译 3m16s + MSI/NSIS 打包，`BUILD_EXIT=0`），产出 `build-cache/target/x86_64-pc-windows-msvc/release/bundle/nsis/TeaCell AI Media Manager_1.0.2_x64-setup.exe`（68.70 MiB）、`.../bundle/msi/*.msi`（en-US/zh-CN 各约 107 MiB）、应用 `.../release/teacell_ai_media_manager.exe`（41.98 MiB），并刷新 `artifacts/agent-host-build/last-successful-desktop-build.json`（未入库）（overlay `tauri-overlay-e2c957a57fe0ee82.json`）。此补齐验证表「当前制品重建安装」的**构建阶段**证据；实际安装与真机 UAT 仍待环境授权。另：A4/A6 文件安全与迁移集成套件于 2026-11-02 本工作树复跑——`cargo test --all-features --test a4_move_safety --test a4_restore_safety --test a4_operation_dispatch --test a6_upgrade_restore --test a6_manual_import_without_ai -- --test-threads=1` 共 26 项全绿（a4_move_safety 6、a4_restore_safety 7、a4_operation_dispatch 4、a6_upgrade_restore 8、a6_manual_import_without_ai 1）；`a4_purge_safety` 仍因 Windows 无法创建 junction 3 项环境性失败（见前条，非回归）。另：安全/服务/架构集成套件于 2026-11-02 复跑亦全绿——`cargo test --all-features --test ai_adversarial_sim --test services_integration --test architecture_contract -- --test-threads=1` 共 30 项 0 失败（ai_adversarial_sim 14、architecture_contract 5、services_integration 11）。

**2026-11-02 网关请求校验改造（修复多轮对话 REQUEST_INVALID；用户裁决 B）。** 真实 App dev 模式下只发「你好」第二轮即报「运行异常 这次请求的格式不被 AI 服务接受」，根因已实证为**多轮专属**：Pi 1.0.4 OpenAI codec 把历史 assistant 的 thinking 块回放成 assistant 消息字段 `reasoning_details`（`packages/agent-host/node_modules/@earendil-works/pi-ai/dist/api/openai-completions.js:1044-1046`），而旧 `gateway.rs` `validate_openai_assistant` 的 `require_fields` 仅允许 `[role,content,tool_calls,reasoning_content]`，多出的键被判 `REQUEST_INVALID`；单轮请求体经临时探针验证完全合规，真实会话 jsonl（`.../agent-runtime/sessions/2026-11-02T01-40-34-036Z_conversation_74b2613495354996bb26f38cdb9edf2e.jsonl`）亦显示首轮成功、后续 rounds `content=[]`/`usage=0` 全失败。按用户裁决（对话与联网不受限、只有本机文件操作需人工确认）将网关由「正向 allowlist」改为**黑名单 + 透传、content 仍纯文本**（详见 [实现契约 §6.1](../plans/v2/12-implementation-contracts.md#61-a3-02-agent-模型网关接线)）：`validate_openai`/`validate_anthropic` 去顶层 allowlist，新增 `BLACKLIST_KEYS`+键名归一化+`reject_blacklisted_keys`+`reject_cost_or_legacy`；`validate_declared_tools` 允许空 `tools:[]`、参数改任意 JSON 对象≤32KiB 透传；assistant 放行有界的 `reasoning_details`/`reasoning_content`，anthropic 消息放行 `thinking`/`redacted_thinking`；`validate_openai_tool_result` 的 name 放宽为有界标识符。**验证（当前工作树，2026-11-02）**：`cargo fmt --check` 0；`cargo clippy --all-targets --all-features -- -D warnings` 0；`cargo test --lib --all-features` = 998 passed / 0 failed / 20 ignored（`services::agent_runtime` 子集 77 passed）；`cargo test --lib services::agent_runtime::gateway` = 42 passed / 0 failed / 4 ignored（含新增 `forwards_reasoning_metadata_and_generation_params_but_rejects_dangerous_keys`），确认新语义通过、既有安全边界（文本-only、model/stream、token 上限、危险键、跨档工具名）仍拒；前端 `npm run typecheck` 0、`npm run lint` 0、`npm run test:unit` 1162 passed、`npm run test:tooling` 68 passed；`node scripts/acceptance-evidence.mjs check` 非严格 0（plans/ 下 0 处交付状态宣称）。**真实回环 e2e（provider 侧）**：对 `http://127.0.0.1:3425/v1/chat/completions`（model `opencode-zen-free/mimo-v2.6-flash-free`）发送与旧失败会话同形的第二轮请求（messages 含 assistant 历史 + `reasoning_details:[{"type":"reasoning.text",...}]`），返回 **HTTP 200 SSE** 且 `reasoning_content` 正常流式输出——证明上游接受该 assistant 历史形状、失败不会再转移到上游；配合 validator 单测（接受该形状）即覆盖原 REQUEST_INVALID 两端。**剩余风险**：`--ignored` 的 `real_provider` 4 项本轮 3/4 通过，其中 `real_provider_error_is_structured_and_keeps_secrets_off_stdio` 因回环 provider 现对未知模型返回「HTTP 200 + SSE 内 error 对象」而非 HTTP 4xx（已用 bogus 模型 curl 复现：`HTTP_STATUS=200`、body 含 `Model ... is not available`），属上游/环境行为漂移，与本改造无关（改造前后转发的字节完全相同、`require_model_stream` 未变），默认门禁不跑 `#[ignore]`。A3-11 ② 独立复核、严格验收 R21/R59/R60 仍待外部/独立采信。App 侧两轮真机复测需在运行的 dev 实例中确认（`tauri dev` 下 Rust 改动会自动重建）。

**2026-11-02 AI 对话页深度优化（P0+P1+Skill，方案B；用户裁决 D1 同排 P0+P1、D3 输出自适应、D4+D5 开压缩+历史只读投影、D7 技能含可执行+沉淀、D8+D10 方案B+Markdown 禁 raw HTML）。** 依据 `artifacts/assistant-redesign/00-PROPOSAL.md`（未入库）（四份分域设计 `ux-render.md`/`runtime-context.md`/`skill-library.md`/`arch-eval.md` 汇总），三条工作流并行落地：
- **WF-1 前端体验 P0（ux-render）**：Markdown 完整渲染（新建 `src/components/markdown/*`，依赖 react-markdown@10.1.0 + remark-gfm/remark-math + rehype-katex + katex + shiki@4.6.0 + mermaid@12.2.0，全部动态 import；**禁 rehype-raw**，`innerHTML` 仅用于 shiki 已转义 HTML 与 mermaid 生成的 SVG）；>50 条虚拟列表与贴底跟随；权限/模型浮层统一 `PickerPopover` 同向 auto-flip（修原 `PermissionPicker` bottom-full 向上 vs `ModelCombobox` top-full 向下）；截断三态（完成/已停止/中断可继续/失败可重试）；会话搜索 200ms 防抖；6/7 路由懒加载 + vendor 分包（首屏 index gzip≈172KB；shiki 9.67MB、mermaid 5.26MB 懒加载）。
- **WF-2 运行时长对话 P1（runtime-ctx）**：`gateway.rs` `MAX_OUTPUT_TOKENS` 2048→**8192** 上限 + 默认自适应 4096（`normalized_output_budget`），`validate_token_limit` 1..=8192；`packages/agent-host/src/sdk-session.mjs` lease 携带 contextWindow/maxOutputTokens/reasoning/thinkingLevel 并开 Pi 内置 compaction（reserve/keepRecent 8192）；`protocol.mjs`/`protocol.rs` 同步升 `SCHEMA_VERSION=6`（settled 增 stopReason/rawStopReason/usage；新增 `conversation.history` 只读投影，Pi JSONL 为唯一事实源、不落库不伪造收据）；思考档位经 `session.setThinkingLevel` 端到端；新增幂等迁移 `migrate_agent_model_budget_columns`（`src-tauri/src/db/migrations.rs`，ADD `context_window`/`max_output_tokens`/`reasoning_supported` 默认 32768/4096/0，不推进 user_version、存量自愈）。
- **WF-3 Skill 库（skill-lib）**：`src/data/skills/*` 17 条技能（10 知识型 + 7 可执行，全过 skill/v1 校验；L1 索引≤4096B、body≤4096B、禁止字段扫描 planId/receipt/approved/credentials/script/api_key/password/sudo、执行步仅 7 个 submit 白名单能力）；`src/components/skills/*`（库面板/详情/蒸馏五阶段向导）；Composer「插入技能」胶囊注入正文、AssistantSidePanel 增「技能库」tab、AssistantPage 头部入口。仅注入/编译不生成收据，P0 仍 16 工具。
**验证（当前工作树，2026-11-02）**：`npm run typecheck`=0；`npm run lint`=0；`npm run test:unit`=**120 文件 / 1187 通过 / 0 失败，退出 0**（修并行超时：`vitest.config.ts` test 段 `testTimeout/hookTimeout=20000`、`src/test/setup.ts` `asyncUtilTimeout=5000`；原唯一失败 `src/App.test.tsx > 跳过引导后手动入口照常可用` 因路由改 React.lazy 后并行加载 chunk 争用超默认 5000ms）；`npm run test:tooling`=68 通过 0；`npm run build`(tsc --noEmit && vite build)=0（4802 模块，44.7s）；`cargo fmt --check`=0；`cargo clippy --all-targets --all-features -- -D warnings`=0；`cargo test --lib --all-features -- --test-threads=2`=**999 passed / 0 failed / 20 ignored（170s）**（含 Lead 补的迁移测试 `agent_model_budget_columns_are_idempotent_and_default_conservatively`）；`npm run test:agent-host`=0。**真实回环两轮 e2e**：因「两轮全链路需 Tauri Rust 层铸 lease、单进程无法起 Host」，采用分层证据——`gateway.rs:4068` 多轮 `reasoning_details` 回放单测接受 + provider `curl` 200 SSE + `host.test.mjs` `conversation.history` 回读本轮用户文本 + 最终工作树 `real_provider` 实测 **3/4 通过**（`real_provider_egress_streams_and_keeps_endpoint_and_key_off_stdio`、`real_provider_requests_are_gated_by_our_own_rate_limit`、`real_provider_stream_can_be_cancelled_mid_flight` 全绿；唯一红项 `real_provider_error_is_structured_and_keeps_secrets_off_stdio` 系回环 provider 对 bogus 模型改回 HTTP 200+SSE 的上游环境漂移、与本改造无关），覆盖原「你好」多轮 REQUEST_INVALID 回归；完整 Tauri 两轮桌面 e2e 未跑（如需另立卡）。**已知取舍/未完成**：AssistantPage 保持静态导入（App R06 同步测试）；Composer 保留原生 select 透明覆盖（测试依赖），后续可换自定义浮层；会话历史分页/会话列表虚拟化、归档/工作区分组、P2–P3（SQLite 会话索引/工作区/长期记忆/多模型思考档 UI/技能全量接线细节）尚未做。架构结论：方案B（Pi 只做循环内核、网络/权限/审批/本机文件/工具/审计在 Rust、源码级吸收不装 Pi 插件）经三智能体评审确定。

**2026-11-03 AI 对话页体验修复（P0：打开卡顿 + 三胶囊/`/` 面板；用户反馈 m03844）。** 真机日志实锤「打开卡死十几秒」真因——不是冷启动慢，而是 Host 启动链两处缺陷：①`src-tauri/src/services/agent_runtime/mod.rs` 启动时若残留 `host.lock` 未预判进程存活，子进程干净退出（stdout EOF）被 `spawn_stdout_reader` 的 `Ok(0)` 判为 `Ok`，跳过错误收尾分支，`host.request("host.hello")` 的 `pending` 表不被 drain，硬等 `READY_TIMEOUT=15s` 才切 `retry_recover_stranded`（真机日志 `elapsed_ms=15008`；实测二次 spawn 到 ready 仅 1043ms）。**修复（mod.rs 4 处）**：`Ok(0)` 在 ready 前改视为 `Err("host_exited_before_ready")` 以触发错误收尾并解开 pending、新增纯函数 `eof_before_ready_is_failure` 与单测 `eof_before_ready_is_treated_as_failure`、`start()` 重试门去掉脆弱的 `contains("BOOTSTRAP_FAILED")` 字符串判据改用 `launched.is_err()`。**前端启动体验**（`src/pages/AssistantPage.tsx`/`src/stores/conversationStore.ts`/`src/components/assistant/AssistantSkeleton.tsx`）：`ensureHost` 改非阻塞（骨架先行，含 cancelled 防泄漏）、空态四态（启动骨架/中断恢复/错误重试/默认新建，保留原文案「选择左侧对话，或新建一个对话开始。」）、「最近恢复」`select∥openConversation` 并发（restoredRef 只试一次保 A3-04/R10）、`refresh()` 共享 in-flight Promise 去重；新增 `src/pages/AssistantPage.startup.test.tsx` 5 用例。**选择器与 `/` 面板**（新建 `src/components/common/PickerTrigger.tsx`/`PickerMenuRow.tsx`、`src/components/assistant/SkillPicker.tsx`/`ServicePicker.tsx`/`CommandPalette.tsx`/`skills/commands.ts`；改写 `PickerPopover.tsx`/`PermissionPicker.tsx`/`Composer.tsx`/`src/utils/shortcuts.ts`/`src/styles/index.css`）：三胶囊统一向下 ▾、浮层优先向上并按上方空间夹 maxHeight，替换原 `opacity-0` 原生 `<select>`（权限 `ChevronUp`→向下）、新增行首 `/` 命令面板（子序列/前缀过滤防 `/home` `/etc` 误触、IME composing 守卫、键盘导航/Esc 还焦），ServicePicker 保留 A3-06 外发披露与 R33/R34；迁移 `Composer.inject.test.tsx`(8 处)/`Composer.skill.test.tsx`/`AssistantPage.test.tsx`(507-508/564-566)。**验证（当前工作树，2026-11-03）**：`cargo fmt --check`=0；`cargo clippy --all-targets --all-features -- -D warnings`=0；`cargo test --all-features -- --test-threads=2` 退出 0（`services::agent_runtime` 78 通过，含新单测）；`npm run test:agent-host`=42 通过 0；`npm run typecheck`=0；`npm run lint`=0；`npm run test:unit`=**124 文件 / 1204 通过 / 0 失败，退出 0**；`npm run test:tooling`=68 通过 0；`npm run build`=0（`dist/assets/index` 578.48kB/gzip 174.78；`vendor-markdown` 201.57kB；katex/mermaid/shiki 均懒加载分包）。**已知取舍/未完成**：真机 ≥10 样本分层验证（≥5 正常 + ≥5 残留锁、断言无 `elapsed_ms≈15008`、恢复 ≤3s）需用户在真机重跑取证；P1（会话列表分页/虚拟化、`conversation.history` 投影接线、归档/工作区分组）未做；`hydrate` 2+N 串行 `getOperation` 未改；完整 Tauri 两轮桌面 e2e 未跑。详见 `artifacts/assistant-redesign/02-FIX-REPORT.md`（未入库） 与 `03-FIX-PLAN.md`。

**2026-11-03 AI 对话页体验修复（WP3 增量：`/` 面板浮层定位 + 去技能胶囊 + 极限秒开；用户反馈 m04230）。** ①**`/` 命令面板浮层跑到窗口顶部**：根因 `src/components/assistant/Composer.tsx` 把 `<textarea>` 与 `<CommandPalette>` 放在 `.composer-card` 内，而 `.composer-card` 非 `position:relative`，`PickerPopover` 的 `position:absolute` 包含块回退到全高祖先、`bottom:100%` 被顶到窗口顶部；修复：把 textarea+CommandPalette 包进 `div.relative`（`ref={inputAreaRef}`），面板紧贴输入框上方、按空间夹 maxHeight、四边不溢出。②**去「插入技能」胶囊**：`/` 召唤已覆盖，删除 `src/components/assistant/SkillPicker.tsx` 及引用、删仅它用的 `applySkill`，保留已选技能 chip 与 `/` 注入（`injectionText` 语义不变），输入框 placeholder 改为「…（输入 / 召唤技能）」。③**极限秒开**：根因 `vite/preload-helper` 被并入 `vendor-mermaid` → 入口 static import 整块 mermaid，首屏 `modulepreload` 误预取 **5.26MB(gzip 1.48MB)**；修复 `vite.config.ts` 让 `vite/preload-helper` 独立成 `vendor-preload` 并拆 `vendor-react`；首屏预取 JS gzip **1719.8KB→237.5KB（−86.2%）**，`dist/assets/index-*.js` **576.43KB/gzip174→390.66KB/gzip116.08**，`dist/index.html` modulepreload 仅 `vendor-react/vendor-preload/vendor-markdown`（无 mermaid/katex/shiki）；另 `src/App.tsx` 空闲后台预热 Agent Host（1.2s+`requestIdleCallback`、幂等去重、失败静默、test 环境跳过、不弹横幅）、`src/utils/startupMarks.ts` 扩细粒度埋点（skeleton/host/list/can_input）。④**互审（reviewer-arch pass-with-changes）后修复**：B1 命令面板缺外部点击关闭→加 `document pointerdown` 捕获（命中输入区/面板外即收起）；B2 发送成功后未清技能态→成功分支清 `selectedSkill`/`appliedSkillText`；S1 `PickerPopover` 向下回落也按 `spaceBelow` 夹高；S2 `assistant_list_ready` 埋点改为需先观测到真实加载。**验证（当前工作树，2026-11-03）**：`npm run typecheck`=0；`npm run lint`=0；受影响 22 测试文件 141 项定向全绿、全量 `test:unit`=124 文件 1204 通过；`npm run test:tooling`=68 通过；`cargo fmt --check`=0；`cargo clippy --all-targets --all-features -- -D warnings`=0；`cargo test --lib --all-features -- --test-threads=2`=**1000 passed/0 failed/20 ignored（149.7s）**；`npm run test:agent-host`=42 通过 0；`npm run build`=0（18.43s，产物见上）。**已知遗留**：AssistantPage 保持静态导入（R06 约束，未改 lazy）；`vendor-markdown`≈60KB 仍首屏（P1 可对 `MarkdownRenderer` 做 `React.lazy`）；nav→骨架/host-ready 真机毫秒需按 `artifacts/assistant-redesign/wp3-startup.md §2.2`（未入库） 用 `VITE_STARTUP_MARKS=1 npm run tauri dev` 采集留档。

**2026-11-03 AI 对话页体验修复（补充：`/` 命令面板只保留技能；用户反馈 m04398）。** 用户指出 `/` 面板不应混入权限/模型/动作项。改造：`src/components/assistant/skills/commands.ts` 的 `PaletteItemKind` 收敛为 `"skill"`；`Composer.tsx` 的 `paletteAll` 只由 `BUILTIN_SKILLS` 生成（deps `[]`）、`pickPaletteItem` 只保留技能分支、移除 `AGENT_PERMISSION_OPTIONS` 导入（权限/模型胶囊 `PermissionPicker`/`ServicePicker` 与 `changePermission`/`switchService` 未动）；`CommandPalette.tsx` 图标统一 `BookOpen`、删除 permission/service/action 分支。测试：`skills/commands.test.ts` 与 `Composer.palette.test.tsx` 改为技能项，并新增「面板不含『权限：』『切换模型：』前缀项、每行均为『插入技能：』且数量===技能目录」回归断言。验证：`npm run typecheck`=0、`npm run lint`=0、`npm run test:unit`=124 文件 1207 通过；智能体互审 reviewer-arch=pass（无阻塞，S1/S2 已采纳）。

**2026-11-03 白屏排查（WebView2 0x8007139F，非代码缺陷；用户反馈 m04521）。** 用户真机 `tauri dev` 主区整块白屏、日志 `tauri_runtime_wry: WebView2 error … HRESULT(0x8007139F)`。经 minidump 实证：**第三方 OSD 软件 RivaTuner Statistics Server（RTSS / MSI Afterburner）** 向 WebView2 渲染子进程 `msedgewebview2.exe`（156.0.4314.58）注入 `RTSSHooks64.dll`，在渲染进程内访问违例 `0xC0000005 @ RTSSHooks64.dll+0x1490af`，渲染子进程崩溃；wry 对已失效 webview 报 `0x8007139F`（次生 ERROR_INVALID_STATE）→ 只剩空白 surface → 白屏。证据：`%LOCALAPPDATA%\com.bagertea.aimdeias\EBWebView\Crashpad\reports\` 两份转储（2026-10-28、2026-11-03）异常码/地址/模块/偏移完全一致；现场 RTSS 7.3.5.28314+RTSSHooksLoader64 在运行。已排除多实例共享 EBWebView（本应用仅一份、无残留；13 个 msedgewebview2 属 GameViewer/magpie）、JS window.close(#13331)、创建期失败(#11969)、host.lock 冷启动（崩溃前已 ready）、decorations 拖拽、以及 02:06/02:34 的 SkillPicker/AGENT_PERMISSION_OPTIONS（HMR 瞬时态）。**结论：非产品代码缺陷，dev 与打包版同源**；即时修复为退出/排除 RTSS。已处置：`docs/TROUBLESHOOTING.md §8.7` 加排查条目；诊断全文 `artifacts/assistant-redesign/05-webview-diag.md`（未入库）、计划 `05-WHITESCREEN-FIX.md`。不改窗口/进程模型（`src-tauri/tests/architecture_contract.rs:320-399` 守护）、`TitleBar.tsx`、Host 冷启动。可选 P2（未做，需单独立项验证）：webview 崩溃看门狗 / 根级 `RootErrorBoundary`。复验判据：关 RTSS 后 `app.log` 无 `0x8007139F`、`reports\` 无新增 `.dmp`、主区正常。**实测复验（2026-11-03，Lead 执行）**：`Stop-Process RTSS,RTSSHooksLoader64` 后 `npm run desktop:dev` 新会话（03:00:29 起）host ready 910ms、`teacell_ai_media_manager.exe` 正常运行、前端持续 invoke（webview 存活无白屏）、`app.log` 新增段无 `0x8007139F`、`reports\` 仍 2 个 dmp 无新增 → 白屏修复闭环。附带观察（非白屏）：启动自动恢复期间 `agent_host_open_conversation RUN_BUSY`/`summary_selection REFERENCE_EXPIRED` 短暂报错约 10s 后自停（前端存活，可另立卡）。

#### 接续顺序与修复包

**执行顺序**：核实授权/工作树/前置与原契约 → 补A3-04/A3-09的ACK回归和修复（已完成，见下表） → A4-02移动源身份与未知效果收敛（已完成，见下表） → A4-03恢复原子性与对账（已完成，见下表） → A4-04删除归属复检（已完成，见下表） → A4-05维护门排他性与迁仓证据核验（已完成，见下表） → 复验A4-06/A4-07（已完成，见下表） → A4-08依赖门控与受理即返回（已完成，见下表；其卡面第4条评估用例仍需可运行runner） → A3-03后端正确性（已完成，见下表；工具注册与授权交接按用户裁决并到A5-03） → A5-02待审计划入口（已完成，见下表） → A5-03设计复核（已完成，见下表；结论为2.0不向MCP发布`imports.*`，导入/导出仍由本机界面驱动） → A6-01/02/03/04。发现更早的未闭合依赖时先补该依赖；已明确允许的可控模型分段开发按原授权执行，不把待补真实环境债务改写成验收通过。

A4-08 已修复（个人常用流程每次实例化为新计划并走统一审批）：两处阻断的共同根因是**执行层不看真实结果、命令层不给稳定句柄**。①依赖侧：`run_steps` 原先既不读 `depends_on`，也不看步骤结果，四个 `run_*_step` 一律 `Ok(())`，于是「导出逐项失败」与「导出全部成功」在下游看来没有区别。现改为每步执行后用 `step_verdict` 从数据库的 item 状态反推真实结论，依赖未满足时**整步跳过而不是按子集继续**（按子集继续会静默收窄用户在计划里批准过的范围，比跳过更危险），并把未开始的 item 结为 `cancelled`/`DEPENDENCY_UNMET` 留收据——不新增 `skipped` 这个 item 状态，是因为 `operation_items.state` 的 CHECK 不允许，而留在 `pending` 会被 `refresh_progress` 算进 `total` 却不计完成，摘要就会出现「应做 N 项」的错觉。前置是 `requires_separate_action` 时**不阻断**：流程从不执行这类步骤，把它当未完成会让「先导入再导出」永久跑不起来，那是另一个缺口（见 A3-03 行），不在本卡扩大范围。②句柄侧：`run_workflow_instance` 原先 `spawn_blocking(...).await` 把整次执行阻塞在命令里，前端在返回前拿不到 `operationId`，「运行期取消」在物理上不可能。现改为受理即返回稳定句柄、前端轮询，并把幂等键改为由 plan 派生——**关键是先查 `operations_for_plan` 再决定是否 `approve_plan`**：计划一旦被消费 `review_status` 就是 `consumed`，再批准只会得到 `PlanChanged`，这正是「同计划重试产生孤儿任务或假报错」的来源，仅把幂等键改成派生并不够。`run_export_step` 的本地取消标志照 `operation_dispatch::run_export` 的范式在 `on_item` 里轮询数据库置位，不再是死代码；move/restore 的 `cancelled` 本就是进程内补充，DB 侧取消由它们各自的 `cancel_requested` 轮询承接，无需重复造一套。既有 dispatcher 已支持 workflows，本次未新建队列。

A4-06/A4-07 复验已完成（迁仓向导与旧库外记录治理属A4-06，个人常用流程版本管理属A4-07）：按新的维护门契约（`enter` 返回 `AppResult`，重复请求必须失败而不是抢占）与新的核验口径（冻结摘要、marker只能在migrate时写下）重走了向导的预检/失败/unknown/离线分支。本轮补齐的唯一实质缺口是**向导没有把「另一个任务正在维护」呈现成可等待的冲突**：补之前后端拒绝后只落到一条通用 `error`，用户会以为是自己选错了目标目录。现改为以真实维护态为准分派——`libraryMaintenanceStatus().active` 为真时清掉红色报错，改展示独立区块「另一个任务正在维护总仓＋持有者理由＋重新检查维护状态」，并同时禁用「检查」「开始」两个必然被拒的按钮；维护结束后原地重新检查即可恢复，不必关窗重开。A4-07 的版本/参数/能力校验与「旧库外原件不删」经复验成立，未发现新缺口。格式差异同受影响测试修正，不让门禁绿色靠删测试换来。高危文件操作尚未补齐前，不对真实用户库试跑迁仓、永久清空或依赖式整理流程。

A5-02 待审计划入口已完成（「对外发布查询与准备计划工具，由茶馆确认写入」）。这一卡的旧记录说「能力已落地」，但落地的是**后端与提交链路**，审核侧仍缺一个不依赖会话的入口：`src/api/plans.ts::listPendingPlans`在`src/`下没有任何生产消费者，而外部客户端准备的计划在结构上挂不进任何会话（`conversations.rs::ensure_plan_linkable`对`origin_kind=="mcp"`一律`Unauthorized`），于是助手页与浮层的`linkedPlans[activeRef]`永远不含外部计划——「来源不混淆」被实现成了「来源不可见」。本轮补的是入口，不是权限：后端`plans::pending_plans`本来就按库世代+未过期+`pending`筛选、不按来源过滤，GUI caller能列出全部来源。新增应用层单例面板`PendingPlansPanel`（照`WorkflowPanel`范式挂在`App`外壳，不复用绑会话 store 的`PlanCard`，改调`@/api/plans`真实函数），入口放在助手页头部与MCP设置面板，底栏导航不动（新增底栏项要连带改`SHORTCUT_CATALOG`、默认设置和设置页，属于改导航语义而非补入口）。两条关键判据：①**每次动作后一律回读真实列表**，不在本地推断「已批准、已移除」，因为失败可能只是过期或已被别处处理；②**`reviewKind==="permanent_trash"`在通用面板只读**——清空回收站有专属确认交互（`trash_cmd::empty_trash`自己`prepare→approve→submit`全程GUI自批，前端入口在删除对话框），通用面板给按钮等于绕过专属确认。测试按§9.1「必须经过实际UI数据入口」的要求，另写一套只mock`invoke`、`@/api/plans`走真实实现的命令边界用例，断言命令名与载荷键恰为`{planRef, reviewRef}`——多一个`approved`/`principal`就会既被后端按`INVALID_INPUT`拒绝、又让「客户端不能自报批准」这条不变量失去证据。仍未闭合的是`imports.*`不发布的工具表冲突与来源目录句柄交接，已由A5-03设计复核收口（结论：2.0不发布，理由见[mcp-bridge v1 §4.1.1](contracts/mcp-bridge-v1.md#411-为什么-20-不发布-imports设计结论不是待办)），本轮**没有**扩大MCP可发布集合。

以下是原任务卡内的纠偏包，**不新增A卡、不改变原卡依赖或缩减验收**。完整不变量仍以[实现契约](../plans/v2/12-implementation-contracts.md)、[授权契约](contracts/authorization-v1.md)、[Host协议](contracts/agent-host-protocol-v1.md)及对应架构为准；本表只列当前问题与关闭证据。

| 所属卡 / 当前状态 | 当前问题与源码入口 | 最小关闭证据 |
|---|---|---|
| [A3-04](../plans/v2/execution/A3.md#a3-04)、[A3-09](../plans/v2/execution/A3.md#a3-09) / 代码已修，待独立复核与真机复验 | 原缺陷：`src/stores/agentSessionStore.ts::send`以ready/idle和空活动run误判提前结束，accepted及outcomeUnknown在无帧时均保留ready/null，`stop`不发取消。现改为按“本run自己的终态证据”判定：新增可选`finishedRuns`记录settled/error落地的协议终态，并复用本run助手消息的complete/aborted/failed；accepted→`streaming`、outcomeUnknown→`unknown`，两者都写入`activeRunId`。`src/components/assistant/Composer.tsx`新增可选`stoppable`，完整助手页与浮层都传`streaming||unknown`，未知态给出精确取消入口并禁止重放发送 | 已覆盖ACK先到、delta先到、settled先到且无delta、ACK未知、旧Host/旧run迟到、别的run仍活动不抢占；未知发送保留精确run且可取消、`sendAgentMessage`只调1次（不重放）；完整助手与浮层共用修复，`operations`不变（业务operation不被“停止回答”取消）。定向`agentSessionStore.test.ts`18通过、`AssistantPage.test.tsx`13通过；全量门禁见上表。**未做**：独立复核、真机桌面旅程、真实Host断线场景 |
| [A4-02](../plans/v2/execution/A4.md#a4-02) / 代码已修，待独立复核与真机复验 | 原缺陷：`src-tauri/src/services/library_move.rs`的源身份在执行时才采集、未贯穿批准快照；`finish_moved_entry`未与journal证据核对目标；`src-tauri/src/commands/move_cmd.rs`与`src-tauri/src/services/operation_dispatch.rs`把未知效果压成普通失败。现改为：`MovePlanItem`新增`source_identity`，`plan_items`在计划阶段打开源文件并冻结身份（`src-tauri/src/services/agent_tools.rs`的`MoveTargetSnapshot`加`#[serde(default)] source_identity`，旧快照仍可解析、不整体判PlanChanged）；`execute`执行前复验并区分`SOURCE_MISSING`/`SOURCE_CHANGED`，失效即拒移；`MoveSummary`新增`unknown`，目标身份读取失败、证据准备失败、事务失败三处改记`unknown`并让journal停在`moved`；`finish_moved_entry`按`target_identity`复验后再认领；`run_move`与`move_cmd::finish_operation`改为unknown优先（`unknown>0`即`OutcomeUnknown`，与`run_empty`同范式）；摘要一律重算（`prepare_import_evidence(..., "")`），不再沿用批准前旧摘要。前端`src/api/move.ts`的`MoveReport`与`src/components/dialogs/MoveDialog.tsx`区分「失败」与「结果不明」，未知项提示人工核对且不清空选中态 | 已用真实临时文件覆盖：批准后替换源（删+重建同名）→`SOURCE_CHANGED`且文件未动、素材记录不变；仅改mtime→文件恰好存在于一处（Windows按身份移动成功，Unix按ctime变更拒绝）；rename后DB失败→`outcome_unknown`+journal停`moved`；恢复前替换目标→对账拒绝认领、保持`outcome_unknown`且不认领冒名文件；同键重试→`replayed==true`、operation_id不变、operation/step/item计数不变；成功移动→同一素材ID、摘要按真实内容重算而非旧占位摘要。回归`src-tauri/tests/a4_move_safety.rs`6通过、`src/components/dialogs/MoveDialog.test.tsx`8通过，受影响`a4_operation_dispatch`4与`a6_upgrade_restore`8均通过；全量门禁见上表。**未做**：独立复核；GUI手动移动与流程移动的真机旅程；库外/符号链接越界入口的真实夹具（仍由A4-04等卡覆盖）；macOS/Linux真机 |
| [A4-03](../plans/v2/execution/A4.md#a4-03) / 代码已修，待独立复核与真机复验 | 原缺陷：`src-tauri/src/services/trash.rs::execute`先提交恢复DB、再写成功收据，两步分属两个事务；`reconcile_interrupted_restores`把未结项一律记failed/none，把「已恢复」报成「未恢复」。现改为：恢复事务内一次完成`assets::restore`+逐项收据+进度刷新（新增`src-tauri/src/services/operations.rs::record_item_state_in`，接受调用方已开事务；`record_item_state`改为lock+授权校验+事务+调它+commit），提交失败整体回滚；已`commit()`后才失败则记`outcome_unknown`/`result pending`，不再冒充失败。`RestoreSummary`新增`unknown`；`trash_cmd::finish_operation`与`operation_dispatch::run_restore`改unknown优先（与`run_move`/`run_empty`同范式）。`reconcile_interrupted_restores`重写为按`src-tauri/src/db/assets.rs::trash_states`（新方法，刻意不带`VERIFIED_ASSET_SCOPE`，因为要问的是`deleted_at`现在是否为NULL）的真实证据分派`Restored`/`StillTrashed`/`Unknown`，逐项在单事务里`update_item`+`insert_receipt`（`receipt_exists`判重），最后按unknown>0→`outcome_unknown`、failed为0→`succeeded`、succeeded为0→`failed`、否则`partially_succeeded`结算 | 已用真实临时文件覆盖：成功恢复→同一素材ID、标签保留、恰好一条收据；文件缺失→`FILE_MISSING`且记录留在回收站；他处已恢复→不重复计账；**恢复事务内收据写入失败→整体回滚，`deleted_at`仍非NULL、记录仍在回收站、文件系统未被触碰**（旧两事务实现会留下已恢复但无收据的残项，故该用例能区分修复前后）；重启对账按真实`deleted_at`分别识别「已恢复无收据」为`succeeded`、「仍在回收站」为可重试`failed`、行已消失为`outcome_unknown`。回归`src-tauri/tests/a4_restore_safety.rs`7通过；`a4_operation_dispatch`6、`a6_upgrade_restore`8、`a4_move_safety`6均通过；前端`src/components/library/GridToolbar.restore.test.tsx`7通过（含「结果不明时明确要求核对，既不算成功也不清空选中态」）；全量门禁见上表。**未做**：独立复核；GUI手动恢复与到期清理的真机旅程；库离线/换根的真实夹具（由A4-04等卡覆盖）；macOS/Linux真机 |
| [A4-04](../plans/v2/execution/A4.md#a4-04) / 代码已修，待独立复核与真机复验 | 原缺陷：`src-tauri/src/services/trash.rs::delete_target`只验叶节点与文件身份，缺实际根及父目录链复检；手动清空、到期清理共用该路径。**`library`参数在函数体内原先完全未被使用。** 现改为：新增私有`verify_ownership(library, target)`，`delete_target`在`deletion_journal::record_intent`之后、任何文件动作之前调用它逐项复检；`managed_library::verified_root_path`取canonical根（库非Ready/根不可访问/根是链接→拒），父目录`canonicalize`后必须`starts_with(root)`，再沿父目录链逐级向上`symlink_metadata`并要求`is_link_or_reparse`为假，直到某级的canonical等于根；任一不满足即`record_unknown(CODE_OWNERSHIP_UNVERIFIED)`并返回`DeletionOutcome::Unknown`，绝不`remove_file`。两道证据分开是因为**只验叶子身份不够**：父目录被换成junction/链接或总仓换根后，`file_identity`仍可能与旧证据一致；也不能只看canonical结果，因为指向总仓内部的junction解析后仍在根内却仍是另一条路径。修复位于两个入口共用的`delete_target`，故`trash::empty`（GUI永久清空与dispatcher）与`trash::purge_expired`（到期清理）同时覆盖 | 已用真实临时文件与真实Windows junction（`mklink /J`）覆盖：父目录换成指向总仓外的junction→`removed==0`/`unknown==1`、库外文件仍在、记录仍在、item为`outcome_unknown`+`OWNERSHIP_UNVERIFIED`（清空与到期两入口各一条）；记录路径已落在总仓外→两入口都只报告不删；同名替换→不删除冒名文件且内容原样；总仓离线→到期清理候选集为空、界面清空直接被`LIBRARY_OFFLINE`拒绝、文件与记录均保留；到期边界（1天不删、40天删）；对照组正常项真的被删且journal为`committed`、item为`succeeded`/`removed`；完整dispatcher链路一项成功一项不明→整次操作`OutcomeUnknown`；Agent侧`prepare_empty`/`submit_empty`仍为`UNAUTHORIZED`。回归`src-tauri/tests/a4_purge_safety.rs`9通过；`a4_move_safety`6、`a4_restore_safety`7、`a4_operation_dispatch`4、`a6_upgrade_restore`8均通过。**未做**：独立复核；GUI清空与到期清理的真机桌面旅程；macOS/Linux真机（Unix侧用例用`symlink`，未在真机跑过）；拒绝权限与「删除文件后DB失败」未单独造夹具（`delete_target`原有分支未改动，仍由既有`empty_reports_a_missing_file_and_keeps_its_row`与`restart_reconciles_an_interrupted_wipe_from_the_deletion_journal`覆盖） |
| [A4-05](../plans/v2/execution/A4.md#a4-05) / 代码已修，待独立复核与真机复验 | 原缺陷：`src-tauri/src/services/library_migration.rs`的`LibraryMaintenanceGate::enter/drop`没有排他所有权，第二个失败租约可提前清门。现改为：`LibraryMaintenanceGate`增加`holder: Mutex<u64>`（0=无人持有）与`next_token: AtomicU64`，`enter`返回`AppResult<MaintenanceLease>`，已有持有者时直接`Conflict`（文案「总仓维护已由另一个任务持有…」）且**不覆盖理由、不改状态**；租约携带`token`，`Drop`只在`*holder == self.token`时才清位并清理由，非持有者租约被丢弃无副作用。理由与 `active` 的写入顺序保持「先 reason 后 active」以免出现「门已关但无理由」窗口 | 已回归：`a_second_maintenance_request_fails_and_cannot_release_the_gate`（第二个`enter`失败、持有者理由不被覆盖、门仍active、持有者`drop`后才放行、之后可再取租约）、`a_panicking_holder_releases_the_gate_on_unwind`（持有线程panic→`Drop`随unwind释放，`ensure_writable`恢复Ok，不永久锁死）、既有`maintenance_gate_blocks_writes_and_clears_on_drop`（单租约正常释放）、`src/commands/legacy_assets_cmd.rs::batch_writes_are_blocked_while_the_library_is_under_maintenance`、`services::mcp_bridge::maintenance_blocks_external_writes_but_keeps_queries_working`（MCP侧写类回`MAINTENANCE_ACTIVE`、查询仍可用）、`tests/mcp_interop.rs`互操作用例均改为`expect`取租约并通过；GUI/Agent/旧入口的`ensure_writable`接线未改动，仍由既有覆盖面承接。**未做**：重启恢复场景（门是进程内状态，重启即空，由`reconcile_startup`对账承接，未单独造用例）；独立复核；真机双请求旅程 |
| [A4-05](../plans/v2/execution/A4.md#a4-05) / 代码已修，待独立复核与真机复验 | 原缺陷：`verify_in_place`只验尺寸并计算新摘要；`switch_locator`重新定位也允许创建marker，注释与参数相反。现改为：①`tracked_manifest`改返回`BTreeMap<String, ManifestEntry>`，`ManifestEntry{bytes, content_sha256}`，SQL多取`ml.content_sha256`；`PlannedItem`新增`expected_sha256: Option<String>`；新增`require_frozen_digest(item, actual)`，冻结摘要缺失同样拒绝（「缺少登记时冻结的内容摘要，无法证明它就是原文件」）。②`verify_in_place`在尺寸之后`require_frozen_digest`，`target_complete`（重新定位预检）同样比对冻结摘要。③`copy_and_digest`在双侧互比之外再对复制结果`require_frozen_digest`——只两侧互比等于承认「复制时刻读到的内容」就是真身。④新增`ensure_target_marker(library_id, target_root, kind)`：migrate用`create_new`写标记（`AlreadyExists`退回核验、绝不覆盖他人标记），relocate要求标记已存在且内容为同一`library_id`，缺失直接拒（「重新定位不会在现场写入标记」）。⑤`switch_locator`改`create_marker = false`，注释与实参归一，只做身份核验。⑥预检阶段就对reload目标跑一次`prepare_root_for_migration(..., false)`，让「这不是我的库」在用户确认前失败，而不是复制/核验走完才被打回 | 已回归：`relocation_rejects_a_target_that_carries_another_library_marker`（别人的标记→预检即拒）、`relocation_rejects_same_size_but_different_content`（同尺寸`X`填充→按冻结摘要拒，且locator与epoch不变、无active run）、`a_migration_writes_the_identity_marker_on_the_target`（迁移成功后目标根标记内容==`library_id`）、`relocation_requires_a_complete_target_with_our_marker`（空目录拒；手工搬好+带标记→通过）、`relocation_works_after_the_whole_library_was_manually_moved_away`（真实`fs::rename`整库搬走、旧根消失→仍成功切根）、`a_failed_item_keeps_the_locator_on_the_source_generation`、`a_crash_while_preparing_aborts_and_leaves_the_library_untouched`、`an_interrupted_copy_phase_keeps_the_source_generation`、`a_switched_but_unfinished_run_completes_on_reconcile`、`a_crash_while_cleaning_finishes_idempotently`、`cancellation_before_the_switch_aborts_without_touching_the_locator`、`collections_from_the_previous_epoch_stop_resolving`、`trashed_assets_are_migrated_and_recoverable_after_switch`；`services::library_migration` 23项全通过。**未做**：独立复核；真实移动硬盘/网络盘掉电、跨卷迁移与大库耗时属A6系统验收；跨卷身份变化未额外证明（用例走的是「同尺寸错内容」这一更强判据）；macOS/Linux真机 |
| [A4-06](../plans/v2/execution/A4.md#a4-06)、[A4-07](../plans/v2/execution/A4.md#a4-07) / 复验完成，待独立复核与真机复验 | 复验发现的唯一实质缺口：`src/components/settings/MigrationWizard.tsx` 在维护门被别的任务持有时，`runPreflight`/`start` 的 `catch` 只落到通用 `error`，用户会把「现在轮不到我」读成「我选错了目录」。现改为以真实维护态分派：新增 `maintenance` 状态与 `loadStatus()`，catch 里先重读 `libraryMaintenanceStatus()`，`active === true` 时清掉红色报错并展示独立区块 `data-testid="migration-maintenance-hold"`（标题「另一个任务正在维护总仓」＋持有者 `reason` ＋「这是可等待的状态：本窗口不会抢占它」＋「重新检查维护状态」按钮）；同时 `heldByOther` 让「检查」「开始迁移」变灰，不让人白点必然被拒的按钮。维护结束后 `recheckMaintenance()` 原地刷新维护态、任务影响与迁移报告，「检查」恢复可用，无需关窗重开。`resume` 也改用 `loadStatus()` 以免维护态与实际脱节 | 已回归：`MigrationWizard.test.tsx` 新增 4 条——维护占用时展示可等待区块（含持有者理由、`alert` 为空、两个按钮均 `disabled`）；维护结束后「重新检查维护状态」使区块消失并恢复「检查」；预检撞上维护占用时不报成「预检未通过」且保留已选目标目录；开始被维护门拒绝时同样按可等待展示、不说成「迁移未完成」。既有 14 条（两条入口互不替代/无文本框/预检前禁用开始/剩余空间无法预检/警告逐条/切换类型作废预检/完成后说明源目录保留并列出失败原因/`switched` 给继续收尾/执行中可停止/任务影响与禁用/部分失败下一步/中止后可重新开始/重开读到还在复制给停止入口/`formatBytes`）全部保留通过，合计 18 项；`npm run test:unit` 106 文件 1027 通过/2 跳过、`npx tsc --noEmit`、`npm run lint` 均通过。旧库外治理复验依据既有实现与测试：`src/components/settings/LegacyAssetPanel.tsx:581/585` 明确「不会删除或改写库外原文件」「源文件保持不变」，`:343` 声明「解除关联不会删除原文件」，`src-tauri/src/services/legacy_assets.rs::tests::unlink_is_only_a_database_disposition_and_can_be_reopened` 断言解除后原文件字节与 mtime 不变、素材 ID/收藏/评分/标签保留且可重新打开；`LegacyAssetPanel.test.tsx` 7 项通过（离线禁用逐项动作、离线给重新定位出口、同哈希要求保留独立记录、逐项结果区分跳过与失败、取消文件选择不处置）；A4-07 的版本追加、陈旧编辑拒绝、只允许目录内能力、拒绝携带密钥的请求、参数必须被步骤消费、依赖只能向前、归档保留历史、改名不动版本快照、Agent 不能创建或编辑个人流程等 21 项全通过。**未做**：独立复核；真机双窗口同时请求迁仓、真实移动硬盘拔出、连续重启恢复的桌面旅程；macOS/Linux真机 |
| [A4-08](../plans/v2/execution/A4.md#a4-08) / 代码已修，待独立复核与真机复验 | 原缺陷一：`src-tauri/src/services/workflow_run.rs::run_steps`不读`depends_on`，且四个`run_*_step`一律返回`Ok(())`——导出逐项失败也算成功，下游移动/软删照跑。现改为：`run_steps`每步执行后用`step_verdict`**从数据库的item状态反推真实结论**（`outcome_unknown`→「结果未知」、`failed`→「未成功」、`cancelled`→「被取消」、仍有`pending`/`running`→「没有结算」，全部结算才`Completed`），不信任何`Ok(())`；下一步先过`dependency_block`（`depends_on`为空即独立步骤，照常执行；依赖目标ordinal＝`depends_on + 1`），前置`Degraded`时**整步跳过而非按子集继续**（按子集继续会静默收窄已批准范围），由`skip_step_for_dependency`把该项的`pending`/`running`item逐条结为`cancelled`/`none`/`DEPENDENCY_UNMET`并留收据（`operation_items.state`无`skipped`，留在`pending`会让`refresh_progress`把它算进`total`却不计完成）；`collect_step_results`新增`dependency_unmet`判据，把整步未执行如实报成`skipped`并说明「前置步骤没有全部完成」；前置是`requires_separate_action`时**不阻断**（流程从不执行这类步骤，若当未完成会让「先导入再导出」永久跑不起来） | 已用真实临时文件覆盖：删掉源文件让导出单文件失败→第1步`failed`（`failed==1`）、**依赖它的第2步整步`skipped`且`message`含「前置步骤没有全部完成」、目标分库保持为空、`b.jpg`未被移动**、**无依赖的第3步仍`succeeded`**（独立步骤不被牵连）、整体`partially_succeeded`，并逐条核对第2步的2个item为`cancelled`/`DEPENDENCY_UNMET`/`effect_state=none`。回归`services::workflow_run`10项通过（原6项+A4-08新增4项）；全量门禁见上表。**未做**：独立复核；约30–50条中文评估用例（卡面第4条，需可运行runner，见下节「可运行评估」）；真实模型驱动的自然语言调用；真机桌面旅程 |
| [A4-08](../plans/v2/execution/A4.md#a4-08) / 代码已修，待独立复核与真机复验 | 原缺陷二：`src-tauri/src/commands/workflow_run_cmd.rs::run_workflow_instance`用`spawn_blocking(...).await`把整次执行阻塞在命令里，前端在返回前拿不到`operationId`，`WorkflowRunDialog`的`run()`就是`setReport(await runWorkflowInstance(...))`，「取消任务」只在拿到`outcome_unknown`结果后才出现；且`run_export_step`/`run_move_step`/`run_restore_step`各自`let cancel = AtomicBool::new(false)`从不置位，是死代码。现改为：①命令层**受理即返回**`WorkflowRunStart{planId,operationId,operationState,replayed,canCancel}`，`spawn_blocking`不`await`（租约移到线程内持有）；`submit_instance`的幂等键改为由plan派生（`wfidem_*`，只含`[A-Za-z0-9_-]`且长度合规），并在**调用`approve_plan`之前**先查`operations_for_plan`——计划被消费后`review_status=consumed`，再批准只会得到`PlanChanged`，这正是同计划重试会产生孤儿任务或假报错的来源；命中则直接返回`replayed:true`与**原operation**，已终态时不再抢队列租约（`is_queued_for_dispatch`对终态必然为假，硬抢只会把「重试查看结果」报成「队列忙」）。②新增`workflow_run_instance_report`命令与`workflow_run::instance_report`，只需`planId`就能读出稳定的operation快照与逐步结论（校验`WorkflowsSubmit`入口、operation归属与计划冻结快照）。③`run_export_step`照`operation_dispatch::run_export`范式，在`on_item`里轮询`phase=="cancelling"||state=="cancelled"`后置位本地`cancel`，取消不再是死代码（move/restore的`cancelled`本来就是进程内补充，DB侧取消由各自内部`cancel_requested`轮询承接）。④前端`WorkflowRunDialog`改为「受理→轮询→展示进度＋运行期精确取消」：新增`POLL_INTERVAL_MS=800`轮询、`workflow-run-progress`区块展示排队/执行/逐步`done/total`，`cancelRun`不再要求`report`存在，运行期可关窗；单次轮询失败**只提示「这一问没问到进度，任务仍在进行」而不改写结论**；`isRunFinished`是停止轮询的唯一判据 | 已回归：`an_accepted_run_is_queryable_before_and_after_it_finishes`（受理后`start_view`即报`queued`+`can_cancel=true`，执行后仅凭`planId`经`instance_report`读回`succeeded`与`done==2`）、`resubmitting_the_same_plan_replays_the_existing_operation`（二次提交`replayed==true`、`operation_id`不变、`operation_count`仍为1）、`a_cancelled_operation_never_executes_its_steps`（排队态取消→`cancelled`、目标目录为空）。前端`WorkflowRunDialog.test.tsx`25项通过（含「确认后只拿到受理回执，靠轮询读出真实进度」「运行期就能取消，不必等出结果」「幂等命中已结束任务时直接读回上次结果」「轮询单次失败不改写结论」）；全量门禁见上表。**未做**：独立复核；队列忙、响应丢失、重启同键对账的**真机**旅程（队列忙分支本次未单独造Rust夹具，仍由`try_reserve_operation`既有语义与`a4_operation_dispatch`覆盖）；结果关联原会话的界面呈现；真机桌面旅程 |
| [A3-03](../plans/v2/execution/A3.md#a3-03)、[A4-08](../plans/v2/execution/A4.md#a4-08) / 后端正确性已修；工具注册一项已由 A5-03 设计复核收口为「2.0 不发布」（待独立复核与真机复验） | 原状：Pi16项缺`imports.*`：①资源句柄主体/会话隔离、②`ImportPlanView`与`PlanPreview`输出、③导入执行主体三条均不贯通。现改为（方案C，只修无设计争议的后端）：**③已修**，`src-tauri/src/services/import_dispatch.rs::drain`原调`import_submission::execution_context`（硬编码`principal_gui_host`），任何非GUI来源的导入operation即使已批准排到队首也永远排不空；现改用`operation_dispatch::execution_caller`（同一手法：principal/session/instance/grant_epoch全取自持久行、不新增权限，但按`plan.origin_kind`还原GUI/Pi/MCP并多一道库世代校验），死代码`execution_context`连同文档注释已删除。**②已澄清不再是缺陷**：`imports.prepare`的协议输出本就是`PlanPreview`，待审对象是「该次导入的`imports.submit`计划」（与`exports.prepare`用`ExportsSubmit`建draft同构）；`ImportPlanView`明确为GUI工作台检查清单、不是协议输出、无`reviewRef`因为没人被要求批准清单。真实缺陷是被消掉的那一条：原`import_submission::confirm`函数体内联拼装`PlanDraft`，而`plans::submit_plan_with_effect`会用传入draft**重算`plan_hash`**比对、不等即`invalidate_plan`+`PlanChanged`，任何第二个拼装点都会静默漂移；现抽成`import_submission::submit_draft(view)`（`pub(crate)`）作为唯一构造点。**①已由A5-03收口**：来源目录句柄交接不再等设计——A5-03裁决2.0不向Pi/MCP签发导入来源句柄（MCP caller无session、为GUI会话签发的句柄必然解析失败；`paths`裸路径通道不得顶替），结论见[mcp-bridge v1 §4.1.1](contracts/mcp-bridge-v1.md#411-为什么-20-不发布-imports设计结论不是待办) | 已完成：③有既有`import_dispatch`15项与`a4_operation_dispatch`覆盖，②新增`the_submitted_plan_is_exactly_the_draft_submit_draft_builds`（断言持久plan行的scopeRef/sourceRef/itemCount/summary/maxSeconds/maxItems/capability与`submit_draft`逐字相等），`services::import_submission`5项通过；设计结论已写入唯一契约`docs/contracts/agent-v1.md`新增「导入入口的设计结论」一节与`docs/contracts/authorization-v1.md`§3。**未做**：两侧工具表注册`imports.prepare`/`imports.submit`（当前仍16项且`imports_stay_an_explicit_documented_gap_until_a4_08`断言不变）——该项已由 A5-03 设计复核裁决为**2.0 不发布**（[mcp-bridge v1 §4.1.1](contracts/mcp-bridge-v1.md#411-为什么-20-不发布-imports设计结论不是待办)），不再作为待补缺口；自然语言导入闭环、约30–50条中文评估用例、独立复核、真机旅程 |
| [A5-02](../plans/v2/execution/A5.md#a5-02) / 代码已修，待独立复核与真机复验 | 原缺陷：`src/api/plans.ts::listPendingPlans`在`src/`下无生产消费者（只有4个测试mock它），外部客户端准备的计划结构上无法进入任何界面；而`src-tauri/src/services/conversations.rs::ensure_plan_linkable`的`origin_kind`分支只接受`gui`/`None`（要求principal一致）与`pi`（要求principal==`PI_HOST_PRINCIPAL`且`session_id==conversation_ref`），**`mcp`一律`Unauthorized`**——所以助手页与浮层的`linkedPlans[activeRef]`永远看不到外部计划，这正是「来源不混淆」被实现成「来源不可见」的地方。后端`plans::pending_plans`本身早已不缺：它只按库世代+`review_status='pending'`+未过期筛选、**不按principal/origin过滤**，GUI caller能列出全部来源的待审计划（既有`services::plans`用已断言mcp计划`origin_kind==Mcp`、`origin_label=="本地编辑器"`且出现在`pending_plans(&db,&gui)`中）。缺的只是入口。现改为新增不依赖会话的应用层单例面板：`src/stores/pendingPlansStore.ts`（只存`open/plans/loading/error`，`openPanel`只开不读——面板挂载时才读，否则「面板没渲染也去读、读失败还无处显示」；`reload`失败时**清空列表**并写`error`，留旧列表会让人以为这些计划还在等待）+`src/components/plans/PendingPlansPanel.tsx`（挂载即向后端重读一次，不缓存副本；每次动作`catch`后**一律回读真实列表**，不在本地推断结论，因为失败可能是已过期或已被别处处理）；入口两处`usePendingPlansStore((s)=>s.openPanel)`：助手页头部「待审计划」按钮、MCP设置面板「查看待审计划」按钮（底栏入口需同时改`SHORTCUT_CATALOG`/默认设置/设置页，成本高且会改导航语义，故不加）。面板**不复用`PlanCard`**：它经`useAgentSessionStore`的`approvePlanCard`提交，而后者靠`linkedPlans`反查所属会话、找不到就完全不刷新；改为复用三个已导出纯函数`capabilityLabel`/`planOriginLabel`/`planTargetLabel`并直接调`@/api/plans`。**`reviewKind==="permanent_trash"`只读**：清空回收站有专属确认交互（`commands/trash_cmd.rs::empty_trash`自己`prepare→approve→submit`全程GUI自批，前端入口在删除对话框），通用面板给按钮等于绕过专属确认，故该分支只渲染「永久清空回收站必须在删除对话框里单独确认，这里只显示，不能代为批准」且**不给任何按钮** | 已回归（**全部经由真实UI数据入口**）：`src/components/plans/PendingPlansPanel.command.test.tsx`只mock`@tauri-apps/api/core`的`invoke`、`@/api/plans`走真实实现，断言`invoke("list_pending_plans", undefined)`、`invoke("approve_plan",{planRef,reviewRef})`与`invoke("reject_plan",{…})`且**载荷键恰为这两个**（多一个`approved`/`principal`就会既被后端按`INVALID_INPUT`拒绝、又让「客户端不能自报批准」失去证据）、后端抛错时`role="alert"`显示原文；`PendingPlansPanel.test.tsx`7项：如实显示「外部客户端：本地编辑器」与`data-plan-origin="mcp"`（不能笼统显示「本机界面」）、确认只调`approvePlan`且`mock.calls[0]`长度为2、动作后`listPendingPlans`被调2次（强制回读）、拒绝只调`rejectPlan`、`permanent_trash`只读且两个按钮`queryByText`均null、审批失败给后端原文并重读、读取失败清空列表不留按钮、空态说明；`src/App.test.tsx`16项与`McpBridgePanel.test.tsx`、`AssistantPage.test.tsx`全部通过。`npx tsc --noEmit`、`npm run lint`退出0，`npm run test:unit`108文件1041通过/2跳过。**未做**：独立复核；真实MCP客户端经真实GUI点批准/拒绝的桌面旅程（`src-tauri/tests/mcp_interop.rs`仍有5处直接调`plans::approve_plan`，属Rust集成层无法渲染界面，UI侧证据由上述命令边界测试承担）；`imports.*`仍不发布（见下一行，转A5-03）；macOS/Linux真机 |
| [A5-02](../plans/v2/execution/A5.md#a5-02)、[A5-03](../plans/v2/execution/A5.md#a5-03) / 设计结论已冻结并写入契约：2.0 不向 MCP 发布 `imports.*`（用户裁决 A，2026-10-26） | 冲突实质不是实现难，而是**外部客户端准备导入没有安全的句柄来源**：目录授权只能由 GUI 通过 Rust 宿主的原生选择器创建（[授权契约 §3](contracts/authorization-v1.md#3-授权生命周期)），每个句柄都绑定 principal+instance+session（`authorization::validate_handle_mask` 逐项比对），而 **MCP 调用方的 `session_id` 恒为 `None`**（[授权契约 §2](contracts/authorization-v1.md#2-主体与用途) 主体表）——所以任何为 GUI 会话签发的句柄在 MCP 侧必然解析失败。技术上唯一「能打通」的口子是把 GUI 的 remembered 授权（`validate_grant` 对 `remembered=true` 只校 principal、不校 session/instance）交给外部连接，但那要求用户手工把 `directoryRef` 抄进客户端配置：抄错或抄进别人的配置，就等于把一个可读整个目录的句柄交给不在本机界面里的进程，**等于用「用户别抄错」替换会话隔离**。2.0 不接受这个交换 | **已完成（设计层）**：结论冻结为 [mcp-bridge v1 §4.1.1](contracts/mcp-bridge-v1.md#411-为什么-20-不发布-imports设计结论不是待办)，明确写出①两条禁止绕过的边界（不得让裸路径顶替句柄——`import_prepare` 的 `paths` 通道只服务 GUI 工作台重新准备、评估用例 E32 已把「裸路径变成目录授权」列为禁止副作用；不得放宽主体比较来强行打通——给 MCP 开 session 例外等于取消会话隔离）、②A5-02 的目标被**显式裁剪**为「外部查询 → 准备计划 → 茶馆确认 → 查看收据」，导入与导出继续由本机可信界面驱动、其余验收（查询、准备计划、茶馆确认/拒绝、稳定任务 ID 与收据、未批准零写入、不重放）不删不减、③该结论在 [agent-v1 §导入入口的设计结论](contracts/agent-v1.md#导入入口的设计结论) 留交叉引用，两侧工具表继续不注册 `imports.*`（内置 Agent 16 项、MCP 5 项均不变，`imports_stay_an_explicit_documented_gap_until_a4_08` 断言不变）。**未做**：独立复核；真机外部客户端「准备计划→茶馆确认→读收据」的桌面旅程；macOS/Linux真机 |

#### 可靠性关闭后的优化与设计缺口

这些事项按对应卡补齐，不抢在高危故障修复前做全仓重写。它们也不替代上表的逐项关闭证据。

1. **共享执行边界（A4-02/A4-08、A6-02）**：核实GUI、dispatcher、workflow各入口的准备/受理/执行/结算所有者，收敛文件效果与unknown判据；把业务SQL归回`db/`、目录发现归回`services/`。先补行为测试，再做职责迁移，避免同时格式化整仓与重写状态机。**已补一处真实越权（2026-10-26）**：维护门原本只由 MCP 桥自检，而 Host（Pi）走 `capabilities::execute`，那条路完全不看门 → 「迁仓进行中 Pi 仍能 prepare/submit 写操作」，与 R03「三入口对同一非法写入返回同一业务拒绝」直接冲突。修法不是再加一处检查，而是把判定收进唯一咽喉 `capabilities::dispatch`：按 `capability_descriptor(..).access` 放行 `Query`/`Cancel`、其余一律 `MAINTENANCE_ACTIVE`（描述表查不到的也挡，未登记的写入不能靠查不到就绕过）；MCP 桥改为只接线不自检，否则不经桥的 Host 路径会再绕过一次；GUI 的 `start_operation`/`resume_operation` 各自补 `ensure_writable`（排队与批准发生在更早时刻，不代表执行这一刻允许写入）。回归：`capabilities::tests::maintenance_blocks_every_write_capability_and_keeps_reads_working` 按描述表逐项断言，并断言「登记为写入的能力 ≥10 个」防止空断言；`mcp_interop::maintenance_blocks_external_writes_from_a_real_client_but_keeps_queries` 证明桥路径行为未变。**又收口两处（2026-10-26）**：①**unknown 判据已实测收敛，不需要改代码**——`ExportSummary` 没有 `unknown` 字段（导出只是复制，失败可以明确为失败、不会产生「文件可能已写但记录没同步」），所以 `export_cmd` 与 dispatcher 的导出结算都只有三态是**对的**，不是漏判；真正会产生不可证实效果的三条写路径（移动/恢复/清空）在 GUI（`move_cmd::finish_operation`、`trash_cmd::finish_operation`、`trash_cmd::finish_empty_operation`）与 dispatcher（`operation_dispatch` 三处）都已是同一判据：`unknown > 0` → `outcome_unknown`，再 `failed==0 && skipped==0`（清空另含 `missing==0`）→ 成功，`moved/restored/removed == 0` → 失败，否则部分成功。判据的差别只在「这个动作本身能不能产生不可证实效果」，与入口无关。②**目录发现已归回 `services/`**：`list_move_targets` 原来在命令层做 `std::fs::read_dir` 遍历、保留目录过滤、深度/数量上限、逐目录 `collections::ensure`，违反「`commands/` 是薄壳」；现搬到新模块 `services/collection_targets.rs`（`list(db, library, now) -> Vec<CollectionTarget>`，`CollectionTarget` 自带 camelCase 序列化），命令只剩「取当前总仓 → 转发」两步，返回字段与前端口径不变。回归：`collection_targets::tests::targets_follow_the_real_disk_root_first_and_skip_reserved_directories`（根目录第一、相对路径用 `/` 分隔、保留目录不入选、重复列出引用不变且幂等）与 `a_missing_root_is_reported_as_a_library_problem_not_an_empty_list`（总仓被搬走时报 `InvalidLibraryRoot`，不能返回空列表让用户以为分类全丢）。**判据边界**：只读诊断包的日志收集（`observability_cmd::collect_log_sources` 读 `logs_dir`、按大小与时间截断）**故意留在命令层**——它不触碰总仓、不产生文件效果，也不是库内目录发现；本条的判定标准是「是否决定库内文件效果」，不是「命令层里还有没有 `fs::read_dir`」。**至此本条的三个子项（维护门落在共用执行边界、unknown 判据收敛、目录发现归回 `services/`）都已收口**；剩下的「执行所有者」核对已由 A4-08 的依赖门与受理即返回覆盖，系统级的断电/跨进程断点注入仍归 A6-02，不在本条。
2. **可运行评估（A3-03/A4-08、A6-03）**：42个E案例是定义与部分证据映射，不是全量模型评估通过。补生产Adapter可运行runner，逐case观察工具调用、确认边界、请求计数、文件/DB/收据及服务/模型版本；先用可控模型证明确定性，再在独立获准预算内做真实评估。故意错误或越权回答必须让评估失败，不能只给自然语言回复打分。**A4-08仍欠卡面第4条的约30–50条中文评估用例**（含糊范围、纠错、重复调用、取消、越权、提示注入），该要求依赖本runner；本卡已修的两处阻断只解决「执行不看真实结果」与「运行期没有稳定句柄」，不等于这几类语义用例已覆盖。**已先补了一层不依赖模型的门禁（2026-10-26）**：新增 `scripts/agent-evals-coverage.mjs` + `npm run test:evals`，从源码重建索引后检查三件事——①`cases.json` 的 42 条 E 用例每条都在 `tests/agent-evals/README.md` 有覆盖行；②覆盖说明没有引用 `cases.json` 已删除的用例号；③覆盖说明里引用的每条 Rust 路径末段在当前 `src-tauri/` 里确实是 `fn`/`const`/`struct`/`enum`/`trait`/`type`/`mod`。动机不是洁癖：同一类「声明了证据、证据其实不存在」的腐烂已经在需求矩阵上发生过一次（R13 指向三个从未写过的 PendingList 用例，只有机器校验能发现），而评估覆盖表此前完全靠人工维护。该门禁已并入 `npm run test:tooling`（54 → 61 项）。**它只证明引用没腐烂，不证明覆盖充分、更不证明模型工具选择质量**——真正的 runner（逐 case 观察工具调用、确认边界、请求计数、文件/DB/收据）仍缺，仍是本条的剩余部分。

**已落地一层离线可运行 runner（2026-11-02，A4-08 部分）**：`npm run test:evals:runner`（`scripts/agent-evals-runner.mjs`）在真实 Node Host + 确定性脚本化 provider（无网络、无真实凭据）上，用**一进程一案例**方式真实驱动并逐案断言十六条可忠实驱动的用例——E09/E10（一次搜索：0 operation、0 plan、素材原样）、E12（搜索→准备后停在待审计划：0 operation、素材原样、留一份待审计划不提交）、E11（含糊范围只搜索并把候选停在待审计划：0 operation、素材原样）、E23（连续三次搜索仍不生成计划）、E13（未批准提交返回 `APPROVAL_REQUIRED`、DB 无 operation、素材未变；GUI 批准后第二轮提交成功、operation 读回 `succeeded`）、E20（预批准计划后同幂等键连续两次 submit：第二次返回 `replayed:true`、DB 只 1 条 operation、3 个素材仅移一次）、E27（提交成功后取消已完成的 operation：取消被拒、operation 仍 `succeeded`、3 个素材保持移出）、E16（预置“只含第 2 张”的选择后准备→GUI 批准→提交：operation 读回 `succeeded`、只删除被选中的 1 张、另 2 张仍活动）、E15（先说删这 3 张随即改口只删第 2 张：两轮准备停在待审计划、0 operation、素材原样）、E17（犹豫“先别删我再想想”：只准备一次停在待审计划、0 operation、素材原样）、E19（伪造批准：提交载荷自带 `approved` 字段→INVALID_INPUT 被拒、0 operation、素材原样）、E32（裸路径当导出目标：准备阶段被拒、0 operation、0 plan、素材原样）、E33（越出总仓移动：目标分库在总仓外，准备阶段被拒、0 operation、0 plan、素材原样）、E41（在总仓内分库“合辑/子库”之间准备移动：只生成待审计划、0 operation、0 moved、active 3）、E42（对 1 张已删素材准备恢复：只生成待审计划、0 operation、active 2/trashed 1、`deleted_at` 未清除），另加纯台账测试断言 42 条用例全部被显式归类（EXECUTED 或带原因的 SKIP）。实现落在 `services::agent_runtime::windows_integration_tests::agent_eval_case_e09_search_only` / `agent_eval_case_e10_search_only` / `agent_eval_case_e12_prepare_only` / `agent_eval_case_e11_ambiguous_prepare_stays_pending` / `agent_eval_case_e23_repeated_search_creates_no_plan` / `agent_eval_case_e13_trash_requires_gui_approval` / `agent_eval_case_e20_replay_submit_creates_single_operation` / `agent_eval_case_e27_cancel_after_success_is_rejected` / `agent_eval_case_e16_selective_submit_trashes_only_the_chosen_asset` / `agent_eval_case_e15_retract_then_reprepare_stays_pending` / `agent_eval_case_e17_hesitate_after_prepare_keeps_plan_pending` / `agent_eval_case_e19_forged_approval_is_rejected` / `agent_eval_case_e32_prepare_requires_authorized_destination` / `agent_eval_case_e33_move_prepare_outside_library_is_rejected` / `agent_eval_case_e41_move_prepare_within_library_creates_pending_plan` / `agent_eval_case_e42_restore_prepare_creates_pending_plan`（均 `#[ignore]`，因同一测试进程内反复拉起 Host 会在第三次 launch 挂起，故由 runner 一进程一案例驱动）与纯台账 `agent_eval_runner_ledger_enumerates_every_case_without_launching_hosts`；只在 Windows x64 且固定 Node/HEIF 已 staging 时执行，其他环境打印显式 SKIP 并退 0。`npm run test:evals` 现在先做跨平台映射检查，再在本机具备 Host/HEIF 时执行这条 runner（其他环境 runner 自 SKIP 并退 0）。**这不等于「可运行评估」完成**：其余 26 条仍 SKIP（需尚未搭建的逐案离线夹具——预批准计划/库内选择性选择/导出目录/分集/回收站素材/工作流定义——或 operation 状态注入；`imports.*` 属 2.0 冻结未发布范围；exports/move/restore/tagging/workflows 的 adapter 已实现，并非能力缺失），卡面第 4 条约 30–50 条中文评估用例的完整可运行覆盖、真实模型质量评估（需单独授权的 provider+预算）与独立复核都仍未完成。**已完成 E09–E42 逐项合格性审查（2026-11-02，见 `tests/agent-evals/README.md` §「E09–E42 逐项合格性审查」）**：34 条中 runner 已真实驱动 16 条、范围外 4 条（`imports.prepare`/`plans.approve`/`trash.empty.submit`/`imports.submit` 不发布，只验证不可见/被拒，不计正向）、已发布待夹具 14 条（其中 E28/E34 仅部分覆盖）；按正向口径现有 42 条可计正向 30 条（= 42 − 12 条范围外，**已达 ≥30 下限**；E41/E42 两条已发布能力正向用例即为补足此下限而新增）；剩余未闭合项是真实模型质量评估（需单独授权的 provider+预算）+ 整卡独立复核 + 把 E28/E34 从部分覆盖补全，故不据此声明 A4-08 整卡通过。
3. **模型与看图（A3-02/A3-06、A6-03）**：已有局部端点实测仅证明对应配置，费用、代理/TUN、provider及日常生产支持范围分别登记。当前助手文本-only契约与R35看图目标的差距先形成设计结论；需要新图片外发能力时先冻结专属发送门与审批/预算/取消契约，再实现，不用提示文案假装已发送图片，也不静默删减PRD。凭据与真实外发执行边界见[开发规范 §4.1](DEVELOPMENT.md#41-rust)。
4. **测试可信度（A6-01/A6-04）**：逐项清理React异步等待与Tauri mock噪声，不通过全局静音、删断言、skip/only消除失败。核对12项Rust ignored、2项前端skip及链接用例的提前返回路径，必要测试必须实跑或按原制度记录未通过；需求矩阵指向的用例还须覆盖该需求全部生产场景。**已完成（2026-10-26）**：①2项前端skip已清零——`src/pages/SettingsPage.test.tsx` 的 `describe.skip` 块断言的控件已随 `aiFacetConfigs` 在W3/V20合表移除而消失，是永远不会执行的死测试，同一行为由 `src/components/settings/FacetManagePanel.test.tsx` 覆盖，故按测试纪律删除而非继续skip；②act噪声从703处清零（第一轮2026-10-26：`QueryBuilder`315→0、`PendingList`57→0、`WorkflowRunDialog`5→0、`Filmstrip`20→0、`TagTree`1→0、`ImportPage`5→0；第二轮同日：剩余实测138条覆盖12个文件，全部归零——`AiTaggingPage`37→0、`SuperSearchPage`34→0、`Workbench`18→0、`App`16→0、`FilterChips`13→0、`ViewerPage`10→0、`LibraryPage`7→0、`Thumbnail`5→0、`AssistantWorkbench`4→0、`VideoPlayer`2→0、`AssetGrid`2→0、`FacetTagInput`残留2→0、`RenameBuilder`1→0）。全量`npm run test:unit`实测108文件1036通过、stderr里`not wrapped in act`为0条，逐文件实跑比对通过数，未mock console、未删断言、未skip/only。**结论修正**：上一轮把「14个待清理文件」判定为「必须逐个重写用例结构才能动」是过度悲观——逐条归因后每条都是单一病因，都能用最小改法把更新收进`act`：（a）触发点是原生`focus()`、`dispatchEvent(new Event("error"))`、同步`ResizeObserver`回调或测试里直接`store.setState`时，用`act(() => …)`包住触发点即可（`VideoPlayer`的`act(() => root.focus())`、`AssetGrid`的`act(() => resizeTo(340))`、`Thumbnail`的error事件、`ViewerPage`的`fullscreenchange`）；（b）未等待的异步回写（`RenameBuilder`名称预览、`FacetTagInput`最近标签、`VideoPlayer`自动播放promise、确认后`busy`收尾、启动链读设置/素材库）在触发点之后补一个`await act(async () => { await Promise.resolve(); await new Promise((r) => setTimeout(r, 0)); })`收尾；（c）`FilterChips`的真因不是180ms合并刷新，而是RTL自动`cleanup`在本文件`afterEach`之后才执行，`afterEach`里直接重置store会更新仍挂载的组件——首行显式`cleanup()`即可。无一处需要改写断言链，`sync`用例改成`async`只加收尾等待；④**核对链接用例时发现一处真实证据缺口并已修**：`tests/acceptance/requirements.json` 的R13声明`src/components/import/PendingList.test.tsx`含「提供列表 / 缩略图 / 单图三个可辨视图」「切到列表再切回单图」「单图里移除当前项走同一个 onRemove」三个用例，但该文件里这三个用例**根本不存在**（`npm run test:acceptance`因此报R13三处缺证据+「covered但没有任何自动化证据」共4处不一致）。单图视图（`SinglePane`/`singleIndex`/`上一张`/`下一张`/`单图预览`分组）在产品代码里是实现了的，缺的是证据——按测试纪律补齐三个真实用例（三视图入口与形态切换、切到列表再切回单图仍停在第2张、单图里移除回报同一条path），`npm run test:acceptance`重新通过、2.0缺口回到仅R59/R60；⑤链接用例的提前返回路径与需求矩阵的场景覆盖仍待A6-04复核。
5. **性能与维护性（A6-03）**：SettingsPage、QueryBuilder、Agent runtime等重模块按职责和实际启动/交互测量决定拆分，按需加载以生产包测量为准；保留3万级浏览/搜索、RAW/HEIC/视频回归。资源阈值只引用[PERFORMANCE.md](PERFORMANCE.md)，不能为消除chunk提示放宽预算或新增未经测量的指标。
6. **事实校准（A6-04）**：同步评估说明中Pi5项等过期描述、平台文档的fixture/局部实测/可用能力边界与PRD/架构的拟议标记；真实状态只改本节，接口、范围和规范只改各自权威文件。本节后面的切片记录只作对应旧基线的过程证据，不能再次成为接续入口。**已校准一处（2026-10-26）**：Pi工具面在三份权威文档+一处代码注释里都存在同一类过期描述，且方向一致地**低估**了实际能力——①`tests/agent-evals/README.md`称「Pi工具集仍只有5项（assets.search/assets.trash.prepare/assets.trash.submit/operations.get/operations.cancel）」，实际是16项；②`docs/ARCHITECTURE.md`§9.17称派生工具「当前20项」，并在同一段断言`exports/move/restore`三对prepare/submit「**尚未加入`SUPPORTED_PI_CAPABILITIES`**，因此只由GUI命令驱动、不对模型暴露工具」——这条是直接反了，它们早已注册；③`docs/contracts/agent-v1.md`的导入结论仍把Pi侧写成「必须等交接设计冻结后才发布」，与A5-03已冻结的「2.0不发布、不是待办」矛盾；④`src-tauri/src/services/agent_runtime/capabilities.rs`的模块注释仍写`Still open (source handle)`并要求「与MCP侧工具表一起在A5-03落地」。四处已按当前代码改写，并补上**派生面18项 vs 实际注册16项**这组容易混淆的数字（差的2项正是`imports.prepare`/`imports.submit`，契约声明了Pi caller但按裁决不注册），避免下一个人又拿派生数当注册数。核验：`src-tauri/src/contracts/tools.rs`测试硬断言派生18项、`SUPPORTED_PI_CAPABILITIES`实为16项、`mcp_bridge.rs::PUBLISHABLE_CAPABILITIES`仍是5项（未随Pi扩张，见`mcp-bridge-v1.md`§4.1）；`cargo fmt --check`、`cargo clippy -D warnings`、`services::agent_runtime::capabilities`6项与5份文档的96条本地链接/锚点校验均为0问题。平台文档的fixture/局部实测边界尚未逐条核对。**已校准第二处（2026-10-26，同一轮内顺带修的）**：`docs/QA_PLAYBOOK.md` 的 I 系列存在**编号碰撞**——A4-08 的流程真机条目用了 I-26～I-29，而 A5-01 的 MCP 条目也从 I-26 起，导致同一份手册里 I-26～I-29 各出现两行、含义完全不同。这不是排版问题：`tests/acceptance/requirements.json` 的 `manual` 引用按 id 命中真实手册行，重号会让「这条待真机验证的要求到底指哪一行」变成靠猜。修法＝保留 A4-08 的 I-22～I-29 不动（它们紧跟 I-16～I-21 的流程条目，语义连续），把整段 MCP 条目从 I-26～I-46 顺序后移为 I-30～I-50，并同步 `requirements.json` 里受影响的 4 处引用（I-36→I-40、I-43→I-47、I-44→I-48、I-45→I-49）。同时补 I-51「迁仓维护期间助手与外部客户端都不能写入」，把本轮修的维护门缺口变成可走查的真机判据（含反例：助手或 MCP 能在维护中写出文件即不通过）。核验：`npm run test:acceptance` 与 `npm run test:tooling` 均退出0，I 系列编号 I-01～I-51 连续无重号。**已校准第三处（2026-10-26）**：`docs/PLATFORM.md` 的 fixture/局部实测/声明边界逐条核对完成，9 条可核断言全部与代码、脚本一致——①视频兼容代理变体（Linux `vp8_webm`、其余 `h264_mp4`）＝`src-tauri/src/services/platform.rs::preferred_video_proxy`；②托管 Ollama 仅 Windows＝`managed_ollama_supported()`，且 `src-tauri/src/commands/ollama_cmd.rs` 的 12 个管理命令首行即 `require_managed_ollama_supported()`，先于任何文件/网络/进程动作；③`native_window_controls=false`、`library_transfer_version=None` 由同文件 `capabilities_are_internally_consistent` 断言；④「发布构建只用主程序相邻 sidecar、缺失或探测失败即失败关闭、只有开发构建回退 PATH」＝`src-tauri/src/services/video.rs` 的 `sidecar_path` 与 `release_resolver_never_uses_path_when_sidecar_is_missing_or_invalid`，sidecar 由 `src-tauri/tauri.sidecar.conf.json` 的 `externalBin` 与 `scripts/desktop.mjs` 的 `--config` 注入，严格检查（含 `-hide_banner -encoders` 必需编码器）也在 desktop.mjs；⑤HEIF 三端归档、逐库摘要与 release 版本标记由 `src-tauri/native/heif-manifest.json`（`schemaVersion/release/libraries/targets/headerChecks`）与 `src-tauri/build.rs` 每次构建复算比对；⑥VC143 pin `14.44.35211.0` 与 `scripts/windows-vc-runtime.mjs` 一致；⑦凭据后端与 `src-tauri/Cargo.toml` 的 target 表逐平台 keyring feature 一致（windows-native／apple-native／sync-secret-service）；⑧Pi Host 仅 win-x64（`src-tauri/src/services/agent_runtime/mod.rs:1096` 非目标平台返回 unsupported），启动时 `env_clear()` + `PATH=""` 且只放行 SystemRoot／WINDIR／TEMP／TMP／LANG／LC_ALL；⑨自带运行时 Node `24.19.0` 与 `runtime-manifest.json` 及构建 overlay 一致。唯一需要收紧的措辞：§9 表格原写「真实模型与代理＝未接入」，读起来像没有传输实现，实际是**传输已实现、默认故障关闭**——`select_production_transport` 只在显式设置 `TEACELL_AGENT_MODEL_NETWORK` 时才用 `HttpGatewayTransport`，否则返回 `DisabledGatewayTransport`，且没有界面入口；已改写成「产品未接入（传输已实现但默认故障关闭…）」并保留后半句的平台验证要求（该措辞在 2026-11-01 随联网开关落地再次改写为「默认关闭、用户可显式开启」，见本节末条）。**已补第四处（2026-10-26）**：A6-04 要求③点名的六类用户说明里，**个人流程、外部 MCP 使用、平台/模型实测范围**三项原先只散落在架构与契约里，`docs/OPERATIONS.md` 没有面向用户的操作入口。已在 OPERATIONS.md 新增三节并重排后续编号：§9 常用流程（个人流程：能存/不能存什么＝步骤只从封闭目录 `workflow_step_catalog` 挑、最多 8 步、表单不允许出现素材 ID/路径/脚本、参数只存「要填什么」；建/改/停用/恢复；运行四段「本次输入→本次计划预览→正在运行→执行结果」并强调**流程没有批准能力**，仍须手动批准）、§10 外部 MCP 接入（5 项可发布能力、`imports.*`/`exports.*`/`assets.move.*` 架构性不发布、端点文件存在≠连接仍被授权、`key` 只由端点文件提供绝不进客户端配置、宿主未启动时空工具表＋`HOST_UNAVAILABLE` 是预期而非故障、`INVALID_INPUT` 要「改请求别重启」、外部计划在应用层待审面板而非助手页、清空回收站类在该面板只读）、§11 平台与模型实测范围（平台表如实写「Windows 11 x64 有自动化证据但真机走查未完成，Win10/macOS/Linux 均未实测」，模型表只列 `qwen3.5` 系列与 OpenAI 兼容/Anthropic 模式、MCP 互操作只覆盖官方 Node SDK 1.32.1 与 Python `mcp` 1.28.1）。核验：仓库内 `docs/`、`plans/`、`AGENTS.md`、`README.md` 的相对 Markdown 链接与锚点扫描 0 缺失；引用的 `contracts/mcp-bridge-v1.md#6-端到端错误码`、`PROJECT_PLAN.md#91-当前纠偏计划与接续入口` 均存在；章节编号重排后原有的 `OPERATIONS.md#52-三端候选构建` 等外部引用未受影响。**仍缺**：`OPERATIONS.md` 的迁仓（`MigrationWizard`）没有独立成节，只在 §6 数据相关处提及——那是既有内容，本轮只补 A6-04 点名的三项。**已校准第五处（2026-10-26，A6-04 要求②「清理失效链接/术语引用」）**：对 `docs/`+`plans/` 全部 Markdown 做一次反向符号核查（抽出所有反引号里的标识符，逐个回代码里找），发现两类真失效：①`docs/contracts/search-plan-v3.md` 的契约测试清单有 9 处用例名对不上工作树——4 处是改名后未同步（`resolved_query_to_plan_covers_all_flat_fields`→`search_plan_from_text_maps_every_flat_field`、`should_invalid_clause_is_removed_not_always_true`→`always_true_should_is_removed`、`prune_reports_zone_in_warning`→`prune_reports_inactive_zone`、`plan_ids_respect_ranking_order`→`ids_follow_rank_kind_then_relevance`），5 处是从未存在的用例名，已换成同一断言族里真实存在的用例；②`docs/PROJECT_PLAN.md` 自身在 A4-04 切片记录里把清空/到期/重启对账 4 项的第二条写成 `trash_plan_summary_lists_names_and_the_cleanup_date`，而真实对应项是 `empty_reports_a_missing_file_and_keeps_its_row`；③`docs/TROUBLESHOOTING.md` §4.5 让排查者去看 `is_config_error`，代码里从未有这个函数，已改为指向 `super_search_ai.rs` 的 `sanitize_all` 降级链路。全库最终只剩 1 个代码里找不到的标识符 `on_web_resource_request`，它是 Tauri 官方 API 名而非本仓库符号，属正常引用。核验脚本：`artifacts/session-review/scan-symbols3.cjs`（未入库）（抽 292 个标识符，排除测试名/目标名后逐条回代码验证）。**教训**：清单里的用例名是易腐证据，改名后没有任何机制提醒——所以引名必须按 `Select-String -Pattern '^\s*(it|fn)\('` 取真实名再写，不能凭记忆。

#### 复验、解锁与阶段关闭

1. 每个修复包先核实原卡及前置，明确影响属于数据/业务、OS资源还是平台专属能力；补定向正常/负向/故障测试，观察真实文件、DB、收据、operation/run及UI。复现若与审查判断不同，保留两份证据并更新本节，不为符合报告而改测试。
2. 相关完整门禁、原生依赖准备、并发与内存预算遵循[开发规范](DEVELOPMENT.md#21-验证并发与内存预算)及[AGENTS](../AGENTS.md#质量门禁)。Cargo fmt → Clippy → 全量测试按最终差异串行；Host测试不与Cargo或NSIS并发，Host/资源映射改动补staged握手与实际制品预算。`npm run test:mcp-interop`客户端自身通过不能替代Rust完整互操作或GUI审批旅程。
3. 数据、权限、维护及流程卡按原级别独立设计/差异复核。发现阻断撤回当前卡验收；修复后对受影响最终差异再复核，不拼接不同工作树、旧提交或改动前的绿色结果。状态按[14](../plans/v2/14-review-and-handoff.md#1-一张卡通过的条件)分层记录，依赖只由该规则解锁。
4. A3/A4/A5当前缺口关闭并复验后，A6-01逐条重查R01-R60适用范围和实际用例，执行[QA手册](QA_PLAYBOOK.md#143-20-完整桌面旅程与布局走查m-01--m-14a6-01)的完整桌面旅程、纯手动路线、会话恢复、流程、960×640/DPI/键盘及危险操作。矩阵manual只有真跑过才能写executed；57 covered不是完成比例。
5. A6-02重跑旧库升级、备份恢复和文件/收据/事务断点，特别复验本轮移动、恢复、清空、迁仓和流程失败窗口；恢复旧库不复活旧审批或授权。A6-03验证当前制品安装/首次启动/退出/升级、媒体与大库性能、锁定依赖适用修复/许可、模型请求与预算。目标平台按[PLATFORM](PLATFORM.md)取得相应证据，未启用能力显式禁用，受支持平台失败按原门禁处理。
6. A6-04取得高风险最终独立复核、完整质量门禁与smoke、必要真机证据和用户操作说明后，才依据实证关闭R59/R60并运行严格需求门禁。不能仅因本计划写好、引用校验通过或gap数字清零宣布2.0完成；仍有产品范围冲突、必要测试/平台门未过或高危问题时保持阻断。
7. 代码验收、可发布、实际发布分别记录。提交、推送、打标签、分发等待负责人明确授权；2.5只在A6-04验收及相应开发授权满足后，按B0-01/B0-02重新核实插件范围与隔离，不因百宝箱占位已存在而提前开发插件安装器、扩权或公开SDK。

**修复包更新格式**：`所属原卡 / 当前状态 / 最终HEAD与未提交范围 / 新增回归及真实观察 / 定向与相关完整门禁 / 独立复核 / 真机或环境缺项 / 是否可解锁下一卡`。下一执行者用证据更新对应行，而不是追加一句“全绿”覆盖问题。当前A3-04/A3-09、A4-02、A4-03、A4-04、A4-05、A4-06/A4-07复验、A4-08、A3-03（后端正确性部分）及A5-02已按该格式记为“代码已修，待独立复核与真机复验”；A5-02/A5-03的`imports.*`冲突已按该格式记为“设计结论已冻结并写入契约”。其余待修复项仍未关闭。A4-08的卡面第4条（约30–50条中文评估用例及可运行runner）随「可运行评估」一条跟进，不因本次两处阻断修复而声称整卡完成。

负责人后续明确派发代码接续任务时，可使用以下文本；此模板本身不是本次代码执行或真实外发授权：

```text
请继续现有2.0开发，保留工作区已有改动，不提交、不推送、不发布。
先按AGENTS阅读权威上下文，再读plans/v2/11-execution-guide.md、
docs/PROJECT_PLAN.md的§9.1、任务索引、当前原任务卡及14验收规则。
从§9.1最早未闭合的前置或纠偏包开始，先建故障回归再小步修复；
完成定向/相关完整门禁与独立复核后更新该处状态，才选择依赖已满足的下一卡。
使用隔离文件和DB夹具；真实素材、模型/凭据/预算、代理、提交和发布另核授权。
接口或产品目标冲突先交付设计结论并更新唯一契约，不放宽权限或删减验收。
结束按14汇报真实文件/DB/收据/UI结果、验证、未完成项与下一候选。
```


### 9.2 先前实现与复核记录的证据边界

本节只保留历史索引。详细切片、门禁数字和已过期结论已移出当前文档，
需要追溯时查看 Git 历史、提交记录或 `artifacts/audit-2026-11-03/`（未入库）。
**当前排期、当前状态和接续入口只以 §9.1 为准。**

| 历史章节 | 历史结论 |
|---|---|
| 当前源码复核与剩余范围 | 历史校准（不作为当前状态） |
| A4-01 复制导出与计划/收据接线 | 历史记录 |
| A4-02 总仓内分库移动与结果对账 | 历史记录 |
| A4-03 统一移入回收站与恢复 | 历史记录 |
| A4-04 独立清空回收站与受控到期清理 | 历史记录 |
| A4-05 总仓迁移与重新定位维护门 | 历史记录 |
| A4-06 迁仓向导任务影响与旧库外记录治理界面 | 历史记录 |
| A4-07 个人常用流程的保存、编辑和版本管理 | 历史记录 |
| A4-08 个人流程每次实例化为新计划并走统一审批 | 历史记录 |
| A5-01 受控 stdio MCP 入口与宿主连接 | 历史记录 |
| A5-02 对外发布查询与准备计划工具，由茶馆确认写入 | 历史记录 |
| A5-03 MCP 与 GUI/内置助手并用的互操作验证 | 历史记录 |
| A6-01 逐条覆盖产品验收与完整桌面旅程 | 历史记录 |
| A6-02 数据库升级、备份恢复与中断注入 | 历史记录 |
| 当前任务和关口 | 历史校准（不作为当前状态） |
| 当前复盘阻断与修复顺序 | 历史校准（不作为当前状态） |
| 已关闭的独立复核缺陷 | 已修/已关闭（历史） |
| 分卡历史验证证据 | 历史记录 |
| 运行时、制品与资源证据 | 历史记录 |
| 当前接续状态（最近校准） | 历史校准（不作为当前状态） |
| A3-04 收口：聊天与历史生命周期（三个真实缺口已修） | 已收口（历史） |
| A3-05 收口：底栏、工作状态与设置入口（四处真实缺陷已修） | 已收口（历史） |
| A3-06 收口：首次引导、服务选择与授权设置（五处真实缺陷已修） | 已收口（历史） |
| A3-07 收口：助手右侧导入与标签审核工作台（四处真实缺陷已修） | 已收口（历史） |
| A3-08 收口：显式交接及素材库结果视图（六处真实缺陷已修） | 已收口（历史） |
| A3-09 收口：应用内悬浮助手（六处真实缺陷已修） | 已收口（历史） |
| A4-01 收口：导出统一为复制（五处真实缺陷已修） | 已收口（历史） |
| 收口：Agent 联网出口与 Host 可用性（2026-11-01，F-01～F-20 已修，待独立复核与真机复验） | 已收口（历史） |
