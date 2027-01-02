#!/usr/bin/env node
/* global process, console */
import assert from 'node:assert/strict';
import { createHash, randomUUID } from 'node:crypto';
import { cp, mkdir, mkdtemp, readFile, rm, stat } from 'node:fs/promises';
import { existsSync } from 'node:fs';
import { spawn, spawnSync } from 'node:child_process';
import { clearTimeout, setTimeout } from 'node:timers';
import { tmpdir } from 'node:os';
import { basename, dirname, join, relative, resolve, sep } from 'node:path';
import { fileURLToPath, pathToFileURL } from 'node:url';
import { WINDOWS_VC_RUNTIME_FILES } from './windows-vc-runtime.mjs';

const repositoryRoot = resolve(dirname(fileURLToPath(import.meta.url)), '..');
const artifactsRoot = join(repositoryRoot, 'artifacts', 'agent-runtime');
const overlayRoot = join(repositoryRoot, 'artifacts', 'agent-host-build');
const target = 'x86_64-pc-windows-msvc';
const appBuild = JSON.parse(await readFile(join(repositoryRoot, 'package.json'), 'utf8')).version;

const args = process.argv.slice(2);
let frontend = 'tauri';
for (let index = 0; index < args.length; index += 1) {
  const arg = args[index];
  if (arg === '--frontend' && args[index + 1]) { frontend = args[++index]; }
  else if (arg.startsWith('--frontend=')) frontend = arg.slice('--frontend='.length);
  else { console.error(`未知参数：${arg}`); process.exit(2); }
}
assert.ok(['tauri', 'flutter'].includes(frontend), `--frontend 仅支持 tauri 或 flutter：${frontend}`);
const buildRecordPath = join(
  overlayRoot,
  frontend === 'flutter' ? 'last-successful-flutter-build.json' : 'last-successful-desktop-build.json',
);

// 干净检出（例如全新 CI runner）在首次 desktop build 之前没有构建记录。此时探针无待测产物，
// 应显式跳过而非抛出裸 EOF：缺失记录不是产品失败，只是这一步没有被触发（构建成功后重跑即生效）。
// 严格手动运行时可用 TEACELL_STAGE_PROBE_REQUIRE_RECORD=1 强制要求记录存在（缺记录硬失败）。
if (!existsSync(buildRecordPath)) {
  if (process.env.TEACELL_STAGE_PROBE_REQUIRE_RECORD === '1') {
    assert.fail(`缺少桌面成功构建记录：${buildRecordPath}（frontend=${frontend}，TEACELL_STAGE_PROBE_REQUIRE_RECORD=1 要求必须存在）`);
  }
  console.error(`A5-05：尚未生成桌面成功构建记录，跳过 staged 资源探针（非产品失败）：${buildRecordPath}`);
  process.exit(0);
}
const buildRecord = JSON.parse(await readFile(buildRecordPath, 'utf8'));
assert.equal(buildRecord.schemaVersion, 1, 'a successful desktop build record is required');
assert.equal(buildRecord.target, target, 'the successful desktop build must target Windows x64');
let hostSource;
let nodeSource;
let licenseSource;
let vcRuntimeSource;
let probeRecordInfo = {};
if (frontend === 'tauri') {
  const overlayPath = resolve(buildRecord.overlay);
  assert.ok(overlayPath.startsWith(`${overlayRoot}${process.platform === 'win32' ? '\\' : '/'}`), 'build record overlay must be inside the generated overlay directory');
  assert.match(overlayPath, /tauri-overlay-[a-f0-9]+\.json$/u);
  const overlayName = overlayPath.slice(overlayRoot.length + 1);
  const overlayText = await readFile(overlayPath, 'utf8');
  const overlaySha256 = createHash('sha256').update(overlayText).digest('hex');
  assert.equal(overlayName, `tauri-overlay-${overlaySha256.slice(0, 16)}.json`, 'build record must point to the exact content-addressed overlay');
  const overlay = JSON.parse(overlayText);
  const resources = overlay.bundle?.resources;
  assert.ok(resources && typeof resources === 'object', 'overlay must include a resource map');
  const sourceFor = (destination) => {
    const match = Object.entries(resources).find(([, mapped]) => mapped === destination);
    assert.ok(match, `overlay is missing ${destination}`);
    return resolve(match[0]);
  };
  hostSource = sourceFor('agent-host/host');
  nodeSource = sourceFor('agent-host/runtime/node-v24.19.0-win-x64/node.exe');
  licenseSource = sourceFor('agent-host/runtime/node-v24.19.0-win-x64/LICENSE');
  vcRuntimeSource = (name) => sourceFor(name);
  probeRecordInfo = { overlay: overlayName, overlaySha256 };
} else {
  assert.equal(buildRecord.frontend, 'flutter', 'Flutter 构建记录必须声明 frontend=flutter');
  assert.equal(buildRecord.agentHostIncluded, true, 'Flutter 构建记录必须包含 Agent Host（--no-agent 仅用于 A6 预算基线）');
  const repoPrefix = `${repositoryRoot}${sep}`;
  const stagingPath = resolve(repositoryRoot, String(buildRecord.stagingDir ?? ''));
  assert.ok(stagingPath.startsWith(repoPrefix), 'Flutter 构建记录的 stagingDir 必须位于仓库内');
  assert.ok(existsSync(stagingPath), `Flutter staging 目录不存在：${stagingPath}`);
  const installerPath = resolve(repositoryRoot, String(buildRecord.installer ?? ''));
  assert.ok(installerPath.startsWith(repoPrefix), 'Flutter 构建记录的 installer 必须位于仓库内');
  assert.ok(existsSync(installerPath), `Flutter 安装包不存在：${installerPath}`);
  const installerBytes = (await stat(installerPath)).size;
  const installerSha256 = createHash('sha256').update(await readFile(installerPath)).digest('hex');
  assert.equal(buildRecord.installerBytes, installerBytes, 'Flutter 构建记录 installerBytes 与安装包不一致');
  assert.equal(buildRecord.installerSha256, installerSha256, 'Flutter 构建记录 installerSha256 与安装包不一致');
  for (const required of ['teacell_ai_media_manager.exe', 'teacell_bridge.dll', 'ffmpeg.exe', 'ffprobe.exe', 'licenses/media-tools', 'licenses/heif']) {
    assert.ok(existsSync(join(stagingPath, ...required.split('/'))), `Flutter staging 缺少必要文件：${required}`);
  }
  hostSource = join(stagingPath, 'agent-host', 'host');
  nodeSource = join(stagingPath, 'agent-host', 'runtime', 'node-v24.19.0-win-x64', 'node.exe');
  licenseSource = join(stagingPath, 'agent-host', 'runtime', 'node-v24.19.0-win-x64', 'LICENSE');
  assert.ok(existsSync(join(hostSource, 'src', 'protocol.mjs')), 'Flutter staging 缺少 agent-host/host');
  assert.ok(existsSync(join(hostSource, 'node_modules')), 'Flutter staging 缺少 agent-host/host/node_modules');
  assert.ok(existsSync(nodeSource), 'Flutter staging 缺少随包 node.exe');
  assert.ok(existsSync(licenseSource), 'Flutter staging 缺少随包 Node LICENSE');
  vcRuntimeSource = (name) => join(stagingPath, name);
  probeRecordInfo = {
    buildRecord: basename(buildRecordPath),
    stagingDir: relative(repositoryRoot, stagingPath).split(sep).join('/'),
    installer: relative(repositoryRoot, installerPath).split(sep).join('/'),
    installerSha256,
    installerBytes,
  };
}
const stageRoot = join(artifactsRoot, `agent-host-stage-${process.pid}-${Date.now()}`);
const stagedHost = join(stageRoot, 'agent-host', 'host');
const stagedNode = join(stageRoot, 'agent-host', 'runtime', 'node-v24.19.0-win-x64', 'node.exe');
const stagedLicense = join(stageRoot, 'agent-host', 'runtime', 'node-v24.19.0-win-x64', 'LICENSE');

