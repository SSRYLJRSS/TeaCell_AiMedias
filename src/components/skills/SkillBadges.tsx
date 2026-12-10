/** 技能相关的小徽章与中文标签（助手页马卡龙软色徽标）。 */
import clsx from "clsx";
import type { ReactNode } from "react";
import type {
  ApprovalPoint,
  PermissionTier,
  SkillCategory,
  SkillKind,
  SkillStatus,
} from "@/data/skills/types";

export const CATEGORY_LABELS: Record<SkillCategory, string> = {
  ingest: "入库",
  search: "搜索",
  curation: "整理",
  tagging: "打标",
  export: "导出",
  cleanup: "清理",
  organize: "移动",
  workflow: "流程",
  meta: "元信息",
};

export const KIND_LABELS: Record<SkillKind, string> = {
  knowledge: "知识型",
  executable: "可执行",
};

export const PERMISSION_LABELS: Record<PermissionTier, string> = {
  Read: "只读",
  Standard: "标准",
  Full: "完全",
};

export const APPROVAL_LABELS: Record<ApprovalPoint, string> = {
  plan: "计划批准",
  permanentTrash: "永久删除确认",
  resumeReview: "恢复审阅",
  trustedReview: "可信审核",
  guiManual: "界面手动",
};

/** 徽标色相：对应 index.css 里的 .badge-<tone>（软底 + 描边 + 色字）。 */
export type BadgeTone =
  | "builtin"
  | "custom"
  | "read"
  | "standard"
  | "full"
  | "knowledge"
  | "exec"
  | "muted";

export function Badge({
  children,
  tone = "muted",
  className,
}: {
  children: ReactNode;
  tone?: BadgeTone;
  className?: string;
}): ReactNode {
  return <span className={clsx("badge-soft", `badge-${tone}`, className)}>{children}</span>;
}

/** 技能来源状态：内置（蓝）/ 自定义（琥珀）/ 已归档（灰）。 */
export function StatusBadge({ status }: { status: SkillStatus }): ReactNode {
  if (status === "builtin") return <Badge tone="builtin">内置</Badge>;
  if (status === "user") return <Badge tone="custom">自定义</Badge>;
  return <Badge tone="muted">已归档</Badge>;
}

export function CategoryBadge({ category }: { category: SkillCategory }): ReactNode {
  return <Badge tone="muted">{CATEGORY_LABELS[category]}</Badge>;
}

export function KindBadge({ kind }: { kind: SkillKind }): ReactNode {
  return <Badge tone={kind === "executable" ? "exec" : "knowledge"}>{KIND_LABELS[kind]}</Badge>;
}

const PERMISSION_TONE: Record<PermissionTier, BadgeTone> = {
  Read: "read",
  Standard: "standard",
  Full: "full",
};

export function PermissionBadges({ tiers }: { tiers: PermissionTier[] }): ReactNode {
  return (
    <span className="inline-flex flex-wrap gap-1">
      {tiers.map((tier) => (
        <Badge key={tier} tone={PERMISSION_TONE[tier]}>
          {PERMISSION_LABELS[tier]}
        </Badge>
      ))}
    </span>
  );
}

export function ApprovalBadge({ point }: { point: ApprovalPoint }): ReactNode {
  return <Badge tone={point === "permanentTrash" ? "full" : "muted"}>{APPROVAL_LABELS[point]}</Badge>;
}
