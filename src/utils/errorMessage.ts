import { AppError } from "@/api/client";

/** 统一的错误文案：AppError 用其 message，普通 Error/String 原样转文本，其余给中文兜底。 */
export function errorMessage(error: unknown): string {
  if (error instanceof AppError) return error.message;
  if (error instanceof Error) return error.message;
  if (typeof error === "string") return error;
  return "未知错误";
}
