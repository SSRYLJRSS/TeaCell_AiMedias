#!/usr/bin/env node
/* global process, console */
/**
 * Cross-platform Flutter gate (Windows / macOS / Linux, Node 22+).
 *
 * Usage:
 *   node scripts/flutter-gate.mjs                       # all checks
 *   node scripts/flutter-gate.mjs --only colors,yaml   # subset
 *   node scripts/flutter-gate.mjs --only test --path test/app/
 *   node scripts/flutter-gate.mjs --only test --path test/features/a/,test/features/b/
 *
 * Steps:
 *   analyze   flutter analyze (in flutter_app/)
 *   test      flutter test  (in flutter_app/, optionally limited by --path)
 *   colors    fail on hardcoded Color(0x / Colors. / Color.from outside lib/core/theme/
 *   codegen   node scripts/gen-bridge.mjs --check (FRB drift)
 *   yaml      parse flutter_app/pubspec.yaml and .github/workflows/code-gate.yml
 *   identity  product version / binary name / window title consistency
 *
 * Flutter resolution: FLUTTER_BIN -> Windows default C:\tools\flutter\bin\flutter.bat
 * -> `flutter` on PATH. Windows `.bat`/`.cmd` wrappers are invoked through cmd.exe
 * directly (never the broken bash wrapper); real executables are spawned directly.
 */
import { spawnSync } from "node:child_process";
import { existsSync, readdirSync, readFileSync, realpathSync, statSync } from "node:fs";
import { dirname, isAbsolute, join, relative, resolve } from "node:path";
import { fileURLToPath } from "node:url";

const HERE = dirname(fileURLToPath(import.meta.url));
export const REPOSITORY_ROOT = dirname(HERE);
export const FLUTTER_APP_ROOT = "flutter_app";

export const ALL_STEPS = Object.freeze(["analyze", "test", "colors", "codegen", "yaml", "identity"]);
export const EXPECTED_PRODUCT_VERSION = "1.0.2";
export const EXPECTED_BINARY_NAME = "teacell_ai_media_manager";
export const EXPECTED_WINDOW_TITLE = "茶馆";
export const WINDOWS_DEFAULT_FLUTTER = "C:\\tools\\flutter\\bin\\flutter.bat";

const COLOR_SCAN_ROOT = "flutter_app/lib";
const COLOR_EXCLUDED_PREFIXES = Object.freeze(["flutter_app/lib/core/theme/"]);

const PUBSPEC_PATH = "flutter_app/pubspec.yaml";
const IDENTITY_PATH = "flutter_app/lib/app/app_identity.dart";
const WORKFLOW_PATH = ".github/workflows/code-gate.yml";

// ---------------------------------------------------------------------------
// Minimal read-only YAML parser
//
// The repository has no `yaml`/`js-yaml` dependency and this gate is not allowed
// to add one, so pubspec.yaml and code-gate.yml are validated by this strict
// subset parser: block mappings/sequences, quoted & plain scalars, flow
// collections, comments, and block scalars (`|`, `>`). It rejects tab
// indentation, inconsistent dedents, missing colons, duplicate mapping keys,
// unterminated quotes/flow collections and unexpected deeper indentation.
// ---------------------------------------------------------------------------

const BLOCK_SCALAR_INDICATOR = /^[|>](?:[+-]?[1-9]?|[1-9]?[+-])$/u;

function isFlowBalanced(text) {
  let quote = null;
  const stack = [];
  for (let i = 0; i < text.length; i += 1) {
    const ch = text[i];
    if (quote) {
      if (quote === '"' && ch === "\\") {
        i += 1;
        continue;
      }
      if (ch === quote) {
        if (quote === "'" && text[i + 1] === "'") {
          i += 1;
          continue;
        }
        quote = null;
      }
      continue;
    }
    if (ch === '"' || ch === "'") quote = ch;
    else if (ch === "[" || ch === "{") stack.push(ch);
    else if (ch === "]") {
      if (stack.pop() !== "[") return false;
    } else if (ch === "}") {
      if (stack.pop() !== "{") return false;
    }
  }
  return quote === null && stack.length === 0;
}

function stripInlineComment(text) {
  let quote = null;
  for (let i = 0; i < text.length; i += 1) {
    const ch = text[i];
    if (quote) {
      if (quote === '"' && ch === "\\") {
        i += 1;
        continue;
      }
      if (ch === quote) {
        if (quote === "'" && text[i + 1] === "'") {
          i += 1;
          continue;
        }
        quote = null;
      }
      continue;
    }
    if (ch === '"' || ch === "'") {
      quote = ch;
      continue;
    }
    if (ch === "#" && (i === 0 || /\s/u.test(text[i - 1]))) {
      return text.slice(0, i).trimEnd();
    }
  }
  return text.trimEnd();
}

function findKeySeparator(text) {
  let quote = null;
  let depth = 0;
  for (let i = 0; i < text.length; i += 1) {
    const ch = text[i];
    if (quote) {
      if (quote === '"' && ch === "\\") {
        i += 1;
        continue;
      }
      if (ch === quote) {
        if (quote === "'" && text[i + 1] === "'") {
          i += 1;
          continue;
        }
        quote = null;
      }
      continue;
    }
    if (ch === '"' || ch === "'") {
      quote = ch;
      continue;
    }
    if (ch === "[" || ch === "{") {
      depth += 1;
      continue;
    }
    if (ch === "]" || ch === "}") {
      depth = Math.max(0, depth - 1);
      continue;
    }
    if (ch === ":" && depth === 0) {
      const next = text[i + 1];
      if (next === undefined || next === " " || next === "\t") return i;
    }
  }
  return -1;
}

function isSequenceLine(text) {
  return text === "-" || text.startsWith("- ");
}

