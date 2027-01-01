import 'dart:async';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:teacell_ai_media_manager/core/theme/tea_theme.dart';
import 'package:teacell_ai_media_manager/features/library/grid/library_backend.dart';
import 'package:teacell_ai_media_manager/features/library/grid/library_models.dart';

/// 网格缩略图：先用素材自带占位图，再经后端 `get_thumbnail` 替换为高清图；
/// 文件缺失或读取失败时回退到主题色占位图标，不打断网格渲染。
class LibraryThumbnail extends ConsumerStatefulWidget {
  const LibraryThumbnail({super.key, required this.asset, this.hdSize = 512});

  final LibraryAsset asset;
  final int hdSize;

  @override
  ConsumerState<LibraryThumbnail> createState() => _LibraryThumbnailState();
}

class _LibraryThumbnailState extends ConsumerState<LibraryThumbnail> {
  String? _hdPath;
  bool _requested = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      unawaited(_loadHd());
    });
  }

  Future<void> _loadHd() async {
    if (!mounted || _requested) return;
    _requested = true;
    try {
      final String? path = await ref
          .read(libraryBackendProvider)
          .getThumbnail(
            assetId: widget.asset.id,
            kind: 'hd',
            size: widget.hdSize,
          );
      if (!mounted) return;
      if (path != null && path.isNotEmpty) {
        setState(() => _hdPath = path);
      }
    } catch (_) {
      // 缩略图是增强信息：失败时保留占位图/图标，不把网格变成错误页。
    }
  }

  @override
  Widget build(BuildContext context) {
    final TeaThemeExtension tea = context.tea;
    final String placeholder = widget.asset.placeholderPath ?? '';
    final String? imagePath = (_hdPath != null && _hdPath!.isNotEmpty)
        ? _hdPath
        : (placeholder.isNotEmpty ? placeholder : null);
    return ColoredBox(
      color: tea.surface,
      child: imagePath == null
          ? _fallback(tea)
          : Image.file(
              File(imagePath),
              fit: BoxFit.cover,
              width: double.infinity,
              height: double.infinity,
              excludeFromSemantics: true,
              gaplessPlayback: true,
              filterQuality: FilterQuality.low,
              errorBuilder: (
                BuildContext context,
                Object error,
                StackTrace? stackTrace,
              ) => _fallback(tea),
            ),
    );
  }

  Widget _fallback(TeaThemeExtension tea) {
    return Center(
      child: Icon(
        widget.asset.isVideo ? Icons.movie_outlined : Icons.image_outlined,
        size: 22,
        color: tea.textTertiary,
      ),
    );
  }
}
