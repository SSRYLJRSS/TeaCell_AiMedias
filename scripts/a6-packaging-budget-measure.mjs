#!/usr/bin/env node
/* global process, console */
/**
 * A6-03 Flutter 打包/运行时预算实测：读取 `desktop.mjs build --frontend flutter` 生成的
 * 两个 Flutter Windows NSIS 安装包（带 Agent / 不带 Agent 基线），实测随包 Host 的
 * ready/exit/空闲 working set/单流 working set 与生产 Rust 网关传输的增量 working set，
 * 生成 `artifacts/agent-runtime/a6-03-packaging-budget.json` 并用冻结阈值复核。
 *
 * 用法：
 *   node scripts/a6-packaging-budget-measure.mjs [--samples 10] [--idle-ms 4000] [--out <path>]
 *
 * 前置：
 *   1. node scripts/desktop.mjs build --frontend flutter --no-agent   # 基线（只写 baseline 构建记录）
 *   2. node scripts/desktop.mjs build --frontend flutter              # 带 Agent（写主构建记录）
 *   3. cargo build --package teacell-bridge --release                 # 供 rustc 链接网关探针
 */
import assert from "node:assert/strict";
import { createHash, randomUUID } from "node:crypto";
import { spawn, spawnSync } from "node:child_process";
import { cp, mkdir, mkdtemp, readFile, rm, stat, writeFile } from "node:fs/promises";
import { existsSync, readdirSync } from "node:fs";
import { clearTimeout, setTimeout } from "node:timers";
import { tmpdir } from "node:os";
import { dirname, join, relative, resolve, sep } from "node:path";
import { fileURLToPath, pathToFileURL } from "node:url";
import { WINDOWS_VC_RUNTIME_FILES } from "./windows-vc-runtime.mjs";
import { FROZEN_BUDGETS, recomputeBudgets, summarize } from "./a6-packaging-budget.mjs";

const MIB = 1024 * 1024;
const repositoryRoot = resolve(dirname(fileURLToPath(import.meta.url)), "..");
const buildCacheRoot = join(repositoryRoot, "build-cache");
const recordRoot = join(repositoryRoot, "artifacts", "agent-host-build");
const DEFAULT_OUT = join(repositoryRoot, "artifacts", "agent-runtime", "a6-03-packaging-budget.json");
const target = "x86_64-pc-windows-msvc";

function parseArgs(argv) {
  const options = {
    samples: 10,
    idleMs: 4000,
    out: DEFAULT_OUT,
    withAgent: null,
    baseline: null,
    gatewayProbe: null,
  };
  for (let index = 0; index < argv.length; index += 1) {
    const arg = argv[index];
    if (arg === "--samples" && argv[index + 1]) options.samples = Number(argv[++index]);
    else if (arg === "--idle-ms" && argv[index + 1]) options.idleMs = Number(argv[++index]);
    else if (arg === "--out" && argv[index + 1]) options.out = resolve(argv[++index]);
    else if (arg === "--with-agent" && argv[index + 1]) options.withAgent = resolve(argv[++index]);
    else if (arg === "--baseline" && argv[index + 1]) options.baseline = resolve(argv[++index]);
    else if (arg === "--gateway-probe" && argv[index + 1]) options.gatewayProbe = resolve(argv[++index]);
    else throw new Error(`未知参数：${arg}`);
  }
  assert.ok(Number.isInteger(options.samples) && options.samples >= 10, "--samples 必须为 >= 10 的整数（预算要求至少 10 次独立进程）");
  assert.ok(Number.isFinite(options.idleMs) && options.idleMs >= 0, "--idle-ms 需为非负数");
  return options;
}

const sha256File = async (path) => createHash("sha256").update(await readFile(path)).digest("hex");
const round = (value, digits = 2) => Math.round(value * 10 ** digits) / 10 ** digits;

function minimalEnvironment() {
  const env = { PATH: "" };
  for (const key of ["SystemRoot", "WINDIR", "TEMP", "TMP", "LANG", "LC_ALL"]) {
    if (process.env[key]) env[key] = process.env[key];
  }
  return env;
}