function parseQuoted(text, errors, line) {
  const quote = text[0];
  if (quote === "'") {
    let result = "";
    for (let i = 1; i < text.length; i += 1) {
      const ch = text[i];
      if (ch === "'") {
        if (text[i + 1] === "'") {
          result += "'";
          i += 1;
          continue;
        }
        if (text.slice(i + 1).trim() !== "") {
          errors.push(`${line}: 单引号标量闭合后还有多余内容`);
          return null;
        }
        return result;
      }
      result += ch;
    }
    errors.push(`${line}: 未闭合的单引号标量`);
    return null;
  }
  let result = "";
  for (let i = 1; i < text.length; i += 1) {
    const ch = text[i];
    if (ch === '"') {
      if (text.slice(i + 1).trim() !== "") {
        errors.push(`${line}: 双引号标量闭合后还有多余内容`);
        return null;
      }
      return result;
    }
    if (ch !== "\\") {
      result += ch;
      continue;
    }
    const escaped = text[i + 1];
    if (escaped === undefined) break;
    i += 1;
    switch (escaped) {
      case "n":
        result += "\n";
        break;
      case "r":
        result += "\r";
        break;
      case "t":
        result += "\t";
        break;
      case '"':
        result += '"';
        break;
      case "\\":
        result += "\\";
        break;
      case "/":
        result += "/";
        break;
      case "0":
        result += "\0";
        break;
      case "x":
      case "u":
      case "U": {
        const width = escaped === "x" ? 2 : escaped === "u" ? 4 : 8;
        const hex = text.slice(i + 1, i + 1 + width);
        if (!new RegExp(`^[0-9a-fA-F]{${width}}$`, "u").test(hex)) {
          errors.push(`${line}: 无效的转义序列 \\${escaped}${hex}`);
          return null;
        }
        result += String.fromCodePoint(Number.parseInt(hex, 16));
        i += width;
        break;
      }
      case " ":
        result += " ";
        break;
      default:
        errors.push(`${line}: 不支持的转义序列 \\${escaped}`);
        return null;
    }
  }
  errors.push(`${line}: 未闭合的双引号标量`);
  return null;
}

function parsePlainScalar(text) {
  const trimmed = text.trim();
  if (trimmed === "" || trimmed === "~" || trimmed === "null") return null;
  return trimmed;
}

function parseFlow(text, errors, line) {
  const state = { text, pos: 0, errors, line };

  const skipSpaces = () => {
    while (state.pos < state.text.length && /\s/u.test(state.text[state.pos])) state.pos += 1;
  };

  const readQuoted = () => {
    const quote = state.text[state.pos];
    let result = "";
    state.pos += 1;
    while (state.pos < state.text.length) {
      const ch = state.text[state.pos];
      if (ch === quote) {
        if (quote === "'" && state.text[state.pos + 1] === "'") {
          result += "'";
          state.pos += 2;
          continue;
        }
        state.pos += 1;
        return result;
      }
      if (quote === '"' && ch === "\\") {
        const escaped = state.text[state.pos + 1];
        const simple = { n: "\n", r: "\r", t: "\t", '"': '"', "\\": "\\", "/": "/", " ": " " }[escaped];
        if (simple === undefined) {
          state.errors.push(`${line}: flow 标量中的无效转义 \\${escaped ?? ""}`);
          return null;
        }
        result += simple;
        state.pos += 2;
        continue;
      }
      result += ch;
      state.pos += 1;
    }
    state.errors.push(`${line}: flow 集合中存在未闭合引号`);
    return null;
  };

  const readPlain = (stopChars) => {
    const start = state.pos;
    while (state.pos < state.text.length) {
      const ch = state.text[state.pos];
      if (stopChars.includes(ch)) break;
      state.pos += 1;
    }
    return state.text.slice(start, state.pos).trim();
  };

  const readValue = () => {
    skipSpaces();
    if (state.pos >= state.text.length) return null;
    const ch = state.text[state.pos];
    if (ch === "[") {
      state.pos += 1;
      const items = [];
      skipSpaces();
      if (state.text[state.pos] === "]") {
        state.pos += 1;
        return items;
      }
      while (state.pos < state.text.length) {
        skipSpaces();
        if (state.text[state.pos] === "]") {
          state.pos += 1;
          return items;
        }
        const item = readValue();
        items.push(item);
        skipSpaces();
        if (state.text[state.pos] === ",") {
          state.pos += 1;
          continue;
        }
        if (state.text[state.pos] === "]") {
          state.pos += 1;
          return items;
        }
        state.errors.push(`${line}: flow 序列缺少 "," 或 "]"`);
        return null;
      }
      state.errors.push(`${line}: flow 序列未闭合 "]"`);
      return null;
    }
    if (ch === "{") {
      state.pos += 1;
      const map = {};
      skipSpaces();
      if (state.text[state.pos] === "}") {
        state.pos += 1;
        return map;
      }
      while (state.pos < state.text.length) {
        skipSpaces();
        if (state.text[state.pos] === "}") {
          state.pos += 1;
          return map;
        }
        let key;
        if (state.text[state.pos] === '"' || state.text[state.pos] === "'") {
          key = readQuoted();
        } else {
          key = readPlain([":", "}", ","]);
        }
        skipSpaces();
        if (state.text[state.pos] !== ":") {
          state.errors.push(`${line}: flow 映射缺少 ":"`);
          return null;
        }
        state.pos += 1;
        skipSpaces();
        const value = state.text[state.pos] === "," || state.text[state.pos] === "}"
          ? null
          : readValue();
        if (key) {
          if (Object.prototype.hasOwnProperty.call(map, key)) {
            state.errors.push(`${line}: flow 映射中存在重复键 "${key}"`);
          }
          map[key] = value;
        } else if (key === "") {
          state.errors.push(`${line}: flow 映射键不能为空`);
          return null;
        }
        skipSpaces();
        if (state.text[state.pos] === ",") {
          state.pos += 1;
          continue;
        }
        if (state.text[state.pos] === "}") {
          state.pos += 1;
          return map;
        }
        state.errors.push(`${line}: flow 映射缺少 "," 或 "}"`);
        return null;
      }
      state.errors.push(`${line}: flow 映射未闭合 "}"`);
      return null;
    }
    if (ch === '"' || ch === "'") return readQuoted();
    return parsePlainScalar(readPlain([",", "]", "}"]));
  };

  const value = readValue();
  skipSpaces();
  if (state.pos < state.text.length) {
    state.errors.push(`${line}: flow 集合后还有多余内容 "${state.text.slice(state.pos, state.pos + 20)}"`);
    return null;
  }
  return value;
}

