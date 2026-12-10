/** 网格卡片（指导书 §2.2/§6.1）：缩略图 + 角标 + 选中态 + 文件名 + 单击/双击/右键。
 *  FB2-01/02（§9）：卡格比例由 appearance.grid.cellAspect 决定（决策 4：一个设置管素材库与入库两页），
 *  缩略图填充方式由 appearance.grid.cellFit 经 resolveFit 解析（cover/contain/smart，绝不拉伸）。
 *  FB3-01（§3.2）：色条恒定槽位——开关打开时卡片永远预留色条高度（与 rowHeight 同用 HEIGHT_PX），
 *  palette 未到达渲染空槽；视频 hover 仅在卡片内受控播放短片段；双击进入 Viewer。 */
import { memo, useCallback, useContext, useMemo } from "react";
import clsx from "clsx";
import Thumbnail from "./Thumbnail";
import AssetCardVideoLayer from "./AssetCardVideoLayer";
import ColorStrip, { HEIGHT_PX, toPaletteSegments, type PaletteSegment } from "@/components/library/ColorStrip";
import { isVideoAsset } from "@/utils/assetKind";
import { useAppearance } from "@/hooks/useAppearance";
import { useHoverIntent } from "@/hooks/useHoverIntent";
import { GridScrollingContext } from "@/components/library/GridScrollContext";
import { ASPECT_CSS, ASPECT_RATIO, resolveFit } from "@/utils/cellFit";
import { formatDuration } from "@/utils/mediaMeta";
import type { Asset } from "@/types/asset";

interface AssetCardProps {
  asset: Asset;
  index: number;
  selected: boolean;
  thumbSize: number;
  onSelect: (asset: Asset, index: number, mods: { shiftKey: boolean }) => void;
  onPreview: (asset: Asset) => void;
  onContextMenu: (asset: Asset, index: number, e: React.MouseEvent) => void;
  /** FB2-08（§14.9）：点击主色段以同色系搜索；不传则色条主色段不可点 */
  onSearchDominant?: (segment: PaletteSegment) => void;
}

/** v5：文件大小格式化（缺少像素尺寸时作为备用信息）。 */
function formatFileSize(bytes: number): string {
  if (bytes >= 1 << 30) return `${(bytes / (1 << 30)).toFixed(1)} GB`;
  if (bytes >= 1 << 20) return `${(bytes / (1 << 20)).toFixed(1)} MB`;
  return `${Math.round(bytes / 1024)} KB`;
}

