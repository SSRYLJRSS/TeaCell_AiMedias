/* global process */
import { createHash } from 'node:crypto';
import { execFileSync } from 'node:child_process';
import { copyFileSync, existsSync, lstatSync, mkdirSync, mkdtempSync, readFileSync, readdirSync, renameSync, rmSync, writeFileSync, constants as fsConstants } from 'node:fs';
import { dirname, join, resolve } from 'node:path';
import { fileURLToPath } from 'node:url';

export const WINDOWS_VC_RUNTIME_FILES = Object.freeze([
  'concrt140.dll',
  'msvcp140.dll',
  'msvcp140_1.dll',
  'msvcp140_2.dll',
  'msvcp140_atomic_wait.dll',
  'msvcp140_codecvt_ids.dll',
  'vccorlib140.dll',
  'vcruntime140.dll',
  'vcruntime140_1.dll',
  'vcruntime140_threads.dll',
]);

export const WINDOWS_VC_RUNTIME_PIN = Object.freeze({
  version: '14.44.35211.0',
  packageSha256: 'cc0ff0eb1dc3f5188ae6300faef32bf5beeba4bdd6e8e445a9184072096b713b',
  files: Object.freeze({
    'concrt140.dll': Object.freeze({ bytes: 324208, sha256: '2405355f0a58067b258f8df33c327e3a3d716eaac5a3a5aebb757842d85bd376' }),
    'msvcp140.dll': Object.freeze({ bytes: 557728, sha256: '0f885b509a685d2bbfa652fed26b5fb31d88fbdab0a978c641d1c7b8aa460aa9' }),
    'msvcp140_1.dll': Object.freeze({ bytes: 35952, sha256: 'bfad5aef4c63a669e3c140655cdfdf395b6c979b400a447bd5dcb65ed8826c3d' }),
    'msvcp140_2.dll': Object.freeze({ bytes: 280200, sha256: '3ea06f0ee098b4823cb79599df3780e7f23cce52c19aac31d2a0d47efe33a5e9' }),
    'msvcp140_atomic_wait.dll': Object.freeze({ bytes: 50304, sha256: '640b2aefced484d0368eea5bdd06addd0658a3a70a49256e560d6923b404a479' }),
    'msvcp140_codecvt_ids.dll': Object.freeze({ bytes: 31872, sha256: 'f2069a52880ec885ee7f0511186100eb7fada0411a2b4948fafea7735b878a18' }),
    'vccorlib140.dll': Object.freeze({ bytes: 352384, sha256: '19839407c3fdbc824e5bce189bf68ddf8097f12ec28b757797ffa0415c144ddd' }),
    'vcruntime140.dll': Object.freeze({ bytes: 124544, sha256: 'd5e4d9a3e835fa679450145d6a7d94e36573a509317111904d9b3712c30d9066' }),
    'vcruntime140_1.dll': Object.freeze({ bytes: 49792, sha256: '1f2d41c4aa5db0bc33ebf7b66d72943a817d7ce6cbe880502a9403823633093f' }),
    'vcruntime140_threads.dll': Object.freeze({ bytes: 38528, sha256: '219915cf20822f34d5e7c1fdd4e21ae7f3396881096c51036225fb8f84b47afa' }),
  }),
});

const REPOSITORY_ROOT = resolve(dirname(fileURLToPath(import.meta.url)), '..');
export const VENDORED_VC_RUNTIME_DIRECTORY = resolve(REPOSITORY_ROOT, 'vendor', 'vc-runtime', 'x64');

const fail = (message) => { throw new Error(`[vc-runtime] ${message}`); };
const sha256 = (value) => createHash('sha256').update(value).digest('hex');
const isSha256 = (value) => typeof value === 'string' && /^[a-f0-9]{64}$/iu.test(value);
const isMicrosoftSigner = (value) => typeof value === 'string' && /(?:^|,\s*)O=Microsoft Corporation(?:,|$)/iu.test(value);
const samePath = (left, right) => resolve(left).toLowerCase() === resolve(right).toLowerCase();
const isCompleteCrtDirectory = (directory) =>
  existsSync(directory) && WINDOWS_VC_RUNTIME_FILES.every(name => existsSync(join(directory, name)));