function sampleProcess(pid, property = "WorkingSet64") {
  const result = spawnSync(
    "powershell",
    [
      "-NoProfile",
      "-NonInteractive",
      "-Command",
      `$p = Get-Process -Id ${pid} -ErrorAction Stop; $p.Refresh(); Write-Output $p.${property}`,
    ],
    { encoding: "utf8", windowsHide: true },
  );
  assert.equal(result.status, 0, `Get-Process ${property} 失败：${result.stderr}`);
  const value = Number(result.stdout.trim());
  assert.ok(Number.isFinite(value) && value > 0, `Get-Process ${property} 返回无效值：${result.stdout}`);
  return value;
}

async function readRecord(name) {
  const path = join(recordRoot, name);
  assert.ok(existsSync(path), `缺少构建记录：${path}（先运行 desktop.mjs build --frontend flutter${name.includes("baseline") ? " --no-agent" : ""}）`);
  return JSON.parse(await readFile(path, "utf8"));
}

function createHostSession(staged, agentDir, instance) {
  const child = spawn(
    staged.stagedNode,
    [join(staged.stagedHost, "src", "bootstrap.mjs"), agentDir, instance, staged.appBuild, "fresh"],
    { cwd: agentDir, env: minimalEnvironment(), windowsHide: true, stdio: ["pipe", "pipe", "pipe"] },
  );
  const decoder = new staged.FrameDecoder();
  const frames = [];
  const waiters = [];
  let stderr = "";
  let pinCount = 0;
  let unpinCount = 0;
  child.stdout.on("data", (chunk) => {
    for (const frame of decoder.push(chunk)) {
      frames.push(frame);
      if (frame.type === "session.pin_request") {
        pinCount += 1;
        child.stdin.write(staged.encodeFrame({
          protocol: 1,
          instance,
          type: "session.pin_result",
          pinId: frame.pinId,
          approved: true,
        }));
      }
      if (frame.type === "session.unpin_request") unpinCount += 1;
      for (const wake of waiters.splice(0)) wake();
    }
  });
  child.stdout.on("end", () => decoder.end());
  child.stderr.setEncoding("utf8").on("data", (chunk) => {
    stderr = `${stderr}${chunk}`.slice(-4096);
  });
  const send = (type, payload = {}) => {
    const requestId = `request_${randomUUID().replaceAll("-", "")}`;
    child.stdin.write(staged.encodeFrame({ protocol: 1, instance, requestId, type, ...payload }));
    return requestId;
  };
  const waitFor = async (predicate, timeoutMs = 15000) => {
    const deadline = Date.now() + timeoutMs;
    while (true) {
      const index = frames.findIndex(predicate);
      if (index >= 0) return frames.splice(index, 1)[0];
      const remaining = deadline - Date.now();
      assert.ok(remaining > 0, `Host 等待超时；stderr=${stderr}；frames=${JSON.stringify(frames)}`);
      await new Promise((resolveWait, rejectWait) => {
        const wake = () => {
          clearTimeout(timer);
          resolveWait();
        };
        const timer = setTimeout(() => {
          const at = waiters.indexOf(wake);
          if (at >= 0) waiters.splice(at, 1);
          rejectWait(new Error(`Host 等待超时；stderr=${stderr}`));
        }, remaining);
        waiters.push(wake);
      });
    }
  };
  let exitCode;
  const exit = new Promise((resolveExit) => child.once("exit", (code) => {
    exitCode = code;
    resolveExit(code);
  }));
  return { child, send, waitFor, exit, getExitCode: () => exitCode, getStderr: () => stderr, getPinCount: () => pinCount, getUnpinCount: () => unpinCount };
}

