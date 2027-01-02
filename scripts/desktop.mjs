#!/usr/bin/env node
/* global process, console */
/** Shared desktop entry point: target-specific native dependencies and bundled media tools. */
import { Buffer } from "node:buffer";
import { createHash } from "node:crypto";
import {
  appendFileSync,
  copyFileSync,
  cpSync,
  existsSync,
  mkdirSync,
  readdirSync,
  readFileSync,
  rmSync,
  statSync,
  writeFileSync,
} from "node:fs";
import { spawnSync } from "node:child_process";
import { dirname, join, relative, resolve, sep } from "node:path";
import { fileURLToPath } from "node:url";
import { verifyHeifCache } from "./heif-contract.mjs";
import { assertFlutterProductIdentity, assertProductIdentity } from "./product-identity.mjs";
import { buildFlutterInvocation, resolveFlutterExecutable } from "./flutter-gate.mjs";
import { WINDOWS_VC_RUNTIME_FILES, WINDOWS_VC_RUNTIME_PIN } from "./windows-vc-runtime.mjs";
import { assertInsideRepository, resolveTargetDirectory } from "./build-cache.mjs";

const root = resolve(dirname(fileURLToPath(import.meta.url)), "..");
const tauri = join(root, "src-tauri");
const core = join(root, "crates", "teacell-core");
const flutterApp = join(root, "flutter_app");
const manifestPath = join(tauri, "binaries", "manifest.json");
const heifManifestPath = join(core, "native", "heif-manifest.json");
const targets = {
  "x86_64-pc-windows-msvc": { os: "windows", ext: ".exe", heif: ["crates", "teacell-core", "native", "heif", "x86_64-pc-windows-msvc"] },
  "aarch64-apple-darwin": { os: "macos", ext: "", heif: ["crates", "teacell-core", "native", "heif", "aarch64-apple-darwin"] },
  "x86_64-unknown-linux-gnu": { os: "linux", ext: "", heif: ["crates", "teacell-core", "native", "heif", "x86_64-unknown-linux-gnu"] },
};
const flutterPlatformByTarget = {
  "x86_64-pc-windows-msvc": "windows",
  "aarch64-apple-darwin": "macos",
  "x86_64-unknown-linux-gnu": "linux",
};
const stagingRoot = join(root, "build-cache", "flutter-staging");

const sha256 = (file) => createHash("sha256").update(readFileSync(file)).digest("hex");
const die = (message) => { console.error(`[desktop] ${message}`); process.exit(1); };

function defaultTarget() {
  if (process.platform === "win32" && process.arch === "x64") return "x86_64-pc-windows-msvc";
  if (process.platform === "darwin" && process.arch === "arm64") return "aarch64-apple-darwin";
  if (process.platform === "linux" && process.arch === "x64") return "x86_64-unknown-linux-gnu";
  return null;
}

function parseArgs(args) {
  const [mode, ...rest] = args;
  let target;
  let strict = false;
  let frontend = "tauri";
  let noAgent = false;
  const passthrough = [];
  for (let i = 0; i < rest.length; i += 1) {
    if (rest[i] === "--target" && rest[i + 1]) target = rest[++i];
    else if (rest[i] === "--strict-release") strict = true;
    else if (rest[i] === "--frontend" && rest[i + 1]) frontend = rest[++i];
    else if (rest[i].startsWith("--frontend=")) frontend = rest[i].slice("--frontend=".length);
    else if (rest[i] === "--no-agent") noAgent = true;
    else passthrough.push(rest[i]);
  }
  return { mode, target: target ?? defaultTarget(), strict, frontend, noAgent, passthrough };
}

