# `scripts/uat` — W4-C 真机验收自动化脚本（Phase 2 驱动）

本目录是 W4-C 为真机 UAT（`docs/QA_PLAYBOOK.md` 的 X-01~X-10、M-01~M-14 等）准备的自动化驱动脚本。**Phase 1 只落脚本与素材生成能力，不执行本机安装/卸载/缩放，也不声称任何真机条目通过**；真机执行由协调者按 Phase 2 计划驱动，结果写回 `docs/QA_PLAYBOOK.md` 第 14 节。

## 通用约定

- **兼容性**：Windows PowerShell 5.1 与 PowerShell 7+（Windows）均可运行；脚本均为 ASCII-only（Windows PowerShell 5.1 会把无 BOM 脚本按 ANSI 读取），需要中文的路径/快捷方式名（如「茶馆」）由 `common.ps1` 的 `U` 码点助手构造。
- **运行位置**：可在仓库根直接 `pwsh scripts/uat/<script>.ps1 ...`（或 `powershell -File scripts/uat/<script>.ps1 ...`）；脚本通过 `$PSScriptRoot` 定位仓库根，不依赖当前目录。
- **输出**：所有报告/清单均为 UTF-8（无 BOM）JSON；默认落在被 `.gitignore` 忽略的 `build-cache/uat/evidence`、`build-cache/uat/backups`；素材默认在 `.uat-media/`（同样被忽略，不入库）。
- **不改系统设置**：除 `display-scale.ps1 -Set ...`（显式开关，先存原值）与 `install-driver.ps1`（显式 `install/uninstall`）外，其余脚本只读/只写各自输出目录。`display-scale.ps1` 不带参数只显示当前缩放。
- **不改后台设施**：所有脚本都不创建计划任务、不修改系统/用户环境变量、不写代理设置、不改区域/语言选项，也不联网下载；`%APPDATA%\bagertea_ai_media_v2` 只在 `backup`/`verify`/数据 `restore` 中被读取或按备份还原，安装与卸载脚本只做前后指纹比对、绝不删除该目录。
- **诚实原则**：脚本把「驱动完成」与「IME 文案行为通过」分开；`ime-uat.ps1` 的 `result=ok` 只代表输入序列与截图证据采集完成，`verdict` 固定为 `manual_review_required`，需要人/coordinator 看截图、UIA 文本或可选诊断日志后，才可在 QA_PLAYBOOK 记「通过/失败」。
- `npm run test:tooling` 是 `package.json` 里的显式文件列表（11 个 `*.test.mjs`），**不会扫描本目录**；W4-C 未改 `package.json`，这些脚本用 PowerShell 语法解析（5.1 + 7 双解析）与安全的只读/临时目录运行验证，详见交付报告。

## 脚本一览

| 脚本 | 用途 | 是否改系统/应用状态 |
|---|---|---|
| `common.ps1` | 共用助手（路径、哈希、树清单、注册表快照、快捷方式、截屏） | 否（被其他脚本 dot-source） |
| `backup-restore.ps1` | 备份/校验/还原数据目录、安装目录、卸载/厂商注册表键、快捷方式、安装包 | backup 只读源；restore 会写回（显式调用） |
| `install-driver.ps1` | Flutter NSIS 候选包 `/S` 静默安装、`/S` 卸载、安装/卸载契约断言 | `install`/`uninstall` 显式改动；`assert` 只读 |
| `display-scale.ps1` | 读取/临时切换/还原显示缩放（100% ↔ 150%） | 仅 `-Set` / `-Restore` 写 HKCU 并广播 |
| `launch-and-shot.ps1` | 启动真实 exe、等主窗口、窗口截图、可选 UIA 树导出、关闭并确认进程退出 | 启动/关闭应用；不改设置 |
| `ime-uat.ps1` | 切换微软拼音/搜狗、聚焦输入框、SendInput 组词/Enter/空格序列、逐步截图/UIA 读取、恢复原输入法 | 临时切换输入法（结束恢复）；不改设置 |
| `make-test-media.ps1` | 生成 S1~S5 标准素材包与 `manifest.json`（含缺口清单） | 只写 `.uat-media/`（gitignored） |

## 推荐执行顺序（Phase 2）