async function stageHostForMeasure(stagingPath) {
  const stageRoot = join(buildCacheRoot, `a6-host-measure-${process.pid}-${Date.now()}`);
  const stagedHost = join(stageRoot, "agent-host", "host");
  const stagedNode = join(stageRoot, "agent-host", "runtime", "node-v24.19.0-win-x64", "node.exe");
  const stagedLicense = join(stageRoot, "agent-host", "runtime", "node-v24.19.0-win-x64", "LICENSE");
  const hostSource = join(stagingPath, "agent-host", "host");
  const nodeSource = join(stagingPath, "agent-host", "runtime", "node-v24.19.0-win-x64", "node.exe");
  const licenseSource = join(stagingPath, "agent-host", "runtime", "node-v24.19.0-win-x64", "LICENSE");
  for (const source of [hostSource, nodeSource, licenseSource]) {
    assert.ok(existsSync(source), `staging 缺少必要 Agent 资源：${source}`);
  }
  await cp(hostSource, stagedHost, { recursive: true, errorOnExist: true, force: false });
  await mkdir(dirname(stagedNode), { recursive: true });
  await cp(nodeSource, stagedNode, { errorOnExist: true, force: false });
  await cp(licenseSource, stagedLicense, { errorOnExist: true, force: false });
  for (const name of WINDOWS_VC_RUNTIME_FILES) {
    const source = join(stagingPath, name);
    assert.ok(existsSync(source), `staging 缺少 VC runtime：${name}`);
    await cp(source, join(stageRoot, name), { errorOnExist: true, force: false });
  }
  const protocol = await import(pathToFileURL(join(stagedHost, "src", "protocol.mjs")).href);
  const { PI_TOOL_NAMES } = await import(pathToFileURL(join(stagedHost, "src", "tools.mjs")).href);
  const appBuild = JSON.parse(await readFile(join(repositoryRoot, "package.json"), "utf8")).version;
  return {
    stageRoot,
    stagedHost,
    stagedNode,
    appBuild,
    FrameDecoder: protocol.FrameDecoder,
    encodeFrame: protocol.encodeFrame,
    SCHEMA_VERSION: protocol.SCHEMA_VERSION,
    SDK_VERSION: protocol.SDK_VERSION,
    PI_TOOL_NAMES,
  };
}

async function measureHostSample(staged, idleMs) {
  const agentDir = await mkdtemp(join(tmpdir(), "teacell-a6-idle-"));
  const instance = randomUUID();
  const session = createHostSession(staged, agentDir, instance);
  try {
    session.child.stdin.write("start\n");
    const readyRequest = session.send("host.hello", {
      appBuild: staged.appBuild,
      schemaVersion: staged.SCHEMA_VERSION,
      sdkVersion: staged.SDK_VERSION,
    });
    const readyAt = Date.now();
    const ready = await session.waitFor((frame) => frame.requestId === readyRequest && frame.type === "ready");
    const readyMs = Date.now() - readyAt;
    assert.equal(ready.modelNetwork, false);
    await new Promise((resolveWait) => setTimeout(resolveWait, idleMs));
    const workingSetBytes = sampleProcess(session.child.pid);
    const shutdownRequest = session.send("host.shutdown");
    const shutdownAt = Date.now();
    const shutdown = await session.waitFor((frame) => frame.requestId === shutdownRequest && frame.type === "ack");
    assert.equal(shutdown.type, "ack");
    const closed = await Promise.race([session.exit, new Promise((resolveWait) => setTimeout(() => resolveWait(-1), 8000))]);
    const exitMs = Date.now() - shutdownAt;
    assert.equal(closed, 0, `Host 未干净退出：code=${closed}；stderr=${session.getStderr()}`);
    return { readyMs, exitMs, workingSetBytes, workingSetMiB: round(workingSetBytes / MIB, 2) };
  } finally {
    if (session.child.exitCode === null) {
      session.child.kill();
      await Promise.race([session.exit, new Promise((resolveWait) => setTimeout(resolveWait, 5000))]);
    }
    await rm(agentDir, { recursive: true, force: true });
  }
}