export default memo(function AssetCard({ asset, index, selected, thumbSize, onSelect, onPreview, onContextMenu, onSearchDominant }: AssetCardProps) {
  const { grid, hoverPreview, colorStrip } = useAppearance();
  const isScrolling = useContext(GridScrollingContext);
  const handleClick = useCallback(
    (e: React.MouseEvent) => onSelect(asset, index, e),
    [asset, index, onSelect],
  );
  const handleDoubleClick = useCallback(() => onPreview(asset), [asset, onPreview]);
  const handleContextMenu = useCallback(
    (e: React.MouseEvent) => onContextMenu(asset, index, e),
    [asset, index, onContextMenu],
  );
  // F01-03：键盘可达 —— Space 选中/取消，Enter 打开预览。
  const handleKeyDown = useCallback(
    (e: React.KeyboardEvent) => {
      if (e.key === " " || e.key === "Spacebar") {
        e.preventDefault();
        onSelect(asset, index, { shiftKey: e.shiftKey });
      } else if (e.key === "Enter") {
        e.preventDefault();
        onPreview(asset);
      }
    },
    [asset, index, onSelect, onPreview],
  );

  // B-4：视频类型统一按 MIME 判断（导入时长读取失败时 durationMs 为 null 也能识别为视频）
  const isVideo = isVideoAsset(asset);

  // FB2-02：容器比例 + 内容填充（smart 需 contentAspect）
  const aspectCSS = ASPECT_CSS[grid.cellAspect] ?? ASPECT_CSS["4:3"];
  const [cw, ch] = ASPECT_RATIO[grid.cellAspect] ?? ASPECT_RATIO["4:3"];
  const contentAspect =
    typeof asset.width === "number" &&
    typeof asset.height === "number" &&
    asset.height > 0 &&
    asset.width > 0
      ? asset.width / asset.height
      : null;
  const containerAspect = cw / ch;
  const fit = resolveFit(grid.cellFit, contentAspect, containerAspect);

  // v5：第一眼只展示图片。名称/尺寸只在 hover 时以纯文字显示，不加任何背景板。
  const sizeLabel =
    asset.width && asset.height ? `${asset.width}×${asset.height}` : formatFileSize(asset.fileSize);
  const cardTags = (asset.tags ?? []).slice(0, 2);
  const hoverLabel =
    grid.cardInfo === "name"
      ? asset.fileName
      : grid.cardInfo === "name_size"
        ? `${asset.fileName} · ${sizeLabel}`
        : [asset.fileName, sizeLabel, ...cardTags.map((t) => t.name)].filter(Boolean).join(" · ");

  // FB2-03：视频 hover 原位预览。滚动抑制通过动态护栏读取，不能把 ref
  // 在 render 时快照成过期布尔值，否则滚动结束后指针停在卡片上也不会恢复。
  const previewEnabled = isVideo && hoverPreview.enabled && hoverPreview.inLibraryGrid;
  const { active: hoverActive, triggerProps } = useHoverIntent({
    disabled: !previewEnabled,
    canActivate: () => !isScrolling(),
  });
  // 只在 intent 激活（enter 300ms 后）出现
  const showVideoLayer = isVideo && previewEnabled && hoverActive;

  // FB2-08（§5.2）：只在色条确定要渲染时才把 palette 转 segments（不做模块级缓存——
  // 色板随回算变化，模块级缓存会让用户回算后看到旧色）；memo 依赖 asset.palette。
  const stripOn = colorStrip.enabled && colorStrip.showInLibraryGrid;
  const paletteSegments = useMemo(
    () => (stripOn ? toPaletteSegments(asset.palette) : []),
    [stripOn, asset.palette],
  );
  // FB6 需求三：色条实际可见时媒体框底部直角、色条只留底边圆角 → 两者无缝拼接无白缝；
  // 色条关闭/空 palette 时媒体卡片保持原有整体圆角（空 palette 不渲染色条内容，几何由恒定槽位保证）。
  // FB6（白线修复）：媒体框的 inset 描边会在底边画 1px hairline（深色主题为白 8%），紧贴色条顶边
  //形成「白线」。色条可见时把描边/选中 ring/hover 全部上移到卡片外层（媒体框+色条作为一个整体
  // 描边，接缝处无线）；色条不可见时维持原结构（ring 在媒体框上）。
  const stripVisible = stripOn && (asset.palette?.length ?? 0) > 0;
  const ringClasses = selected
    ? "ring-2 ring-[var(--color-accent)]"
    : "ring-1 ring-inset ring-[var(--color-hairline)] hover:ring-[var(--color-border-strong)]";

  return (
    <div
      className={clsx(
        "relative",
        stripVisible &&
          "group overflow-hidden rounded-md ring-offset-2 ring-offset-[var(--color-bg)] transition-shadow",
        stripVisible && ringClasses,
      )}
    >
      <div
        role="button"
        tabIndex={0}
        aria-pressed={selected}
        onClick={handleClick}
        onDoubleClick={handleDoubleClick}
        onContextMenu={handleContextMenu}
        onKeyDown={handleKeyDown}
        {...triggerProps}
        style={{ aspectRatio: aspectCSS, borderRadius: stripVisible ? "var(--radius-item) var(--radius-item) 0 0" : undefined }}
        className={clsx(
          "relative cursor-pointer overflow-hidden outline-none select-none",
          // 色条不可见时：媒体框自带 group + 描边（原结构）；色条可见时 group/描边在外层 wrapper
          !stripVisible && "group rounded-md",
          !stripVisible && "ring-offset-2 ring-offset-[var(--color-bg)] transition-shadow",
          !stripVisible && ringClasses,
          stripVisible && "group rounded-b-none",
        )}
      >
        <Thumbnail assetId={asset.id} placeholderPath={asset.placeholderPath} alt={asset.fileName} size={thumbSize} fit={fit} />

        {/* FB2-03：视频 hover 原位播放层（absolute inset-0，不是 fixed；卡片内如此结构） */}
        {showVideoLayer && <AssetCardVideoLayer asset={asset} previewSeconds={hoverPreview.previewSeconds} />}

        {/* 视频角标（时长缺失时仅按视频识别，不显示时长数字） */}
        {isVideo && asset.durationMs != null && (
          <span className="absolute right-1 bottom-1 rounded bg-black/60 px-1 text-[10px] leading-4 text-white">
            {formatDuration(asset.durationMs)}
          </span>
        )}

        {/* 选中勾选 */}
        {selected && (
          <span className="absolute top-1 left-1 flex h-4 w-4 items-center justify-center rounded-full bg-[var(--color-accent)] text-[10px] text-[var(--color-accent-text)]">
            ✓
          </span>
        )}

        {/* hover 文件名（§3.3：只允许透明度变化，不创建媒体层）
            M-13：长中文文件名在卡片上只能 truncate，必须能 hover 看到全量，否则用户无从确认是哪个文件
            v5：只显示纯文字，不使用深色背景板；用极轻的语义遮罩文字阴影保证浅色照片上可读。 */}
        <div
          className="pointer-events-none absolute inset-x-0 bottom-0 truncate px-1.5 pb-1 text-[11px] font-medium text-white opacity-0 transition-opacity group-hover:opacity-100"
          style={{ textShadow: "0 1px 3px var(--color-overlay)" }}
          title={hoverLabel}
        >
          {hoverLabel}
        </div>
      </div>

      {/* FB3-01（§3.2）：色条恒定槽位 —— 开关打开时永远渲染固定高度 wrapper（HEIGHT_PX 与
          AssetGridView.rowHeight 同一常量），palette 未到达时留空槽不显示假色带。
          色板异步补齐只更新内容，不改卡片外框几何 → Virtualizer 行高不再累计错位。 */}
      {stripOn ? (
        <div style={{ height: HEIGHT_PX[colorStrip.height] }} aria-hidden={!asset.palette?.length}>
          {asset.palette?.length ? (
            <ColorStrip
              palette={paletteSegments}
              mode={colorStrip.mode}
              height={colorStrip.height}
              count={colorStrip.count}
              rounded
              onSearchDominant={onSearchDominant}
            />
          ) : null}
        </div>
      ) : null}

      {/* 色条槽位（见上）；v5 不再渲染任何常驻名称/尺寸/标签行。 */}
    </div>
  );
});