```powershell
# 0) 准备标准素材（首次或 -Force 重建）
pwsh scripts/uat/make-test-media.ps1

# 1) 退出应用后完整备份旧 Tauri 1.0.2：数据 + 安装目录 + 注册表 + 快捷方式 + 找到的旧安装包
pwsh scripts/uat/backup-restore.ps1 -Mode backup -InstallerCandidatePath <旧版1.0.2安装包路径>
pwsh scripts/uat/backup-restore.ps1 -Mode verify

# 2) 覆盖安装 Flutter NSIS 候选包（/S），脚本会比对旧 installation-id 并断言单一卸载项
pwsh scripts/uat/install-driver.ps1 -Action install -InstallerPath <TeaCell AI Media Manager_1.0.2_x64-setup.exe>

# 3) 启动截图/UIA 探针，确认是否可读输入框（X-01）
pwsh scripts/uat/launch-and-shot.ps1 -ExePath "$env:LOCALAPPDATA\TeaCell AI Media Manager\teacell_ai_media_manager.exe" -DumpUia

# 4) 按 X-02..X-06 / M-xx 逐项操作并留存截图/证据（可用 orca computer 辅助）

# 5) IME 三条：100% 用当前缩放；150% 先 -Set 150（可能需注销/重登再验），验完 -Restore
pwsh scripts/uat/display-scale.ps1
pwsh scripts/uat/ime-uat.ps1 -ExePath <exe> -Ime MicrosoftPinyin -Scale 100 -InputX 700 -InputY 540
pwsh scripts/uat/ime-uat.ps1 -ExePath <exe> -Ime SogouPinyin -Scale 100 -InputX 700 -InputY 540
pwsh scripts/uat/display-scale.ps1 -Set 150
#   （如系统要求注销/重登，先注销重登，确认 display-scale.ps1 显示 150%）
pwsh scripts/uat/ime-uat.ps1 -ExePath <exe> -Ime SogouPinyin -Scale 150 -InputX <按150%截图重测的坐标>
pwsh scripts/uat/display-scale.ps1 -Restore

# 6) 卸载并断言数据目录未被动、快捷方式/注册表/目录清理（X-05/X-06）
pwsh scripts/uat/install-driver.ps1 -Action uninstall

# 7) 还原旧 1.0.2 安装与数据（先校验备份；-RestoreInstall 才会还原程序本身）
pwsh scripts/uat/backup-restore.ps1 -Mode restore -RestoreInstall
```

> 每步开始前确保应用已退出；`backup-restore.ps1` 与 `install-driver.ps1` 遇到运行中的 `teacell_ai_media_manager`/旧进程会失败并列出 PID，而不是硬杀进程。

## 各脚本要点

### `backup-restore.ps1`

- `-Mode backup`：把 `%APPDATA%\bagertea_ai_media_v2`（含 WAL/shm、隐藏/子目录）复制到 `backup-<时间戳>/data`；复制安装目录到 `install/`；记录 `HKCU\...\Uninstall\TeaCell AI Media Manager`、`HKCU\Software\TeaCell\TeaCell AI Media Manager`、旧「茶馆」HKCU/HKLM 键（含值类型与值）；记录桌面/开始菜单「茶馆」与旧英文名快捷方式；在 `-InstallerCandidatePath`、`%USERPROFILE%\Downloads`、`build-cache\target\x86_64-pc-windows-msvc\release\bundle\nsis` 中找安装包，优先含 `1.0.2` 的，复制到 `installer/` 并记 SHA256。生成 `backup-manifest.json`（相对路径、字节、SHA256、总大小、installation-id、环境、缺口）。
- `-Mode verify`：按 manifest 重算存在性/字节/SHA256（`-SkipHash` 可只比字节）。
- `-Mode restore`：先强制 verify；把当前数据目录移到 `pre-restore-<时间戳>/` 再按备份还原数据并核对哈希；不带 `-RestoreInstall` 时只还原数据并明确记录跳过安装还原（报告里的 `install_restore_skipped` 检查项即此含义）。
- `-RestoreInstall`：优先用当前卸载器 `/S` 卸载新版（轮询卸载键消失），再复制备份的 `install/` 回来、按值类型还原注册表快照与快捷方式，校验 `installation-id.txt`、`DisplayVersion`、快捷方式目标与备份一致。若备份时没有安装包/安装目录，会如实记录。
- 安装包找不到时仍生成备份，但 `installer.found=false`；旧 Tauri 1.0.2 安装包若不在本机，请从 GitHub release v1.0.2 取回后通过 `-InstallerCandidatePath` 传入（Phase 2 前置）。

### `install-driver.ps1`

