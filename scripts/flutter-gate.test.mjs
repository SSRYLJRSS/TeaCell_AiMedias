import assert from "node:assert/strict";
import { mkdirSync, mkdtempSync, readFileSync, rmSync, writeFileSync } from "node:fs";
import { tmpdir } from "node:os";
import { dirname, join } from "node:path";
import test from "node:test";

import {
  ALL_STEPS,
  EXPECTED_BINARY_NAME,
  EXPECTED_PRODUCT_VERSION,
  EXPECTED_WINDOW_TITLE,
  REPOSITORY_ROOT,
  buildFlutterInvocation,
  collectIdentityMismatches,
  findHardcodedColorViolations,
  parseArgs,
  parseYaml,
  resolveFlutterExecutable,
  scanHardcodedColors,
  validateYamlFiles,
} from "./flutter-gate.mjs";
import { driftBetween, normalizeLineEndings } from "./gen-bridge.mjs";

function makeTempTree(prefix, files) {
  const root = mkdtempSync(join(tmpdir(), prefix));
  for (const [relativePath, content] of Object.entries(files)) {
    const file = join(root, relativePath);
    mkdirSync(dirname(file), { recursive: true });
    writeFileSync(file, content, "utf8");
  }
  return root;
}

// ---------------------------------------------------------------------------
// Zero hardcoded colors
// ---------------------------------------------------------------------------

test("color regex flags Color(0x, Colors. and Color.from on code lines", () => {
  const source = [
    "final a = Color(0xFF112233);",
    "final b = const Color( 0x80FFFFFF);",
    "final c = Colors.red;",
    "final d = Color.fromARGB(255, 1, 2, 3);",
    "final e = Color.from(alpha: 1, red: 0, green: 0, blue: 0);",
    "final ok = theme.bg;",
  ].join("\n");
  const violations = findHardcodedColorViolations(source);
  assert.deepEqual(
    violations.map((violation) => [violation.line, violation.pattern]),
    [
      [1, "Color(0x"],
      [2, "Color(0x"],
      [3, "Colors."],
      [4, "Color.from"],
      [5, "Color.from"],
    ],
  );
});

test("color regex ignores line comments and non-matching semantic tokens", () => {
  const source = [
    "// final a = Color(0xFF112233);",
    "/// 文档注释里的 Colors.red 只是示例",
    "final bg = tea.bg;",
    "final color = theme.colorScheme.primary;",
  ].join("\n");
  assert.deepEqual(findHardcodedColorViolations(source), []);
});

test("scanHardcodedColors exempts lib/core/theme and reports file:line elsewhere", () => {
  const root = makeTempTree("teacell-colors-", {
    "flutter_app/lib/core/theme/tea_theme.dart": "const a = Color(0xFFFF0000);\nconst b = Colors.red;\n",
    "flutter_app/lib/app/bad.dart": "// ok\nconst a = Color(0xFF00FF00);\n",
    "flutter_app/lib/features/widget.dart": "const b = Colors.blue;\n",
    "flutter_app/test/ignored.dart": "const c = Color(0xFF0000FF);\n",
    "flutter_app/lib/readme.md": "Color(0xFF123456)\n",
  });
  try {
    const { scannedFiles, violations } = scanHardcodedColors(root);
    assert.equal(scannedFiles, 2);
    assert.deepEqual(
      violations.map((violation) => `${violation.file}:${violation.line}`),
      ["flutter_app/lib/app/bad.dart:2", "flutter_app/lib/features/widget.dart:1"],
    );
  } finally {
    rmSync(root, { recursive: true, force: true });
  }
});

test("the repository itself has no hardcoded colors outside lib/core/theme", () => {
  const { violations } = scanHardcodedColors(REPOSITORY_ROOT);
  assert.deepEqual(violations, []);
});

// ---------------------------------------------------------------------------
// YAML subset parser
// ---------------------------------------------------------------------------

test("parseYaml handles mappings, sequences, inline mappings, flow values, quotes and block scalars", () => {
  const source = [
    "name: demo # trailing comment",
    "description: \"茶馆 # 不是注释\" # 注释",
    "nested:",
    "  list:",
    "    - x: 1",
    "      y: [a, b]",
    "    - {k: v, n: 2}",
    "  empty: {}",
    "  flow: []",
    "script: |",
    "  echo hi: there",
    "  # 不是注释",
    "  echo done",
    "last: 'it''s ok'",
    "",
  ].join("\n");
  const { value, errors } = parseYaml(source);
  assert.deepEqual(errors, []);
  assert.equal(value.name, "demo");
  assert.equal(value.description, "茶馆 # 不是注释");
  assert.deepEqual(value.nested.list, [
    { x: "1", y: ["a", "b"] },
    { k: "v", n: "2" },
  ]);
  assert.deepEqual(value.nested.empty, {});
  assert.deepEqual(value.nested.flow, []);
  assert.equal(value.script, "echo hi: there\n# 不是注释\necho done");
  assert.equal(value.last, "it's ok");
});

