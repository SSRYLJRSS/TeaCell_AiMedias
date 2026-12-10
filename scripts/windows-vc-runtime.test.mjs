import assert from 'node:assert/strict';
import { Buffer } from 'node:buffer';
import { createHash } from 'node:crypto';
import { copyFileSync, mkdirSync, mkdtempSync, readFileSync, readdirSync, rmSync, writeFileSync } from 'node:fs';
import test from 'node:test';
import { tmpdir } from 'node:os';
import { join } from 'node:path';
import {
  locateWindowsVCRuntime,
  stageVCRuntimeInventory,
  VENDORED_VC_RUNTIME_DIRECTORY,
  WINDOWS_VC_RUNTIME_FILES,
  WINDOWS_VC_RUNTIME_PIN,
  validateVCRuntimeInventory,
} from './windows-vc-runtime.mjs';

const MICROSOFT_SIGNER = 'CN=Microsoft Windows Software Compatibility Publisher, O=Microsoft Corporation, L=Redmond, S=Washington, C=US';

function fixture(t) {
  const directory = mkdtempSync(join(tmpdir(), 'windows-vc-runtime-'));
  t.after(() => rmSync(directory, { recursive: true, force: true }));
  const contents = Buffer.alloc(1024, 0x2a);
  const digest = createHash('sha256').update(contents).digest('hex');
  const version = '14.44.35211.0';
  const inventory = {
    schemaVersion: 1,
    source: 'installed',
    version,
    package: {
      version,
      bytes: 25_635_768,
      signatureStatus: 'Valid',
      signer: 'CN=Microsoft Corporation, O=Microsoft Corporation',
      sha256: digest,
    },
    files: WINDOWS_VC_RUNTIME_FILES.map(name => ({
      name,
      path: join(directory, name),
      version,
      bytes: 1024,
      signatureStatus: 'Valid',
      signer: MICROSOFT_SIGNER,
      sha256: digest,
    })),
  };
  for (const file of inventory.files) writeFileSync(file.path, contents, { flag: 'wx' });
  return {
    inventory,
    pin: {
      version,
      packageSha256: digest,
      files: Object.fromEntries(inventory.files.map(file => [file.name, { bytes: file.bytes, sha256: digest }])),
    },
  };
}

/** 用仓库内 vendored 文件的实际摘要构造 inventory，验证入库副本与 pin 一致。 */
function vendoredInventory() {
  return {
    schemaVersion: 1,
    source: 'vendored',
    version: WINDOWS_VC_RUNTIME_PIN.version,
    files: WINDOWS_VC_RUNTIME_FILES.map(name => {
      const path = join(VENDORED_VC_RUNTIME_DIRECTORY, name);
      const bytes = readFileSync(path);
      return {
        name,
        path,
        version: WINDOWS_VC_RUNTIME_PIN.version,
        signatureStatus: 'Valid',
        signer: MICROSOFT_SIGNER,
        bytes: bytes.length,
        sha256: createHash('sha256').update(bytes).digest('hex'),
      };
    }),
  };
}

/** 用 pin 声明的摘要描述一组文件；用于证明“校验前文件被改动”会失败。 */
function pinnedVendoredInventory(directory) {
  return {
    schemaVersion: 1,
    source: 'vendored',
    version: WINDOWS_VC_RUNTIME_PIN.version,
    files: WINDOWS_VC_RUNTIME_FILES.map(name => ({
      name,
      path: join(directory, name),
      version: WINDOWS_VC_RUNTIME_PIN.version,
      signatureStatus: 'Valid',
      signer: MICROSOFT_SIGNER,
      bytes: WINDOWS_VC_RUNTIME_PIN.files[name].bytes,
      sha256: WINDOWS_VC_RUNTIME_PIN.files[name].sha256,
    })),
  };
}