export function validateVCRuntimeInventory(inventory, pin = WINDOWS_VC_RUNTIME_PIN) {
  const source = inventory?.source;
  if (inventory?.schemaVersion !== 1 || (source !== 'installed' && source !== 'vendored') ||
      inventory.version !== pin.version || !/^14\.\d+\.\d+\.\d+$/u.test(inventory.version)) {
    fail('Microsoft VC Runtime inventory version or schema is invalid');
  }
  if (source === 'installed') {
    const packageInfo = inventory.package;
    if (packageInfo?.version !== inventory.version || packageInfo.signatureStatus !== 'Valid' ||
        !isMicrosoftSigner(packageInfo.signer) || !isSha256(packageInfo.sha256) ||
        packageInfo.sha256.toLowerCase() !== pin.packageSha256 ||
        !Number.isSafeInteger(packageInfo.bytes) || packageInfo.bytes <= 0) {
      fail('Microsoft VC Redistributable package signature, version, or SHA256 is invalid');
    }
  } else if (inventory.package !== undefined) {
    fail('vendored Microsoft VC Runtime inventory must not declare a Redistributable package');
  }
  if (!Array.isArray(inventory.files) || inventory.files.length !== WINDOWS_VC_RUNTIME_FILES.length) {
    fail('Microsoft VC Runtime inventory must contain the complete x64 CRT file set');
  }
  const filesByName = new Map(inventory.files.map(file => [file?.name?.toLowerCase(), file]));
  if (filesByName.size !== WINDOWS_VC_RUNTIME_FILES.length ||
      WINDOWS_VC_RUNTIME_FILES.some(name => !filesByName.has(name))) {
    fail('Microsoft VC Runtime inventory has missing, duplicate, or unexpected files');
  }
  const files = WINDOWS_VC_RUNTIME_FILES.map(name => filesByName.get(name));
  for (const file of files) {
    const expected = pin.files[file.name.toLowerCase()];
    if (file.version !== inventory.version || file.signatureStatus !== 'Valid' ||
        !isMicrosoftSigner(file.signer) || !isSha256(file.sha256) ||
        !expected || file.bytes !== expected.bytes || file.sha256.toLowerCase() !== expected.sha256 ||
        !Number.isSafeInteger(file.bytes) || file.bytes <= 0 || typeof file.path !== 'string') {
      fail(`Microsoft VC Runtime file is untrusted or inconsistent: ${file.name}`);
    }
    const info = lstatSync(file.path);
    if (!info.isFile() || info.isSymbolicLink() || info.size !== file.bytes ||
        sha256(readFileSync(file.path)) !== file.sha256.toLowerCase()) {
      fail(`Microsoft VC Runtime file changed after signature inspection: ${file.name}`);
    }
  }
  return {
    version: inventory.version,
    source,
    package: source === 'installed' ? inventory.package : null,
    files,
  };
}