function parseScalarText(text, errors, line) {
  const trimmed = text.trim();
  if (trimmed.startsWith("'") || trimmed.startsWith('"')) {
    return parseQuoted(trimmed, errors, line);
  }
  if (trimmed.startsWith("[") || trimmed.startsWith("{")) {
    return parseFlow(trimmed, errors, line);
  }
  return parsePlainScalar(trimmed);
}

function buildYamlLines(source) {
  const errors = [];
  const rawLines = String(source).replace(/^\uFEFF/u, "").split(/\r?\n/u);
  const lines = rawLines.map((raw, index) => {
    let indent = 0;
    let badTab = false;
    while (indent < raw.length) {
      const ch = raw[indent];
      if (ch === " ") {
        indent += 1;
      } else if (ch === "\t") {
        badTab = true;
        indent += 1;
      } else {
        break;
      }
    }
    if (badTab) errors.push(`${index + 1}: 缩进中不允许使用制表符`);
    return { raw, indent, content: raw.slice(indent), line: index + 1 };
  });
  return { lines, errors };
}

/**
 * Parses the YAML subset used by this repository.
 * Returns `{ value, errors }`; `value` is null whenever any error was recorded.
 */
export function parseYaml(source) {
  const { lines, errors } = buildYamlLines(source);

  const isIgnorable = (rec) => rec.raw.trim() === "" || rec.content.startsWith("#");
  const skipIgnorable = (start) => {
    let cursor = start;
    while (cursor < lines.length && isIgnorable(lines[cursor])) cursor += 1;
    return cursor;
  };

  function parseBlockScalar(startIndex, parentIndent) {
    const body = [];
    let cursor = startIndex;
    let blockIndent = null;
    while (cursor < lines.length) {
      const rec = lines[cursor];
      if (rec.raw.trim() === "") {
        body.push("");
        cursor += 1;
        continue;
      }
      if (blockIndent === null) {
        if (rec.indent <= parentIndent) break;
        blockIndent = rec.indent;
      } else if (rec.indent < blockIndent) {
        if (rec.indent > parentIndent) {
          errors.push(`${rec.line}: 块标量缩进不一致（至少需要 ${blockIndent} 个空格）`);
          cursor += 1;
          continue;
        }
        break;
      }
      body.push(rec.raw.slice(blockIndent));
      cursor += 1;
    }
    while (body.length > 0 && body[body.length - 1] === "") body.pop();
    return { value: body.join("\n"), nextIndex: cursor };
  }

  function parseFlowWithContinuation(initialText, startIndex, parentIndent, line) {
    let text = initialText;
    let cursor = startIndex;
    let balanced = isFlowBalanced(text);
    while (!balanced && cursor < lines.length) {
      const next = skipIgnorable(cursor);
      if (next >= lines.length) break;
      const rec = lines[next];
      if (rec.indent <= parentIndent) break;
      text = `${text} ${stripInlineComment(rec.content).trim()}`;
      balanced = isFlowBalanced(text);
      cursor = next + 1;
    }
    const value = parseFlow(text, errors, line);
    return { value, nextIndex: cursor };
  }

  function parseMappingAt(startIndex, indent, inlineEntry = null) {
    const map = {};
    let cursor = startIndex;
    let pending = inlineEntry;
    while (true) {
      let rec;
      if (pending) {
        rec = pending;
        pending = null;
      } else {
        cursor = skipIgnorable(cursor);
        if (cursor >= lines.length) break;
        rec = lines[cursor];
        if (rec.indent < indent) break;
        if (rec.indent > indent) {
          errors.push(`${rec.line}: 映射缩进不一致（期望 ${indent} 个空格，实际 ${rec.indent}）`);
          cursor += 1;
          continue;
        }
        const text = stripInlineComment(rec.content).trimEnd();
        if (text === "") {
          cursor += 1;
          continue;
        }
        if (isSequenceLine(text)) {
          errors.push(`${rec.line}: 映射位置出现序列项（缺少父键）`);
          break;
        }
        rec = { ...rec, content: text };
        cursor += 1;
      }

      const separator = findKeySeparator(rec.content);
      if (separator < 0) {
        errors.push(`${rec.line}: 期望 "键: 值"，但未找到冒号`);
        continue;
      }
      const rawKey = rec.content.slice(0, separator).trim();
      const key = rawKey.startsWith("'") || rawKey.startsWith('"')
        ? parseQuoted(rawKey, errors, rec.line)
        : rawKey;
      if (!key) {
        if (rawKey === "") errors.push(`${rec.line}: 映射键不能为空`);
        continue;
      }
      if (Object.prototype.hasOwnProperty.call(map, key)) {
        errors.push(`${rec.line}: 重复的键 "${key}"`);
      }

      const valueText = rec.content.slice(separator + 1).trim();
      if (valueText === "") {
        const next = skipIgnorable(cursor);
        if (next >= lines.length) {
          map[key] = null;
          continue;
        }
        const nextRec = lines[next];
        if (nextRec.indent > indent) {
          const { value, nextIndex } = parseNode(next, nextRec.indent);
          map[key] = value;
          cursor = nextIndex;
        } else if (nextRec.indent === indent && isSequenceLine(stripInlineComment(nextRec.content).trimEnd())) {
          const { value, nextIndex } = parseSequence(next, indent);
          map[key] = value;
          cursor = nextIndex;
        } else {
          map[key] = null;
        }
        continue;
      }
      if (BLOCK_SCALAR_INDICATOR.test(valueText)) {
        const { value, nextIndex } = parseBlockScalar(cursor, indent);
        map[key] = value;
        cursor = nextIndex;
        continue;
      }
      if (valueText.startsWith("[") || valueText.startsWith("{")) {
        const { value, nextIndex } = parseFlowWithContinuation(valueText, cursor, indent, rec.line);
        map[key] = value;
        cursor = nextIndex;
        continue;
      }

      let scalarText = valueText;
      let next = skipIgnorable(cursor);
      while (next < lines.length && lines[next].indent > indent) {
        const nextRec = lines[next];
        const continuation = stripInlineComment(nextRec.content).trim();
        if (isSequenceLine(continuation) || findKeySeparator(continuation) >= 0) {
          errors.push(`${nextRec.line}: 意外的嵌套结构（上一行的值已开始，下一行缩进多出）`);
          cursor = next + 1;
          next = skipIgnorable(cursor);
          continue;
        }
        if (continuation !== "") scalarText = `${scalarText} ${continuation}`;
        cursor = next + 1;
        next = skipIgnorable(cursor);
      }
      map[key] = parseScalarText(scalarText, errors, rec.line);
    }
    return { value: map, nextIndex: cursor };
  }

  function parseSequence(startIndex, indent) {
    const list = [];
    let cursor = startIndex;
    while (true) {
      cursor = skipIgnorable(cursor);
      if (cursor >= lines.length) break;
      const rec = lines[cursor];
      if (rec.indent < indent) break;
      if (rec.indent > indent) {
        errors.push(`${rec.line}: 序列缩进不一致（期望 ${indent} 个空格，实际 ${rec.indent}）`);
        cursor += 1;
        continue;
      }
      const text = stripInlineComment(rec.content).trimEnd();
      if (!isSequenceLine(text)) break;
      const rest = text === "-" ? "" : text.slice(1).trimStart();
      const itemColumn = text === "-" ? indent + 2 : indent + (text.length - rest.length);
      cursor += 1;

      if (rest === "") {
        const next = skipIgnorable(cursor);
        if (next < lines.length && lines[next].indent > indent) {
          const { value, nextIndex } = parseNode(next, lines[next].indent);
          list.push(value);
          cursor = nextIndex;
        } else {
          list.push(null);
        }
        continue;
      }
      if (BLOCK_SCALAR_INDICATOR.test(rest)) {
        const { value, nextIndex } = parseBlockScalar(cursor, indent);
        list.push(value);
        cursor = nextIndex;
        continue;
      }
      if (rest.startsWith("[") || rest.startsWith("{")) {
        const { value, nextIndex } = parseFlowWithContinuation(rest, cursor, indent, rec.line);
        list.push(value);
        cursor = nextIndex;
        continue;
      }
      if (findKeySeparator(rest) >= 0) {
        const inlineEntry = {
          virtual: true,
          raw: rec.raw,
          content: rest,
          indent: itemColumn,
          line: rec.line,
        };
        const { value, nextIndex } = parseMappingAt(cursor, itemColumn, inlineEntry);
        list.push(value);
        cursor = nextIndex;
        continue;
      }

      let scalarText = rest;
      let next = skipIgnorable(cursor);
      while (next < lines.length && lines[next].indent > indent) {
        const nextRec = lines[next];
        const continuation = stripInlineComment(nextRec.content).trim();
        if (isSequenceLine(continuation) || findKeySeparator(continuation) >= 0) {
          errors.push(`${nextRec.line}: 意外的嵌套结构（上一行的值已开始，下一行缩进多出）`);
          cursor = next + 1;
          next = skipIgnorable(cursor);
          continue;
        }
        if (continuation !== "") scalarText = `${scalarText} ${continuation}`;
        cursor = next + 1;
        next = skipIgnorable(cursor);
      }
      list.push(parseScalarText(scalarText, errors, rec.line));
    }
    return { value: list, nextIndex: cursor };
  }

  function parseNode(startIndex, indent) {
    const text = stripInlineComment(lines[startIndex].content).trimEnd();
    if (isSequenceLine(text)) return parseSequence(startIndex, indent);
    return parseMappingAt(startIndex, indent);
  }

  let start = skipIgnorable(0);
  while (start < lines.length && (lines[start].raw.trim() === "---" || lines[start].raw.startsWith("%YAML"))) {
    start += 1;
    start = skipIgnorable(start);
  }
  if (start >= lines.length) {
    return { value: null, errors };
  }
  const rootIndent = lines[start].indent;
  const { value, nextIndex } = parseNode(start, rootIndent);
  const leftover = skipIgnorable(nextIndex);
  if (leftover < lines.length && lines[leftover].raw.trim() !== "...") {
    errors.push(`${lines[leftover].line}: 顶层文档之后存在多余内容`);
  }
  return { value: errors.length > 0 ? null : value, errors };
}

