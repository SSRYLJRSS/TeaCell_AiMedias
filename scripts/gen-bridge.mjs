#!/usr/bin/env node
/* global process, console, Buffer */
/**
 * Generate (or verify) the flutter_rust_bridge 2.13.0 bindings for F2.
 *
 * Usage:
 *   node scripts/gen-bridge.mjs           # regenerate Rust + Dart bindings
 *   node scripts/gen-bridge.mjs --check   # fail on drift without leaving changes
 *
 * The generated files are committed:
 *   - crates/teacell-bridge/src/frb_generated.rs
 *   - flutter_app/lib/src/rust/**
 */
import { spawnSync } from "node:child_process";
import { createHash } from "node:crypto";
import {
  existsSync,
  mkdirSync,
  readdirSync,
  readFileSync,
  rmSync,
  statSync,
  writeFileSync,
} from "node:fs";
import { homedir } from "node:os";
import { delimiter, dirname, join, relative, resolve } from "node:path";
import { fileURLToPath } from "node:url";

const EXPECTED_VERSION = "2.13.0";
const root = resolve(dirname(fileURLToPath(import.meta.url)), "..");
const flutterApp = join(root, "flutter_app");
const configFile = "flutter_rust_bridge.yaml";
const rustGenerated = join(root, "crates", "teacell-bridge", "src", "frb_generated.rs");
const dartGeneratedRoot = join(flutterApp, "lib", "src", "rust");
const checkOnly = process.argv.includes("--check");

const toPosix = (value) => value.replaceAll("\\", "/");
const sha256 = (bytes) => createHash("sha256").update(bytes).digest("hex");

/**
 * Generated files are committed with LF. Windows checkouts (core.autocrlf=true)
 * hand codegen CRLF input while FRB writes LF; compare content modulo CRLF/LF
 * so checkout line endings alone are not reported as generator drift.
 */
export function normalizeLineEndings(bytes) {
  if (bytes === null) return null;
  return Buffer.from(bytes.toString("latin1").replace(/\r\n/g, "\n"), "latin1");
}

const hostTargetTriple = () => {
  const arch = { x64: "x86_64", arm64: "aarch64" }[process.arch];
  if (!arch) throw new Error(`不支持的 Node 架构：${process.arch}`);
  if (process.platform === "win32") return `${arch}-pc-windows-msvc`;
  if (process.platform === "darwin") return `${arch}-apple-darwin`;
  if (process.platform === "linux") return `${arch}-unknown-linux-gnu`;
  throw new Error(`不支持的平台：${process.platform}`);
};

const pathKeyOf = (env) =>
  Object.keys(env).find((key) => key.toUpperCase() === "PATH") ?? "PATH";