function writeFakeLayout(root, { withPackage = true } = {}) {
  const versionRoot = join(root, 'VC', 'Redist', 'MSVC', '14.44.35112');
  const crt = join(versionRoot, 'x64', 'Microsoft.VC143.CRT');
  mkdirSync(crt, { recursive: true });
  for (const name of WINDOWS_VC_RUNTIME_FILES) writeFileSync(join(crt, name), Buffer.alloc(1));
  const packagePath = join(versionRoot, 'vc_redist.x64.exe');
  if (withPackage) writeFileSync(packagePath, Buffer.alloc(1));
  return { versionRoot, crt, packagePath };
}

function saveEnvironment() {
  return {
    runtime: process.env.TEACELL_VC_RUNTIME_DIR,
    redistPackage: process.env.TEACELL_VC_REDIST_PACKAGE,
    tools: process.env.VCToolsRedistDir,
    programFilesX86: process.env['ProgramFiles(x86)'],
  };
}

function restoreEnvironment(saved) {
  const restore = (key, value) => {
    if (value === undefined) delete process.env[key];
    else process.env[key] = value;
  };
  restore('TEACELL_VC_RUNTIME_DIR', saved.runtime);
  restore('TEACELL_VC_REDIST_PACKAGE', saved.redistPackage);
  restore('VCToolsRedistDir', saved.tools);
  restore('ProgramFiles(x86)', saved.programFilesX86);
}

/** 隔离本机 VS：显式清空所有 installed 搜索入口，只保留测试传入的临时布局。 */
function isolateFromVisualStudio(root) {
  delete process.env.TEACELL_VC_RUNTIME_DIR;
  delete process.env.TEACELL_VC_REDIST_PACKAGE;
  delete process.env.VCToolsRedistDir;
  process.env['ProgramFiles(x86)'] = join(root, 'no-vswhere');
}

test('VC Runtime inventory requires the complete, same-version Microsoft-signed x64 file set', (t) => {
  const { inventory, pin } = fixture(t);
  const result = validateVCRuntimeInventory(inventory, pin);
  assert.equal(result.files.length, WINDOWS_VC_RUNTIME_FILES.length);
  assert.equal(result.version, '14.44.35211.0');
  assert.equal(result.source, 'installed');
});

test('VC Runtime inventory rejects missing libraries and mixed runtime versions', (t) => {
  const missing = fixture(t);
  missing.inventory.files.pop();
  assert.throws(() => validateVCRuntimeInventory(missing.inventory, missing.pin), /complete x64 CRT file set/);

  const mixed = fixture(t);
  mixed.inventory.files[0].version = '14.44.35210.0';
  assert.throws(() => validateVCRuntimeInventory(mixed.inventory, mixed.pin), /untrusted or inconsistent/);
});

test('VC Runtime inventory rejects invalid Microsoft signatures and package hash metadata', (t) => {
  const unsigned = fixture(t);
  unsigned.inventory.files[1].signatureStatus = 'NotSigned';
  assert.throws(() => validateVCRuntimeInventory(unsigned.inventory, unsigned.pin), /untrusted or inconsistent/);

  const untrusted = fixture(t);
  untrusted.inventory.files[2].signer = 'CN=Another Publisher, O=Untrusted';
  assert.throws(() => validateVCRuntimeInventory(untrusted.inventory, untrusted.pin), /untrusted or inconsistent/);

  const packageHashMissing = fixture(t);
  packageHashMissing.inventory.package.sha256 = 'invalid';
  assert.throws(() => validateVCRuntimeInventory(packageHashMissing.inventory, packageHashMissing.pin), /package signature, version, or SHA256/);

  // installed 来源缺少包级元数据必须失败，不能因为 vendored 分支而整体跳过包校验。
  const packageMissing = fixture(t);
  delete packageMissing.inventory.package;
  assert.throws(() => validateVCRuntimeInventory(packageMissing.inventory, packageMissing.pin), /package signature, version, or SHA256/);

  const vendoredWithPackage = fixture(t);
  vendoredWithPackage.inventory.source = 'vendored';
  assert.throws(() => validateVCRuntimeInventory(vendoredWithPackage.inventory, vendoredWithPackage.pin), /must not declare a Redistributable package/);
});