export function stageVCRuntimeInventory(validated, repositoryRoot) {
  const cacheParent = join(repositoryRoot, 'artifacts', 'agent-runtime');
  // installed 缓存键保持包摘要，兼容已有缓存；vendored 没有安装包，用文件摘要集合做内容地址。
  const cacheIdentity = validated.source === 'installed'
    ? validated.package.sha256.slice(0, 12)
    : `vendored-${sha256(validated.files.map(file => `${file.name}:${file.sha256.toLowerCase()}`).join('\n')).slice(0, 12)}`;
  const cacheDirectory = join(cacheParent, `vc-runtime-${validated.version}-${cacheIdentity}`);
  const marker = validated.source === 'installed'
    ? {
      schemaVersion: 1,
      version: validated.version,
      packageBytes: validated.package.bytes,
      packageSha256: validated.package.sha256,
      files: Object.fromEntries(validated.files.map(file => [file.name, file.sha256])),
    }
    : {
      schemaVersion: 1,
      source: 'vendored',
      version: validated.version,
      files: Object.fromEntries(validated.files.map(file => [file.name, file.sha256])),
    };
  const markerText = `${JSON.stringify(marker, null, 2)}\n`;
  const markerPath = join(cacheDirectory, 'manifest.json');
  const verifyCache = () => {
    const markerInfo = lstatSync(markerPath);
    if (!markerInfo.isFile() || markerInfo.isSymbolicLink() || readFileSync(markerPath, 'utf8') !== markerText) {
      fail(`existing VC Runtime cache is unowned or changed; preserved without overwrite: ${cacheDirectory}`);
    }
    const expectedEntries = [...WINDOWS_VC_RUNTIME_FILES, 'manifest.json'].sort();
    const actualEntries = readdirSync(cacheDirectory).sort();
    if (JSON.stringify(actualEntries) !== JSON.stringify(expectedEntries)) {
      fail(`existing VC Runtime cache has unexpected entries; preserved without overwrite: ${cacheDirectory}`);
    }
    for (const file of validated.files) {
      const cachedPath = join(cacheDirectory, file.name);
      const info = lstatSync(cachedPath);
      if (!info.isFile() || info.isSymbolicLink() || info.size !== file.bytes ||
          sha256(readFileSync(cachedPath)) !== file.sha256.toLowerCase()) {
        fail(`existing VC Runtime cache file changed; preserved without overwrite: ${file.name}`);
      }
    }
  };

  mkdirSync(cacheParent, { recursive: true });
  const parentInfo = lstatSync(cacheParent);
  if (!parentInfo.isDirectory() || parentInfo.isSymbolicLink()) fail(`VC Runtime cache path is not a regular directory: ${cacheParent}`);
  if (existsSync(cacheDirectory)) {
    const info = lstatSync(cacheDirectory);
    if (!info.isDirectory() || info.isSymbolicLink()) fail(`existing VC Runtime cache is not a regular directory: ${cacheDirectory}`);
    verifyCache();
  } else {
    const stage = mkdtempSync(join(cacheParent, '.vc-runtime-stage-'));
    try {
      for (const file of validated.files) copyFileSync(file.path, join(stage, file.name), fsConstants.COPYFILE_EXCL);
      writeFileSync(join(stage, 'manifest.json'), markerText, { flag: 'wx' });
      for (const file of validated.files) {
        const stagedPath = join(stage, file.name);
        if (sha256(readFileSync(stagedPath)) !== file.sha256.toLowerCase()) fail(`staged VC Runtime file changed during copy: ${file.name}`);
      }
      try {
        renameSync(stage, cacheDirectory);
      } catch (error) {
        if (!existsSync(cacheDirectory)) throw error;
        const info = lstatSync(cacheDirectory);
        if (!info.isDirectory() || info.isSymbolicLink()) throw error;
        verifyCache();
        rmSync(stage, { recursive: true, force: true });
      }
    } catch (error) {
      if (existsSync(stage)) rmSync(stage, { recursive: true, force: true });
      fail(`could not stage verified VC Runtime files: ${error.message}`);
    }
  }
  return {
    directory: cacheDirectory,
    ...validated,
    files: validated.files.map(file => ({ ...file, sourcePath: file.path, path: join(cacheDirectory, file.name) })),
  };
}

function vswhereInstallationPaths() {
  const programFilesX86 = process.env['ProgramFiles(x86)'] ?? 'C:\\Program Files (x86)';
  const vswhere = join(programFilesX86, 'Microsoft Visual Studio', 'Installer', 'vswhere.exe');
  if (!existsSync(vswhere)) return [];
  try {
    // `-all`：GitHub runner 同时装有 VS Enterprise 与 Build Tools，只有其中一个
    // 可能带完整的 VC Redist 包；只看 `-latest` 会漏掉另一个。
    return execFileSync(vswhere, [
      '-all', '-products', '*', '-requires', 'Microsoft.VisualStudio.Component.VC.Tools.x86.x64', '-property', 'installationPath',
    ], { encoding: 'utf8', windowsHide: true })
      .split(/\r?\n/u)
      .map(path => path.trim())
      .filter(Boolean);
  } catch (error) {
    fail(`vswhere could not locate the installed MSVC toolchain: ${error.message}`);
  }
}

const isVersionDirectoryName = (name) => /^\d+(?:\.\d+){2,3}$/u.test(name);
const newestFirst = (left, right) => right.localeCompare(left, undefined, { numeric: true });

/**
 * 定位 VC143 x64 CRT 目录与（仅 installed 来源）配套的 `vc_redist.x64.exe`。
 *
 * 顺序：显式 `TEACELL_VC_RUNTIME_DIR` → 仓库内 `vendor/vc-runtime/x64` →
 * 安装器导出的 `VCToolsRedistDir` → vswhere 找到的 `VC\Redist\MSVC`。
 * `source` 显式区分 `vendored`（仓库副本，无安装包）与 `installed`（本机 VS，
 * 需同时校验 `vc_redist.x64.exe`）。版本目录名（如 `14.44.35112`）与文件版本
 * （如 `14.44.35211.0`）并不相等，且新版 VS 的目录布局可能把 redist 包放在
 * 不同层级，因此**不再用 CRT 路径硬拼包路径**：优先选 CRT 同版本目录里的包，
 * 否则在 MSVC 根下按版本从高到低 glob，最后回退到不区分版本的根级包。
 */