function validateVersions(frontend) {
  const packageJson = JSON.parse(readFileSync(join(root, "package.json"), "utf8"));
  if (frontend === "flutter") {
    try {
      assertFlutterProductIdentity({
        packageJson,
        pubspecYaml: readFileSync(join(flutterApp, "pubspec.yaml"), "utf8"),
        appIdentityDart: readFileSync(join(flutterApp, "lib", "app", "app_identity.dart"), "utf8"),
        nsisTemplate: readFileSync(join(root, "packaging", "nsis", "teacell-flutter.nsi"), "utf8"),
      });
    } catch (error) {
      die(`Flutter 产品身份校验失败：${error.message}`);
    }
    return packageJson.version;
  }
  const tauriConfig = JSON.parse(readFileSync(join(tauri, "tauri.conf.json"), "utf8"));
  const cargoToml = readFileSync(join(tauri, "Cargo.toml"), "utf8");
  try {
    assertProductIdentity(packageJson, tauriConfig, cargoToml);
  } catch (error) {
    die(`产品名称校验失败：${error.message}`);
  }
  const cargoVersion = cargoToml.match(/^version\s*=\s*"([^"]+)"/m)?.[1];
  const versions = [packageJson.version, tauriConfig.version, cargoVersion];
  if (versions.some((version) => !version) || new Set(versions).size !== 1) {
    die(`package.json、tauri.conf.json、Cargo.toml 版本必须一致（当前：${versions.join(", ")}）`);
  }
  return versions[0];
}

function readManifest() {
  try {
    return JSON.parse(readFileSync(manifestPath, "utf8"));
  } catch (error) {
    die(`媒体工具 manifest 不存在或无效：${error.message}`);
  }
}

function checkSidecars(target, meta, strict, mediaManifest) {
  const targetManifest = mediaManifest.targets?.[target];
  const results = [];
  for (const name of ["ffmpeg", "ffprobe"]) {
    const file = join(tauri, "binaries", `${name}-${target}${meta.ext}`);
    const present = existsSync(file) && statSync(file).isFile();
    const problems = [];
    if (strict) {
      const expected = targetManifest?.[`${name}Sha256`];
      if (!present) problems.push("文件缺失");
      if (!/^[a-f0-9]{64}$/i.test(expected ?? "")) problems.push("manifest SHA256 缺失");
      else if (present && sha256(file) !== expected) problems.push("SHA256 不匹配");
      if (present && meta.os !== "windows" && (statSync(file).mode & 0o111) === 0) problems.push("缺少可执行位");
    }
    results.push({ name, file, present, problems });
  }

  const licenseName = targetManifest?.licenseFileName ?? "LICENSE.txt";
  const safeLicenseName = typeof licenseName === "string" && licenseName.length > 0 && !/[\\/]/.test(licenseName) && licenseName !== "." && licenseName !== "..";
  const license = safeLicenseName ? join(tauri, "binaries", "licenses", target, licenseName) : "";
  const licensePresent = Boolean(license) && existsSync(license) && statSync(license).isFile();
  const licenseProblems = [];
  if (strict) {
    if (!safeLicenseName) licenseProblems.push("许可证文件名无效");
    if (!/^[a-f0-9]{64}$/i.test(targetManifest?.licenseSha256 ?? "")) licenseProblems.push("manifest 许可证 SHA256 缺失");
    else if (!licensePresent) licenseProblems.push("许可证文件缺失");
    else if (sha256(license) !== targetManifest.licenseSha256) licenseProblems.push("许可证 SHA256 不匹配");
  }
  results.push({ name: "license", file: license, present: licensePresent, problems: licenseProblems });

  const ffmpeg = results.find((item) => item.name === "ffmpeg");
  if (strict && ffmpeg?.present && ffmpeg.problems.length === 0 && Array.isArray(targetManifest?.requiredEncoders)) {
    const probe = spawnSync(ffmpeg.file, ["-hide_banner", "-encoders"], { encoding: "utf8", maxBuffer: 16 * 1024 * 1024 });
    const output = `${probe.stdout ?? ""}\n${probe.stderr ?? ""}`;
    const missing = targetManifest.requiredEncoders.filter((encoder) => !output.includes(encoder));
    if (probe.status !== 0 || missing.length) ffmpeg.problems.push(`编码器缺失：${missing.join(", ")}`);
  }
  return results;
}

function configureTargetEnv(target) {
  const env = { ...process.env };
  env.HEIF_BINARIES_DIR = join(core, "native", "heif", target);
  return env;
}

function readHeifManifest() {
  try {
    return JSON.parse(readFileSync(heifManifestPath, "utf8"));
  } catch (error) {
    die(`HEIF 来源 manifest 不存在或无效：${error.message}`);
  }
}

