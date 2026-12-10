/** 对话输入框上方的「本次素材」缩略图条（A3 系列垂类改造）。
 *
 * 定位：素材管理软件里，交给助手后用户最关心的是「这批素材长什么样」，
 * 而不是任务卡片。所以对话页中部只保留待审计划，素材以缩略图条形式
 * 常驻输入框上方，可横向滑动，右下角给出数量徽标。
 *
 * 数据来源（按 assetId 去重合并）：
 * - 会话链接的 selection 快照（linkedSelections，分页拉 Asset，封顶 5 页防失控）；
 * - 会话链接的终态 operation 中可解析出的导入产物（get_import_result_assets，
 *   非导入操作探测失败即静默跳过，不视为错误）。
 *
 * 点击行为：来自 selection 的项打开素材库「本次结果视图」；来自导入任务的项
 * 直接切到素材库。条上不编辑选择、不改库内状态。
 */
import { ChevronLeft, ChevronRight } from "lucide-react";
import { useEffect, useMemo, useRef, useState } from "react";
import { getImportResultAssets } from "@/api/import";
import { pageSelection } from "@/api/selections";
import { getThumbnailUrl } from "@/api/thumbnail";
import { useSelectionResultStore } from "@/stores/selectionResultStore";
import type { OperationSnapshot } from "@/types/plans";

/** 缩略图 URL 进程内缓存：同一素材在条与结果视图间复用，避免重复 IPC。 */
const thumbUrlCache = new Map<number, string>();

function StripThumb({ assetId, alt }: { assetId: number; alt: string }) {
  const [url, setUrl] = useState<string | null>(() => thumbUrlCache.get(assetId) ?? null);
  useEffect(() => {
    const cached = thumbUrlCache.get(assetId);
    if (cached) {
      setUrl(cached);
      return;
    }
    let alive = true;
    getThumbnailUrl(assetId, "placeholder")
      .then((next) => {
        thumbUrlCache.set(assetId, next);
        if (alive) setUrl(next);
      })
      .catch(() => {
        // 占位图生成失败：留空格位，不打断整条。
      });
    return () => {
      alive = false;
    };
  }, [assetId]);

  return (
    <div className="h-16 w-16 shrink-0 overflow-hidden rounded-[var(--radius-control)] border border-[var(--color-border)] bg-[var(--color-surface)]">
      {url ? (
        <img src={url} alt={alt} loading="lazy" className="h-full w-full object-cover" />
      ) : null}
    </div>
  );
}

export interface MaterialStripProps {
  /** A3-08：结果视图要能说清来源会话。 */
  conversationRef?: string;
  /** 会话链接的 selection 快照引用（linkedSelections）。 */
  selectionRefs: string[];
  /** 会话链接的 operation 快照；终态任务会尝试解析导入产物。 */
  operations: OperationSnapshot[];
}

