# 茶馆 Flutter 迁移 F0 探针（flutter-spike）

Batch 0 只验证可运行的最小技术探针，不改动主仓库 `src/`、`src-tauri/`、`package.json`、CI 或文档。所有改动限定在 `prototypes/flutter-spike/**`。

## 结论

- **Windows x64：FRB `=2.13.0` + Flutter 3.50.1（Dart 3.14.0）方案可行**。手控 Cargo 编出 `flutter_spike_bridge.dll`，CMake 钩子拷到 runner 同目录，Dart 经 `RustLib.init()` 成功加载。
- **已实测通过**：rusqlite 打开并断言 SQLite `3.45.0` + schema 读写回环；heif-rs 静态链接 libheif `1.23.1`（x265 编码 + libde265 解码）得到非空 128×96 像素；`StreamSink` 连续 100 帧全部到达 Dart、零丢失、顺序/负载/FNV-1a 校验一致；Rust `Result::Err(String)` 经 FRB 映射为 Dart 侧 String 异常且消息完整；`media_kit` 播放本机生成的 2 秒 MP4，断言 `playing=true`、时长约 2023 ms、播放位置前进。
- **无阻断 FRB 三端方案的问题**，另记录两项环境事实：
  1. Flutter 3.50.1 已废弃 `package:flutter/material.dart`，新建工程与 `flutter analyze` 要求使用 `package:material_ui/material_ui.dart`（`material_ui 1.14.0`）；该依赖已补入 v4 批准白名单。
  2. 交付当时本机未开启 Windows 开发者模式（`AllowDevelopmentWithoutDevLicense=0`），`flutter pub get` 创建插件符号链接报 `ERROR_PRIVILEGE_NOT_HELD (1314)`（该报错仅为控制台输出，未单独留存日志文件）；预建目录联接也会被 `flutter pub get` 的 `force: true` 删除。因此本探针**不引入任何 Flutter 原生插件**：`media_kit` 本身是纯 Dart 包，libmpv 由 `scripts/prepare-libmpv.ps1` 按固定 URL + MD5 下载并手工随 exe 打包（`media_kit_video` / `media_kit_libs_windows_video` 未放进探针 pubspec）。**owner 事后已在本机开启开发者模式（复核时注册表 `AllowDevelopmentWithoutDevLicense=1`）**；探针保持无插件 + 手工打包方案。F3a/F6/F7 若使用 `media_kit_video`、`desktop_drop`、`window_manager` 等插件，在未开启开发者模式的机器/runner 上仍需开启开发者模式、提升权限，或采用同样的手工原生库打包策略。
- **未验证项**：微软拼音 150% 已由真实输入法自动化实测 PASS（见 [`IME_CHECKLIST.md`](IME_CHECKLIST.md) 与 `evidence/ime-auto.log`）；微软拼音 100%（需改系统缩放未执行）与搜狗拼音（自动化在 Enter 前收不到稳定组词态日志）仍 `UNVERIFIED`，macOS/Linux 真机/编译见下方清单，均未编造结果。

## 复现命令与实测证据

环境：Windows x64；Flutter `3.50.1`（`C:\tools\flutter\bin\flutter.bat`）；Dart `3.14.0`；`flutter_rust_bridge_codegen 2.13.0`；Node `v24.19.0`；Cargo/Rust `1.98.1`。

### 1. 一键构建脚本

```powershell
pwsh -File prototypes/flutter-spike/scripts/build.ps1
```

退出码：`0`。依次完成：检查 Flutter 3.50.1 → 调 `scripts/prepare-heif-libraries.mjs` 校验/准备 `src-tauri/native/heif/x86_64-pc-windows-msvc` → `scripts/prepare-libmpv.ps1` → `flutter pub get` → `flutter_rust_bridge_codegen generate --config-file flutter_rust_bridge.yaml --no-dart-fix` → `cargo build --manifest-path rust/Cargo.toml --locked` → `flutter test test/ime_guard_test.dart` → `flutter test integration_test/spike_test.dart -d windows`。

关键输出：

```text
Flutter 3.50.1 confirmed.
HEIF_BINARIES_DIR=C:\Users\33887\orca\workspaces\chabaosucai\flutter-ui\src-tauri\native\heif\x86_64-pc-windows-msvc
test/ime_guard_test.dart: All tests passed! (2 passed)
SPIKE_SQLITE_OK version=3.45.0 schema=42
SPIKE_HEIF_OK libheif=1.23.1 128x96 encoded=916 decoded=49152 nonEmpty=12288
SPIKE_STREAM_OK frames=100 lost=0
SPIKE_ERROR_MAP_OK error=SPIKE_EXPECTED_ERR: boom
SPIKE_MEDIA_KIT_OK durationMs=2023 positionMs=50 statePlaying=true playingEvents=[false, true] durations=[0:00:00.000000, 0:00:02.023219]
All tests passed! (2 integration tests)
F0 spike build and integration probe passed.
```