function prepareHeifLibraries(target) {
  const script = join(root, "scripts", "prepare-heif-libraries.mjs");
  const result = spawnSync(process.execPath, [script, "--target", target], { cwd: root, stdio: "inherit", env: process.env });
  if (result.error || result.status !== 0) {
    die(`HEIF 原生依赖准备失败；目标 ${target}，命令：npm run prepare-heif-libraries -- --target ${target}`);
  }
}

function prepareAgentHost(target) {
  if (target !== "x86_64-pc-windows-msvc") return null;
  const script = join(root, "scripts", "prepare-agent-host.mjs");
  const result = spawnSync(process.execPath, [script, "--target", target], {
    cwd: root,
    encoding: "utf8",
    env: process.env,
  });
  if (result.error || result.status !== 0) {
    die(`Agent Host资源准备失败；请核对固定Node/Pi版本、Node归档、许可证和依赖：${(result.stderr ?? "").trim()}`);
  }
  let prepared;
  try { prepared = JSON.parse((result.stdout ?? "").trim()); }
  catch { die("Agent Host资源准备结果无效"); }
  if (!prepared.overlay || !existsSync(prepared.overlay)) die("Agent Host Tauri资源overlay未生成");
  console.log(`[desktop] agent-host resources: ${prepared.agentFileCount} files, ${prepared.agentResourceBytes} bytes`);
  console.log(`[desktop] Visual C++ runtime: ${prepared.vcRuntimeVersion}, ${prepared.vcRuntimeFileCount} files, ${prepared.vcRuntimeBytes} bytes`);
  console.log(`[desktop] agent-host overlay: ${prepared.overlay}`);
  return prepared.overlay;
}

function runTauri(mode, target, passthrough, env, agentHostOverlay) {
  const cli = join(root, "node_modules", "@tauri-apps", "cli", "tauri.js");
  if (!existsSync(cli)) die("Tauri CLI 缺失，请先运行 npm ci");
  const args = [mode, "--target", target];
  if (mode === "build") args.push("--config", agentHostOverlay ?? "src-tauri/tauri.sidecar.conf.json");
  args.push(...passthrough);
  const buildLogPath = mode === "build" ? process.env.CANDIDATE_BUILD_LOG : null;
  const captureOutput = Boolean(buildLogPath);
  const buildRecordPath = join(root, "artifacts", "agent-host-build", "last-successful-desktop-build.json");
  if (mode === "build" && agentHostOverlay) rmSync(buildRecordPath, { force: true });
  const result = spawnSync(process.execPath, [cli, ...args], {
    cwd: root,
    stdio: captureOutput ? ["inherit", "pipe", "pipe"] : "inherit",
    ...(captureOutput ? { maxBuffer: 256 * 1024 * 1024 } : {}),
    env,
  });
  if (captureOutput) {
    const stdout = result.stdout ?? Buffer.alloc(0);
    const stderr = result.stderr ?? Buffer.alloc(0);
    const header = Buffer.from([
      `target: ${target}`,
      `command: ${process.execPath} ${[cli, ...args].join(" ")}`,
      "",
      "",
    ].join("\n"), "utf8");
    const log = Buffer.concat([header, stdout, Buffer.from("\n--- stderr ---\n", "utf8"), stderr]);
    mkdirSync(dirname(buildLogPath), { recursive: true });
    writeFileSync(buildLogPath, log);
    if (stdout) process.stdout.write(stdout);
    if (stderr) process.stderr.write(stderr);
  }
  if (result.error || result.status !== 0) die(`tauri ${mode} 失败（${result.error?.message ?? result.status ?? "signal"}）`);
  if (mode === "build" && agentHostOverlay) {
    mkdirSync(dirname(buildRecordPath), { recursive: true });
    writeFileSync(buildRecordPath, `${JSON.stringify({ schemaVersion: 1, target, overlay: agentHostOverlay }, null, 2)}\n`, { flag: "wx" });
  }
}

// ---------------------------------------------------------------------------
// Flutter frontend (F7 packaging)
// ---------------------------------------------------------------------------