const buildEnv = () => {
  const env = { ...process.env };
  const pathKey = pathKeyOf(env);
  const entries = (env[pathKey] ?? "").split(delimiter).filter(Boolean);
  const seen = new Set(entries.map((entry) => (process.platform === "win32" ? entry.toLowerCase() : entry)));
  const addDir = (dir) => {
    if (!dir) return;
    const resolved = resolve(dir);
    const key = process.platform === "win32" ? resolved.toLowerCase() : resolved;
    if (!seen.has(key) && existsSync(resolved)) {
      seen.add(key);
      entries.push(resolved);
    }
  };

  // Make Flutter/Dart discoverable to the codegen binary on every host without
  // requiring the caller to pre-edit PATH. FRB needs Dart to format output and
  // Cargo to inspect the workspace.
  for (const dir of entries.slice()) {
    if (existsSync(join(dir, "flutter")) || existsSync(join(dir, "flutter.bat"))) {
      addDir(join(dir, "cache", "dart-sdk", "bin"));
    }
  }
  if (process.env.FLUTTER_BIN) {
    const flutterBin = process.env.FLUTTER_BIN;
    if (existsSync(flutterBin) && statSync(flutterBin).isFile()) {
      addDir(dirname(flutterBin));
      addDir(join(dirname(flutterBin), "cache", "dart-sdk", "bin"));
    }
  }
  if (process.env.FLUTTER_ROOT) {
    addDir(join(process.env.FLUTTER_ROOT, "bin"));
    addDir(join(process.env.FLUTTER_ROOT, "bin", "cache", "dart-sdk", "bin"));
  }
  const flutterCandidates =
    process.platform === "win32"
      ? ["C:\\tools\\flutter\\bin", join(homedir(), "flutter", "bin")]
      : [
          "/opt/homebrew/bin",
          "/usr/local/bin",
          join(homedir(), "flutter", "bin"),
          join(homedir(), "development", "flutter", "bin"),
        ];
  for (const dir of flutterCandidates) {
    addDir(dir);
    addDir(join(dir, "cache", "dart-sdk", "bin"));
  }
  if (process.env.CARGO_HOME) addDir(join(process.env.CARGO_HOME, "bin"));
  addDir(join(homedir(), ".cargo", "bin"));
  env[pathKey] = entries.join(delimiter);

  if (!env.HEIF_BINARIES_DIR || !existsSync(env.HEIF_BINARIES_DIR)) {
    const target = process.env.TEACELL_BRIDGE_TARGET || hostTargetTriple();
    const candidates = [
      join(root, "crates", "teacell-core", "native", "heif", target),
      join(root, "src-tauri", "native", "heif", target),
    ];
    const verified = candidates.find((candidate) => existsSync(candidate));
    if (!verified) {
      console.error(
        `HEIF 校验库未准备：缺少 crates/teacell-core/native/heif/${target}。\n` +
          `请先执行：npm run prepare-heif-libraries -- --target ${target}`,
      );
      process.exit(1);
    }
    env.HEIF_BINARIES_DIR = verified;
  }
  return env;
};

const findCodegen = (env) => {
  if (process.env.FRB_CODEGEN) return process.env.FRB_CODEGEN;
  const names =
    process.platform === "win32"
      ? ["flutter_rust_bridge_codegen.exe", "flutter_rust_bridge_codegen"]
      : ["flutter_rust_bridge_codegen"];
  const dirs = [];
  if (process.env.CARGO_HOME) dirs.push(join(process.env.CARGO_HOME, "bin"));
  dirs.push(join(homedir(), ".cargo", "bin"));
  if (process.platform === "win32") dirs.push("C:\\tools\\flutter\\bin");
  const pathKey = pathKeyOf(env);
  dirs.push(...(env[pathKey] ?? "").split(delimiter).filter(Boolean));
  for (const dir of dirs) {
    for (const name of names) {
      const candidate = join(dir, name);
      if (existsSync(candidate)) return candidate;
    }
  }
  return null;
};

const listFiles = (dir) => {
  if (!existsSync(dir)) return [];
  const out = [];
  for (const entry of readdirSync(dir, { withFileTypes: true })) {
    const full = join(dir, entry.name);
    if (entry.isDirectory()) out.push(...listFiles(full));
    else if (entry.isFile()) out.push(full);
  }
  return out;
};

const targetFiles = () => [rustGenerated, ...listFiles(dartGeneratedRoot)].sort();

const snapshot = () =>
  new Map(targetFiles().map((file) => [file, existsSync(file) ? readFileSync(file) : null]));

export const driftBetween = (before, after) => {
  const paths = new Set([...before.keys(), ...after.keys()]);
  const drift = [];
  for (const file of [...paths].sort()) {
    const a = before.has(file) ? before.get(file) : null;
    const b = after.has(file) ? after.get(file) : null;
    if (a === null && b === null) continue;
    if (a === null) drift.push({ file, kind: "added" });
    else if (b === null) drift.push({ file, kind: "removed" });
    else if (!normalizeLineEndings(a).equals(normalizeLineEndings(b))) {
      drift.push({ file, kind: "modified" });
    }
  }
  return drift;
};

const restoreSnapshot = (before) => {
  const current = new Set(targetFiles());
  for (const file of current) {
    if (!before.has(file)) rmSync(file, { force: true });
  }
  for (const [file, bytes] of before) {
    if (bytes === null) continue;
    mkdirSync(dirname(file), { recursive: true });
    writeFileSync(file, bytes);
  }
};

