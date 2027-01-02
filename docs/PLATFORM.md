# 平台支持与差异治理

> 更新日期：2027-01-02
>
> 本文档是支持平台、支持等级、平台能力差异和跨平台开发边界的唯一事实源。产品功能见
> [PRD.md](PRD.md)，当前落地状态见 [PROJECT_PLAN.md](PROJECT_PLAN.md)，验证方法见
> [TEST_STRATEGY.md](TEST_STRATEGY.md) 和 [QA_PLAYBOOK.md](QA_PLAYBOOK.md)。

## 1. 支持目标

当前阶段面向少量知情测试者验证统一代码主线，不承诺三个平台具有相同的功能完备度。

| 平台 | 首发目标 | 支持等级 | 核心承诺 |
|---|---|---|---|
| Windows | Windows 10/11 x64 | 正式支持目标 | 完整功能、完整自动化门禁和真机 UAT |
| macOS | Apple Silicon | 预览支持目标 | 可安装、可启动，核心五步闭环通过真机验收 |
| Linux | Ubuntu 24.04 LTS x64 | 预览支持目标 | 可安装、可启动，核心五步闭环通过真机验收 |

首发范围不包含 Intel Mac、其他 Linux 发行版和其他 CPU 架构。扩大范围必须先增加对应构建、
测试和真机证据，不能只修改宣传文案。此表定义目标，不表示验收已完成；当前证据只记录在
[PROJECT_PLAN.md](PROJECT_PLAN.md)。

## 2. 支持等级

Windows NSIS（Flutter 主线与旧 Tauri 1.0.2）安装/重装时写入新的 `installation-id.txt`，用于下一次启动重新邀请查看教程；开发运行与 macOS/Linux 当前安装格式（`.dmg`/`.deb`）没有该安装钩子，继续保留按用户首次使用的提示行为。该差异只影响教程邀请，不改变素材库及其他设置的数据语义。

| 等级 | 证据要求 | 对外表述 |
|---|---|---|
| 正式支持 | 自动化门禁、完整 UAT、安装与回滚路径均已验证 | 可供目标用户日常使用 |
| 预览支持 | 自动化门禁通过，且当前版本核心五步闭环已在目标真机验证 | 核心流程可用，允许公开已知的次要问题 |
| 实验构建 | 自动化构建通过，但当前版本尚无完整真机证据 | 仅供知情测试者试用，不宣称已支持 |
| 不支持 | 未进入支持范围，或能力被产品决策明确排除 | 入口禁用或不展示，并说明原因 |

核心五步闭环固定为：**导入 → 浏览 → 搜索 → 查看 → 导出**。任一步无法完成，该平台当前版本
不能标记为预览或正式支持。

## 3. 统一主线与发布原则

1. 只维护一个长期 `main`，功能分支按行为目标划分，不建立长期平台分支。
2. 同一版本的三端安装包必须来自同一个 Git 标签和提交；公开时间可以不同。
3. 候选阶段发现任一平台核心闭环失败时，修复并生成新的候选；最终标签前必须满足各自等级。
4. 日常 macOS/Linux 编译或测试失败会阻止合并。基础设施故障只能临时豁免，必须记录原因、
   责任人、恢复条件和期限；不允许永久 `continue-on-error`。
5. 第一阶段不承诺把某一操作系统的数据库和素材目录直接搬到另一系统继续使用。数据库 schema
   和业务语义保持一致，但跨系统搬库属于独立产品能力。

## 4. 功能能力矩阵

| 能力 | Windows | macOS | Ubuntu | 产品处理 |
|---|---|---|---|---|
| 导入、浏览、搜索、查看、导出 | 完整 | 核心闭环 | 核心闭环 | 三端使用同一业务语义 |
| 云端或用户自建兼容 AI 服务 | 支持 | 支持 | 支持 | 走统一外部连接协议 |
| 应用托管的默认 Ollama | 支持目标 | 不支持 | 不支持 | 非 Windows 禁用托管入口，引导配置外部兼容服务 |
| 系统凭据存储 | Windows 原生后端 | Apple 原生后端 | Secret Service | 不可用与未配置必须区分 |
| HEIC、RAW、视频与外部媒体工具 | 以真实构建和样本为准 | 以真实构建和样本为准 | 以真实构建和样本为准 | 不根据操作系统名称猜测运行时可用性 |
| 跨系统素材库搬迁 | 不承诺 | 不承诺 | 不承诺 | 后续单独设计迁移协议 |

能力矩阵描述产品承诺，不代表代码已经全部完成。当前证据和缺口只记录在
[PROJECT_PLAN.md](PROJECT_PLAN.md)，避免把阶段进度混入长期契约。

