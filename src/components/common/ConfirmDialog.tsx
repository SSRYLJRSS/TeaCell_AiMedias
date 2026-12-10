/** 统一确认对话框（F01-04/F04-04）：用可无障碍标注、非阻塞的 Modal 替代原生
 *  window.confirm，风格与全站自定义弹窗一致。默认焦点落在容器而非危险按钮。 */
import type { ReactNode } from "react";
import Modal from "./Modal";
import Button from "./Button";

export interface ConfirmDialogProps {
  open: boolean;
  title?: string;
  message: ReactNode;
  confirmText?: string;
  cancelText?: string;
  /** 危险操作：确认按钮用 danger 样式 */
  danger?: boolean;
  onConfirm: () => void;
  onCancel: () => void;
}

export default function ConfirmDialog({
  open,
  title = "确认",
  message,
  confirmText = "继续",
  cancelText = "取消",
  danger = false,
  onConfirm,
  onCancel,
}: ConfirmDialogProps) {
  return (
    <Modal
      open={open}
      title={title}
      onClose={onCancel}
      footer={
        <>
          <Button variant="ghost" onClick={onCancel}>
            {cancelText}
          </Button>
          <Button variant={danger ? "danger" : "primary"} onClick={onConfirm}>
            {confirmText}
          </Button>
        </>
      }
    >
      <div className="whitespace-pre-wrap text-[var(--color-text)]">{message}</div>
    </Modal>
  );
}