test("parseYaml rejects tab indentation", () => {
  const { value, errors } = parseYaml("a:\n\tb: 1\n");
  assert.equal(value, null);
  assert.ok(errors.some((error) => error.includes("制表符")));
});

test("parseYaml rejects unterminated quoted scalars and flow collections", () => {
  const quote = parseYaml("a: \"oops\n");
  assert.equal(quote.value, null);
  assert.ok(quote.errors.some((error) => error.includes("未闭合")));

  const flow = parseYaml("a: [1, 2\n");
  assert.equal(flow.value, null);
  assert.ok(flow.errors.some((error) => error.includes("flow")));

  const flowMap = parseYaml("a: {x: 1, y\n");
  assert.equal(flowMap.value, null);
  assert.ok(flowMap.errors.length > 0);
});

test("parseYaml rejects inconsistent indentation and unexpected nesting after a scalar", () => {
  const dedent = parseYaml("a:\n    b: 1\n  c: 2\n");
  assert.equal(dedent.value, null);
  assert.ok(dedent.errors.some((error) => error.includes("缩进")));

  const nestedAfterScalar = parseYaml("a: 1\n  b: 2\n");
  assert.equal(nestedAfterScalar.value, null);
  assert.ok(nestedAfterScalar.errors.some((error) => error.includes("意外的嵌套结构")));
});

test("parseYaml rejects duplicate mapping keys and missing colons", () => {
  const duplicate = parseYaml("a: 1\na: 2\n");
  assert.equal(duplicate.value, null);
  assert.ok(duplicate.errors.some((error) => error.includes('重复的键 "a"')));

  const missingColon = parseYaml("a: 1\nbare line\n");
  assert.equal(missingColon.value, null);
  assert.ok(missingColon.errors.some((error) => error.includes("未找到冒号")));
});

test("parseYaml rejects sequence items without a parent key inside a mapping", () => {
  const result = parseYaml("a: 1\n- stray\n");
  assert.equal(result.value, null);
  assert.ok(result.errors.some((error) => error.includes("缺少父键")));
});

const VALID_PUBSPEC = [
  "name: teacell_ai_media_manager",
  "description: \"茶馆 AI 素材管理\"",
  "publish_to: 'none'",
  "version: 1.0.2+1",
  "environment:",
  "  sdk: ^3.14.0",
  "dependencies:",
  "  flutter:",
  "    sdk: flutter",
  "  material_ui: ^1.14.0",
  "flutter:",
  "  uses-material-design: true",
  "  assets:",
  "    - assets/brand/tea_icon.png",
  "",
].join("\n");

const VALID_WORKFLOW = [
  "name: code-gate",
  "on:",
  "  push:",
  "    branches: [main]",
  "  workflow_dispatch:",
  "permissions:",
  "  contents: read",
  "jobs:",
  "  flutter:",
  "    runs-on: ${{ matrix.runner }}",
  "    steps:",
  "      - uses: actions/checkout@v7",
  "      - name: Gate",
  "        run: |",
  "          node scripts/flutter-gate.mjs",
  "          echo \"done\"",
  "",
].join("\n");

test("validateYamlFiles accepts valid pubspec and workflow files", () => {
  const root = makeTempTree("teacell-yaml-ok-", {
    "flutter_app/pubspec.yaml": VALID_PUBSPEC,
    ".github/workflows/code-gate.yml": VALID_WORKFLOW,
  });
  try {
    assert.deepEqual(validateYamlFiles(root), []);
  } finally {
    rmSync(root, { recursive: true, force: true });
  }
});

test("validateYamlFiles reports malformed YAML and missing required top-level keys", () => {
  const root = makeTempTree("teacell-yaml-bad-", {
    "flutter_app/pubspec.yaml": "name: teacell_ai_media_manager\nversion: 1.0.2+1\ndependencies: [oops\n",
    ".github/workflows/code-gate.yml": "name: code-gate\non:\n  push:\npermissions: {}\n",
  });
  try {
    const errors = validateYamlFiles(root);
    assert.ok(errors.some((error) => error.startsWith("flutter_app/pubspec.yaml:")));
    assert.ok(errors.some((error) => error.includes("jobs 必须是映射")));
  } finally {
    rmSync(root, { recursive: true, force: true });
  }
});

