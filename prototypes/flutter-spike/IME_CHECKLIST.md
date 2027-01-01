# F0 中文 IME 核验表（Windows）

> **当前状态（2027-01-01）**：微软拼音 150% 已由真实输入法自动化实测 PASS（证据 `evidence/ime-auto.log`）；微软拼音 100% 未测（需改 owner 系统缩放，未改，标 `UNVERIFIED`）；搜狗拼音 100%/150% 因自动化在 Enter 前收不到稳定组词态，标 `UNVERIFIED（自动化受限：原因见下表）`。
> 所有 PASS 均来自探针应用真实写入 `IME_PROBE_LOG` 的 JSON 状态日志，未根据推测填表。

## 前置与自动化复跑

1. 在 `prototypes/flutter-spike` 执行 `pwsh -File scripts/build.ps1` 生成探针 exe（脚本末尾会重新 `flutter build windows --debug` 产出运行 `lib/main.dart` 的 exe）。
2. 自动化脚本（PowerShell + C# P/Invoke，无新增依赖）：

   ```powershell
   pwsh -File scripts/ime-auto.ps1 -Ime All
   # 可选：-Ime MicrosoftPinyin|SogouPinyin，-ExePath <exe>，-EvidencePath <log>
   ```

   脚本流程：捕获并随后恢复原 TIP → TSF `ITfInputProcessorProfileMgr::ActivateProfile(profileType=1, langid=0x0804, clsid, guidProfile, NULL, TF_IPPMF_FORSESSION)` 切换并 `GetActiveProfile(GUID_TFCAT_TIP_KEYBOARD)` 精确校验 + `GetKeyboardLayout` 校验 `0x08040804` → 等待桌面空闲后可见启动 exe（`ShowWindow`+置顶/标题栏点击前台化）→ 点击输入框（逻辑 `(350,190)×dpr`）→ `SendInput` 发送 `s,h,i` 并等待组词态 → 第一次 Enter 后等 300ms 读日志断言 (a) 不再是纯拼音组词态/或出现中文、(b) `submitted` 为空、(c) 文本未清空、(d) 继续发送 `a` 仍产生新状态并记录 `ignored` 是否增加 → Escape 还原普通文本后第二次 Enter 断言 `submitted` 出现且输入框清空 → companion：`shi` + 空格选中文候选 → Enter 断言中文进入 `submitted` 且清空。结束时关闭探针并恢复原始 TIP。
3. 结果写入 `evidence/ime-auto.log`（含每组激活/校验、逐条检查 PASS/FAIL/UNVERIFIED、原始 JSON 日志节选）；仅当所有组为 PASS 或按要求标注 UNVERIFIED 时退出码为 0，硬失败退出码 1。

## 实测结果（2027-01-01，自动化驱动真实输入法）

系统当时实际缩放为 **150%**（app `first_frame`：`dpr=1.5`，逻辑窗口 1265.33×682.67，物理客户区 1898×1024，`GetDpiForWindow=144`）。**未修改 owner 的系统缩放**。