const manifest = () => {
  const files = targetFiles().map((file) => ({
    path: toPosix(relative(root, file)),
    bytes: statSync(file).size,
    sha256: sha256(readFileSync(file)),
  }));
  const combined = sha256(Buffer.from(files.map((file) => `${file.path}:${file.sha256}\n`).join("")));
  return { files, combined };
};

function normalizeGeneratedFilesToLf() {
  for (const file of targetFiles()) {
    if (!existsSync(file)) continue;
    const current = readFileSync(file);
    const normalized = normalizeLineEndings(current);
    if (!normalized.equals(current)) writeFileSync(file, normalized);
  }
}

function main() {
  const env = buildEnv();
  const codegen = findCodegen(env);
  if (!codegen) {
    console.error(
      `未找到 flutter_rust_bridge_codegen ${EXPECTED_VERSION}。\n` +
        `请安装与 pubspec 锁定的同版本：\n` +
        `  cargo install flutter_rust_bridge_codegen --version ${EXPECTED_VERSION} --locked\n` +
        `或设置 FRB_CODEGEN 指向已安装的二进制。`,
    );
    process.exit(1);
  }

  const versionRun = spawnSync(codegen, ["--version"], { env, encoding: "utf8" });
  if (versionRun.error || versionRun.status !== 0) {
    console.error(`无法运行 ${codegen}：${versionRun.error?.message ?? versionRun.status}`);
    process.exit(1);
  }
  const versionText = `${versionRun.stdout ?? ""}${versionRun.stderr ?? ""}`.trim();
  if (!versionText.includes(EXPECTED_VERSION)) {
    console.error(`flutter_rust_bridge_codegen 版本不匹配：需要 ${EXPECTED_VERSION}，实际：${versionText}`);
    process.exit(1);
  }

  const before = snapshot();
  console.log(
    `${checkOnly ? "[check] " : ""}flutter_rust_bridge_codegen ${EXPECTED_VERSION} (${codegen})`,
  );
  console.log(`HEIF_BINARIES_DIR=${env.HEIF_BINARIES_DIR}`);
  const generated = spawnSync(
    codegen,
    [
      "generate",
      "--config-file",
      configFile,
      "--no-dart-fix",
      "--no-auto-upgrade-dependency",
    ],
    { cwd: flutterApp, env, stdio: "inherit" },
  );

  if (generated.error || generated.status !== 0) {
    if (checkOnly) restoreSnapshot(before);
    console.error(`FRB codegen 失败：${generated.error?.message ?? generated.status}`);
    process.exit(generated.status ?? 1);
  }

  if (!checkOnly) normalizeGeneratedFilesToLf();
  const after = snapshot();
  const drift = driftBetween(before, after);

  if (checkOnly) {
    if (drift.length > 0) {
      restoreSnapshot(before);
      console.error("FRB 生成物与已提交版本不一致（已恢复原文件）：");
      for (const item of drift) {
        console.error(`  ${item.kind}: ${toPosix(relative(root, item.file))}`);
      }
      console.error("请运行 node scripts/gen-bridge.mjs 后提交生成物。");
      process.exit(1);
    }
    const summary = manifest();
    console.log(`Bridge codegen 无漂移：${summary.files.length} 个生成文件，combined sha256=${summary.combined}`);
    process.exit(0);
  }

  const summary = manifest();
  console.log(`Bridge codegen 完成：${summary.files.length} 个文件，combined sha256=${summary.combined}`);
  for (const file of summary.files) {
    console.log(`  ${file.path} (${file.bytes} bytes, sha256=${file.sha256})`);
  }
}

const invokedDirectly =
  process.argv[1] !== undefined &&
  (process.platform === "win32"
    ? resolve(process.argv[1]).toLowerCase() === fileURLToPath(import.meta.url).toLowerCase()
    : resolve(process.argv[1]) === fileURLToPath(import.meta.url));

if (invokedDirectly) main();