test("the repository pubspec and code-gate workflow parse cleanly", () => {
  assert.deepEqual(validateYamlFiles(REPOSITORY_ROOT), []);
});

test("gen-bridge drift ignores CRLF checkout endings but still detects content changes", () => {
  const lf = Buffer.from("line1\nline2\n", "utf8");
  const crlf = Buffer.from("line1\r\nline2\r\n", "utf8");
  assert.equal(normalizeLineEndings(null), null);
  assert.equal(normalizeLineEndings(crlf).toString("utf8"), lf.toString("utf8"));
  assert.deepEqual(driftBetween(new Map([["a.rs", crlf]]), new Map([["a.rs", lf]])), []);
  const changed = new Map([["a.rs", Buffer.from("line1\nchanged\n", "utf8")]]);
  assert.deepEqual(
    driftBetween(new Map([["a.rs", crlf]]), changed).map((item) => [item.file, item.kind]),
    [["a.rs", "modified"]],
  );
});

test("code-gate flutter job builds the bridge cdylib before the gate and exports its path", () => {
  const source = readFileSync(join(REPOSITORY_ROOT, ".github/workflows/code-gate.yml"), "utf8");
  const { value, errors } = parseYaml(source);
  assert.deepEqual(errors, []);
  const flutterJob = value.jobs.flutter;
  assert.ok(
    flutterJob.env.TEACELL_BRIDGE_LIBRARY.includes("build-cache/target/release/"),
    "gate must point the real-FFI loader at the release bridge library",
  );
  const runs = flutterJob.steps.map((step) =>
    step && typeof step.run === "string" ? step.run : "",
  );
  const bridgeIndex = runs.findIndex((run) =>
    run.includes("cargo build --package teacell-bridge --release"),
  );
  const gateIndex = runs.findIndex((run) => run.trim() === "node scripts/flutter-gate.mjs");
  assert.ok(bridgeIndex >= 0, "flutter job must build the bridge cdylib");
  assert.ok(
    gateIndex > bridgeIndex,
    "bridge cdylib must be built before flutter-gate runs the real-FFI tests",
  );
});

// ---------------------------------------------------------------------------
// Product identity / version consistency
// ---------------------------------------------------------------------------

function identityTree(overrides = {}) {
  const files = {
    "flutter_app/lib/app/app_identity.dart": [
      "abstract final class AppIdentity {",
      `  static const String displayName = '${EXPECTED_WINDOW_TITLE}';`,
      "  static const String windowTitle = displayName;",
      `  static const String binaryName = '${EXPECTED_BINARY_NAME}';`,
      `  static const String version = '${EXPECTED_PRODUCT_VERSION}';`,
      "}",
      "",
    ].join("\n"),
    "flutter_app/pubspec.yaml": `name: ${EXPECTED_BINARY_NAME}\nversion: ${EXPECTED_PRODUCT_VERSION}+1\n`,
    "package.json": JSON.stringify({ name: "teacell-ai-media-manager", version: EXPECTED_PRODUCT_VERSION }),
    "src-tauri/tauri.conf.json": JSON.stringify({ productName: "TeaCell AI Media Manager", version: EXPECTED_PRODUCT_VERSION }),
    "crates/teacell-core/Cargo.toml": `[package]\nname = "teacell-core"\nversion = "${EXPECTED_PRODUCT_VERSION}"\n`,
    "crates/teacell-bridge/Cargo.toml": `[package]\nname = "teacell-bridge"\nversion = "${EXPECTED_PRODUCT_VERSION}"\n`,
    "src-tauri/Cargo.toml": `[package]\nname = "teacell_ai_media_manager"\nversion = "${EXPECTED_PRODUCT_VERSION}"\n`,
    "flutter_app/windows/CMakeLists.txt": `set(BINARY_NAME "${EXPECTED_BINARY_NAME}")\n`,
    "flutter_app/linux/CMakeLists.txt": `set(BINARY_NAME "${EXPECTED_BINARY_NAME}")\n`,
    "flutter_app/macos/Runner/Configs/AppInfo.xcconfig": `PRODUCT_NAME = ${EXPECTED_BINARY_NAME}\n`,
    "flutter_app/windows/runner/Runner.rc": `VALUE "ProductName", "${EXPECTED_BINARY_NAME}"\nVALUE "OriginalFilename", "${EXPECTED_BINARY_NAME}.exe"\n`,
    "flutter_app/windows/runner/main.cpp": 'window.Create(L"\\u8336\\u9986", origin, size);\n',
    "flutter_app/linux/runner/my_application.cc": 'gtk_window_set_title(window, "茶馆");\n',
    "flutter_app/macos/Runner/MainFlutterWindow.swift": 'self.title = "茶馆"\n',
    ...overrides,
  };
  return makeTempTree("teacell-identity-", files);
}

