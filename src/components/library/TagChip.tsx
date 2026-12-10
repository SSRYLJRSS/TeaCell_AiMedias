/** 标签小片：展示 / 可选中 / 可移除 */
import clsx from "clsx";

interface TagChipProps {
  label: string;
  active?: boolean;
  onClick?: () => void;
  onRemove?: () => void;
  /** v5：accent = 暖黑主色（其它调用默认不变）；tint = 单一暖茶浅色层级（打标分面用） */
  tone?: "accent" | "tint";
}

export default function TagChip({ label, active, onClick, onRemove, tone = "accent" }: TagChipProps) {
  const stateClass = active
    ? tone === "tint"
      ? "border-[var(--color-tint-accent-border)] bg-[var(--color-tint-accent)] text-[var(--color-tint-accent-text)]"
      : "border-[var(--color-accent)] bg-[var(--color-accent)] text-[var(--color-accent-text)]"
    : tone === "tint"
      ? "border-[var(--color-border)] bg-[var(--color-surface-raised)] text-[var(--color-text-secondary)] hover:border-[var(--color-tint-accent-border)]"
      : "border-[var(--color-border)] bg-[var(--color-surface)] text-[var(--color-text)] hover:border-[var(--color-status)]";
  return (
    <span
      onClick={onClick}
      className={clsx(
        "inline-flex items-center gap-1 rounded-[4px] border px-2 py-1 text-xs transition-colors",
        stateClass,
        onClick && "cursor-pointer",
      )}
    >
      {label}
      {onRemove && (
        <button
          aria-label={`移除标签 ${label}`}
          onClick={(e) => {
            e.stopPropagation();
            onRemove();
          }}
          className="opacity-60 hover:opacity-100"
        >
          ×
        </button>
      )}
    </span>
  );
}