async function measureSingleStream(staged, idleMs) {
  const agentDir = await mkdtemp(join(tmpdir(), "teacell-a6-stream-"));
  const instance = randomUUID();
  const session = createHostSession(staged, agentDir, instance);
  // Node Host 协议上限：MAX_PROMPT_BYTES=4096、MAX_FRAME_BYTES=64KiB。340KB Unicode 与
  // 1.8MB 文本是 Rust 网关侧请求体上限（MAX_REQUEST_BYTES=2MiB），不能通过 Host 协议发送；
  // 这里按协议上限实测 10 次短文本 + 10 次 4KB 文本的 working set 与进程峰值。
  const payloads = [
    { label: "short", text: "short prompt probe" },
    { label: "unicode-3900-bytes", text: "茶".repeat(1300) },
  ];
  const samples = [];
  try {
    session.child.stdin.write("start\n");
    const readyRequest = session.send("host.hello", {
      appBuild: staged.appBuild,
      schemaVersion: staged.SCHEMA_VERSION,
      sdkVersion: staged.SDK_VERSION,
    });
    await session.waitFor((frame) => frame.requestId === readyRequest && frame.type === "ready");
    const conversationId = `conversation_${randomUUID().replaceAll("-", "")}`;
    const opened = session.send("conversation.open", {
      conversationId,
      mode: "new",
      permission: "full",
      tools: [...staged.PI_TOOL_NAMES],
    });
    const openAck = await session.waitFor((frame) => frame.requestId === opened && frame.type === "ack");
    assert.equal(openAck.type, "ack");
    await new Promise((resolveWait) => setTimeout(resolveWait, Math.min(idleMs, 1000)));
    for (const payload of payloads) {
      for (let iteration = 0; iteration < 10; iteration += 1) {
        const runId = `run_${randomUUID().replaceAll("-", "")}`;
        const requestId = session.send("conversation.send", { conversationId, runId, text: payload.text });
        const ack = await session.waitFor((frame) => frame.requestId === requestId && frame.type === "ack");
        assert.equal(ack.runId, runId);
        let settled = false;
        while (!settled) {
          const frame = await session.waitFor((candidate) => candidate.runId === runId || candidate.type === "ack" || candidate.type === "error");
          if (frame.type === "settled") {
            assert.equal(frame.aborted, false);
            settled = true;
          } else if (frame.type === "error") {
            throw new Error(`单流请求失败：${JSON.stringify(frame)}`);
          }
        }
        const workingSetBytes = sampleProcess(session.child.pid);
        samples.push({ payload: payload.label, iteration, workingSetBytes, workingSetMiB: round(workingSetBytes / MIB, 2) });
      }
    }
    const peakWorkingSetBytes = sampleProcess(session.child.pid, "PeakWorkingSet64");
    const shutdownRequest = session.send("host.shutdown");
    const shutdown = await session.waitFor((frame) => frame.requestId === shutdownRequest && frame.type === "ack");
    assert.equal(shutdown.type, "ack");
    const closed = await Promise.race([session.exit, new Promise((resolveWait) => setTimeout(() => resolveWait(7000), 8000))]);
    assert.equal(closed, 0, `单流 Host 未干净退出：code=${closed}；stderr=${session.getStderr()}`);
    const maxSampledBytes = Math.max(...samples.map((sample) => sample.workingSetBytes));
    return {
      payloads: payloads.map((payload) => ({ ...payload, text: undefined, bytes: Buffer.byteLength(payload.text, "utf8"), sends: 10 })),
      sampleCount: samples.length,
      maxSampledBytes,
      maxSampledMiB: round(maxSampledBytes / MIB, 2),
      peakWorkingSetBytes,
      peakWorkingSetMiB: round(peakWorkingSetBytes / MIB, 2),
      maxOfSampledAndPeakBytes: Math.max(maxSampledBytes, peakWorkingSetBytes),
      maxOfSampledAndPeakMiB: round(Math.max(maxSampledBytes, peakWorkingSetBytes) / MIB, 2),
      samples,
    };
  } finally {
    if (session.child.exitCode === null) {
      session.child.kill();
      await Promise.race([session.exit, new Promise((resolveWait) => setTimeout(resolveWait, 5000))]);
    }
    await rm(agentDir, { recursive: true, force: true });
  }
}

function windowsMsvcImportLibDirs() {
  const cargoHome = process.env.CARGO_HOME ? resolve(process.env.CARGO_HOME) : join(process.env.USERPROFILE ?? "", ".cargo");
  const registrySrc = join(cargoHome, "registry", "src");
  const dirs = [];
  if (!existsSync(registrySrc)) return dirs;
  for (const registry of readdirSync(registrySrc, { withFileTypes: true })) {
    if (!registry.isDirectory()) continue;
    for (const crate of readdirSync(join(registrySrc, registry.name), { withFileTypes: true })) {
      if (!crate.isDirectory() || !/^windows_x86_64_msvc-/u.test(crate.name)) continue;
      const libDir = join(registrySrc, registry.name, crate.name, "lib");
      if (existsSync(libDir)) dirs.push(libDir);
    }
  }
  return dirs;
}

