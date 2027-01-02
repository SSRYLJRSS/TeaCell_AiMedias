// User-facing identity is separate from persistent compatibility identifiers.
export function assertProductIdentity(packageJson, config, cargoToml) {
  const packageSection = cargoToml.match(/^\[package\]\s*\r?\n([\s\S]*?)(?=^\[|$)/m)?.[1] ?? "";
  const cargoName = packageSection.match(/^name\s*=\s*"([^"]+)"/m)?.[1];
  const librarySection = cargoToml.match(/^\[lib\]\s*\r?\n([\s\S]*?)(?=^\[|$)/m)?.[1] ?? "";
  const libraryName = librarySection.match(/^name\s*=\s*"([^"]+)"/m)?.[1];
  const expected = [
    ["npm name", packageJson.name, "teacell-ai-media-manager"],
    ["Cargo package name", cargoName, "teacell_ai_media_manager"],
    ["Cargo library crate name", libraryName, "teacell_ai_media_manager_lib"],
    ["productName", config.productName, "TeaCell AI Media Manager"],
    ["publisher", config.bundle?.publisher, "TeaCell"],
    ["homepage", config.bundle?.homepage, "https://github.com/SSRYLJRSS/TeaCell_AiMedias"],
    ["window title", config.app?.windows?.find((window) => window.label === "main")?.title, "茶馆"],
  ];
  for (const [field, actual, value] of expected) {
    if (actual !== value) throw new Error(`${field} 必须为 ${value}`);
  }
  // No alternative filename may silently bring back an old executable name.
  if (config.mainBinaryName && config.mainBinaryName !== cargoName) {
    throw new Error(`mainBinaryName 必须与 Cargo package name 一致：${cargoName}`);
  }
  // Preserve installed libraries, credentials and the Windows upgrade family.
  if (config.identifier !== "com.bagertea.aimdeias"
    || config.bundle?.windows?.wix?.upgradeCode !== "30bc1910-3467-5659-bcff-284af99c9896") {
    throw new Error("品牌更名不得改变应用数据标识或 MSI upgradeCode；需要单独的数据迁移方案");
  }
}

export const FLUTTER_PRODUCT_IDENTITY = Object.freeze({
  npmName: "teacell-ai-media-manager",
  pubspecName: "teacell_ai_media_manager",
  binaryName: "teacell_ai_media_manager",
  displayName: "茶馆",
  windowTitle: "茶馆",
  installerProductName: "TeaCell AI Media Manager",
  shortcutName: "茶馆",
});

function flutterStringConstant(source, name) {
  const pattern = new RegExp(
    `static\\s+const\\s+String\\s+${name}\\s*=\\s*(?:'([^']*)'|"([^"]*)"|([A-Za-z_][A-Za-z0-9_]*))\\s*;`,
    "u",
  );
  const match = pattern.exec(source);
  if (!match) return null;
  if (match[1] !== undefined) return match[1];
  if (match[2] !== undefined) return match[2];
  return flutterStringConstant(source, match[3]);
}

/**
 * Flutter 主线身份校验：不校验 Tauri/WiX 的 upgradeCode（Flutter 安装包为
 * Windows NSIS、macOS ad-hoc DMG、Linux DEB，没有 MSI），但用户可见名称与
 * 窗口标题必须保持「茶馆」，二进制名/版本必须与 pubspec、NSIS 模板一致。
 */
export function assertFlutterProductIdentity({ packageJson, pubspecYaml, appIdentityDart, nsisTemplate } = {}) {
  const expected = FLUTTER_PRODUCT_IDENTITY;
  if (packageJson?.name !== expected.npmName) {
    throw new Error(`npm name 必须为 ${expected.npmName}`);
  }
  const version = packageJson?.version;
  if (typeof version !== "string" || !/^\d+\.\d+\.\d+$/.test(version)) {
    throw new Error("package.json version 必须是 x.y.z");
  }
  if (typeof pubspecYaml !== "string") throw new Error("缺少 flutter_app/pubspec.yaml");
  const pubspecName = pubspecYaml.match(/^name:\s*(\S+)\s*$/m)?.[1];
  if (pubspecName !== expected.pubspecName) {
    throw new Error(`pubspec name 必须为 ${expected.pubspecName}`);
  }
  const pubspecVersion = pubspecYaml.match(/^version:\s*([^\s+]+)/m)?.[1];
  if (pubspecVersion !== version) {
    throw new Error(`pubspec version（${pubspecVersion ?? "缺失"}）必须与 package.json（${version}）一致`);
  }
  if (typeof appIdentityDart !== "string") throw new Error("缺少 flutter_app/lib/app/app_identity.dart");
  const identity = {
    version: flutterStringConstant(appIdentityDart, "version"),
    binaryName: flutterStringConstant(appIdentityDart, "binaryName"),
    displayName: flutterStringConstant(appIdentityDart, "displayName"),
    windowTitle: flutterStringConstant(appIdentityDart, "windowTitle"),
  };
  const checks = [
    ["Flutter identity version", identity.version, version],
    ["Flutter identity binaryName", identity.binaryName, expected.binaryName],
    ["Flutter identity displayName", identity.displayName, expected.displayName],
    ["Flutter identity windowTitle", identity.windowTitle, expected.windowTitle],
  ];
  for (const [field, actual, value] of checks) {
    if (actual !== value) throw new Error(`${field} 必须为 ${value}（实际 ${actual ?? "缺失"}）`);
  }
  if (nsisTemplate !== undefined) {
    if (typeof nsisTemplate !== "string") throw new Error("缺少 Flutter NSIS 模板");
    const defines = [
      ["PRODUCTNAME", expected.installerProductName],
      ["SHORTCUTNAME", expected.shortcutName],
      ["MAINBINARYNAME", `${expected.binaryName}.exe`],
    ];
    for (const [name, value] of defines) {
      const pattern = new RegExp(`^\\s*!define\\s+${name}\\s+"${value.replace(/[.*+?^${}()|[\]\\]/g, "\\$&")}"\\s*$`, "mu");
      if (!pattern.test(nsisTemplate)) throw new Error(`Flutter NSIS 模板 !define ${name} 必须为 ${value}`);
    }
  }
  return { version, binaryName: expected.binaryName, displayName: expected.displayName };
}