function flutterOutputPath(target) {
  if (target === "x86_64-pc-windows-msvc") return join(flutterApp, "build", "windows", "x64", "runner", "Release");
  if (target === "aarch64-apple-darwin") {
    return join(flutterApp, "build", "macos", "Build", "Products", "Release", "teacell_ai_media_manager.app");
  }
  return join(flutterApp, "build", "linux", "x64", "release", "bundle");
}

function flutterBridgeLibrary(target) {
  const output = flutterOutputPath(target);
  if (target === "x86_64-pc-windows-msvc") return join(output, "teacell_bridge.dll");
  if (target === "aarch64-apple-darwin") return join(output, "Contents", "Frameworks", "libteacell_bridge.dylib");
  return join(output, "lib", "libteacell_bridge.so");
}

function flutterMainExecutable(target) {
  const output = flutterOutputPath(target);
  if (target === "x86_64-pc-windows-msvc") return join(output, "teacell_ai_media_manager.exe");
  if (target === "aarch64-apple-darwin") return join(output, "Contents", "MacOS", "teacell_ai_media_manager");
  return join(output, "teacell_ai_media_manager");
}

function createFlutterLogger(target) {
  const buildLogPath = process.env.CANDIDATE_BUILD_LOG || null;
  let headerWritten = false;
  return {
    ensureHeader(note) {
      if (!buildLogPath || headerWritten) return;
      mkdirSync(dirname(buildLogPath), { recursive: true });
      writeFileSync(buildLogPath, `target: ${target}\nfrontend: flutter\n${note ?? ""}\n`, "utf8");
      headerWritten = true;
    },
    note(text) {
      if (!buildLogPath) return;
      this.ensureHeader();
      appendFileSync(buildLogPath, text, "utf8");
    },
  };
}

function runExternal(logger, command, args, { cwd = root, env = process.env, label } = {}) {
  const result = spawnSync(command, args, {
    cwd,
    env,
    encoding: "utf8",
    maxBuffer: 512 * 1024 * 1024,
    windowsHide: true,
  });
  const text = `\n$ ${label ?? [command, ...args].join(" ")}\n${result.stdout ?? ""}${result.stderr ? `\n--- stderr ---\n${result.stderr}` : ""}\n[exit ${result.status}]\n`;
  logger.note(text);
  if (result.stdout) process.stdout.write(result.stdout);
  if (result.stderr) process.stderr.write(result.stderr);
  if (result.error || result.status !== 0) {
    die(`${label ?? command} 失败（${result.error?.message ?? result.status ?? "signal"}）`);
  }
  return result;
}

function runFlutterCommand(logger, args, { cwd = flutterApp } = {}) {
  const flutter = resolveFlutterExecutable({ platform: process.platform, env: process.env });
  logger.ensureHeader(`flutter: ${flutter.source} (${flutter.command})`);
  const invocation = buildFlutterInvocation(flutter.command, args, { platform: process.platform, env: process.env });
  logger.note(`\n$ flutter ${args.join(" ")}  # ${flutter.source} (${flutter.command})\n`);
  const result = spawnSync(invocation.command, invocation.args, {
    cwd,
    env: process.env,
    encoding: "utf8",
    maxBuffer: 512 * 1024 * 1024,
    windowsHide: true,
    windowsVerbatimArguments: invocation.via === "cmd",
  });
  const output = `${result.stdout ?? ""}${result.stderr ? `\n--- stderr ---\n${result.stderr}` : ""}\n[exit ${result.status}]\n`;
  logger.note(output);
  if (result.stdout) process.stdout.write(result.stdout);
  if (result.stderr) process.stderr.write(result.stderr);
  if (result.error || result.status !== 0) {
    die(`flutter ${args[0]} ${args[1] ?? ""} 失败（${result.error?.message ?? result.status ?? "signal"}）`);
  }
}

function pathBytes(path) {
  const info = statSync(path);
  if (info.isFile()) return info.size;
  let total = 0;
  for (const entry of readdirSync(path, { withFileTypes: true })) {
    const child = join(path, entry.name);
    if (entry.isDirectory()) total += pathBytes(child);
    else if (entry.isFile()) total += statSync(child).size;
  }
  return total;
}

