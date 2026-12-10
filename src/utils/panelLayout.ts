/** 分栏宽度持久化（本地偏好，非业务数据）。
 *
 * 设计边界：
 * - 所有可拖拽面板的像素宽存进同一个带版本号的 localStorage 键，按 `key` 分桶；
 * - 读写都对脏数据做防御：非对象 / 非有限数值一律忽略，避免坏值把布局推进非法宽；
 * - 布局宽度属于「本机视觉偏好」，不是用户素材/业务事实，不参与后端状态；
 *   设置页「恢复默认」可调用 `clearPanelLayout()` 一键复位。
 *
 * 版本升级策略：改了存储结构就换 `PANEL_LAYOUT_STORAGE_KEY` 的版本号，
 * 旧键自然失效，无需迁移（布局偏好丢了也只是回到默认宽）。
 */
export const PANEL_LAYOUT_STORAGE_KEY = "chabaosucai.panel-layout.v1";

type LayoutMap = Record<string, number>;

function hasStorage(): boolean {
  try {
    return typeof localStorage !== "undefined";
  } catch {
    return false;
  }
}

function readAll(): LayoutMap {
  if (!hasStorage()) return {};
  try {
    const raw = localStorage.getItem(PANEL_LAYOUT_STORAGE_KEY);
    if (!raw) return {};
    const parsed: unknown = JSON.parse(raw);
    if (!parsed || typeof parsed !== "object" || Array.isArray(parsed)) return {};
    const out: LayoutMap = {};
    for (const [key, value] of Object.entries(parsed as Record<string, unknown>)) {
      if (typeof value === "number" && Number.isFinite(value)) out[key] = value;
    }
    return out;
  } catch {
    return {};
  }
}

/** 读某面板上次保存的像素宽；不存在或脏数据返回 null。 */
export function readPanelWidth(key: string): number | null {
  const value = readAll()[key];
  return typeof value === "number" && Number.isFinite(value) ? value : null;
}

/** 写某面板像素宽（保留其他面板的既有记录）。 */
export function writePanelWidth(key: string, width: number): void {
  if (!hasStorage() || !Number.isFinite(width)) return;
  try {
    const all = readAll();
    all[key] = width;
    localStorage.setItem(PANEL_LAYOUT_STORAGE_KEY, JSON.stringify(all));
  } catch {
    // 隐私模式/配额满时静默降级为「本次会话有效」，不影响使用。
  }
}

/** 清空所有面板宽度记忆（设置页「恢复默认」或「重置布局」调用）。 */
export function clearPanelLayout(): void {
  if (!hasStorage()) return;
  try {
    localStorage.removeItem(PANEL_LAYOUT_STORAGE_KEY);
  } catch {
    // 同上，失败不阻断。
  }
}