export function locateWindowsVCRuntime({ vendoredDirectory = VENDORED_VC_RUNTIME_DIRECTORY } = {}) {
  const searched = [];
  const roots = [];
  const addRoot = (root, source) => {
    if (!root) return;
    const resolved = resolve(root);
    searched.push(`${source}: ${resolved}`);
    if (existsSync(resolved)) roots.push(resolved);
  };

  const vendored = resolve(vendoredDirectory);
  const explicit = process.env.TEACELL_VC_RUNTIME_DIR;
  if (explicit) addRoot(explicit, 'TEACELL_VC_RUNTIME_DIR');
  searched.push(`vendored repository copy: ${vendored}`);
  if (isCompleteCrtDirectory(vendored)) roots.push(vendored);
  if (process.env.VCToolsRedistDir) addRoot(process.env.VCToolsRedistDir, 'VCToolsRedistDir');
  for (const installation of vswhereInstallationPaths()) {
    addRoot(join(installation, 'VC', 'Redist', 'MSVC'), `vswhere installationPath (${installation})`);
  }
  const uniqueRoots = [...new Set(roots)];

  const crtCandidates = [];
  for (const root of uniqueRoots) {
    if (samePath(root, vendored)) {
      crtCandidates.push(vendored);
      continue;
    }
    const lower = root.toLowerCase();
    if (lower.endsWith('microsoft.vc143.crt')) {
      crtCandidates.push(root);
      continue;
    }
    const direct = lower.endsWith('x64')
      ? join(root, 'Microsoft.VC143.CRT')
      : join(root, 'x64', 'Microsoft.VC143.CRT');
    if (existsSync(direct)) crtCandidates.push(resolve(direct));
    const versioned = readdirSync(root, { withFileTypes: true })
      .filter(entry => entry.isDirectory() && isVersionDirectoryName(entry.name))
      .map(entry => join(root, entry.name, 'x64', 'Microsoft.VC143.CRT'))
      .filter(existsSync)
      .sort(newestFirst)
      .map(path => resolve(path));
    crtCandidates.push(...versioned);
  }
  const complete = [...new Set(crtCandidates)].filter(isCompleteCrtDirectory);
  const crtDirectory = complete[0];
  if (!crtDirectory) {
    const searchedList = [...searched, ...[...new Set(crtCandidates)].map(path => `CRT candidate: ${path}`)];
    fail(
      'signed x64 VC143 runtime files were not found; restore vendor/vc-runtime/x64, install the Visual C++ Redistributable component with Visual Studio Build Tools, or set TEACELL_VC_RUNTIME_DIR'
      + `\nsearched:\n${searchedList.map(entry => `  - ${entry}`).join('\n')}`,
    );
  }
  const source = samePath(crtDirectory, vendored) ? 'vendored' : 'installed';
  if (source === 'vendored') return { crtDirectory, packagePath: null, source };

  const packageCandidates = [];
  const versionRootOf = (directory) => {
    const lower = directory.toLowerCase();
    if (lower.endsWith('microsoft.vc143.crt')) return dirname(dirname(directory));
    if (lower.endsWith('x64')) return dirname(directory);
    return directory;
  };
  // 与选中的 CRT 同一版本目录的包最可信：两者版本必须一致（见 inventory 校验）。
  packageCandidates.push(join(versionRootOf(crtDirectory), 'vc_redist.x64.exe'));
  for (const root of uniqueRoots) {
    const base = versionRootOf(root);
    // 兼容不同 VS 版本的布局：版本根、其父级 `VC\Redist`、根级与版本级 `x64` 子目录。
    packageCandidates.push(join(base, 'vc_redist.x64.exe'));
    packageCandidates.push(join(dirname(base), 'vc_redist.x64.exe'));
    packageCandidates.push(join(base, 'x64', 'vc_redist.x64.exe'));
    if (existsSync(base)) {
      const versioned = readdirSync(base, { withFileTypes: true })
        .filter(entry => entry.isDirectory() && isVersionDirectoryName(entry.name))
        .map(entry => entry.name)
        .sort(newestFirst);
      for (const name of versioned) {
        packageCandidates.push(join(base, name, 'vc_redist.x64.exe'));
        packageCandidates.push(join(base, name, 'x64', 'vc_redist.x64.exe'));
      }
    }
  }
  const uniquePackages = [...new Set(packageCandidates.map(path => resolve(path)))];
  const packagePath = uniquePackages.find(existsSync);
  if (!packagePath) {
    fail(
      'the signed x64 VC Redistributable package (vc_redist.x64.exe) was not found next to the MSVC redistributable layout'
      + `\nsearched:\n${uniquePackages.map(path => `  - ${path}`).join('\n')}`
      + `\nCRT directory: ${crtDirectory}`,
    );
  }
  const packageInfo = lstatSync(packagePath);
  if (!packageInfo.isFile() || packageInfo.isSymbolicLink()) {
    fail(`vc_redist.x64.exe is not a regular file: ${packagePath}`);
  }
  return { crtDirectory, packagePath, source };
}