### 2. 验收命令（规划 §2 F0 原文）

```powershell
npm run prepare-heif-libraries -- --target x86_64-pc-windows-msvc; if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }; $env:HEIF_BINARIES_DIR=(Resolve-Path "src-tauri/native/heif/x86_64-pc-windows-msvc").Path; Push-Location prototypes/flutter-spike; & "C:\tools\flutter\bin\flutter.bat" test integration_test/spike_test.dart -d windows; $rc=$LASTEXITCODE; Pop-Location; exit $rc
```

退出码：`0`。实测输出（节选）：

```text
HEIF libraries already verified: ...\src-tauri\native\heif\x86_64-pc-windows-msvc
√ Built build\windows\x64\runner\Debug\flutter_spike.exe
SPIKE_SQLITE_OK version=3.45.0 schema=42
SPIKE_HEIF_OK libheif=1.23.1 128x96 encoded=916 decoded=49152 nonEmpty=12288
SPIKE_STREAM_OK frames=100 lost=0
SPIKE_ERROR_MAP_OK error=SPIKE_EXPECTED_ERR: boom
SPIKE_MEDIA_KIT_OK durationMs=2023 positionMs=33 statePlaying=true playingEvents=[false, true]
All tests passed!
```

### 3. 负向 HEIF 哈希门禁

```powershell
pwsh -File prototypes/flutter-spike/scripts/negative-heif.ps1
```

脚本退出码：`0`（脚本判定两个负向构建均“预期失败”）；两次 `cargo build` 实际退出码均为 `101`。完整记录在 [`evidence/negative-heif.log`](evidence/negative-heif.log)。

- 用例 1：复制 `HEIF_BINARIES_DIR` 到临时目录并向 `lib/heif.lib` 追加字节，篡改静态库哈希。`cargo build` 退出码 `101`，`build.rs` panic：`HEIF native libraries for x86_64-pc-windows-msvc are missing or unverified...`（同时 heif-rs 报 `Invalid archive member header`）。
- 用例 2：使用篡改后的 manifest（`staticLibrarySha256s.heif.lib` 改为 64 个 `0`），通过 `HEIF_MANIFEST_PATH` 指向临时文件。`cargo build` 退出码 `101`，`build.rs` 在 manifest 哈希比对处 panic，同样输出 “missing or unverified”。

### 4. 静态分析

```powershell
Push-Location prototypes/flutter-spike; & "C:\tools\flutter\bin\flutter.bat" analyze; $rc=$LASTEXITCODE; Pop-Location; exit $rc
```

退出码：`0`（`No issues found!`）。

> 注：脚本与测试用到的 `material_ui 1.14.0` 来自 Flutter 3.50.1 新建工程默认模板，已补入 v4 批准白名单；换成 `package:flutter/material.dart` 会被 analyzer 判 deprecated info 导致退出码 1。

## 探针覆盖点与证据

| 目标 | 实现位置 | 证据 |
|---|---|---|
| SQLite 打开 + 版本断言 | `rust/src/api/probe.rs::probe_sqlite`（rusqlite 0.31 `bundled`） | `sqlite_version()` 与 `rusqlite::version()` 均为 `3.45.0`，schema/UTF-8 中文回环一致；集成测试断言 |
| HEIF 静态解码非空 | `rust/src/api/probe.rs::probe_heif`（heif-rs 26.7，静态链接 `src-tauri/native/heif/x86_64-pc-windows-msvc`） | libheif `1.23.1`；128×96 渐变图编码 916 字节、解码 49,152 字节、`nonEmpty=12288`；集成测试断言 |
| `StreamSink` 100 帧零丢失 | `rust/src/api/probe.rs::stream_frames` + `integration_test/spike_test.dart` | 收到 100/100 帧，`lost=0`，逐帧 `index`/`payload`/`checksum` 一致 |
| Rust `Err(String)` → Dart 异常 | `rust/src/api/probe.rs::probe_err` + `integration_test/spike_test.dart` | `probeErr(message: 'boom')` 在 Dart 侧 catch 到 String 异常且含 `SPIKE_EXPECTED_ERR: boom`；输出 `SPIKE_ERROR_MAP_OK` |
| 负向哈希必败 | `rust/build.rs` + `scripts/negative-heif.ps1` | 两用例 cargo 均退出 `101`，日志见 `evidence/negative-heif.log` |
| `media_kit` 播 MP4 | `integration_test/spike_test.dart`；测试素材 `test_assets/sample.mp4`（ffmpeg 生成，31 KB，H.264+AAC 2s） | `playing=true`、时长 2023 ms、position 前进（33~50 ms）、error 流为空 |
| 中文 IME 最小窗口 + 文字核验表 | `lib/main.dart`、`lib/ime_guard.dart`、`IME_CHECKLIST.md` | 窗口含 DPR/尺寸显示、带 composing 守卫的输入框、提交记录与核验表；widget test 2 条通过（仅逻辑/组件级，**不冒充真机 IME**） |

