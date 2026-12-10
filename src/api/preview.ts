/** 待入库文件预览缩略图（PRD v2.6）；失败返回 null 由 UI 显示占位图标 */
import { invoke } from "./client";
import { convertFileSrc } from "@tauri-apps/api/core";

// 模块级缓存：同一路径成功结果只请求一次（滚动/切换视图不重复解码）。
// F02-03：失败不缓存——首次偶发失败（磁盘忙、文件暂不可读）曾因缓存 Promise<null>
// 导致同一路径永不重试、长期占位，直到重开应用。删除失败项即可在下次调用重试。
const cache = new Map<string, Promise<string | null>>();

export function getPreviewUrl(path: string): Promise<string | null> {
  const cached = cache.get(path);
  if (cached) return cached;
  const p = invoke<string | null>("get_preview", { path })
    .then((disk) => (disk ? convertFileSrc(disk) : null))
    .catch(() => {
      cache.delete(path);
      return null;
    });
  cache.set(path, p);
  return p;
}