test('production VC Runtime pin rejects validly signed but unapproved servicing versions', (t) => {
  const { inventory } = fixture(t);
  inventory.version = '14.44.35212.0';
  inventory.package.version = inventory.version;
  for (const file of inventory.files) file.version = inventory.version;
  assert.throws(() => validateVCRuntimeInventory(inventory), /version or schema is invalid/);
  assert.equal(WINDOWS_VC_RUNTIME_PIN.version, '14.44.35211.0');
  assert.equal(Object.keys(WINDOWS_VC_RUNTIME_PIN.files).length, WINDOWS_VC_RUNTIME_FILES.length);
});

test('vendored VC Runtime copy matches the pinned Microsoft-signed file set', () => {
  const result = validateVCRuntimeInventory(vendoredInventory());
  assert.equal(result.source, 'vendored');
  assert.equal(result.package, null);
  assert.equal(result.version, WINDOWS_VC_RUNTIME_PIN.version);
  assert.equal(result.files.length, WINDOWS_VC_RUNTIME_FILES.length);
});

test('a single changed byte in a vendored library fails and names that file', (t) => {
  const directory = mkdtempSync(join(tmpdir(), 'windows-vc-runtime-tamper-'));
  t.after(() => rmSync(directory, { recursive: true, force: true }));
  for (const name of WINDOWS_VC_RUNTIME_FILES) {
    copyFileSync(join(VENDORED_VC_RUNTIME_DIRECTORY, name), join(directory, name));
  }
  const tamperedPath = join(directory, 'msvcp140.dll');
  const bytes = readFileSync(tamperedPath);
  bytes[0] ^= 0xff;
  writeFileSync(tamperedPath, bytes);

  assert.throws(
    () => validateVCRuntimeInventory(pinnedVendoredInventory(directory)),
    /file changed after signature inspection: msvcp140\.dll/u,
  );
});

test('VC Runtime staging is content-addressed, idempotent, and preserves a changed cache', (t) => {
  const { inventory, pin } = fixture(t);
  const validated = validateVCRuntimeInventory(inventory, pin);
  const repository = mkdtempSync(join(tmpdir(), 'windows-vc-runtime-stage-'));
  t.after(() => rmSync(repository, { recursive: true, force: true }));

  const first = stageVCRuntimeInventory(validated, repository);
  assert.match(first.directory, /artifacts[\\/]agent-runtime[\\/]vc-runtime-14\.44\.35211\.0-/u);
  assert.deepEqual(readdirSync(first.directory).sort(), [...WINDOWS_VC_RUNTIME_FILES, 'manifest.json'].sort());
  const second = stageVCRuntimeInventory(validated, repository);
  assert.equal(second.directory, first.directory);

  const tamperedPath = join(first.directory, WINDOWS_VC_RUNTIME_FILES[0]);
  writeFileSync(tamperedPath, 'preserve this changed cache');
  assert.throws(() => stageVCRuntimeInventory(validated, repository), /cache file changed; preserved without overwrite/u);
  assert.equal(readFileSync(tamperedPath, 'utf8'), 'preserve this changed cache');
});

test('vendored VC Runtime staging is content-addressed and records no package', (t) => {
  const validated = validateVCRuntimeInventory(vendoredInventory());
  const repository = mkdtempSync(join(tmpdir(), 'windows-vc-runtime-vendored-stage-'));
  t.after(() => rmSync(repository, { recursive: true, force: true }));

  const first = stageVCRuntimeInventory(validated, repository);
  assert.match(first.directory, /vc-runtime-14\.44\.35211\.0-vendored-[a-f0-9]{12}$/u);
  assert.deepEqual(readdirSync(first.directory).sort(), [...WINDOWS_VC_RUNTIME_FILES, 'manifest.json'].sort());
  const marker = JSON.parse(readFileSync(join(first.directory, 'manifest.json'), 'utf8'));
  assert.equal(marker.source, 'vendored');
  assert.equal(marker.packageSha256, undefined);
  assert.equal(stageVCRuntimeInventory(validated, repository).directory, first.directory);
});