### HEIF 静态库链接要点

- 探针 `rust/build.rs` 复刻 `src-tauri/build.rs` 的 `verify_heif_binaries()` 校验链：marker `schemaVersion=2`、target/release/asset/大小/静态库 SHA-256/许可证 SHA-256/头文件版本检查；manifest 默认读取 `src-tauri/native/heif-manifest.json`（F0 旧路径，F1 才迁移），可用 `HEIF_MANIFEST_PATH` 指向临时副本做负向测试。
- 探针带 `rust/native/msvc_stl_shim.cpp`（自 `src-tauri/msvc_stl_shim.cpp` 复制），保持与主仓相同的 Windows MSVC STL ABI 兼容链接。
- 根 `.cargo/config.toml` 的 `target-dir`/`jobs`/`HEIF_BINARIES_DIR` 会作用于仓库内子目录；脚本显式传入 `CARGO_TARGET_DIR`/`--target-dir` 与 `HEIF_BINARIES_DIR`，避免污染主仓 `build-cache/` 或落到占位路径。

### media_kit 与 libmpv

- pubspec 锁 `flutter_rust_bridge: 2.13.0`、`media_kit: ^1.2.6`、`material_ui: ^1.14.0`；未引入 `media_kit_video`/`media_kit_libs_windows_video` 插件包，原因见下方“Windows 插件符号链接前置条件”（owner 已开启开发者模式，探针保持无插件方案）。
- `scripts/prepare-libmpv.ps1` 固定 `mpv-dev-x86_64-20230924-git-652a1dd.7z`（URL 固定，MD5 `a832ef24b3a6ff97cd2560b5b9d04cd8`，与 `media_kit_libs_windows_video 1.0.11` 同源），解出 `third_party/libmpv/libmpv-2.dll`（29.8 MB，已 gitignore），由 `windows/runner/teacell_bridge.cmake` 安装到 exe 同目录。
- 仅验证了 `media_kit` 核心播放与时长/位置/播放状态（无视频纹理/VideoController 画面渲染）；`media_kit_video` 画面输出路径留给 F3a/F6 在允许插件的环境补测。

## 未验证项（不编造结果）

### 中文 IME 人工核验表（Windows）

| 输入法 | 系统缩放 | 核验点 | 状态 | 证据 / 说明 |
|---|---|---|---|---|
| 微软拼音 | 100% | 组词中回车不误发、二次回车才提交 | **UNVERIFIED（未执行）** | 需改 Windows 缩放为 100%，本任务未改 owner 设置 |
| 微软拼音 | 150% | 同上（DPR=1.50） | **PASS（自动化驱动真实输入法，2027-01-01）** | `evidence/ime-auto.log`；首回车将原始拼音 `shi` 上屏为普通文本（不提交/不清空/`ignored` 不增），二次回车提交并清空；空格选 `是` 后回车提交中文也已验证 |
| 搜狗拼音 | 100% | 同上 | **UNVERIFIED（自动化受限：搜狗未在 Enter 前提供稳定组词态日志；且未改缩放）** | `evidence/ime-auto.log` |
| 搜狗拼音 | 150% | 同上（DPR=1.50） | **UNVERIFIED（自动化受限：搜狗未在 Enter 前提供稳定组词态日志）** | TSF 切换/焦点/布局校验通过，`SendInput s,h,i` 后 8s 内探针未收到 composing 日志 |

说明：复跑 `pwsh -File scripts/ime-auto.ps1 -Ime All` 生成证据（仅 PASS 或按要求标注 UNVERIFIED 时退出 0）；`test/ime_guard_test.dart` 只验证了 `TextEditingValue.composing` 守卫逻辑与 Flutter 测试输入动作下的组件行为，**不是**真实 IME 结果。候选窗像素因本环境截屏全黑未直接核验，证据边界见 [`IME_CHECKLIST.md`](IME_CHECKLIST.md)。

### macOS / Linux

