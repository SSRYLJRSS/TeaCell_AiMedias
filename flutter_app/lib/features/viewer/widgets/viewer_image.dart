import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

/// 图片渲染钩子：生产环境用 `Image.file` 读本地高清图；测试覆盖
/// [viewerImageBuilderProvider] 以确定性模拟成功/失败，不依赖真实解码器。
typedef ViewerImageWidgetBuilder =
    Widget Function({
      required BuildContext context,
      required String path,
      required String semanticLabel,
      required BoxFit fit,
      required VoidCallback onError,
    });

Widget defaultViewerFileImage({
  required BuildContext context,
  required String path,
  required String semanticLabel,
  required BoxFit fit,
  required VoidCallback onError,
}) {
  return Semantics(
    image: true,
    label: semanticLabel,
    child: _FileImageWithError(path: path, fit: fit, onError: onError),
  );
}

class _FileImageWithError extends StatefulWidget {
  const _FileImageWithError({
    required this.path,
    required this.fit,
    required this.onError,
  });

  final String path;
  final BoxFit fit;
  final VoidCallback onError;

  @override
  State<_FileImageWithError> createState() => _FileImageWithErrorState();
}

class _FileImageWithErrorState extends State<_FileImageWithError> {
  String? _reportedPath;

  @override
  void didUpdateWidget(covariant _FileImageWithError oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.path != widget.path) {
      _reportedPath = null;
    }
  }

  @override
  Widget build(BuildContext context) {
    final String path = widget.path;
    return Image.file(
      File(path),
      key: const Key('viewer-image'),
      fit: widget.fit,
      filterQuality: FilterQuality.medium,
      gaplessPlayback: true,
      errorBuilder: (BuildContext context, Object error, StackTrace? stack) {
        if (_reportedPath != path) {
          _reportedPath = path;
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (mounted && _reportedPath == path && widget.path == path) {
              widget.onError();
            }
          });
        }
        return const SizedBox.shrink();
      },
    );
  }
}

/// 测试可覆盖的图片构建器。
final Provider<ViewerImageWidgetBuilder> viewerImageBuilderProvider =
    Provider<ViewerImageWidgetBuilder>(
      (Ref ref) => defaultViewerFileImage,
    );