| 输入法 | 系统缩放 | 场景 | 状态 | 实际结果 | 证据路径 | 执行方式/日期 |
|---|---|---|---|---|---|---|
| 微软拼音 | 100% | `shi` 组词态回车确认候选不误发；再次回车才提交 | **UNVERIFIED（未执行）** | 需把 Windows 缩放临时改为 100% 并重启探针；本任务不得改 owner 系统设置，未执行 | — | 自动化未执行 / 2027-01-01 |
| 微软拼音 | 150% | 同上（确认 DPR=1.50、无布局溢出/候选窗遮挡异常） | **PASS** | TSF 激活精确匹配（`clsid=81d4e9c9…`、`guid=fa550b04…`），HKL `0x08040804`，前台 `FLUTTERVIEW` 焦点。`s/h/i` 进入组词态 `composingRange=[0,3] composingText="shi"`。**第一次回车后 300ms**：`text="shi"`、`composingRange=null`（组词态已折叠，实际是输入法把原始拼音 `shi` 上屏为普通文本，并非中文候选）、`submitted=[]`、文本未清空、`ignored` 仍为 0（回车被输入法消费，未到 Flutter 守卫，未误发）。随后发 `a` 得到 `text="shia" composingRange=[3,4]`（仍能接收输入），Escape 还原为 `text="shi" composingRange=null`。**第二次回车**：`event="submitted" text="" composingRange=null submitted=["shi"] lastEvent="已提交：shi"`。**companion**：再次输入 `shi` 组词态按空格 → `text="是" composingRange=null`；按回车 → `submitted=["是","shi"]`、输入框清空。DPR=1.5 日志全程如此。 | `evidence/ime-auto.log` | 自动化驱动（真实微软拼音）/ 2027-01-01 |
| 搜狗拼音 | 100% | 同上 | **UNVERIFIED（自动化受限：搜狗拼音未在 Enter 前提供稳定组词态日志；且 100% 缩放未改系统设置）** | TSF 切换到搜狗（`clsid=e7ea138e…`、`guid=e7ea138f…`）校验 PASS、HKL `0x08040804`、前台与 `FLUTTERVIEW` 焦点均 PASS；但 `SendInput` 发送 `s,h,i` 后 8s 内 `IME_PROBE_LOG` 未产生任何 `changed/composing` 事件，Flutter 侧未收到可等待的组词态，无法按脚本断言 a–d。另：探索性运行中同探针在 Enter 按下时出现约 3ms 的 `composingRange=[0,3] composingText="shi"` 随即折叠为 `text="shi" composingRange=null`，之后继续输入 `a` 未产生新日志，未能稳定闭合自动化流程。 | `evidence/ime-auto.log`（脚本失败/UNVERIFIED 原始日志节选） | 自动化驱动（真实搜狗拼音）诊断 / 2027-01-01 |
| 搜狗拼音 | 150% | 同上（确认 DPR=1.50） | **UNVERIFIED（自动化受限：同上，搜狗拼音未在 Enter 前提供稳定组词态日志）** | 同上；系统实际 DPR=1.5，但搜狗流程未能在脚本中跑到 Enter#1 之后的断言 | `evidence/ime-auto.log` | 自动化驱动（真实搜狗拼音）诊断 / 2027-01-01 |

### 实测行为与预期差异（重要）

- 真实微软拼音（当前机器默认设置）在组词态按 **Enter** 是“回车上屏英文/编码”，把原始拼音 `shi` 作为普通文本上屏，**不是**把候选中文确认上屏；随后 `composing` 为 `null`，真正的中文候选需按空格选择（实测首候选 `是`）。因此清单原“回车确认候选词得到中文”的预期与实际不符，本表按实际行为记录。
- 核心安全要求已实测满足：第一次 Enter 时 `submitted` 不新增、文本不清空、不误提交；且该 Enter 在组词态被输入法消费，`ignored` 不增加（未到达 Flutter 的组词守卫分支）；第二次 Enter 才触发 `submitted` 并清空。空格选中文后 Enter 提交中文的路径也通过 companion 验证。

## 证据边界（未验证项）

- **候选窗像素/输入法版本 UI 未直接核验**：本环境截屏全黑，脚本不依赖截图；候选是否存在以日志 `composingRange/composingText` 及文本变化为证据。候选窗的视觉遮挡/溢出仍待人工目视或用可用截图能力补核。
- **100% 缩放两行未执行**：需要改系统缩放并重启，本任务明确不改 owner 系统设置、不注销。
- **搜狗拼音完整场景未自动化通过**：上述卡点已如实标注 `UNVERIFIED（自动化受限：原因）`，未编造 PASS。

## 自动化对照（非真机 IME）

`test/ime_guard_test.dart` 已验证：

- `shouldSubmitIme` 仅在 `composing.isCollapsed` 且文本非空时返回 true；
- widget 测试中先注入 composing 的 `shi` 文本再触发 `TextInputAction.done`（回车动作）不会提交且保留文本；把 composing 置空后再触发才会进入已提交列表。

该结果仅证明 Flutter 侧守卫代码正确，**不能替代**微软拼音/搜狗在真实 Windows 输入法框架下的组词回车行为核验。