| 平台 | 探针项 | 状态 | 补证据责任 |
|---|---|---|---|
| macOS（aarch64，`libflutter_spike_bridge.dylib` + `@rpath`） | FRB 2.13.0 + heif-rs 静态库 + rusqlite + StreamSink + media_kit 编译/运行 | **UNVERIFIED（本机无真机）** | F6 三端 CI（`macos-15`）首次补编译与 `flutter test` 证据；B4 真机补 X-01~X-06 |
| Linux（x86_64，`libflutter_spike_bridge.so` + `$ORIGIN/lib`） | 同上（含 libmpv/libgtk 依赖） | **UNVERIFIED（本机无真机）** | F6 三端 CI（`ubuntu-24.04`，装 `libgtk-3-dev libmpv-dev mpv ninja-build pkg-config`）补编译与 `flutter test` 证据；B4 真机补 X-01~X-06 |

## 踩坑与结论摘要

1. **Flutter 3.50.1 默认 UI 包变更**：`flutter create` 模板用 `material_ui`，`package:flutter/material.dart` 被标记 deprecated；`material_ui 1.14.0` 已补入 v4 批准白名单（否则 `flutter analyze` 退出码 1）。
2. **Windows 插件符号链接前置条件（交付时本机未开开发者模式）**：交付当时 `flutter pub get` 在创建 `windows/flutter/ephemeral/.plugin_symlinks` 时返回 `ERROR_PRIVILEGE_NOT_HELD`（控制台输出，未单独留日志文件）；目录联接会被后续 `flutter pub get`（`force: true`）删掉重建。**owner 事后已在本机开启开发者模式（复核时 `AllowDevelopmentWithoutDevLicense=1`）**。探针用“纯 Dart `media_kit` + 手工打包 libmpv”绕过，**FRB 本身不经 Flutter 插件机制，不受此限制影响**。
3. **`flutter_rust_bridge_codegen generate` 需要 `flutter` 在 PATH 且 HEIF 环境变量已设置**：codegen 会调 `cargo check`，必须先设 `HEIF_BINARIES_DIR`（脚本已设）。
4. **生成的 `StreamSink` 位于 `crate::frb_generated::StreamSink`**（codegen 2.13.0 产物），不是 `flutter_rust_bridge::StreamSink`；生成物 `rust/src/frb_generated.rs` 与 `lib/src/rust/**` 已随探针入库。
5. **根 `.cargo/config.toml` 会作用于子目录**：探针脚本显式覆盖 `target-dir`/`HEIF_BINARIES_DIR`，`Cargo.lock` 独立入库（`--locked` 可复现）。
6. **FRB 2.13.0 三端可行判断**：Windows 端从代码生成、静态库链接、动态库加载到 `StreamSink` 100 帧零丢失、Rust `Result::Err(String)` → Dart String 异常映射（`probe_err`）均跑通；三端主要未验证项是动态库命名/加载路径（Windows `.dll`、macOS `.dylib` `@rpath`、Linux `.so` `$ORIGIN/lib`）与 F6 三端 CI 编译，未发现需要改架构的阻断。

## 文件清单（均在 `prototypes/flutter-spike/**`）

- `rust/{Cargo.toml,Cargo.lock,build.rs,src/**,native/msvc_stl_shim.cpp}`：独立 Rust 探针 crate `flutter_spike_bridge`（cdylib + rlib）。
- `flutter_rust_bridge.yaml`、`lib/src/rust/**`：FRB 2.13.0 配置与生成物。
- `lib/main.dart`、`lib/ime_guard.dart`：中文 IME 最小可运行窗口 + 核验表 + `composing.isCollapsed` 守卫。
- `integration_test/spike_test.dart`：Windows 集成测试（SQLite/HEIF/100 帧/Err→Dart 异常/media_kit）。
- `test/ime_guard_test.dart`：IME 守卫逻辑单测 + widget 测试。
- `scripts/{build.ps1,negative-heif.ps1,prepare-libmpv.ps1,ime-auto.ps1}`：可复现脚本（`ime-auto.ps1` 为真实输入法 IME 自动化，证据 `evidence/ime-auto.log`）。
- `windows/CMakeLists.txt`、`windows/runner/teacell_bridge.cmake`：手控 Cargo 动态库与 libmpv 的 runner 拷贝钩子。
- `test_assets/sample.mp4`：ffmpeg 生成的 2 秒 H.264/AAC 测试视频。
- `evidence/negative-heif.log`：负向 HEIF 门禁实测输出与退出码记录。
- `IME_CHECKLIST.md`：人工 IME 核验步骤与回填模板。