function stageFlutterLicenses(target, heifManifest, mediaManifest, destination) {
  rmSync(destination, { recursive: true, force: true });
  mkdirSync(destination, { recursive: true });
  for (const name of ["LICENSE", "NOTICE"]) {
    const source = join(root, name);
    if (!existsSync(source)) die(`根目录缺少 ${name}`);
    copyFileSync(source, join(destination, name));
  }
  const noticesDir = join(root, "LICENSES");
  if (existsSync(noticesDir)) {
    mkdirSync(join(destination, "LICENSES"), { recursive: true });
    for (const entry of readdirSync(noticesDir)) {
      if (entry.toLowerCase().endsWith(".txt")) {
        copyFileSync(join(noticesDir, entry), join(destination, "LICENSES", entry));
      }
    }
  }
  const media = mediaManifest.targets?.[target];
  const licenseName = media?.licenseFileName ?? "LICENSE.txt";
  const mediaLicense = join(tauri, "binaries", "licenses", target, licenseName);
  if (!existsSync(mediaLicense) || sha256(mediaLicense) !== media?.licenseSha256) {
    die(`媒体工具许可证缺失或摘要不匹配：${mediaLicense}`);
  }
  mkdirSync(join(destination, "media-tools"), { recursive: true });
  copyFileSync(mediaLicense, join(destination, "media-tools", licenseName));
  const heifCache = join(core, "native", "heif", target);
  mkdirSync(join(destination, "heif"), { recursive: true });
  for (const library of heifManifest.libraries ?? []) {
    const source = join(heifCache, "licenses", library.licenseFileName);
    if (!existsSync(source) || sha256(source) !== library.licenseSha256) {
      die(`HEIF 许可证缺失或摘要不匹配：${source}`);
    }
    copyFileSync(source, join(destination, "heif", library.licenseFileName));
  }
}

function stageWindowsFlutterApp(target, meta, outputPath, stageBase, licenseDir, mediaManifest, heifManifest, logger, noAgent) {
  const stageAppDir = join(stageBase, noAgent ? "app-baseline" : "app");
  rmSync(stageAppDir, { recursive: true, force: true });
  mkdirSync(stageAppDir, { recursive: true });
  cpSync(outputPath, stageAppDir, { recursive: true });

  for (const name of ["ffmpeg", "ffprobe"]) {
    const source = join(tauri, "binaries", `${name}-${target}${meta.ext}`);
    if (!existsSync(source)) die(`媒体 sidecar 缺失：${source}`);
    copyFileSync(source, join(stageAppDir, `${name}${meta.ext}`));
  }

  const vcDirectory = join(root, "vendor", "vc-runtime", "x64");
  for (const name of WINDOWS_VC_RUNTIME_FILES) {
    const source = join(vcDirectory, name);
    const expected = WINDOWS_VC_RUNTIME_PIN.files[name];
    if (!existsSync(source) || !expected || sha256(source) !== expected.sha256 || statSync(source).size !== expected.bytes) {
      die(`VC runtime 文件缺失或与锁定版本不一致：${source}`);
    }
    copyFileSync(source, join(stageAppDir, name));
  }

  cpSync(licenseDir, join(stageAppDir, "licenses"), { recursive: true });

  let agentResourceBytes = 0;
  if (!noAgent) {
    const overlayPath = prepareAgentHost(target);
    const overlay = JSON.parse(readFileSync(overlayPath, "utf8"));
    const resources = overlay.bundle?.resources ?? {};
    let hostEntries = 0;
    for (const [source, destination] of Object.entries(resources)) {
      const normalized = String(destination).replaceAll("\\", "/");
      if (normalized !== "agent-host" && !normalized.startsWith("agent-host/")) continue;
      const resolvedSource = resolve(source);
      const targetPath = join(stageAppDir, ...normalized.split("/"));
      mkdirSync(dirname(targetPath), { recursive: true });
      cpSync(resolvedSource, targetPath, { recursive: true });
      agentResourceBytes += pathBytes(resolvedSource);
      hostEntries += 1;
    }
    if (hostEntries === 0) die("Agent Host资源overlay未包含 agent-host 条目");
    for (const required of [
      join(stageAppDir, "agent-host", "host", "src", "bootstrap.mjs"),
      join(stageAppDir, "agent-host", "host", "node_modules"),
      join(stageAppDir, "agent-host", "runtime", "node-v24.19.0-win-x64", "node.exe"),
      join(stageAppDir, "agent-host", "runtime", "node-v24.19.0-win-x64", "LICENSE"),
    ]) {
      if (!existsSync(required)) die(`Agent Host staging 缺少必要资源：${required}`);
    }
    logger.note(`[desktop] staged agent-host: ${hostEntries} entries, ${agentResourceBytes} bytes\n`);
  }

  for (const required of [
    "teacell_ai_media_manager.exe",
    "teacell_bridge.dll",
    "ffmpeg.exe",
    "ffprobe.exe",
    "licenses/media-tools",
    "licenses/heif",
  ]) {
    if (!existsSync(join(stageAppDir, required))) die(`Windows staging 缺少必要文件：${required}`);
  }
  return { stageAppDir, agentResourceBytes };
}

