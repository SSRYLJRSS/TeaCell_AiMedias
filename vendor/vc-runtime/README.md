# Vendored VC143 x64 runtime

本目录固定提交了 Windows x64 应用所需的 10 个 VC143 运行库 DLL，供
`scripts/windows-vc-runtime.mjs` 在准备 Agent Host 打包资源时使用。CI 与开发机因此使用同一份文件，
不再取决于 runner 上安装的是哪个 Visual Studio 版本。

## 来源

- 来源路径：`C:\Program Files (x86)\Microsoft Visual Studio\2022\BuildTools\VC\Redist\MSVC\14.44.35112\x64\Microsoft.VC143.CRT\`
- 来源：Visual Studio Build Tools 2022 的 x64 Visual C++ Redistributable（目录名 `14.44.35112`）
- 实际 FileVersion：`14.44.35211.0`（目录名与文件版本不相等，不要用目录名推断版本）
- 文件清单与逐文件字节数/SHA-256：`scripts/windows-vc-runtime.mjs` 的 `WINDOWS_VC_RUNTIME_FILES`
  与 `WINDOWS_VC_RUNTIME_PIN`

## 为什么入库

`prepare-agent-host` 在 Windows CI 的 `windows-latest` runner 上曾因 runner 安装的 Visual Studio
版本不同而无法通过 pin 校验。把同一组官方签名 DLL 纳入仓库后，CI 与开发机使用完全相同的字节；
签名、版本、字节数与 SHA-256 的校验强度保持不变。

## 许可证

这些是 Microsoft 官方签名的 Visual C++ Redistributable 运行库文件，不是项目自制二进制。
允许随使用 Visual Studio 构建的应用再分发，条件见
[`LICENSES/Microsoft-VC-Runtime.txt`](../../LICENSES/Microsoft-VC-Runtime.txt)。

## 校验

`validateVCRuntimeInventory` 对每个文件同时校验 FileVersion、字节数、SHA-256、Microsoft 签名与
签名者，并在签名检查后重新读取文件确认未被替换或改动。**任何文件被修改都会让校验失败**；
不要手工编辑或以其他版本的 DLL 替换这里的文件。

## 刷新

升级 pin 时：

1. 从目标 Visual Studio Build Tools 的 `...\MSVC\<版本>\x64\Microsoft.VC143.CRT\` 复制这 10 个 DLL
   覆盖本目录；
2. 用 `Get-AuthenticodeSignature` 确认全部为 `Valid`，记录 `VersionInfo.FileVersion`；
3. 重新计算每个文件的字节数与 SHA-256，更新 `scripts/windows-vc-runtime.mjs` 的
   `WINDOWS_VC_RUNTIME_PIN`；
4. 同步更新测试、`docs/PLATFORM.md` 与 `LICENSES/Microsoft-VC-Runtime.txt` 中的版本说明；
5. 重新运行 `npm run test:tooling` 与
   `npm run prepare-agent-host -- --target x86_64-pc-windows-msvc`。
