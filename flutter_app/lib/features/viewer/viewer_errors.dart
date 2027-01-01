import '../../core/state/state.dart';

/// 查看器错误映射工具：一律经 [TeaAppError] 的 code 分支，不匹配中文文案。
TeaAppError viewerToTeaAppError(Object error, String operation) {
  if (error is TeaAppError) return error;
  return TeaAppError.from(
    error,
    requestId: RequestId.next(operation),
    durationMs: 0,
  );
}

String viewerAssetLoadMessage(TeaAppError error) {
  if (error.isNotFound) return '素材不存在或已被删除';
  return '加载素材失败：${error.message}';
}

String viewerProxyErrorMessage(TeaAppError error) {
  if (error.isCancelled) return '已取消生成代理';
  if (error.hasCode(TeaErrorCodes.unsupported)) return '当前平台不支持生成视频代理';
  return error.message;
}