test('VC Runtime location pairs the redist package with the CRT layout instead of a hardcoded version path', (t) => {
  const root = mkdtempSync(join(tmpdir(), 'windows-vc-runtime-layout-'));
  t.after(() => rmSync(root, { recursive: true, force: true }));
  // 目录名（14.44.35112）刻意与文件版本（14.44.35211.0）不同，复现 runner 的真实布局：
  // 不能从 CRT 路径反向假设某个固定版本目录里一定有 vc_redist.x64.exe。
  const { versionRoot, crt, packagePath } = writeFakeLayout(root);

  const saved = saveEnvironment();
  process.env.TEACELL_VC_RUNTIME_DIR = crt;
  delete process.env.VCToolsRedistDir;
  try {
    const located = locateWindowsVCRuntime();
    assert.equal(located.source, 'installed');
    assert.equal(located.crtDirectory, crt);
    assert.equal(located.packagePath, packagePath);
    assert.equal(located.packagePath.startsWith(versionRoot), true);
  } finally {
    restoreEnvironment(saved);
  }
});

test('locateWindowsVCRuntime falls back to an installed layout when the vendored copy is absent', (t) => {
  const root = mkdtempSync(join(tmpdir(), 'windows-vc-runtime-fallback-'));
  t.after(() => rmSync(root, { recursive: true, force: true }));
  const { versionRoot, crt, packagePath } = writeFakeLayout(join(root, 'vs'));

  const saved = saveEnvironment();
  try {
    isolateFromVisualStudio(root);
    process.env.VCToolsRedistDir = versionRoot;
    const located = locateWindowsVCRuntime({ vendoredDirectory: join(root, 'missing-vendor') });
    assert.equal(located.source, 'installed');
    assert.equal(located.crtDirectory, crt);
    assert.equal(located.packagePath, packagePath);
  } finally {
    restoreEnvironment(saved);
  }
});

test('an invalid TEACELL_VC_RUNTIME_DIR override falls through to the vendored copy', (t) => {
  const root = mkdtempSync(join(tmpdir(), 'windows-vc-runtime-override-'));
  t.after(() => rmSync(root, { recursive: true, force: true }));

  const saved = saveEnvironment();
  try {
    isolateFromVisualStudio(root);
    process.env.TEACELL_VC_RUNTIME_DIR = join(root, 'does-not-exist');
    const located = locateWindowsVCRuntime();
    assert.equal(located.source, 'vendored');
    assert.equal(located.crtDirectory, VENDORED_VC_RUNTIME_DIRECTORY);
    assert.equal(located.packagePath, null);
  } finally {
    restoreEnvironment(saved);
  }
});

test('an installed VC Runtime layout without vc_redist.x64.exe fails instead of skipping package validation', (t) => {
  const root = mkdtempSync(join(tmpdir(), 'windows-vc-runtime-no-package-'));
  t.after(() => rmSync(root, { recursive: true, force: true }));
  const { versionRoot } = writeFakeLayout(join(root, 'vs'), { withPackage: false });

  const saved = saveEnvironment();
  try {
    isolateFromVisualStudio(root);
    process.env.VCToolsRedistDir = versionRoot;
    assert.throws(
      () => locateWindowsVCRuntime({ vendoredDirectory: join(root, 'missing-vendor') }),
      /vc_redist\.x64\.exe\) was not found/u,
    );
  } finally {
    restoreEnvironment(saved);
  }
});