function inventoryScript(source) {
  const fileInventory = [
    "$names = @('" + WINDOWS_VC_RUNTIME_FILES.join("','") + "')",
    '$files = @(foreach ($name in $names) {',
    '  $path = Join-Path $root $name',
    '  $item = Get-Item -LiteralPath $path',
    '  $signature = Get-AuthenticodeSignature -LiteralPath $path',
    '  [pscustomobject]@{ name = $name; path = $item.FullName; version = $item.VersionInfo.FileVersion; bytes = $item.Length; sha256 = (Get-FileHash -LiteralPath $path -Algorithm SHA256).Hash.ToLowerInvariant(); signatureStatus = $signature.Status.ToString(); signer = $signature.SignerCertificate.Subject }',
    '})',
  ];
  const header = [
    "$ErrorActionPreference = 'Stop'",
    '$root = $env:TEACELL_VC_RUNTIME_DIR',
  ];
  if (source === 'installed') {
    return [
      ...header,
      '$packagePath = $env:TEACELL_VC_REDIST_PACKAGE',
      '$package = Get-Item -LiteralPath $packagePath',
      '$packageSignature = Get-AuthenticodeSignature -LiteralPath $packagePath',
      ...fileInventory,
      '[pscustomobject]@{ schemaVersion = 1; source = \'installed\'; version = (Get-Item -LiteralPath (Join-Path $root "msvcp140.dll")).VersionInfo.FileVersion; package = [pscustomobject]@{ version = $package.VersionInfo.FileVersion; bytes = $package.Length; sha256 = (Get-FileHash -LiteralPath $packagePath -Algorithm SHA256).Hash.ToLowerInvariant(); signatureStatus = $packageSignature.Status.ToString(); signer = $packageSignature.SignerCertificate.Subject }; files = $files } | ConvertTo-Json -Depth 5 -Compress',
    ].join('\n');
  }
  return [
    ...header,
    ...fileInventory,
    '[pscustomobject]@{ schemaVersion = 1; source = \'vendored\'; version = (Get-Item -LiteralPath (Join-Path $root "msvcp140.dll")).VersionInfo.FileVersion; files = $files } | ConvertTo-Json -Depth 5 -Compress',
  ].join('\n');
}

export function loadWindowsVCRuntime() {
  if (process.platform !== 'win32' || process.arch !== 'x64') {
    fail('the x64 Windows VC Runtime must be prepared by a native Windows x64 build');
  }
  const { crtDirectory, packagePath, source } = locateWindowsVCRuntime();
  const env = { ...process.env, TEACELL_VC_RUNTIME_DIR: crtDirectory };
  if (packagePath) env.TEACELL_VC_REDIST_PACKAGE = packagePath;
  else delete env.TEACELL_VC_REDIST_PACKAGE;
  const script = inventoryScript(source);
  let inventory;
  try {
    const stdout = execFileSync('pwsh.exe', ['-NoLogo', '-NoProfile', '-NonInteractive', '-Command', script], {
      encoding: 'utf8',
      windowsHide: true,
      env,
      maxBuffer: 1024 * 1024,
    });
    inventory = JSON.parse(stdout.trim());
  } catch (error) {
    const detail = error.message.split(/[\r\n]/u).slice(0, 2).join(' ').slice(0, 240);
    fail(`Microsoft VC Runtime signature inspection failed: ${detail}`);
  }
  const validated = validateVCRuntimeInventory(inventory);
  const staged = stageVCRuntimeInventory(validated, REPOSITORY_ROOT);
  return {
    ...staged,
    source,
    packageBytes: validated.package?.bytes ?? null,
    packageSha256: validated.package?.sha256 ?? null,
  };
}