function findMakensis() {
  const candidates = [];
  if (process.env.MAKENSIS) candidates.push(process.env.MAKENSIS);
  if (process.platform === "win32") {
    const where = spawnSync("where", ["makensis"], { encoding: "utf8", windowsHide: true });
    if (where.status === 0) candidates.push(...(where.stdout ?? "").split(/\r?\n/).map((line) => line.trim()).filter(Boolean));
    if (process.env.LOCALAPPDATA) candidates.push(join(process.env.LOCALAPPDATA, "tauri", "NSIS", "makensis.exe"));
    candidates.push("C:\\Program Files (x86)\\NSIS\\makensis.exe", "C:\\Program Files\\NSIS\\makensis.exe");
  } else {
    const which = spawnSync("which", ["makensis"], { encoding: "utf8" });
    if (which.status === 0) candidates.push((which.stdout ?? "").trim());
    candidates.push("/usr/bin/makensis", "/usr/local/bin/makensis", "/opt/homebrew/bin/makensis", "/opt/local/bin/makensis");
  }
  const found = candidates.find((candidate) => candidate && existsSync(candidate));
  if (!found) {
    die(
      "未找到 makensis（需要 NSIS 3.x，支持 /INPUTCHARSET UTF8）。请安装 NSIS 或设置环境变量 MAKENSIS 指向可执行文件；"
      + `已查找：${candidates.filter(Boolean).join("；") || "(无)"}`,
    );
  }
  return found;
}

function writeFlutterBuildRecord(target, version, { noAgent, stagingDir, installerPath, agentResourceBytes }) {
  const recordDir = join(root, "artifacts", "agent-host-build");
  mkdirSync(recordDir, { recursive: true });
  const recordPath = join(recordDir, noAgent ? "last-successful-flutter-baseline-build.json" : "last-successful-flutter-build.json");
  const record = {
    schemaVersion: 1,
    frontend: "flutter",
    target,
    version,
    agentHostIncluded: !noAgent,
    stagingDir: relative(root, stagingDir).split(sep).join("/"),
    installer: relative(root, installerPath).split(sep).join("/"),
    installerBytes: statSync(installerPath).size,
    installerSha256: sha256(installerPath),
    agentResourceBytes,
    createdAt: new Date().toISOString(),
  };
  writeFileSync(recordPath, `${JSON.stringify(record, null, 2)}\n`, "utf8");
  return recordPath;
}