function buildRustGatewayProbe() {
  const releaseDeps = join(buildCacheRoot, "target", "release", "deps");
  const rlib = existsSync(releaseDeps)
    ? readdirSync(releaseDeps).find((name) => /^libteacell_core-[a-f0-9]+\.rlib$/u.test(name))
    : null;
  assert.ok(rlib, "缺少 release 版 libteacell_core rlib；先运行 cargo build --package teacell-bridge --release");
  const output = join(buildCacheRoot, "a6-gateway-probe.exe");
  const args = [
    "--edition", "2021", "-O",
    join(repositoryRoot, "packaging", "a6-gateway-probe", "probe.rs"),
    "--extern", `teacell_core=${join(releaseDeps, rlib)}`,
    "-L", `dependency=${releaseDeps}`,
  ];
  for (const dir of windowsMsvcImportLibDirs()) args.push("-L", `native=${dir}`);
  args.push("-o", output);
  const result = spawnSync("rustc", args, { encoding: "utf8", windowsHide: true, maxBuffer: 64 * 1024 * 1024 });
  assert.equal(result.status, 0, `rustc 构建网关探针失败：${(result.stderr ?? "").slice(-2000)}`);
  return output;
}

async function measureGatewayDelta(exePath) {
  const child = spawn(exePath, [], { stdio: ["pipe", "pipe", "pipe"], windowsHide: true });
  let stdout = "";
  let stderr = "";
  child.stdout.setEncoding("utf8").on("data", (chunk) => { stdout += chunk; });
  child.stderr.setEncoding("utf8").on("data", (chunk) => { stderr += chunk; });
  const exit = new Promise((resolveExit) => child.once("exit", (code) => resolveExit(code)));
  const waitForText = async (pattern, timeoutMs = 15000) => {
    const deadline = Date.now() + timeoutMs;
    while (!pattern.test(stdout)) {
      assert.ok(Date.now() < deadline, `网关探针等待 ${pattern} 超时；stdout=${stdout}；stderr=${stderr}`);
      await new Promise((resolveWait) => setTimeout(resolveWait, 50));
    }
  };
  try {
    await waitForText(/READY (\d+)/u);
    const pid = Number(/READY (\d+)/u.exec(stdout)[1]);
    await new Promise((resolveWait) => setTimeout(resolveWait, 400));
    const baselineSamples = [sampleProcess(pid), sampleProcess(pid), sampleProcess(pid)];
    const baselineBytes = Math.max(...baselineSamples);
    child.stdin.write("init\n");
    await waitForText(/INITIALIZED/u);
    await new Promise((resolveWait) => setTimeout(resolveWait, 600));
    const afterSamples = [sampleProcess(pid), sampleProcess(pid), sampleProcess(pid)];
    const afterBytes = Math.max(...afterSamples);
    child.stdin.write("exit\n");
    const code = await Promise.race([exit, new Promise((resolveWait) => setTimeout(() => resolveWait(-1), 8000))]);
    assert.equal(code, 0, `网关探针未干净退出：code=${code}；stderr=${stderr}`);
    const deltaBytes = Math.max(0, afterBytes - baselineBytes);
    return {
      method: "生产代码 SwitchableGatewayTransport::new（reqwest 客户端 + TLS 根证书/连接池）构造前/后的 OS WorkingSet64 差值（Rust 进程；Flutter 主进程加载同一 teacell_bridge.dll 代码）",
      baselineBytes,
      baselineMiB: round(baselineBytes / MIB, 2),
      afterBytes,
      afterMiB: round(afterBytes / MIB, 2),
      deltaBytes,
      deltaMiB: round(deltaBytes / MIB, 2),
      baselineSamples,
      afterSamples,
    };
  } finally {
    if (child.exitCode === null) child.kill();
  }
}