await cp(hostSource, stagedHost, { recursive: true, errorOnExist: true, force: false });
await mkdir(dirname(stagedNode), { recursive: true });
await cp(nodeSource, stagedNode, { errorOnExist: true, force: false });
await cp(licenseSource, stagedLicense, { errorOnExist: true, force: false });
let vcRuntimeBytes = 0;
for (const name of WINDOWS_VC_RUNTIME_FILES) {
  const source = vcRuntimeSource(name);
  const destination = join(stageRoot, name);
  assert.ok(existsSync(source), `staged 资源缺少 ${name}`);
  await cp(source, destination, { errorOnExist: true, force: false });
  vcRuntimeBytes += (await stat(destination)).size;
}

// 只从随包 Host 的 protocol.mjs 取版本常量：宿主会逐字段比对 schemaVersion，
// 在这里写死数字会在协议升级后变成「staged Host timed out」这种无信息的假失败。
const { FrameDecoder, encodeFrame, SCHEMA_VERSION, SDK_VERSION } = await import(
  pathToFileURL(join(stagedHost, 'src', 'protocol.mjs')).href
);
// 工具表同样以随包 Host 的实际声明为唯一事实，避免探针里再抄一份会漂移的清单。
const { PI_TOOL_NAMES } = await import(pathToFileURL(join(stagedHost, 'src', 'tools.mjs')).href);
const runtimeVersion = spawnSync(stagedNode, ['--version'], {
  encoding: 'utf8',
  env: minimalEnvironment(),
  windowsHide: true,
});
assert.equal(runtimeVersion.status, 0, runtimeVersion.stderr);
assert.equal(runtimeVersion.stdout.trim(), 'v24.19.0');

function minimalEnvironment() {
  const env = { PATH: '' };
  for (const key of ['SystemRoot', 'WINDIR', 'TEMP', 'TMP', 'LANG', 'LC_ALL']) {
    if (process.env[key]) env[key] = process.env[key];
  }
  return env;
}