// ---------------------------------------------------------------------------
// Zero hardcoded color gate
// ---------------------------------------------------------------------------

export const HARDCODED_COLOR_PATTERNS = Object.freeze([
  { name: "Color(0x", pattern: /Color\(\s*0x/u },
  { name: "Colors.", pattern: /\bColors\./u },
  { name: "Color.from", pattern: /\bColor\.from/u },
]);

/** Mirrors `test/app/static_guard_test.dart`: only strips `//` line comments. */
export function stripDartLineComment(line) {
  const commentStart = line.indexOf("//");
  return commentStart < 0 ? line : line.slice(0, commentStart);
}

/** Returns `[{ line, text, pattern }]` for one Dart source string. */
export function findHardcodedColorViolations(source) {
  const violations = [];
  const lines = String(source).split(/\r?\n/u);
  for (let index = 0; index < lines.length; index += 1) {
    const code = stripDartLineComment(lines[index]);
    const hit = HARDCODED_COLOR_PATTERNS.find(({ pattern }) => pattern.test(code));
    if (hit) {
      violations.push({ line: index + 1, text: lines[index].trim(), pattern: hit.name });
    }
  }
  return violations;
}

function walkFiles(directory, predicate, collected = []) {
  let entries;
  try {
    entries = readdirSync(directory, { withFileTypes: true });
  } catch {
    return collected;
  }
  for (const entry of entries) {
    const absolute = join(directory, entry.name);
    if (entry.isDirectory()) {
      if (entry.name === "node_modules" || entry.name === "build" || entry.name === ".dart_tool") continue;
      walkFiles(absolute, predicate, collected);
    } else if (entry.isFile() && predicate(entry.name)) {
      collected.push(absolute);
    }
  }
  return collected;
}

/**
 * Scans `flutter_app/lib/**` for hardcoded colors, excluding `lib/core/theme/`.
 * Returns `{ scannedFiles, violations: [{ file, line, text, pattern }] }`.
 */
export function scanHardcodedColors(root = REPOSITORY_ROOT) {
  const files = walkFiles(join(root, COLOR_SCAN_ROOT), (name) => name.endsWith(".dart"));
  const violations = [];
  let scannedFiles = 0;
  for (const file of files) {
    const relativePath = relative(root, file).replaceAll("\\", "/");
    if (COLOR_EXCLUDED_PREFIXES.some((prefix) => relativePath.startsWith(prefix))) continue;
    scannedFiles += 1;
    const source = readFileSync(file, "utf8");
    for (const violation of findHardcodedColorViolations(source)) {
      violations.push({ file: relativePath, ...violation });
    }
  }
  return { scannedFiles, violations };
}

// ---------------------------------------------------------------------------
// YAML validation (pubspec + code-gate workflow)
// ---------------------------------------------------------------------------

function isPlainObject(value) {
  return value !== null && typeof value === "object" && !Array.isArray(value);
}

export function validateYamlFiles(root = REPOSITORY_ROOT) {
  const targets = [
    { relativePath: PUBSPEC_PATH, kind: "pubspec" },
    { relativePath: WORKFLOW_PATH, kind: "workflow" },
  ];
  const errors = [];
  for (const { relativePath, kind } of targets) {
    const file = join(root, relativePath);
    if (!existsSync(file)) {
      errors.push(`${relativePath}: 文件不存在`);
      continue;
    }
    const { value, errors: parseErrors } = parseYaml(readFileSync(file, "utf8"));
    for (const error of parseErrors) errors.push(`${relativePath}:${error}`);
    if (!isPlainObject(value)) {
      if (parseErrors.length === 0) errors.push(`${relativePath}: 顶层必须是映射`);
      continue;
    }
    if (kind === "pubspec") {
      if (typeof value.name !== "string" || value.name === "") errors.push(`${relativePath}: 缺少 name`);
      if (typeof value.version !== "string" || value.version === "") errors.push(`${relativePath}: 缺少 version`);
      if (!isPlainObject(value.dependencies)) errors.push(`${relativePath}: dependencies 必须是映射`);
      if (!isPlainObject(value.environment)) errors.push(`${relativePath}: environment 必须是映射`);
    } else {
      if (typeof value.name !== "string" || value.name === "") errors.push(`${relativePath}: 缺少 name`);
      if (!Object.prototype.hasOwnProperty.call(value, "on")) errors.push(`${relativePath}: 缺少 on 触发器`);
      if (!isPlainObject(value.jobs)) errors.push(`${relativePath}: jobs 必须是映射`);
    }
  }
  return errors;
}

// ---------------------------------------------------------------------------
// Product identity / version consistency
// ---------------------------------------------------------------------------

function readText(root, relativePath, mismatches) {
  const file = join(root, relativePath);
  if (!existsSync(file)) {
    mismatches.push(`${relativePath}: 文件不存在`);
    return null;
  }
  return readFileSync(file, "utf8");
}

function identityConstant(source, name) {
  const pattern = new RegExp(
    `static\\s+const\\s+String\\s+${name}\\s*=\\s*(?:'([^']*)'|"([^"]*)"|([A-Za-z_][A-Za-z0-9_]*))\\s*;`,
    "u",
  );
  const match = pattern.exec(source);
  if (!match) return null;
  if (match[1] !== undefined) return match[1];
  if (match[2] !== undefined) return match[2];
  // e.g. `windowTitle = displayName;` resolves the referenced constant.
  return identityConstant(source, match[3]);
}

function cargoPackageVersion(source) {
  const packageSection = /\[package\][\s\S]*?(?=\n\[|\n*$)/u.exec(source)?.[0] ?? "";
  return /^version\s*=\s*"([^"]+)"/mu.exec(packageSection)?.[1] ?? null;
}