async function main() {
  assert.equal(process.platform, "win32", "A6-03 Flutter 预算测量仅支持 Windows（依赖 Get-Process WorkingSet64 与 NSIS 安装包）");
  const options = parseArgs(process.argv.slice(2));

  const withRecord = await readRecord("last-successful-flutter-build.json");
  const baselineRecord = await readRecord("last-successful-flutter-baseline-build.json");
  assert.equal(withRecord.frontend, "flutter");
  assert.equal(withRecord.agentHostIncluded, true, "带 Agent 构建记录必须 agentHostIncluded=true");
  assert.equal(baselineRecord.frontend, "flutter");
  assert.equal(baselineRecord.agentHostIncluded, false, "基线构建记录必须 agentHostIncluded=false");
  const withPath = resolve(repositoryRoot, withRecord.installer);
  const baselinePath = resolve(repositoryRoot, baselineRecord.installer);
  for (const path of [withPath, baselinePath]) assert.ok(existsSync(path), `安装包不存在：${path}`);
  assert.notEqual(withPath, baselinePath, "带 Agent 与基线安装包必须是两个独立文件");
  const withBytes = (await stat(withPath)).size;
  const baselineBytes = (await stat(baselinePath)).size;
  const withSha = await sha256File(withPath);
  const baselineSha = await sha256File(baselinePath);
  assert.equal(withBytes, withRecord.installerBytes);
  assert.equal(withSha, withRecord.installerSha256);
  assert.equal(baselineBytes, baselineRecord.installerBytes);
  assert.equal(baselineSha, baselineRecord.installerSha256);
  const stagingPath = resolve(repositoryRoot, withRecord.stagingDir);
  assert.ok(stagingPath.startsWith(`${repositoryRoot}${sep}`), "stagingDir 必须位于仓库内");

  console.log(`[a6] with-agent installer: ${withPath} (${withBytes} bytes, sha256 ${withSha})`);
  console.log(`[a6] baseline installer:   ${baselinePath} (${baselineBytes} bytes, sha256 ${baselineSha})`);

  const staged = await stageHostForMeasure(stagingPath);
  let samples = [];
  let singleStream;
  let gatewayDelta;
  try {
    console.log(`[a6] measuring ${options.samples} independent Host processes (idle ${options.idleMs} ms)...`);
    for (let index = 0; index < options.samples; index += 1) {
      const sample = await measureHostSample(staged, options.idleMs);
      samples.push(sample);
      console.log(`[a6] host sample ${index + 1}/${options.samples}: ready ${sample.readyMs} ms, exit ${sample.exitMs} ms, idle ${sample.workingSetMiB} MiB`);
    }
    console.log("[a6] measuring Host single-stream working set...");
    singleStream = await measureSingleStream(staged, options.idleMs);
    console.log(`[a6] single-stream peak ${singleStream.maxOfSampledAndPeakMiB} MiB (sampled max ${singleStream.maxSampledMiB} MiB)`);
  } finally {
    await rm(staged.stageRoot, { recursive: true, force: true });
  }

  console.log("[a6] measuring production Rust gateway transport working set delta...");
  const probeExe = options.gatewayProbe ?? buildRustGatewayProbe();
  gatewayDelta = await measureGatewayDelta(probeExe);
  console.log(`[a6] rust gateway delta ${gatewayDelta.deltaMiB} MiB (base ${gatewayDelta.baselineMiB} MiB -> ${gatewayDelta.afterMiB} MiB)`);

  const maxReadyMs = Math.max(...samples.map((sample) => sample.readyMs));
  const maxExitMs = Math.max(...samples.map((sample) => sample.exitMs));
  const maxIdleBytes = Math.max(...samples.map((sample) => sample.workingSetBytes));
  const maxIdleMiB = round(maxIdleBytes / MIB, 2);
  const singleStreamMiB = singleStream.maxOfSampledAndPeakMiB;
  const gatewayMiB = gatewayDelta.deltaMiB;
  const agentUnpackedBytes = withRecord.agentResourceBytes;

  const report = {
    schemaVersion: 1,
    frontend: "flutter",
    target,
    generatedAt: new Date().toISOString(),
    measurement: {
      platform: process.platform,
      arch: process.arch,
      nodeVersion: `v24.19.0`,
      method: "Flutter Windows NSIS（makensis，LZMA solid）同配置构建：带 Agent Host 与不带 Agent 基线；随包 Node Host 在空 PATH 下启动并采样 OS WorkingSet64",
      hostSamples: samples.length,
      idleMs: options.idleMs,
      singleStreamPayloadSizes: singleStream.payloads.map((payload) => ({ label: payload.label, bytes: payload.bytes, sends: payload.sends })),
    },
    artifacts: {
      withAgentInstaller: {
        path: relative(repositoryRoot, withPath).split(sep).join("/"),
        bytes: withBytes,
        sha256: withSha,
      },
      baselineNoAgentInstaller: {
        path: relative(repositoryRoot, baselinePath).split(sep).join("/"),
        bytes: baselineBytes,
        sha256: baselineSha,
      },
    },
    overlay: {
      totalUnpackedBytes: agentUnpackedBytes,
      note: "带 Agent 随包资源解包总量（Node 24.19.0 + Pi Host 包 + 许可）来自 desktop.mjs 构建记录 agentResourceBytes；不含 VC runtime。",
    },
    budgets: [
      {
        id: "host-idle-workingset-mib",
        measured: `${maxIdleMiB} MiB`,
        limit: `<= ${FROZEN_BUDGETS.hostIdleWorkingSetBytes / MIB} MiB`,
        verdict: maxIdleBytes <= FROZEN_BUDGETS.hostIdleWorkingSetBytes ? "pass" : "fail",
      },
      {
        id: "host-single-stream-mib",
        measured: `${singleStreamMiB} MiB`,
        limit: `<= ${FROZEN_BUDGETS.hostSingleStreamBytes / MIB} MiB`,
        verdict: singleStream.maxOfSampledAndPeakBytes <= FROZEN_BUDGETS.hostSingleStreamBytes ? "pass" : "fail",
      },
      {
        id: "rust-gateway-delta-mib",
        measured: `${gatewayMiB} MiB`,
        limit: `<= ${FROZEN_BUDGETS.rustGatewayDeltaBytes / MIB} MiB`,
        verdict: gatewayDelta.deltaBytes <= FROZEN_BUDGETS.rustGatewayDeltaBytes ? "pass" : "fail",
      },
      {
        id: "host-ready-ms",
        measured: `${maxReadyMs} ms`,
        limit: `<= ${FROZEN_BUDGETS.hostReadyMs} ms`,
        verdict: maxReadyMs <= FROZEN_BUDGETS.hostReadyMs ? "pass" : "fail",
      },
      {
        id: "host-exit-ms",
        measured: `${maxExitMs} ms`,
        limit: `<= ${FROZEN_BUDGETS.hostExitMs} ms`,
        verdict: maxExitMs <= FROZEN_BUDGETS.hostExitMs ? "pass" : "fail",
      },
    ],
    evidence: {
      samples,
      singleStream,
      gatewayProbe: gatewayDelta,
      notes: [
        "Host 协议冻结上限为 MAX_PROMPT_BYTES=4096、MAX_FRAME_BYTES=64KiB；PERFORMANCE.md 中 340KB Unicode 与 1.8MB 文本属于 Rust 网关请求体（MAX_REQUEST_BYTES=2MiB），不能通过 Host 协议发送。host-single-stream-mib 实测为 10 次短文本 + 10 次 3900 字节 Unicode 文本的 working set 采样与进程峰值较大者。",
        "rust-gateway-delta-mib 为 Flutter 主进程内生产网关传输（SwitchableGatewayTransport::new：reqwest 客户端 + rustls TLS 根证书/连接池）构造前/后的 OS WorkingSet64 差值，实测对象是与 Flutter 主进程共享同一 teacell_bridge.dll 代码的 Rust 进程；不再沿用旧 Tauri debug 独立原型数字。",
      ],
    },
  };

  await mkdir(dirname(options.out), { recursive: true });
  await writeFile(options.out, `${JSON.stringify(report, null, 2)}\n`, "utf8");
  console.log(`[a6] report written: ${options.out}`);

  const results = recomputeBudgets(report, { repoRoot: repositoryRoot });
  const summary = summarize(results);
  for (const item of results) {
    const mark = item.verdict === "pass" ? "PASS" : "FAIL";
    const measured = item.measured === undefined ? "" : String(item.measured);
    console.log(`${mark}  ${String(item.id).padEnd(26)} ${measured.padStart(12)}  (${item.limit ?? ""})${item.reason ? `  — ${item.reason}` : ""}`);
  }
  console.log(`\n${summary.passed}/${summary.total} 通过`);
  if (!summary.allPass) process.exitCode = 1;
}

main().catch((error) => {
  console.error(`[a6] ${error instanceof Error ? error.stack ?? error.message : String(error)}`);
  process.exitCode = 1;
});