function runFlutterBuild(target, meta, version, mediaManifest, heifManifest, { noAgent }) {
  const logger = createFlutterLogger(target);
  const flutter = resolveFlutterExecutable({ platform: process.platform, env: process.env });
  logger.ensureHeader(`flutter: ${flutter.source} (${flutter.command})\nversion: ${version}\nnoAgent: ${noAgent}`);
  runFlutterCommand(logger, ["pub", "get"]);
  runFlutterCommand(logger, ["build", flutterPlatformByTarget[target], "--release"]);

  const outputPath = flutterOutputPath(target);
  if (!existsSync(outputPath)) die(`Flutter 构建输出不存在：${outputPath}`);
  const bridge = flutterBridgeLibrary(target);
  if (!existsSync(bridge)) die(`Flutter 构建缺少桥接动态库：${bridge}`);
  const mainExe = flutterMainExecutable(target);
  if (!existsSync(mainExe)) die(`Flutter 构建缺少主程序：${mainExe}`);

  const resolvedTargetDirectory = resolveTargetDirectory();
  if (!resolvedTargetDirectory) die("无法通过 cargo metadata 确定构建目录");
  const targetDirectory = assertInsideRepository(resolvedTargetDirectory, root);
  const stageBase = join(stagingRoot, target);
  mkdirSync(stageBase, { recursive: true });
  const licenseDir = join(stageBase, "licenses");
  stageFlutterLicenses(target, heifManifest, mediaManifest, licenseDir);

  let installerPath;
  let stagingDir;

  if (meta.os === "windows") {
    const staged = stageWindowsFlutterApp(target, meta, outputPath, stageBase, licenseDir, mediaManifest, heifManifest, logger, noAgent);
    stagingDir = staged.stageAppDir;
    const outName = noAgent
      ? `TeaCell AI Media Manager_${version}_x64-setup-noagent.exe`
      : `TeaCell AI Media Manager_${version}_x64-setup.exe`;
    const outDir = noAgent
      ? join(root, "artifacts", "flutter-budget", "no-agent", target)
      : join(targetDirectory, target, "release", "bundle", "nsis");
    mkdirSync(outDir, { recursive: true });
    installerPath = join(outDir, outName);
    const tempOut = join(stageBase, noAgent ? "teacell-setup-noagent.exe" : "teacell-setup.exe");
    rmSync(tempOut, { force: true });
    const makensis = findMakensis();
    const nsi = join(root, "packaging", "nsis", "teacell-flutter.nsi");
    const icon = join(flutterApp, "windows", "runner", "resources", "app_icon.ico");
    const args = [
      "/V2",
      "/INPUTCHARSET",
      "UTF8",
      "/DPRODUCTNAME=TeaCell AI Media Manager",
      "/DSHORTCUTNAME=茶馆",
      "/DMAINBINARYNAME=teacell_ai_media_manager.exe",
      `/DVERSION=${version}`,
      `/DSTAGE_DIR=${stagingDir}`,
      `/DOUTFILE=${tempOut}`,
      ...(existsSync(icon) ? [`/DINSTALLERICON=${icon}`] : []),
      nsi,
    ];
    runExternal(logger, makensis, args, { label: `${makensis} ${nsi}` });
    if (!existsSync(tempOut) || statSync(tempOut).size === 0) die(`makensis 未产出安装包：${tempOut}`);
    rmSync(installerPath, { force: true });
    copyFileSync(tempOut, installerPath);
    rmSync(tempOut, { force: true });
    const recordPath = writeFlutterBuildRecord(target, version, {
      noAgent,
      stagingDir,
      installerPath,
      agentResourceBytes: staged.agentResourceBytes,
    });
    console.log(`[desktop] flutter NSIS installer: ${installerPath} (${statSync(installerPath).size} bytes, sha256 ${sha256(installerPath)})`);
    console.log(`[desktop] flutter build record: ${recordPath}`);
  } else if (meta.os === "macos") {
    stagingDir = join(stageBase, "dmg");
    const archLabel = target.startsWith("aarch64") ? "aarch64" : "x64";
    const outName = `TeaCell AI Media Manager_${version}_${archLabel}.dmg`;
    const outDir = join(targetDirectory, target, "release", "bundle", "dmg");
    mkdirSync(outDir, { recursive: true });
    installerPath = join(outDir, outName);
    runExternal(logger, "bash", [
      join(root, "packaging", "macos", "build-dmg.sh"),
      outputPath,
      stagingDir,
      installerPath,
      version,
      join(tauri, "binaries"),
      target,
      licenseDir,
      "茶馆",
    ], { label: "packaging/macos/build-dmg.sh" });
    if (!existsSync(installerPath)) die(`macOS 打包未产出 DMG：${installerPath}`);
    console.log(`[desktop] flutter DMG: ${installerPath} (${statSync(installerPath).size} bytes, sha256 ${sha256(installerPath)})`);
  } else {
    stagingDir = join(stageBase, "deb");
    const outName = `teacell-ai-media-manager_${version}_amd64.deb`;
    const outDir = join(targetDirectory, target, "release", "bundle", "deb");
    mkdirSync(outDir, { recursive: true });
    installerPath = join(outDir, outName);
    runExternal(logger, "bash", [
      join(root, "packaging", "linux", "build-deb.sh"),
      outputPath,
      stagingDir,
      installerPath,
      version,
      join(tauri, "binaries"),
      target,
      licenseDir,
      join(flutterApp, "linux", "runner", "resources", "tea_icon.png"),
      join(root, "packaging", "linux", "teacell-ai-media-manager.desktop"),
      join(root, "packaging", "linux", "control.in"),
    ], { label: "packaging/linux/build-deb.sh" });
    if (!existsSync(installerPath)) die(`Linux 打包未产出 DEB：${installerPath}`);
    console.log(`[desktop] flutter DEB: ${installerPath} (${statSync(installerPath).size} bytes, sha256 ${sha256(installerPath)})`);
  }
}