- `-Action install -InstallerPath <exe>`：记安装包 SHA256/字节/版本；确认应用未运行；`Start-Process -ArgumentList '/S'`（非默认安装目录时追加 `/D=<dir>`，NSIS 要求 /D 在最后且不加引号）；等安装进程退出并轮询安装产物稳定；断言：注册表 `DisplayName`/`DisplayVersion`/`Publisher`/`InstallLocation`/`UninstallString`/`QuietUninstallString`/`MainBinaryName`/`DisplayIcon`、`HKCU\Software\TeaCell\TeaCell AI Media Manager` 默认值、`teacell_ai_media_manager.exe`/`uninstall.exe`/`teacell_bridge.dll`/`ffmpeg.exe`/`ffprobe.exe`/`agent-host`、`installation-id.txt` 为 GUID 且与升级前不同（有旧 id 时）、桌面/开始菜单「茶馆」目标正确、英文名快捷方式不存在、仅一个 HKCU 卸载项且无旧「茶馆」卸载键、无残留进程、数据目录指纹（文件数/总字节/最大 mtime）不变。
- `-Action uninstall`：优先 `%LOCALAPPDATA%\TeaCell AI Media Manager\uninstall.exe`，否则解析 `QuietUninstallString`；`/S` 后轮询卸载键/主程序/卸载器消失；断言注册表/厂商键/目录/快捷方式清理、无残留进程、数据目录指纹不变。`-AllowAlreadyAbsent` 可把「本来就没装」记为通过。
- 注意：W4-B `61dcccd` 起 NSIS 卸载器在静默 `/S` 下会自动结束运行中的主程序、文件删不净时中止并保留卸载项；`install-driver.ps1` 为遵守「先退出应用、不按进程名杀进程」的验证口径，会在调用安装器/卸载器前检查并在 `app_not_running_before_install/uninstall` 失败时直接拒绝执行，不触发卸载器的自动结束逻辑。
- `-Action assert`：只读跑安装态断言（可带 `-PreviousInstallationId` 检查 id 已更新）。

### `display-scale.ps1`

- 无参数：只读输出 `LogPixels`/`Win8DpiScaling`/`WindowMetrics\AppliedDPI` 与推算百分比。
- `-Set 100|150`：先把原始三项（是否存在、原值）写入 `build-cache/uat/display-scale-state.json`，再写 `LogPixels`（96/144）、`Win8DpiScaling=1`、`AppliedDPI`（96/144），广播 `WM_SETTINGCHANGE("WindowMetrics")`。**成功路径不会自动还原**（Phase 2 需要停在 100% 截图）；若写注册表/广播/校验过程中抛错，脚本会在 catch 中自动按已落盘的原始三项恢复并广播，再以失败退出。
- `-Restore`：按状态文件恢复原值（原来不存在的值会删除），广播并核对。
- **重要**：Windows 10/11 部分版本改注册表后需要**注销重登**（或至少重启 Explorer/应用）才会把新 DPI 应用到当前会话；脚本会记录注册表结果并在报告中写明提示，不假装当前会话已变。X-10（搜狗 150%）前请用 `display-scale.ps1` 只读模式确认已到 150%，并重新用 `launch-and-shot.ps1` 截图定位 150% 下的输入框坐标。

### `launch-and-shot.ps1`

- 启动 exe（工作目录为 exe 所在目录，sidecar 才能被发现）→ 等待当前进程的可见主窗口（优先 `FLUTTER_RUNNER_WIN32_WINDOW`）→ 置前/恢复（`SW_RESTORE` + 临时置顶）→ 等 `-SettleMs` → 截取窗口矩形（或 `-WholeScreen`）为 `shot.png` → 可选 `-DumpUia` 导出 `uia-tree.txt`（RawView 深度 ≤12、节点 ≤1500）→ `CloseMainWindow()` 等进程退出（超时后再发 `WM_CLOSE`；`-ForceClose` 才强杀）→ 写 `report.json`。
- `-NoClose` 保持窗口打开供后续手动/`orca computer`/`ime-uat.ps1` 使用。
- **未验证项**：Flutter Windows 的 UIA 树当前是否暴露输入框文本，需要 Phase 2 实跑 `-DumpUia` 确认；脚本对 UIA 失败/只有顶层窗口会如实记录 `uia.available=false` 或极少节点，不伪造。

### `ime-uat.ps1`

