/** v5：入库页右栏内底条（非 fixed、不横跨左栏）。
 *  左：紧凑进度（阶段 / 2px 进度条 / 已处理 x/y · 失败 n）；右：清空清单 + 开始入库（N）。
 *  准备中/运行中把主按钮切成取消；空清单显示「等待添加文件」并禁用操作。 */
import Button from "@/components/common/Button";

export interface ImportActionProgress {
  label: string;
  completed: number;
  total: number | null;
  failed: number;
  /** 0–100；null = 不确定（显示细条满宽） */
  percent: number | null;
}

interface ImportActionBarProps {
  count: number;
  preparing: boolean;
  running: boolean;
  canCancel: boolean;
  progress: ImportActionProgress | null;
  startDisabled: boolean;
  switchDisabled: boolean;
  onStart: () => void;
  onClear: () => void;
  onCancel: () => void;
}

export default function ImportActionBar({
  count,
  preparing,
  running,
  canCancel,
  progress,
  startDisabled,
  switchDisabled,
  onStart,
  onClear,
  onCancel,
}: ImportActionBarProps) {
  const empty = count === 0;
  return (
    <div className="flex shrink-0 items-center gap-3 border-t border-[var(--color-border)] bg-[var(--color-surface)] px-4 py-2.5" data-testid="import-action-bar">
      {empty ? (
        <span className="text-xs text-[var(--color-text-tertiary)]">等待添加文件</span>
      ) : progress ? (
        <div className="flex min-w-0 flex-col gap-0.5">
          <span className="truncate text-xs text-[var(--color-text-secondary)]">
            {progress.label} · {progress.completed} / {progress.total ?? "?"}
          </span>
          <span className="text-[11px] text-[var(--color-text-tertiary)]">
            已处理 {progress.completed} · 失败 {progress.failed}
          </span>
          <div
            className="mt-0.5 h-[2px] w-[150px] overflow-hidden rounded-[1px]"
            style={{ background: "color-mix(in srgb, var(--color-text-secondary) 18%, transparent)" }}
          >
            <i
              className="block h-full bg-[var(--color-accent)]"
              style={{ width: `${progress.percent ?? 100}%` }}
            />
          </div>
        </div>
      ) : (
        <span className="text-xs text-[var(--color-text-secondary)]">待入库 · {count} 项</span>
      )}

      <div className="ml-auto flex items-center gap-2">
        {running ? (
          <Button disabled={!canCancel || switchDisabled} onClick={onCancel}>
            {preparing ? "取消准备" : "取消入库"}
          </Button>
        ) : (
          <>
            <Button disabled={empty || switchDisabled} onClick={onClear}>
              清空清单
            </Button>
            <Button variant="primary" disabled={empty || startDisabled} onClick={onStart}>
              开始入库（{count}）
            </Button>
          </>
        )}
      </div>
    </div>
  );
}
