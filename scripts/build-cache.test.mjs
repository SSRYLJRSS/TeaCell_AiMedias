import assert from "node:assert/strict";
import { linkSync, mkdirSync, mkdtempSync, rmSync, writeFileSync } from "node:fs";
import { tmpdir } from "node:os";
import { join, resolve } from "node:path";
import test from "node:test";
import {
  assertInsideRepository,
  findIncrementalDirectories,
  formatBytes,
  inspectCache,
  parseArgs,
  selectPrunable,
} from "./build-cache.mjs";

const DAY_MS = 24 * 60 * 60 * 1000;

test("formatBytes renders human readable sizes with stable precision", () => {
  assert.equal(formatBytes(0), "0 B");
  assert.equal(formatBytes(999), "999 B");
  assert.equal(formatBytes(1024), "1.0 KiB");
  assert.equal(formatBytes(1024 ** 3), "1.0 GiB");
  assert.equal(formatBytes(-1), "unknown");
});

test("assertInsideRepository rejects the repository root and any out-of-tree path", () => {
  // 用平台临时目录构造绝对路径：硬编码 Windows 盘符在 Linux/macOS runner 上会被
  // path.resolve 当成相对路径拼接，断言就不再检验被测函数本身。
  const root = join(tmpdir(), "build-cache-repository-root");
  const outside = join(tmpdir(), "build-cache-elsewhere", "target");
  assert.throws(() => assertInsideRepository(root, root), /不能是仓库根/);
  assert.throws(() => assertInsideRepository(outside, root), /必须位于仓库内/);
  const inside = join(root, "build-cache", "target");
  assert.equal(assertInsideRepository(inside, root), resolve(inside));
});

test("selectPrunable always reclaims incremental and expires only stale entries", () => {
  const now = Date.UTC(2026, 9, 18);
  const entries = [
    { name: "incremental", mtimeMs: now, bytes: 10 },
    { name: "debug", mtimeMs: now, bytes: 20 },
    { name: "release", mtimeMs: now - 30 * DAY_MS, bytes: 30 },
  ];
  const prunable = selectPrunable(entries, { now, retentionDays: 7 });
  assert.deepEqual(
    prunable.map((entry) => entry.name),
    ["incremental", "release"],
  );
});

test("selectPrunable keeps everything inside the retention window", () => {
  const now = Date.UTC(2026, 9, 18);
  const entries = [{ name: "debug", mtimeMs: now - DAY_MS, bytes: 1 }];
  assert.deepEqual(selectPrunable(entries, { now, retentionDays: 7 }), []);
});

test("parseArgs accepts documented flags and rejects unknown ones", () => {
  assert.deepEqual(parseArgs(["status"]), { mode: "status", dryRun: false, all: false, retentionDays: 7 });
  assert.deepEqual(parseArgs(["clean", "--dry-run", "--retention-days", "3"]), {
    mode: "clean",
    dryRun: true,
    all: false,
    retentionDays: 3,
  });
  assert.equal(parseArgs(["clean", "--all"]).all, true);
  assert.throws(() => parseArgs(["clean", "--nope"]), /未知参数/);
  assert.throws(() => parseArgs(["clean", "--retention-days", "-2"]), /非负数字/);
  assert.throws(() => parseArgs(["clean", "--retention-days", "abc"]), /非负数字/);
});

test("inspectCache reports per-entry bytes and sorts largest first", () => {
  const directory = mkdtempSync(join(tmpdir(), "build-cache-test-"));
  try {
    mkdirSync(join(directory, "debug"));
    writeFileSync(join(directory, "debug", "big.bin"), "x".repeat(4096));
    writeFileSync(join(directory, "small.txt"), "hello");
    const cache = inspectCache(directory);
    assert.equal(cache.exists, true);
    assert.equal(cache.totalBytes, 4096 + 5);
    assert.deepEqual(
      cache.entries.map((entry) => entry.name),
      ["debug", "small.txt"],
    );
  } finally {
    rmSync(directory, { recursive: true, force: true });
  }
});

test("inspectCache reports a missing directory instead of throwing", () => {
  const cache = inspectCache(join(tmpdir(), "build-cache-definitely-missing"));
  assert.equal(cache.exists, false);
  assert.equal(cache.totalBytes, 0);
  assert.deepEqual(cache.entries, []);
});

test("inspectCache deduplicates hard links so the budget reflects physical bytes", (t) => {
  const directory = mkdtempSync(join(tmpdir(), "build-cache-hardlink-"));
  try {
    mkdirSync(join(directory, "debug"));
    mkdirSync(join(directory, "release"));
    const source = join(directory, "debug", "artifact.bin");
    writeFileSync(source, "x".repeat(4096));
    try {
      linkSync(source, join(directory, "release", "artifact.bin"));
    } catch {
      t.skip("当前文件系统不支持硬链接，跳过 inode 去重断言");
      return;
    }
    const cache = inspectCache(directory);
    assert.equal(cache.totalBytes, 4096, "同一 inode 的硬链接只能计入一次");
  } finally {
    rmSync(directory, { recursive: true, force: true });
  }
});

test("findIncrementalDirectories finds nested Cargo incremental caches and skips deps", () => {
  const directory = mkdtempSync(join(tmpdir(), "build-cache-incremental-"));
  try {
    mkdirSync(join(directory, "debug", "incremental"), { recursive: true });
    mkdirSync(join(directory, "x86_64-pc-windows-msvc", "release", "incremental"), { recursive: true });
    mkdirSync(join(directory, "debug", "deps", "nested", "incremental"), { recursive: true });
    writeFileSync(join(directory, "debug", "incremental", "a.bin"), "x".repeat(128));
    writeFileSync(join(directory, "x86_64-pc-windows-msvc", "release", "incremental", "b.bin"), "x".repeat(256));
    const found = findIncrementalDirectories(directory);
    assert.deepEqual(
      found.map((entry) => entry.name).sort(),
      ["debug/incremental", "x86_64-pc-windows-msvc/release/incremental"],
    );
    assert.equal(found.reduce((sum, entry) => sum + entry.bytes, 0), 128 + 256);
  } finally {
    rmSync(directory, { recursive: true, force: true });
  }
});