function jsonVersion(source, mismatches, label) {
  try {
    const parsed = JSON.parse(source);
    return typeof parsed.version === "string" ? parsed.version : null;
  } catch {
    mismatches.push(`${label}: 不是合法 JSON`);
    return null;
  }
}

function cppUnicodeEscapes(text) {
  return [...text].map((char) => `\\u${char.codePointAt(0).toString(16).padStart(4, "0")}`).join("");
}

function cmakeBinaryName(source) {
  return /set\(\s*BINARY_NAME\s+"([^"]+)"\s*\)/u.exec(source)?.[1] ?? null;
}

/**
 * Verifies product version, binary name and window title across the Flutter
 * identity source, pubspec, Cargo crates, package.json and the three runners.
 * Returns a list of mismatch descriptions (empty means consistent).
 */
export function collectIdentityMismatches(root = REPOSITORY_ROOT) {
  const mismatches = [];

  const identityText = readText(root, IDENTITY_PATH, mismatches);
  const version = identityText ? identityConstant(identityText, "version") : null;
  const binaryName = identityText ? identityConstant(identityText, "binaryName") : null;
  const displayName = identityText ? identityConstant(identityText, "displayName") : null;
  const windowTitle = identityText ? identityConstant(identityText, "windowTitle") : null;

  if (version === null) mismatches.push(`${IDENTITY_PATH}: 未找到 version 常量`);
  if (binaryName === null) mismatches.push(`${IDENTITY_PATH}: 未找到 binaryName 常量`);
  if (displayName === null) mismatches.push(`${IDENTITY_PATH}: 未找到 displayName 常量`);
  if (windowTitle === null) mismatches.push(`${IDENTITY_PATH}: 未找到 windowTitle 常量`);

  if (version !== null && version !== EXPECTED_PRODUCT_VERSION) {
    mismatches.push(`${IDENTITY_PATH}: version=${version}，期望 ${EXPECTED_PRODUCT_VERSION}`);
  }
  if (binaryName !== null && binaryName !== EXPECTED_BINARY_NAME) {
    mismatches.push(`${IDENTITY_PATH}: binaryName=${binaryName}，期望 ${EXPECTED_BINARY_NAME}`);
  }
  if (displayName !== null && displayName !== EXPECTED_WINDOW_TITLE) {
    mismatches.push(`${IDENTITY_PATH}: displayName=${displayName}，期望「${EXPECTED_WINDOW_TITLE}」`);
  }
  if (windowTitle !== null && windowTitle !== EXPECTED_WINDOW_TITLE) {
    mismatches.push(`${IDENTITY_PATH}: windowTitle=${windowTitle}，期望「${EXPECTED_WINDOW_TITLE}」`);
  }

  const expectedVersion = version ?? EXPECTED_PRODUCT_VERSION;
  const compareVersion = (label, actual) => {
    if (actual === null) {
      mismatches.push(`${label}: 未找到版本号`);
    } else if (actual !== expectedVersion) {
      mismatches.push(`${label}: 版本 ${actual} 与 identity ${expectedVersion} 不一致`);
    }
  };

  // pubspec.yaml `version: 1.0.2+1` -> base 1.0.2.
  const pubspecText = readText(root, PUBSPEC_PATH, mismatches);
  if (pubspecText !== null) {
    const parsed = parseYaml(pubspecText);
    const rawVersion = typeof parsed.value?.version === "string" ? parsed.value.version : null;
    compareVersion(`${PUBSPEC_PATH} version`, rawVersion === null ? null : rawVersion.split("+")[0]);
    if (typeof parsed.value?.name === "string" && parsed.value.name !== binaryName) {
      mismatches.push(`${PUBSPEC_PATH}: package name "${parsed.value.name}" 与 identity binaryName "${binaryName}" 不一致`);
    }
  }

  const packageText = readText(root, "package.json", mismatches);
  if (packageText !== null) {
    compareVersion("package.json version", jsonVersion(packageText, mismatches, "package.json"));
  }
  const tauriConfText = readText(root, "src-tauri/tauri.conf.json", mismatches);
  if (tauriConfText !== null) {
    compareVersion("src-tauri/tauri.conf.json version", jsonVersion(tauriConfText, mismatches, "src-tauri/tauri.conf.json"));
  }
  for (const cargoPath of [
    "crates/teacell-core/Cargo.toml",
    "crates/teacell-bridge/Cargo.toml",
    "src-tauri/Cargo.toml",
  ]) {
    const cargoText = readText(root, cargoPath, mismatches);
    if (cargoText !== null) compareVersion(`${cargoPath} version`, cargoPackageVersion(cargoText));
  }

  // Binary name across the three platform runners.
  const checkBinary = (label, actual) => {
    if (actual === null) mismatches.push(`${label}: 未找到二进制名`);
    else if (actual !== binaryName) mismatches.push(`${label}: 二进制名 "${actual}" 与 identity "${binaryName}" 不一致`);
  };
  const windowsCmake = readText(root, "flutter_app/windows/CMakeLists.txt", mismatches);
  if (windowsCmake !== null) checkBinary("flutter_app/windows/CMakeLists.txt BINARY_NAME", cmakeBinaryName(windowsCmake));
  const linuxCmake = readText(root, "flutter_app/linux/CMakeLists.txt", mismatches);
  if (linuxCmake !== null) checkBinary("flutter_app/linux/CMakeLists.txt BINARY_NAME", cmakeBinaryName(linuxCmake));
  const macAppInfo = readText(root, "flutter_app/macos/Runner/Configs/AppInfo.xcconfig", mismatches);
  if (macAppInfo !== null) {
    checkBinary(
      "flutter_app/macos/Runner/Configs/AppInfo.xcconfig PRODUCT_NAME",
      /^PRODUCT_NAME\s*=\s*(\S+)\s*$/mu.exec(macAppInfo)?.[1] ?? null,
    );
  }
  const windowsRc = readText(root, "flutter_app/windows/runner/Runner.rc", mismatches);
  if (windowsRc !== null && binaryName !== null) {
    if (!windowsRc.includes(`"${binaryName}"`)) {
      mismatches.push(`flutter_app/windows/runner/Runner.rc: 缺少二进制名 "${binaryName}"`);
    }
    if (!windowsRc.includes(`"${binaryName}.exe"`)) {
      mismatches.push(`flutter_app/windows/runner/Runner.rc: 缺少 OriginalFilename "${binaryName}.exe"`);
    }
  }

  // Window title 「茶馆」 across the three runners (Windows may use \uXXXX escapes).
  const checkTitle = (label, source, patterns) => {
    if (typeof displayName !== "string") return;
    if (!patterns.some((pattern) => source.includes(pattern(displayName)))) {
      mismatches.push(`${label}: 未找到与 identity 一致的窗题「${displayName}」`);
    }
  };
  const windowsMain = readText(root, "flutter_app/windows/runner/main.cpp", mismatches);
  if (windowsMain !== null) {
    checkTitle("flutter_app/windows/runner/main.cpp", windowsMain, [
      (title) => `L"${title}"`,
      (title) => `L"${cppUnicodeEscapes(title)}"`,
    ]);
  }
  const linuxApp = readText(root, "flutter_app/linux/runner/my_application.cc", mismatches);
  if (linuxApp !== null) {
    checkTitle("flutter_app/linux/runner/my_application.cc", linuxApp, [
      (title) => `gtk_window_set_title(window, "${title}")`,
    ]);
  }
  const macWindow = readText(root, "flutter_app/macos/Runner/MainFlutterWindow.swift", mismatches);
  if (macWindow !== null) {
    checkTitle("flutter_app/macos/Runner/MainFlutterWindow.swift", macWindow, [
      (title) => `self.title = "${title}"`,
    ]);
  }

  return mismatches;
}