- 复用 `prototypes/flutter-spike/scripts/ime-auto.ps1` 已探明的 TSF `ActivateProfile`（微软拼音 `81D4E9C9…/FA550B04…`、搜狗 `E7EA138E…/E7EA138F…`，langid `0x0804`，`TF_IPPMF_FORSESSION`）与 `SendInput` 物理按键；结束时恢复原活动输入法并复查是否与原 CLSID/GUID/langid 一致（`-NoRestoreIme` 可跳过）。`RefreshActive()` 读不到原 TIP 时，脚本直接中止、不切换输入法；只有显式传 `-NoRestoreIme` 才允许继续。
- 序列：点窗口标题栏激活并验证前台（**失败会直接中止，不会继续点输入框或发键**；临时置顶 `HWND_TOPMOST` 在 finally 恢复 `HWND_NOTOPMOST`）→ 点输入框（必须给 `-InputX/-InputY` 物理像素，或先尝试 UIA 找 Edit/Document 控件，失败会提示先用 `launch-and-shot.ps1` 定位）→ 输入 `s,h,i`（`2_composing.png`）→ Enter #1（`3_after_enter1.png`）→ `a` + Esc（`4_after_a.png`、`4_after_escape.png`）→ 再输入 `s,h,i` + 空格（`5_after_space.png`）→ Enter #2（`6_after_enter2.png`）。每步记录前台状态、Win32 焦点类、UIA focused element（ControlType/Name/ValuePattern 文本，若可读）与截图。
- `-Scale 100|150` 为可选防呆：读取 `AppliedDPI` 推算当前百分比，不一致会记失败并提示注销重登后再跑（X-10 用）。
- **真实应用没有 spike 的 `IME_PROBE_LOG`**：判定路径依次为
  1. 先跑 `launch-and-shot.ps1 -DumpUia` 看 Flutter 是否暴露输入框 UIA 文本；若可读，`ime-uat.ps1` 会把每步 UIA value 写进 `report.json`，供自动/人工核对。
  2. 不可读时以 6 张截图为证据（Phase 2 由协调者/orca computer 查看候选窗、输入框内容、是否误发/清空，再记 X-08/X-09/X-10 通过或失败；脚本自身 verdict 永远为 `manual_review_required`）。
  3. 如确实需要自动化文本断言，再考虑给正式包加**最小、仅环境变量开启**的诊断日志（**W4-C Phase 1 不改 `flutter_app/lib/**`**，此处只是给后续授权提供最小方案）：在聊天输入框的 `onChanged`/`TextEditingController` 监听里判断 `Platform.environment['TEACELL_IME_DIAG_LOG']` 非空时才写一行 JSON（`event/text/composingRange/composingText/submitted/lastEvent/ts`）到该路径（例如 `%LOCALAPPDATA%\teacell\ime-diag.log`），无该环境变量时零代码路径变化、零文件写入；正式包不受影响。实现时应放在 UI 输入层（`lib/features/assistant/chat/**`）并用现有 teatest 模式补一条「未设环境变量不写文件」的测试。
- 搜狗 TIP 在共享桌面自动化有已知探针受限史（见 `prototypes/flutter-spike/scripts/ime-auto.ps1` 的 `UNVERIFIED` 记录），Phase 2 如仍出现 `s,h,i` 后无组词态，应如实标「未运行/未验证」并说明原因，不能拿单测冒充。

### `make-test-media.ps1`

- 默认在 `.uat-media/` 生成 `S1`~`S5` 与 `manifest.json`（全部文件相对路径/字节/SHA256）；`-Force` 会先清 `S1..S5` 与 `manifest.json`（自动清 S4 只读属性），拒绝把仓库根当输出目录。已有 manifest 且未加 `-Force` 时直接打印包统计并退出 0。
- S1：30 个 JPG/PNG，混合中文/英文/空格文件名，跨 2024–2026 时间戳；**GPS/拍摄日期 EXIF 未内嵌**（GDI+ 限制，已记入 `gaps`），需要时放真实样本进 `S1/`。
- S2：JPG/PNG/GIF/无 EXIF 截图；有 ffmpeg 时再生成 `mp4_h264.mp4`、`mov_h264.mov`、`webp_still.webp`；HEIC/HEVC/AV1 与 >200MB 长视频不自动生成（`gaps` 明示）；`-IncludeHeavy` 才生成 >20MB 噪声 JPG（8000×6000，耗时/占盘，若仍 <20MB 会如实记 gap）。
- S3：`-S3Count`（默认 1000）个小文件压力包（复制 S1 小图，文件名 `stress_0001.jpg`…）。
- S4：`truncated.jpg`、`zero-byte.jpg`、`fake.txt.jpg`、`readonly.jpg`、`emoji_😀_茶馆.jpg`、`no_extension_茶馆`、12 层深目录 `deep-leaf.jpg`、255 字符文件名（`\\?\` 前缀写入；不支持长路径的环境可能打不开，本身即边界样本；写入失败时退回 184 字符并在 gaps 说明）。
- S5：`base_scene.jpg` + 3 个缩放 + 2 个不同压缩 + 5 张连拍 + 2 张同场景偏移 + 裁剪 + 水平翻转 + `copyA`/`copyB` 完全副本（可验证感知去重与同源组）。
- S4 的 `readonly.jpg` 在 Windows 删除时需先清只读属性；`-Force` 重建已自动处理。

## 清理

```powershell
# 只删生成物（gitignored）
Remove-Item -LiteralPath .uat-media -Recurse -Force   # 若报只读，先清 S4/readonly.jpg 的只读属性或用 make-test-media.ps1 -Force
Remove-Item -LiteralPath build-cache\uat -Recurse -Force
```

`backup-restore.ps1` 的备份是 Phase 2 的还原依据，**真机跑完并确认旧 1.0.2 与新数据都恢复后才可删**，不要提前清空 `build-cache/uat/backups`。