export default function MaterialStrip({ conversationRef, selectionRefs, operations }: MaterialStripProps) {
  const scrollRef = useRef<HTMLDivElement | null>(null);
  const [entries, setEntries] = useState<{ assetId: number; selectionRef?: string }[]>([]);
  const [truncated, setTruncated] = useState(false);
  const openResult = useSelectionResultStore((s) => s.open);

  // 依赖收敛成字符串：operation 状态推进（running→succeeded）要触发重探，
  // 但引用变化不触发。selectionRefs 列表同理。
  const selectionKey = useMemo(() => selectionRefs.join("|"), [selectionRefs]);
  const operationKey = useMemo(
    // state 放前面：operationId 里可能含 ":"，用首个 "~" 才能无损切回 id。
    () => operations.map((op) => `${op.state}~${op.operationId}`).join("|"),
    [operations],
  );

  useEffect(() => {
    let alive = true;
    (async () => {
      // assetId -> 来源 selectionRef（首个来源胜出，导入产物不覆盖 selection）。
      const collected = new Map<number, string | undefined>();
      const refs = selectionKey ? selectionKey.split("|") : [];
      let capped = false;
      for (const ref of refs) {
        try {
          let offset = 0;
          for (let page = 0; page < 5; page += 1) {
            const res = await pageSelection(ref, offset);
            for (const asset of res.items) {
              if (!collected.has(asset.id)) collected.set(asset.id, ref);
            }
            if (res.nextOffset === undefined || res.nextOffset <= offset) break;
            offset = res.nextOffset;
            if (page === 4) capped = true;
          }
        } catch {
          // 快照可能已失效：跳过该来源，不让整条空白。
        }
      }
      const ops = operationKey
        ? operationKey.split("|").map((pair) => pair.slice(pair.indexOf("~") + 1))
        : [];
      for (const operationId of ops) {
        try {
          const view = await getImportResultAssets(operationId);
          for (const item of view.items) {
            if (!collected.has(item.assetId)) collected.set(item.assetId, undefined);
          }
        } catch {
          // 非导入任务（打标/导出等）没有产物视图：静默跳过。
        }
      }
      if (!alive) return;
      setTruncated(capped);
      setEntries(
        [...collected.entries()].map(([assetId, selectionRef]) => ({ assetId, selectionRef })),
      );
    })();
    return () => {
      alive = false;
    };
  }, [selectionKey, operationKey]);

  if (entries.length === 0) return null;

  const scrollBy = (delta: number) => {
    scrollRef.current?.scrollBy({ left: delta, behavior: "smooth" });
  };

  return (
    <section
      aria-label="本对话素材"
      className="relative mx-4 mb-2 rounded-[var(--radius-control)] border border-[var(--color-border)] bg-[var(--color-surface-raised)] px-8 py-2"
    >
      <div
        ref={scrollRef}
        className="flex gap-2 overflow-x-auto py-1 [scrollbar-width:none] [&::-webkit-scrollbar]:hidden"
        onWheel={(event) => {
          // 垂直滚轮转横向滑动：素材多时单手就能浏览整排。
          if (event.deltaY === 0) return;
          event.preventDefault();
          scrollRef.current?.scrollBy({ left: event.deltaY, behavior: "instant" });
        }}
      >
        {entries.map(({ assetId, selectionRef }) => (
          <button
            key={assetId}
            type="button"
            title={selectionRef ? "打开本次结果视图" : "在素材库中查看"}
            onClick={() => {
              if (selectionRef) {
                openResult({
                  selectionRef,
                  title: "助手交接的素材",
                  query: "助手会话",
                  conversationRef,
                });
              }
              window.dispatchEvent(new CustomEvent("app:navigate", { detail: "library" }));
            }}
            className="shrink-0 rounded-[var(--radius-control)] focus:outline-none focus-visible:ring-2 focus-visible:ring-[var(--color-accent)]"
          >
            <StripThumb assetId={assetId} alt={`素材 ${assetId}`} />
          </button>
        ))}
      </div>
      <button
        type="button"
        aria-label="向左滚动素材"
        onClick={() => scrollBy(-320)}
        className="absolute left-1 top-1/2 -translate-y-1/2 rounded-full p-1 text-[var(--color-text-tertiary)] hover:bg-[var(--color-surface)] hover:text-[var(--color-text)]"
      >
        <ChevronLeft size={16} />
      </button>
      <button
        type="button"
        aria-label="向右滚动素材"
        onClick={() => scrollBy(320)}
        className="absolute right-1 top-1/2 -translate-y-1/2 rounded-full p-1 text-[var(--color-text-tertiary)] hover:bg-[var(--color-surface)] hover:text-[var(--color-text)]"
      >
        <ChevronRight size={16} />
      </button>
      <span
        className="pointer-events-none absolute bottom-1.5 right-2.5 text-[11px] text-[var(--color-text-secondary)]"
        title={truncated ? "快照过大，缩略图仅展示前 1000 项" : undefined}
      >
        共 {entries.length} 项素材{truncated ? "+" : ""}
      </span>
    </section>
  );
}