test("collectIdentityMismatches accepts a consistent tree (including Windows \\uXXXX title escapes)", () => {
  const root = identityTree();
  try {
    assert.deepEqual(collectIdentityMismatches(root), []);
  } finally {
    rmSync(root, { recursive: true, force: true });
  }
});

test("collectIdentityMismatches reports pubspec, Cargo, package.json and tauri version drift", () => {
  const root = identityTree({
    "flutter_app/pubspec.yaml": `name: ${EXPECTED_BINARY_NAME}\nversion: 1.0.3+1\n`,
    "crates/teacell-bridge/Cargo.toml": '[package]\nname = "teacell-bridge"\nversion = "1.0.3"\n',
    "package.json": JSON.stringify({ version: "1.0.3" }),
    "src-tauri/tauri.conf.json": JSON.stringify({ version: "1.0.3" }),
  });
  try {
    const mismatches = collectIdentityMismatches(root);
    assert.ok(mismatches.some((entry) => entry.includes("flutter_app/pubspec.yaml version")));
    assert.ok(mismatches.some((entry) => entry.includes("crates/teacell-bridge/Cargo.toml version")));
    assert.ok(mismatches.some((entry) => entry.includes("package.json version")));
    assert.ok(mismatches.some((entry) => entry.includes("src-tauri/tauri.conf.json version")));
  } finally {
    rmSync(root, { recursive: true, force: true });
  }
});

test("collectIdentityMismatches pins identity version to the expected product version", () => {
  const root = identityTree({
    "flutter_app/lib/app/app_identity.dart": [
      "abstract final class AppIdentity {",
      `  static const String displayName = '${EXPECTED_WINDOW_TITLE}';`,
      "  static const String windowTitle = displayName;",
      `  static const String binaryName = '${EXPECTED_BINARY_NAME}';`,
      "  static const String version = '1.0.3';",
      "}",
      "",
    ].join("\n"),
  });
  try {
    const mismatches = collectIdentityMismatches(root);
    assert.ok(mismatches.some((entry) => entry.includes("version=1.0.3") && entry.includes(EXPECTED_PRODUCT_VERSION)));
  } finally {
    rmSync(root, { recursive: true, force: true });
  }
});

test("collectIdentityMismatches reports binary name and window title drift across runners", () => {
  const root = identityTree({
    "flutter_app/macos/Runner/Configs/AppInfo.xcconfig": "PRODUCT_NAME = wrong_binary\n",
    "flutter_app/windows/runner/main.cpp": 'window.Create(L"错的标题", origin, size);\n',
    "flutter_app/macos/Runner/MainFlutterWindow.swift": 'self.title = "错的标题"\n',
    "flutter_app/windows/runner/Runner.rc": `VALUE "ProductName", "${EXPECTED_BINARY_NAME}"\n`,
  });
  try {
    const mismatches = collectIdentityMismatches(root);
    assert.ok(mismatches.some((entry) => entry.includes("AppInfo.xcconfig") && entry.includes("wrong_binary")));
    assert.ok(mismatches.some((entry) => entry.includes("windows/runner/main.cpp")));
    assert.ok(mismatches.some((entry) => entry.includes("MainFlutterWindow.swift")));
    assert.ok(mismatches.some((entry) => entry.includes("Runner.rc") && entry.includes("OriginalFilename")));
  } finally {
    rmSync(root, { recursive: true, force: true });
  }
});

// ---------------------------------------------------------------------------
// --only / --path argument parsing
// ---------------------------------------------------------------------------

test("parseArgs defaults to every step in canonical order", () => {
  const args = parseArgs([]);
  assert.deepEqual(args.errors, []);
  assert.equal(args.help, false);
  assert.deepEqual(args.steps, ALL_STEPS);
  assert.deepEqual(args.paths, []);
});

test("parseArgs selects only requested steps and keeps canonical order", () => {
  assert.deepEqual(parseArgs(["--only", "colors"]).steps, ["colors"]);
  assert.deepEqual(parseArgs(["--only", "test,colors,yaml"]).steps, ["test", "colors", "yaml"]);
  assert.deepEqual(parseArgs(["--only=identity,codegen"]).steps, ["codegen", "identity"]);
  const repeated = parseArgs(["--only", "colors", "--only", "analyze"]);
  assert.deepEqual(repeated.steps, ["analyze", "colors"]);
  assert.deepEqual(repeated.only, ["analyze", "colors"]);
});