## 5. 平台差异的放置规则

开发前先按接触对象分类：

1. **数据与业务逻辑**：SQL、状态机、搜索、标签和通用 UI 默认三端一致，不引入平台假设。
2. **操作系统资源**：路径、文件名编码、进程、权限、凭据、窗口、快捷键和外部二进制必须显式
   设计平台分派和测试。
3. **平台专属能力**：允许能力不同，但必须由后端统一能力入口声明；前端消费能力，不自行探测
   `navigator.platform` 或散落 `isWindows` 判断。

静态能力、运行时健康和产品开关是三种不同事实：

- 静态能力由编译目标决定，例如是否允许应用托管 Ollama。
- 运行时健康由所属服务探测，例如 keyring、FFmpeg 或解码器是否实际可用。
- 产品开关由设置或发布策略决定，不能伪装成平台能力。

当前静态能力 DTO 还声明视频兼容代理的首选变体：Windows/macOS 为 `h264_mp4`，Ubuntu 为
`vp8_webm`。省略变体时由后端按编译目标选择；前端只消费 `platformStore`，不能在组件中自行猜测。
非 Windows 的 Ollama 管理命令在任何文件、网络或进程操作前返回 `unsupported`，但外部兼容 AI
服务的连接与健康探测仍可使用。

打包版 FFmpeg/FFprobe 作为 Tauri sidecar 随安装包提供。发布构建只解析主程序同目录且通过版本
探测的 sidecar；sidecar 缺失、不可执行或探测失败时必须失败关闭，**不得**调用系统 `PATH` 的同名程序。
只有开发构建才允许在 sidecar 缺失或不可用时回退到系统 `PATH`。目标文件名、固定来源、SHA256 和所需编码器由
`src-tauri/binaries/manifest.json` 管理；`scripts/desktop.mjs` 的严格检查必须先通过，才允许打包。
manifest 中的许可证文本只用于随包告知；公开分发还必须提供对应源码和构建材料，具体门禁见
[发布流程](OPERATIONS.md#52-三端候选构建)。媒体工具从固定源码自建，不自动链接 runner 上的第三方媒体库。

HEIF/HEIC 使用 `heif-rs` 与目标专属静态库。`src-tauri/native/heif-manifest.json` 固定三端归档
SHA256、ABI 目标、头文件版本、上游源码提交和 LGPL/GPL 许可证文本摘要，并固定每个目标提取后
静态库的 SHA256；准备脚本校验后缓存到被 Git 忽略的目录，v2 验证标记还记录逐库摘要。`build.rs` 每次构建都会
复算静态库和许可证摘要，并与版本控制中的固定摘要逐一比对，拒绝缺失、被改写或目标不符的缓存，防止复用已污染的本机缓存或 Cargo
静默联网下载错误 ABI。旧 v1 缓存只有在与重新下载并验证过的固定归档逐库一致时才会升级；否则保留
旧缓存并失败，不覆盖本机数据。
Windows x64 的 Tauri 资源 overlay 会把仓库内 `vendor/vc-runtime/x64/`（源自 Visual Studio Build Tools
的 VC143 x64 Runtime DLL）映射到应用安装目录，满足主程序对 `MSVCP140.dll` 的导入。`prepare-agent-host`
优先使用仓库副本（`source: vendored`），仅在副本不全时回退本机 Visual Studio 安装（`source: installed`，
此时还校验 `vc_redist.x64.exe` 包签名与摘要）；两种来源都对每个 DLL 校验 Microsoft 签名、共同版本、
固定版本 `14.44.35211.0` 和逐文件 SHA256，并把来源、版本和摘要写入构建输出；未找到与
`scripts/windows-vc-runtime.mjs` pin 完全匹配的运行库时打包失败。微软运行库安全维护版本需经过显式评估，
再同步更新 vendored 文件、package/DLL 摘要 pin、测试和本机/隔离安装证据；不能因 Build Tools 自动更新而
静默改变交付运行库。
再分发条件见 [Microsoft VC Runtime 说明](../LICENSES/Microsoft-VC-Runtime.txt)。干净 Windows 安装与首次启动
必须在隔离环境中验证，不能依赖开发机已安装的运行库。此处采用应用目录本地部署以支持按用户安装，
不会由 Windows 统一更新运行库；后续运行库安全修复须在应用打包更新中纳入。Microsoft 也提示本地部署会增加
运行库维护成本，正式分发需持续核对 [再分发与部署方式](https://learn.microsoft.com/cpp/windows/choosing-a-deployment-method?view=msvc-170)。

组合安装包适用 GPL-3.0-or-later。HEIF 的三个静态库源码和构建脚本必须进入对应源码包，不能用
来源链接或许可证文本代替。依赖自身的许可证和原版权声明继续保留。

Rust 目标依赖放在 `Cargo.toml` 的 `[target.'cfg(...)'.dependencies]`。平台条件分支应收敛到
能力层或所属 OS 服务边界；新增散落的 `cfg(target_os)` 必须在评审中说明为何不能收敛。

## 6. 高风险区域

后台探针、媒体工具与托管服务统一经 `utils/process.rs` 启动；Windows 创建子进程时设置 `CREATE_NO_WINDOW`，不能以重定向输出或主程序 GUI subsystem 代替。非 Windows 不设置 Windows 进程标志。用户主动安装时的权限/安装器界面与后台控制台分别验收；GUI 安装器还须保留静默参数。
托管安装包缓存只在 `managedOllama` 已就绪且允许时读取；未知/失败能力状态和非 Windows 不发托管请求，通用缓存统计仍可使用。

碰到以下领域时，必须阅读本文并增加目标平台测试：

- 路径分隔符、大小写和非 UTF-8 文件名。
- 系统凭据、文件权限、文件锁和 SQLite WAL。
- 外部进程、sidecar、安装器、PATH 和可执行文件权限。
- HEIC/RAW/视频解码器及其原生依赖。
- 窗口装饰、快捷键、系统托盘和文件选择器。
- 打包格式、代码签名、公证和 Linux 系统库。

路径必须区分原生可打开路径、比较/索引键和可移植迁移路径，不能用一种字符串规范化同时承担
三种职责。首发应用和数据库 IPC 使用 UTF-8 路径；无法无损表示的导入文件必须在扫描阶段跳过并
明确告警，原文件保持不动。来自操作系统的 `OsString`/`PathBuf` 应尽可能保留原生形式直到文件或
进程调用；穿过 JSON/SQLite 字符串边界时用可失败转换，不能用 `to_string_lossy()` 生成后再拿去打开、
删除或启动进程。仅用于日志/显示的有损文本不得回流成操作路径。

## 7. 验证与缺陷口径

- 数据损坏、误删、数据库不一致在任何平台都是 P0。
- 无法安装、启动或完成核心五步闭环会阻止该平台发布。
- Windows 正式支持功能失效按正式版严重度处理。
- macOS/Linux 次要问题可以作为已知问题随预览版本发布。
- 已明确标记为不支持的平台能力不算缺陷；错误暴露入口、假成功或静默降级仍算缺陷。

自动化 CI 只能证明编译和自动测试下限，不能替代桌面真机验收。测试者反馈至少包含应用版本、
Git 提交、操作系统与架构、失败步骤、预期与实际、素材包版本以及脱敏日志或诊断包。

## 8. 安装包范围

当前 Flutter 主线（`--frontend flutter`，F7 三端打包）第一阶段目标产物：

- Windows x64：NSIS 单个 `.exe`（不再生成 MSI）。每用户安装，默认目录 `%LOCALAPPDATA%\TeaCell AI Media Manager`；安装/卸载显示名 `TeaCell AI Media Manager`，卸载键 `HKCU\Software\Microsoft\Windows\CurrentVersion\Uninstall\TeaCell AI Media Manager`（与旧 Tauri 1.0.2 相同，覆盖升级不并列出第二个卸载项），开始菜单与桌面快捷方式名「茶馆」；支持 `/S` 静默安装与卸载。用户数据目录 `%APPDATA%\bagertea_ai_media_v2` 从不被安装器读写或删除；每次安装/重装写入新的 `installation-id.txt` 供重新邀请新手教程。旧 Tauri 1.0.2 安装包仅作覆盖升级对照，不再是主线产物。
- macOS Apple Silicon：ad-hoc 签名、未公证的 `.dmg`（卷名「茶馆」）。当前只做 CI 产包与 `verify-candidates`，真机核心五步未运行前不得称为预览或正式支持；更正式的预览分发前应完成签名与公证方案。
- Ubuntu 24.04 x64：`.deb`（包名 `teacell-ai-media-manager`，安装到 `/opt/teacell-ai-media-manager`，desktop 文件 Name「茶馆」）；`libmpv2` 声明为系统依赖（`Depends`），不随包提供。当前只做 CI 产包与 `verify-candidates`，真机核心五步未运行前不得称为预览或正式支持。

`src-tauri/` 下旧 Tauri 壳的资源与 sidecar 资产路径（如 `src-tauri/binaries/`、`src-tauri/native/`）在双壳期仍保留，其迁移/清理由 Batch5 处理。Flutter 主线的 FFmpeg/FFprobe sidecar 仍只解析主程序同目录并通过 `src-tauri/binaries/manifest.json` 校验，`scripts/desktop.mjs` 的严格检查必须先通过。构建、签名和发布操作见 [OPERATIONS.md](OPERATIONS.md)。

## 9. 2.0 Agent平台增量

本节定义平台能力边界，不提升第1–2节的支持等级。产品范围见 [PRD第8节](PRD.md#8-20-agent-与25插件的已批准目标)，模块见 [ARCHITECTURE第9节](ARCHITECTURE.md#916-pi-agent-host-进程与协议a3-01)，当前卡状态与证据只见[项目计划](PROJECT_PLAN.md#9-20-agent开发状态)。

| 能力 | 当前可用目标 | 边界 |
|---|---|---|
| Pi Agent Host 进程/协议 | Windows x64 | 使用应用自带 Node 24.19.0 与锁定的 Pi Host；启动时不读全局 Node、Pi 配置、凭据或模型缓存；只运行离线模型 fixture。 |
| 其他平台的 Agent Host | 未启用 | macOS、Linux、非 x64 目标返回 `unsupported`，不得显示成可启动功能。须按各自平台重新验证产物、环境隔离、进程组回收、单实例、打包和预算。 |
| 真实模型与代理 | 两条正交判定：**①能否外发**按网关准入（绑定服务、连接启用、密钥可用），代理只认 `settings.agent_model_proxy` 里用户显式填写的 http(s) 地址，`TEACELL_AGENT_MODEL_NETWORK` 环境变量已移除；**②能用哪层工具**按会话权限档位，默认 `Standard`。两者的权威定义见[实现契约 §6.1](../plans/v2/12-implementation-contracts.md#61-a3-02-agent-模型网关接线)与[§6.2](../plans/v2/12-implementation-contracts.md#62-agent-会话权限档位a3-10)，本节不复制 | 代理**不读系统/环境代理，也不支持 TUN/PAC**；真实 provider、外部 HTTPS、系统代理与费用验收仍按 A3-02/A3-11/A0-03 单独进行，不能从 Host 子进程继承代理或凭据来绕过。档位只收窄能力，不放宽任何审批。 |

Windows Host 的进程、目录与帧规则以[协议契约](contracts/agent-host-protocol-v1.md)为准。开发工具链 Node 与随包运行时是不同制品；打包必须使用固定来源/摘要的运行时和 Tauri resource overlay。Windows 使用隐藏后台进程和 Job Object 回收自有进程树，不按进程名杀进程；会话目录每次只允许一个有效租约所有者，恢复必须由可信 GUI 明确触发。真实模型传输、完整 GUI 生命周期与会话投影、真实素材 UAT 尚未由 A3-01 覆盖。

A0-03 分别验证系统代理、环境代理和 TUN；A6 在目标平台验证打包、退出、会话恢复及核心五步。未验证平台不标记支持，受支持目标的编译/测试失败仍阻止合并。单平台成功不关闭三端门禁。2.5 插件容器和原生媒体新增能力另过其关口，不在 2.0 实现。

A1-03当前实现以标准路径规范化和文件句柄身份复核为公共层：拒绝符号链接/Windows reparse point 作为授权根，逐级检查目录条目，打开后复核真实文件身份、大小、观察时间和根内位置。Windows 使用 `BY_HANDLE_FILE_INFORMATION` 卷序列与文件索引；Unix 使用设备/inode 身份。该层不声明 `O_NOFOLLOW`、目录句柄相对打开或同账户敌对进程隔离已经等价；macOS/Linux 真机仍须按目标平台验证链接、大小写、跨卷和 TOCTOU 行为，未验证时只保留已支持平台上的明确降级，不把路径前缀检查当成授权。

A2-03 回仓发布要求暂存目录与正式目标位于同一总仓文件系统，并依赖该文件系统支持硬链接创建。代码在复制后重开暂存路径核对收据对象身份，硬链接后再核对正式目标；若目标身份不符或目标在发布窗口内被替换，保留该目标并将收据标记为 `outcome_unknown`，不按路径删除未能证明归属的对象。路径检查与硬链接/暂存删除系统调用之间仍有时间窗口，因此此机制不隔离同一 OS 账户下主动并发改写目录的对手。已测试的平台/文件系统组合以 A2-03 验收证据为准；不支持硬链接或跨卷时明确返回 `UNSUPPORTED` 并保留原文件、收据和暂存内容。当前尚无安全迁仓入口，错误提示要求用户保留现场；不得引导用户手动移动后复用旧收据。其他文件系统组合通过前不得宣称已验证。
