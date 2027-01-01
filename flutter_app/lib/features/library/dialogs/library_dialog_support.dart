import 'package:teacell_ai_media_manager/core/state/state.dart';
import 'package:teacell_ai_media_manager/features/library/grid/library_models.dart';

/// 对话框内把任意异常转成带请求元数据的 [TeaAppError]，提示文案按 `code` 选择。
TeaAppError libraryDialogError(Object error, String operation) {
  return TeaAppError.from(
    error,
    requestId: RequestId.next(operation),
    durationMs: 0,
  );
}

/// 按 [TeaAppError.code] 给出对话框里的用户提示，不匹配后端消息文本。
String libraryDialogErrorMessage(TeaAppError error, {required String action}) {
  switch (error.code) {
    case TeaErrorCodes.maintenanceActive:
      return '总仓正在维护，暂时无法$action。';
    case TeaErrorCodes.grantRevoked:
      return '目录授权已失效，请重新选择目录后再$action。';
    case TeaErrorCodes.cancelled:
      return '操作已取消。';
    case TeaErrorCodes.unsupported:
      return error.message.isEmpty ? '当前平台不支持$action。' : error.message;
    case TeaErrorCodes.unauthorized:
      return '没有权限$action，请检查目录授权。';
    case TeaErrorCodes.notFound:
      return error.message.isEmpty ? '目标不存在，无法$action。' : error.message;
    case TeaErrorCodes.conflict:
      return error.message.isEmpty ? '目标冲突，无法$action。' : error.message;
    case TeaErrorCodes.invalidArg:
      return error.message.isEmpty ? '参数无效，无法$action。' : error.message;
    case TeaErrorCodes.invalidResponse:
      return '后端返回了无法识别的数据。';
    default:
      return error.message.isEmpty
          ? '无法$action（${error.code}）。'
          : error.message;
  }
}

const Map<String, String> _exportErrorLabels = <String, String>{
  'TARGET_EXISTS': '目标目录同名文件过多',
  'PERMISSION_DENIED': '目标目录拒绝写入',
  'DISK_FULL': '目标磁盘空间不足',
  'SOURCE_MISSING': '源文件已不在原位置',
  'CANCELLED': '已取消，未开始复制',
  'PATH_REJECTED': '目标子目录不安全，该文件未写入',
  'IO_ERROR': '读写失败',
};

/// 逐文件导出失败原因；未知码原样回显，便于排查（QA G-08）。
String exportErrorLabel(LibraryExportItem item) {
  final String code = item.errorCode ?? 'IO_ERROR';
  final String base = _exportErrorLabels[code] ?? code;
  final String? message = item.errorMessage;
  return message != null && message.isNotEmpty ? '$base（$message）' : base;
}

/// 失败项最多列 5 条，其余折叠成计数。
List<LibraryExportItem> visibleExportFailures(
  LibraryExportReport report, {
  int limit = 5,
}) {
  return report.failedItems.take(limit).toList(growable: false);
}

const Map<String, String> _moveErrorLabels = <String, String>{
  'TARGET_EXISTS': '目标位置已存在同名文件',
  'TARGET_OCCUPIED': '目标文件被其他程序占用',
  'SOURCE_MISSING': '源文件已不在原位置',
  'SOURCE_CHANGED': '源路径已不是普通文件',
  'LIBRARY_CHANGED': '总仓身份已变化，请重新核验',
  'PERMISSION_DENIED': '没有写入权限',
  'CANCELLED': '已取消，未开始移动',
  'IO_ERROR': '读写失败',
};

/// 逐文件移动失败原因；未知码原样回显。
String moveErrorLabel(LibraryMoveItem item) {
  final String code = item.errorCode ?? 'IO_ERROR';
  return _moveErrorLabels[code] ?? code;
}

List<LibraryMoveItem> visibleMoveFailures(
  LibraryMoveReport report, {
  int limit = 5,
}) {
  return report.failedItems.take(limit).toList(growable: false);
}

List<LibraryMoveItem> visibleUnknownMoves(
  LibraryMoveReport report, {
  int limit = 5,
}) {
  return report.unknownItems.take(limit).toList(growable: false);
}