test("parseArgs normalizes --path values relative to flutter_app", () => {
  const args = parseArgs([
    "--only",
    "test",
    "--path",
    "./test/features/library/grid/",
    "--path=test\\core\\widgets",
    "--path",
    "test/app/,test/bridge/",
  ]);
  assert.deepEqual(args.errors, []);
  assert.deepEqual(args.steps, ["test"]);
  assert.deepEqual(args.paths, [
    "test/features/library/grid",
    "test/core/widgets",
    "test/app",
    "test/bridge",
  ]);
  assert.deepEqual(parseArgs(["--path", "test/app/,test/app"]).paths, ["test/app"]);
  assert.deepEqual(parseArgs(["--path", "test/features/super_search/,test/features/treasure/"]).paths, [
    "test/features/super_search",
    "test/features/treasure",
  ]);
});

test("parseArgs rejects unknown steps, missing values and escaping paths", () => {
  assert.ok(parseArgs(["--only", "bogus"]).errors.some((error) => error.includes("未知步骤")));
  assert.ok(parseArgs(["--only"]).errors.some((error) => error.includes("--only")));
  assert.ok(parseArgs(["--path"]).errors.some((error) => error.includes("--path")));
  assert.ok(parseArgs(["--unknown"]).errors.some((error) => error.includes("未知参数")));
  assert.ok(parseArgs(["--path", "../outside"]).errors.some((error) => error.includes("..")));
  assert.ok(parseArgs(["--path", "/abs/path"]).errors.some((error) => error.includes("相对路径")));
  assert.ok(parseArgs(["--path", "C:\\abs\\path"]).errors.some((error) => error.includes("相对路径")));
  assert.ok(parseArgs(["--path", "test//app"]).errors.some((error) => error.includes("空段")));
  assert.equal(parseArgs(["--help"]).help, true);
});

// ---------------------------------------------------------------------------
// Flutter executable resolution / invocation
// ---------------------------------------------------------------------------

test("resolveFlutterExecutable prefers FLUTTER_BIN, then Windows default .bat, then PATH", () => {
  assert.deepEqual(
    resolveFlutterExecutable({
      platform: "win32",
      env: { FLUTTER_BIN: "D:\\flutter\\bin\\flutter.exe" },
      exists: () => true,
    }),
    { command: "D:\\flutter\\bin\\flutter.exe", source: "FLUTTER_BIN" },
  );
  assert.deepEqual(
    resolveFlutterExecutable({ platform: "win32", env: {}, exists: (path) => path.endsWith("flutter.bat") }),
    { command: "C:\\tools\\flutter\\bin\\flutter.bat", source: "windows-default" },
  );
  assert.deepEqual(
    resolveFlutterExecutable({ platform: "win32", env: {}, exists: () => false }),
    { command: "flutter", source: "PATH" },
  );
  assert.deepEqual(
    resolveFlutterExecutable({ platform: "darwin", env: {}, exists: () => true }),
    { command: "flutter", source: "PATH" },
  );
  assert.deepEqual(
    resolveFlutterExecutable({ platform: "linux", env: {}, exists: () => true }),
    { command: "flutter", source: "PATH" },
  );
});

test("buildFlutterInvocation routes Windows .bat/.cmd through cmd.exe and never bash", () => {
  const invocation = buildFlutterInvocation(
    "C:\\tools\\flutter\\bin\\flutter.bat",
    ["test", "test/app/"],
    { platform: "win32", env: { ComSpec: "C:\\Windows\\System32\\cmd.exe" } },
  );
  assert.equal(invocation.command, "C:\\Windows\\System32\\cmd.exe");
  assert.equal(invocation.via, "cmd");
  assert.deepEqual(invocation.args.slice(0, 3), ["/d", "/s", "/c"]);
  assert.ok(invocation.args[3].includes("flutter.bat"));
  assert.ok(invocation.args[3].includes("test/app/"));
  assert.ok(!invocation.args.join(" ").toLowerCase().includes("bash"));
});

test("buildFlutterInvocation spawns real Windows exe and non-Windows flutter directly", () => {
  const exe = buildFlutterInvocation("D:\\flutter\\bin\\flutter.exe", ["analyze"], {
    platform: "win32",
    env: {},
  });
  assert.equal(exe.command, "D:\\flutter\\bin\\flutter.exe");
  assert.deepEqual(exe.args, ["analyze"]);
  assert.equal(exe.via, "direct");

  const unix = buildFlutterInvocation("flutter", ["analyze"], { platform: "darwin", env: {} });
  assert.equal(unix.command, "flutter");
  assert.deepEqual(unix.args, ["analyze"]);
  assert.equal(unix.via, "direct");
});