function main() {
  const { mode, target, strict, frontend, noAgent, passthrough } = parseArgs(process.argv.slice(2));
  if (!["dev", "build", "check"].includes(mode)) die("用法：npm run desktop:<dev|build|check> -- --target <triple> [--frontend tauri|flutter]");
  if (!["tauri", "flutter"].includes(frontend)) die(`--frontend 仅支持 tauri 或 flutter：${frontend}`);
  if (!target || !targets[target]) die(`不支持或无法推断 target：${target ?? "(none)"}`);
  if (frontend === "tauri" && noAgent) die("--no-agent 仅适用于 --frontend flutter");
  if (frontend === "flutter" && mode === "dev") die("flutter 前端不支持 desktop dev；请在 flutter_app/ 运行 flutter run");

  const version = validateVersions(frontend);
  const meta = targets[target];
  const mediaManifest = readManifest();
  const heifManifest = readHeifManifest();
  if (!mediaManifest.targets?.[target]) die(`媒体工具 manifest 缺少目标：${target}`);
  const expectedRunner = mediaManifest.targets[target].runner;
  if (!expectedRunner || process.platform !== expectedRunner.os || process.arch !== expectedRunner.arch) {
    die(`目标必须由原生 runner 构建：${target} 需要 ${expectedRunner?.os ?? "?"}/${expectedRunner?.arch ?? "?"}，当前 ${process.platform}/${process.arch}`);
  }
  const effectiveStrict = strict || mode === "build";
  console.log(`[desktop] mode=${mode} frontend=${frontend} target=${target} version=${version} os=${meta.os} host=${process.platform}/${process.arch}`);

  if (mode !== "check") prepareHeifLibraries(target);
  const heifResult = verifyHeifCache(join(core, "native", "heif", target), heifManifest, target);
  const heifCurrent = heifResult.ok && !heifResult.legacy;
  const heifStatus = heifCurrent
    ? "verified"
    : heifResult.ok
      ? "legacy marker; re-run prepare-heif-libraries to upgrade"
      : `not prepared (${heifResult.reason})`;
  console.log(`[desktop] heif: ${heifStatus}`);

  const sidecars = checkSidecars(target, meta, effectiveStrict, mediaManifest);
  for (const item of sidecars) {
    const problems = item.problems.length ? ` (${item.problems.join("；")})` : "";
    console.log(`[desktop] ${item.name}: ${item.present ? item.file : "missing"}${problems}`);
  }
  if (effectiveStrict && !heifCurrent) {
    die(`严格校验失败；先运行 npm run prepare-heif-libraries -- --target ${target}`);
  }
  if (effectiveStrict && sidecars.some((item) => item.problems.length)) {
    die(`严格校验失败；先运行 npm run prepare-media-tools -- --target ${target}`);
  }

  if (frontend === "flutter") {
    if (mode === "check") {
      console.log(`[desktop] flutter check passed: ${target} ${version}`);
      return;
    }
    runFlutterBuild(target, meta, version, mediaManifest, heifManifest, { noAgent });
    return;
  }

  const agentHostOverlay = prepareAgentHost(target);
  if (mode === "check") return;
  if (!heifCurrent) die(`HEIF 原生依赖校验失败；先运行 npm run prepare-heif-libraries -- --target ${target}`);
  runTauri(mode, target, passthrough, configureTargetEnv(target), agentHostOverlay);
}

main();
