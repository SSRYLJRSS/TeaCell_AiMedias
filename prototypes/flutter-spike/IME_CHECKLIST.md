# F0 中文 IME 人工核验表（Windows）

> **当前状态：全部 UNVERIFIED（未人工操作）**。本机探针只自动跑了 `composing.isCollapsed` 守卫逻辑的 widget test，不构成真机输入法结果。
> 责任：QA / owner 在 Windows 真机执行后回填“实际结果/证据/日期”。

## 前置

1. 在 `prototypes/flutter-spike` 执行：
   ```powershell
   pwsh -File scripts/build.ps1
   & "C:\tools\flutter\bin\flutter.bat" run -d windows -t lib/main.dart
   ```
   或直接运行已生成的 `build\windows\x64\runner\Debug\flutter_spike.exe`（若使用编译产物需先完成 `scripts/build.ps1`）。
2. 窗口顶部应显示 `设备像素比 DPR` 与逻辑窗口尺寸；下方是带 `Key: ime_input` 的输入框、最后事件、`composing` 状态、忽略组词回车次数、已提交列表和本核验表。
3. 系统缩放分别设为 100% 和 150%：Windows 设置 → 系统 → 屏幕 → 缩放；每次切换后重启窗口并确认顶部 DPR 分别为 1.00 与 1.50（或系统对应值）。

## 每个场景的操作步骤

1. 清空记录（按钮“清空记录”），点击输入框聚焦。
2. 切换到目标输入法（微软拼音或搜狗拼音）。
3. 输入 `shi`（或 `ceshi`）并保持**组词/候选态**（候选条仍显示、`composing: active(...)`）。
4. 按一次回车确认候选词：
   - 预期：组合文本提交到输入框显示中文（如“是/测试”），但**不新增已提交条目、不清空文本、不丢焦点**；`忽略组词回车次数` 可能增加（若回车事件到达 Flutter 时仍处于 composing），或输入法直接消费回车。
   - 禁止结果：已提交列表出现半成品拼音（如 `shi`）、文本被清空、焦点丢失。
5. 再按一次回车（此时 `composing: collapsed`）：
   - 预期：当前中文文本进入“已提交”列表并清空输入框 `最后事件：已提交：<文本>`。
6. 记录：输入法版本号、DPR、第 4/5 步实际结果、截图/录屏路径、执行人、日期。

## 核验表（回填用）

| 输入法 | 系统缩放 | 场景 | 状态 | 实际结果（人工执行后填） | 证据路径 | 执行人/日期 |
|---|---|---|---|---|---|---|
| 微软拼音 | 100% | `shi` 组词态回车确认候选不误发；再次回车才提交 | **UNVERIFIED（未人工操作）** | 待填 | 待填 | 待填 |
| 微软拼音 | 150% | 同上（确认 DPR=1.50、无布局溢出/候选窗遮挡异常） | **UNVERIFIED（未人工操作）** | 待填 | 待填 | 待填 |
| 搜狗拼音 | 100% | 同上 | **UNVERIFIED（未人工操作）** | 待填 | 待填 | 待填 |
| 搜狗拼音 | 150% | 同上（确认 DPR=1.50） | **UNVERIFIED（未人工操作）** | 待填 | 待填 | 待填 |

## 自动化对照（非真机 IME）

`test/ime_guard_test.dart` 已验证：

- `shouldSubmitIme` 仅在 `composing.isCollapsed` 且文本非空时返回 true；
- widget 测试中先注入 composing 的 `shi` 文本再触发 `TextInputAction.done`（回车动作）不会提交且保留文本；把 composing 置空后再触发才会进入已提交列表。

该结果仅证明 Flutter 侧守卫代码正确，**不能替代**微软拼音/搜狗在真实 Windows 输入法框架下的组词回车行为核验。