const agentDir = await mkdtemp(join(tmpdir(), 'teacell-agent-stage-probe-'));
const instance = randomUUID();
const conversationId = `conversation_${randomUUID().replaceAll('-', '')}`;
const runId = `run_${randomUUID().replaceAll('-', '')}`;
const child = spawn(stagedNode, [
  join(stagedHost, 'src', 'bootstrap.mjs'),
  agentDir,
  instance,
  appBuild,
  'fresh',
], {
  cwd: agentDir,
  env: minimalEnvironment(),
  windowsHide: true,
  stdio: ['pipe', 'pipe', 'pipe'],
});
const decoder = new FrameDecoder();
const frames = [];
const waiters = [];
let stderr = '';
let pinCount = 0;
let unpinCount = 0;
child.stdout.on('data', chunk => {
  for (const frame of decoder.push(chunk)) {
    frames.push(frame);
    if (frame.type === 'session.pin_request') {
      pinCount += 1;
      assert.ok(frame.fileName.endsWith(`_${frame.conversationId}.jsonl`));
      child.stdin.write(encodeFrame({
        protocol: 1,
        instance,
        type: 'session.pin_result',
        pinId: frame.pinId,
        approved: true,
      }));
    }
    if (frame.type === 'session.unpin_request') unpinCount += 1;
    for (const wake of waiters.splice(0)) wake();
  }
});
child.stdout.on('end', () => decoder.end());
child.stderr.setEncoding('utf8').on('data', chunk => {
  stderr = `${stderr}${chunk}`.slice(-4096);
});

function send(type, payload = {}) {
  const requestId = `request_${randomUUID().replaceAll('-', '')}`;
  child.stdin.write(encodeFrame({ protocol: 1, instance, requestId, type, ...payload }));
  return requestId;
}

async function waitFor(predicate, timeoutMs = 10000) {
  const deadline = Date.now() + timeoutMs;
  while (true) {
    const index = frames.findIndex(predicate);
    if (index >= 0) return frames.splice(index, 1)[0];
    const remaining = deadline - Date.now();
    assert.ok(remaining > 0, `staged Host timed out; stderr=${stderr}; frames=${JSON.stringify(frames)}`);
    await new Promise((resolveWait, rejectWait) => {
      const wake = () => {
        clearTimeout(timer);
        resolveWait();
      };
      const timer = setTimeout(() => {
        const index = waiters.indexOf(wake);
        if (index >= 0) waiters.splice(index, 1);
        rejectWait(new Error(`staged Host timed out; stderr=${stderr}`));
      }, remaining);
      waiters.push(wake);
    });
  }
}

async function request(type, payload = {}) {
  const requestId = send(type, payload);
  return waitFor(frame => frame.requestId === requestId && ['ack', 'ready', 'error'].includes(frame.type));
}

let exitCode;
const exit = new Promise(resolveExit => child.once('exit', code => {
  exitCode = code;
  resolveExit(code);
}));
try {
  child.stdin.write('start\n');
  const readyRequest = send('host.hello', { appBuild, schemaVersion: SCHEMA_VERSION, sdkVersion: SDK_VERSION });
  const ready = await waitFor(frame => frame.requestId === readyRequest && frame.type === 'ready');
  assert.equal(ready.modelNetwork, false);
  assert.deepEqual(ready.tools, [...PI_TOOL_NAMES]);

  const opened = await request('conversation.open', {
    conversationId,
    mode: 'new',
    permission: 'full',
    tools: [...PI_TOOL_NAMES],
  });
  assert.equal(opened.type, 'ack');
  assert.equal(opened.conversationId, conversationId);
  assert.deepEqual(opened.tools, [...PI_TOOL_NAMES]);

  const sendRequest = send('conversation.send', { conversationId, runId, text: 'staged production probe' });
  assert.equal((await waitFor(frame => frame.requestId === sendRequest && frame.type === 'ack')).runId, runId);
  assert.ok((await waitFor(frame => frame.type === 'delta' && frame.runId === runId)).text.length > 0);
  assert.equal((await waitFor(frame => frame.type === 'settled' && frame.runId === runId)).aborted, false);

  assert.equal((await request('conversation.close', { conversationId })).type, 'ack');
  const shutdown = await request('host.shutdown');
  assert.equal(shutdown.type, 'ack');
  assert.equal(await Promise.race([exit, new Promise(resolveWait => setTimeout(() => resolveWait(-1), 5000))]), 0);
  assert.equal(exitCode, 0);
  assert.equal(pinCount, 1);
  assert.equal(unpinCount, 1);
  console.log(JSON.stringify({
    result: 'passed',
    target,
    frontend,
    nodeVersion: runtimeVersion.stdout.trim(),
    vcRuntimeFiles: WINDOWS_VC_RUNTIME_FILES.length,
    vcRuntimeBytes,
    ...probeRecordInfo,
    stageRoot,
    stagedHost: 'agent-host/host',
    pinCount,
    unpinCount,
  }, null, 2));
} finally {
  if (child.exitCode === null) {
    child.kill();
    await Promise.race([exit, new Promise(resolveWait => setTimeout(resolveWait, 5000))]);
  }
  await rm(agentDir, { recursive: true, force: true });
}
