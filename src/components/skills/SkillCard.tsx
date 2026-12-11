/** 技能库列表中的单条技能卡片。 */
import clsx from "clsx";
import type { ReactNode } from "react";
import type { SkillSummary } from "@/data/skills/types";
import { KindBadge, PermissionBadges, StatusBadge } from "./SkillBadges";

interface SkillCardProps {
  skill: SkillSummary;
  selected?: boolean;
  disabled?: boolean;
  onSelect: () => void;
  onToggleDisabled?: () => void;
}

export default function SkillCard({
  skill,
  selected = false,
  disabled = false,
  onSelect,
  onToggleDisabled,
}: SkillCardProps): ReactNode {
  return (
    <li
      className={clsx(
        "flex items-start gap-1.5 rounded-[var(--radius-card-sm)] border px-[11px] py-2.5 transition-colors",
        selected
          ? "border-[var(--color-status)] bg-[var(--color-surface)]"
          : "border-[var(--color-border)] bg-[var(--color-surface-raised)] hover:border-[var(--color-border-strong)] hover:shadow-[var(--shadow-hover)]",
        disabled && "opacity-60",
      )}
    >
      <button
        type="button"
        className="min-w-0 flex-1 text-left focus-visible:outline focus-visible:outline-2 focus-visible:outline-[var(--color-status)]"
        onClick={onSelect}
        aria-pressed={selected}
      >
        <div className="flex items-center gap-1.5">
          <span className="truncate text-[13px] font-semibold text-[var(--color-text)]">{skill.name}</span>
          {disabled ? (
            <span className="shrink-0 text-[11px] text-[var(--color-text-secondary)]">已停用</span>
          ) : null}
        </div>
        <p
          title={skill.description}
          className="mt-1 line-clamp-1 text-[12px] leading-5 text-[var(--color-text-secondary)]"
        >
          {skill.description}
        </p>
        <div className="mt-1.5 flex flex-wrap items-center gap-1">
          <StatusBadge status={skill.status} />
          <PermissionBadges tiers={skill.appliesTo} />
          <KindBadge kind={skill.kind} />
        </div>
      </button>
      {onToggleDisabled ? (
        <button
          type="button"
          className="shrink-0 self-start rounded-[var(--radius-control)] px-1.5 py-1 text-[11px] text-[var(--color-text-secondary)] hover:text-[var(--color-text)] focus-visible:outline focus-visible:outline-2 focus-visible:outline-[var(--color-status)]"
          onClick={onToggleDisabled}
          aria-label={disabled ? `启用技能 ${skill.name}` : `停用技能 ${skill.name}`}
        >
          {disabled ? "启用" : "停用"}
        </button>
      ) : null}
    </li>
  );
}