// ---------------------------------------------------------------------------
// Arguments & Flutter executable resolution
// ---------------------------------------------------------------------------

function normalizeGatePath(raw) {
  let value = String(raw).trim().replaceAll("\\", "/");
  if (value === "") return { error: "路径不能为空" };
  if (value.startsWith("/") || /^[A-Za-z]:/u.test(value) || isAbsolute(value)) {
    return { error: "必须是 flutter_app 内的相对路径" };
  }
  value = value.replace(/^\.\//u, "").replace(/\/+$/u, "");
  if (value === "") return { error: "路径不能为空" };
  const segments = value.split("/");
  if (segments.some((segment) => segment === "" || segment === "." || segment === "..")) {
    return { error: "不允许空段、. 或 .." };
  }
  return { path: value };
}

/**
 * Parses `--only` (comma separated subset) and `--path` (one or more comma
 * separated paths relative to `flutter_app/`, repeatable).
 */
export function parseArgs(argv) {
  const errors = [];
  const requestedSteps = new Set();
  let sawOnly = false;
  const paths = [];
  let help = false;

  for (let index = 0; index < argv.length; index += 1) {
    const arg = argv[index];
    if (arg === "--help" || arg === "-h") {
      help = true;
      continue;
    }
    if (arg === "--only" || arg.startsWith("--only=")) {
      const raw = arg === "--only" ? argv[index + 1] : arg.slice("--only=".length);
      if (arg === "--only") index += 1;
      if (!raw || raw.trim() === "") {
        errors.push("--only 需要逗号分隔的步骤名");
        continue;
      }
      sawOnly = true;
      for (const name of raw.split(",").map((item) => item.trim()).filter(Boolean)) {
        if (!ALL_STEPS.includes(name)) {
          errors.push(`未知步骤 "${name}"（可用：${ALL_STEPS.join(", ")}）`);
        } else {
          requestedSteps.add(name);
        }
      }
      if (requestedSteps.size === 0 && !errors.some((error) => error.includes("未知步骤"))) {
        errors.push("--only 不能为空");
      }
      continue;
    }
    if (arg === "--path" || arg.startsWith("--path=")) {
      const raw = arg === "--path" ? argv[index + 1] : arg.slice("--path=".length);
      if (arg === "--path") index += 1;
      if (!raw || raw.trim() === "") {
        errors.push("--path 需要 flutter_app 内的相对路径");
        continue;
      }
      for (const piece of raw.split(",")) {
        const normalized = normalizeGatePath(piece);
        if (normalized.error) errors.push(`--path "${piece}"：${normalized.error}`);
        else paths.push(normalized.path);
      }
      continue;
    }
    errors.push(`未知参数 "${arg}"`);
  }

  const steps = sawOnly ? ALL_STEPS.filter((step) => requestedSteps.has(step)) : [...ALL_STEPS];
  return {
    help,
    steps,
    only: steps,
    paths: [...new Set(paths)],
    errors,
  };
}

/** FLUTTER_BIN -> Windows C:\tools\flutter\bin\flutter.bat -> `flutter` on PATH. */
export function resolveFlutterExecutable({
  platform = process.platform,
  env = process.env,
  exists = existsSync,
} = {}) {
  const configured = String(env.FLUTTER_BIN ?? "").trim();
  if (configured !== "") return { command: configured, source: "FLUTTER_BIN" };
  if (platform === "win32" && exists(WINDOWS_DEFAULT_FLUTTER)) {
    return { command: WINDOWS_DEFAULT_FLUTTER, source: "windows-default" };
  }
  return { command: "flutter", source: "PATH" };
}

function quoteCmdToken(token) {
  if (token === "") return '""';
  if (!/[\s"&|<>^()%!;,]/u.test(token)) return token;
  return `"${token.replaceAll('"', '""')}"`;
}

/**
 * Builds the concrete spawn invocation. On Windows, `.bat`/`.cmd` wrappers (or
 * a bare `flutter` that PATHEXT may resolve to a wrapper) go through cmd.exe
 * without any bash involvement; real `.exe` binaries are spawned directly.
 */
export function buildFlutterInvocation(command, args, {
  platform = process.platform,
  env = process.env,
} = {}) {
  if (platform === "win32") {
    const isWrapper = /\.(bat|cmd)$/iu.test(command);
    const looksLikeBinary = /[\\/]/u.test(command) || /\.(exe|com)$/iu.test(command);
    if (isWrapper || !looksLikeBinary) {
      const commandLine = [command, ...args].map(quoteCmdToken).join(" ");
      const shell = env.ComSpec || env.COMSPEC || "cmd.exe";
      return { command: shell, args: ["/d", "/s", "/c", `"${commandLine}"`], via: "cmd" };
    }
    return { command, args, via: "direct" };
  }
  return { command, args, via: "direct" };
}

function spawnInvocation(invocation, { cwd, env, stdio }) {
  const result = spawnSync(invocation.command, invocation.args, {
    cwd,
    env,
    stdio,
    windowsHide: true,
    // cmd.exe is handed one already-quoted `/c` command line; without verbatim
    // arguments Node escapes the inner quotes and cmd fails to recognize it.
    windowsVerbatimArguments: invocation.via === "cmd",
  });
  if (result.error) {
    return { ok: false, status: 1, error: result.error };
  }
  return { ok: result.status === 0, status: result.status ?? 1, error: null };
}

// ---------------------------------------------------------------------------
// CLI
// ---------------------------------------------------------------------------

const USAGE = `用法：node scripts/flutter-gate.mjs [--only analyze,test,colors,codegen,yaml,identity] [--path <flutter_app 内相对路径,...>]

步骤：
  analyze   flutter analyze（工作目录 flutter_app/）
  test      flutter test（可用 --path 限定目录，如 test/features/<feature>/）
  colors    lib/ 零硬编码颜色（Color(0x / Colors. / Color.from，放行 lib/core/theme/）
  codegen   node scripts/gen-bridge.mjs --check（FRB 生成物漂移）
  yaml      pubspec.yaml 与 .github/workflows/code-gate.yml 可解析
  identity  版本 / 二进制名 / 窗题在 identity、pubspec、Cargo、package.json 与三端 runner 一致`;

function checkPathsExist(flutterAppDir, paths) {
  const missing = [];
  for (const gatePath of paths) {
    const absolute = resolve(flutterAppDir, gatePath);
    const relativeToApp = relative(flutterAppDir, absolute);
    if (relativeToApp.startsWith("..") || isAbsolute(relativeToApp) || !existsSync(absolute)) {
      missing.push(gatePath);
    }
  }
  return missing;
}

function runGate(options) {
  const { steps, paths, root = REPOSITORY_ROOT, env = process.env, platform = process.platform } = options;
  const flutterAppDir = join(root, FLUTTER_APP_ROOT);
  const results = new Map();

  const flutter = resolveFlutterExecutable({ platform, env });
  const runFlutter = (args, label) => {
    const invocation = buildFlutterInvocation(flutter.command, args, { platform, env });
    console.log(`[flutter-gate] ${label}：${flutter.source} (${flutter.command}) ${args.join(" ")}`);
    return spawnInvocation(invocation, { cwd: flutterAppDir, env, stdio: "inherit" });
  };

  for (const step of steps) {
    console.log(`\n== [${step}] ==`);
    let passed = false;
    if (step === "analyze") {
      const missing = checkPathsExist(flutterAppDir, paths);
      if (missing.length > 0) {
        console.error(`[flutter-gate] analyze 路径不存在：${missing.join(", ")}`);
      } else {
        passed = runFlutter(["analyze", ...paths], "flutter analyze").ok;
      }
    } else if (step === "test") {
      const missing = checkPathsExist(flutterAppDir, paths);
      if (missing.length > 0) {
        console.error(`[flutter-gate] test 路径不存在：${missing.join(", ")}`);
      } else {
        passed = runFlutter(["test", ...paths], "flutter test").ok;
      }
    } else if (step === "colors") {
      const { scannedFiles, violations } = scanHardcodedColors(root);
      if (violations.length === 0) {
        console.log(`[flutter-gate] lib/ 零硬编码颜色：扫描 ${scannedFiles} 个 Dart 文件（放行 lib/core/theme/）`);
        passed = true;
      } else {
        console.error(`[flutter-gate] 发现 ${violations.length} 处硬编码颜色（放行 lib/core/theme/）：`);
        for (const violation of violations) {
          console.error(`  ${violation.file}:${violation.line}: ${violation.text}`);
        }
      }
    } else if (step === "codegen") {
      const result = spawnInvocation(
        { command: process.execPath, args: [join(root, "scripts", "gen-bridge.mjs"), "--check"], via: "direct" },
        { cwd: root, env, stdio: "inherit" },
      );
      if (result.error) console.error(`[flutter-gate] 无法运行 gen-bridge.mjs --check：${result.error.message}`);
      passed = result.ok;
    } else if (step === "yaml") {
      const errors = validateYamlFiles(root);
      if (errors.length === 0) {
        console.log(`[flutter-gate] YAML 解析通过：${PUBSPEC_PATH}、${WORKFLOW_PATH}`);
        passed = true;
      } else {
        console.error(`[flutter-gate] YAML 校验失败（${errors.length} 处）：`);
        for (const error of errors) console.error(`  ${error}`);
      }
    } else if (step === "identity") {
      const mismatches = collectIdentityMismatches(root);
      if (mismatches.length === 0) {
        console.log(
          `[flutter-gate] 版本身份一致：version=${EXPECTED_PRODUCT_VERSION}，binary=${EXPECTED_BINARY_NAME}，title=「${EXPECTED_WINDOW_TITLE}」`,
        );
        passed = true;
      } else {
        console.error(`[flutter-gate] 版本身份不一致（${mismatches.length} 处）：`);
        for (const mismatch of mismatches) console.error(`  ${mismatch}`);
      }
    }
    results.set(step, passed);
  }

  console.log("\n== flutter-gate 摘要 ==");
  for (const step of ALL_STEPS) {
    const status = results.has(step) ? (results.get(step) ? "PASS" : "FAIL") : "SKIP";
    console.log(`${status.padEnd(4)} ${step}`);
  }
  const failed = steps.filter((step) => !results.get(step));
  if (failed.length > 0) {
    console.error(`\nflutter-gate 失败：${failed.join(", ")}`);
    return 1;
  }
  console.log(`\nflutter-gate 通过（${steps.join(", ")}${paths.length ? `；path=${paths.join(",")}` : ""}）。`);
  return 0;
}

function main(argv) {
  const options = parseArgs(argv);
  if (options.help) {
    console.log(USAGE);
    return 0;
  }
  if (options.errors.length > 0) {
    for (const error of options.errors) console.error(`[flutter-gate] ${error}`);
    console.error(`\n${USAGE}`);
    return 2;
  }
  return runGate(options);
}

function invokedDirectly() {
  const entry = process.argv[1];
  if (!entry) return false;
  try {
    if (!statSync(entry).isFile()) return false;
    return realpathSync(entry) === realpathSync(fileURLToPath(import.meta.url));
  } catch {
    return false;
  }
}

if (invokedDirectly()) {
  process.exitCode = main(process.argv.slice(2));
}
