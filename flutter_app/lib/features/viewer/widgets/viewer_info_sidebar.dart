import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/state/state.dart';
import '../../../core/theme/tea_theme.dart';
import '../../../core/widgets/tea_focus.dart';
import '../viewer_errors.dart';
import '../viewer_gateway.dart';
import '../viewer_models.dart';
import '../viewer_video.dart';
import 'viewer_icon_button.dart';

/// 查看器左属性栏：评级 + 收藏（统一经 ViewerPage 写入）、通用/图片/视频属性、
/// 重新读取媒体属性与可折叠原始 JSON。
///
/// 只做展示与回调；点星与键盘快捷键共用 ViewerPage 的同一写入口。
class ViewerInfoSidebar extends ConsumerStatefulWidget {
  const ViewerInfoSidebar({
    super.key,
    required this.asset,
    required this.onRate,
    required this.onToggleFavorite,
    this.busy = false,
    this.onRefreshed,
  });

  final ViewerAsset asset;
  final ValueChanged<int> onRate;
  final VoidCallback onToggleFavorite;
  final bool busy;
  final ValueChanged<ViewerAsset>? onRefreshed;

  @override
  ConsumerState<ViewerInfoSidebar> createState() => _ViewerInfoSidebarState();
}

enum _InfoTab { general, image, video }

class _ViewerInfoSidebarState extends ConsumerState<ViewerInfoSidebar> {
  late _InfoTab _activeTab = _defaultTab(widget.asset);
  bool _rescanning = false;
  String? _rescanMsg;

  _InfoTab _defaultTab(ViewerAsset asset) =>
      asset.isVideo ? _InfoTab.video : _InfoTab.image;

  @override
  void didUpdateWidget(covariant ViewerInfoSidebar oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.asset.id != widget.asset.id ||
        oldWidget.asset.isVideo != widget.asset.isVideo) {
      setState(() {
        _activeTab = _defaultTab(widget.asset);
        _rescanMsg = null;
      });
    }
  }

  Future<void> _rescan() async {
    if (_rescanning) return;
    setState(() {
      _rescanning = true;
      _rescanMsg = null;
    });
    try {
      final ViewerAsset fresh = await ref
          .read(viewerGatewayProvider)
          .rescanMetadataAndPalette(widget.asset.id);
      if (!mounted) return;
      setState(() {
        _rescanning = false;
        _rescanMsg = '已重新读取媒体属性';
      });
      widget.onRefreshed?.call(fresh);
    } catch (error) {
      if (!mounted) return;
      final TeaAppError err = viewerToTeaAppError(error, 'viewer.rescan');
      setState(() {
        _rescanning = false;
        _rescanMsg = err.message;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final TeaThemeExtension tea = context.tea;
    final ViewerAsset asset = widget.asset;
    final int rating = asset.rating;
    final bool favorited = asset.isFavorite;
    return SingleChildScrollView(
      key: const Key('viewer-sidebar'),
      padding: const EdgeInsets.fromLTRB(12, 12, 12, 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Text(
            '评级',
            style: teaTextStyle(
              context,
              fontSize: 10,
              fontWeight: FontWeight.w500,
              color: tea.textSecondary,
            ),
          ),
          const SizedBox(height: 6),
          Row(
            children: <Widget>[
              Semantics(
                label: '评级',
                container: true,
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: <Widget>[
                    for (int star = 1; star <= 5; star++)
                      ViewerIconButton(
                        key: Key('viewer-star-$star'),
                        label: '设为 $star 星',
                        tooltip: rating == star && rating >= star
                            ? '清除评级（当前 $star 星）'
                            : '设为 $star 星',
                        icon: rating >= star
                            ? Icons.star_rounded
                            : Icons.star_border_rounded,
                        selected: rating >= star,
                        size: 26,
                        iconSize: 18,
                        activeForeground: tea.accent,
                        foreground: tea.textSecondary,
                        onPressed: widget.busy
                            ? null
                            : () => widget.onRate(rating == star ? 0 : star),
                      ),
                  ],
                ),
              ),
              const SizedBox(width: 6),
              ViewerIconButton(
                key: const Key('viewer-favorite'),
                label: favorited ? '取消收藏' : '收藏',
                icon: favorited
                    ? Icons.star_rounded
                    : Icons.star_border_rounded,
                selected: favorited,
                size: 26,
                iconSize: 18,
                activeForeground: tea.accent,
                foreground: tea.textSecondary,
                onPressed: widget.busy ? null : widget.onToggleFavorite,
              ),
            ],
          ),
          const SizedBox(height: 16),
          Text(
            '属性',
            style: teaTextStyle(
              context,
              fontSize: 10,
              fontWeight: FontWeight.w500,
              color: tea.textSecondary,
            ),
          ),
          const SizedBox(height: 6),
          Row(
            children: <Widget>[
              _SidebarTextButton(
                key: const Key('viewer-info-tab-general'),
                label: '通用',
                selected: _activeTab == _InfoTab.general,
                onPressed: () => setState(() => _activeTab = _InfoTab.general),
              ),
              const SizedBox(width: 2),
              _SidebarTextButton(
                key: const Key('viewer-info-tab-image'),
                label: '图片',
                selected: _activeTab == _InfoTab.image,
                onPressed: () => setState(() => _activeTab = _InfoTab.image),
              ),
              const SizedBox(width: 2),
              _SidebarTextButton(
                key: const Key('viewer-info-tab-video'),
                label: '视频',
                selected: _activeTab == _InfoTab.video,
                onPressed: () => setState(() => _activeTab = _InfoTab.video),
              ),
              const Spacer(),
              _SidebarTextButton(
                key: const Key('viewer-info-rescan'),
                label: _rescanning ? '读取中…' : '重新读取',
                tooltip: '重新读取该素材的媒体属性',
                onPressed: _rescanning ? null : _rescan,
              ),
            ],
          ),
          if (_rescanMsg != null)
            Padding(
              padding: const EdgeInsets.only(top: 4),
              child: Text(
                _rescanMsg!,
                key: const Key('viewer-info-rescan-message'),
                style: teaTextStyle(
                  context,
                  fontSize: 11,
                  color: tea.textSecondary,
                ),
              ),
            ),
          const SizedBox(height: 8),
          _buildTabBody(context),
          if (asset.mediaMetadataJson != null &&
              asset.mediaMetadataJson!.trim().isNotEmpty)
            _JsonDisclosure(json: asset.mediaMetadataJson!),
        ],
      ),
    );
  }

  Widget _buildTabBody(BuildContext context) {
    final TeaThemeExtension tea = context.tea;
    final ViewerAsset asset = widget.asset;
    switch (_activeTab) {
      case _InfoTab.general:
        return _fieldsColumn(context, _commonFields(context, asset));
      case _InfoTab.image:
        if (asset.isVideo) {
          return Text(
            '此素材为视频，图片属性不适用。',
            style: teaTextStyle(
              context,
              fontSize: 12,
              color: tea.textSecondary,
            ),
          );
        }
        return _fieldsColumn(context, _imageFields(context, asset));
      case _InfoTab.video:
        if (!asset.isVideo) {
          return Text(
            '此素材为图片，视频属性不适用。',
            style: teaTextStyle(
              context,
              fontSize: 12,
              color: tea.textSecondary,
            ),
          );
        }
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            _fieldsColumn(context, _videoFields(context, asset)),
            if (asset.metadataError != null &&
                asset.metadataError!.trim().isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(top: 6),
                child: Text(
                  '媒体探测失败，某些字段可能缺失。',
                  style: teaTextStyle(
                    context,
                    fontSize: 12,
                    color: tea.danger,
                  ),
                ),
              ),
          ],
        );
    }
  }

  Widget _fieldsColumn(BuildContext context, List<_MetaEntry> entries) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        for (final _MetaEntry entry in entries)
          Padding(
            padding: const EdgeInsets.only(bottom: 6),
            child: _MetaRow(entry: entry),
          ),
      ],
    );
  }

  List<_MetaEntry> _commonFields(BuildContext context, ViewerAsset a) {
    final bool failed = a.metadataError != null && a.metadataError!.isNotEmpty;
    final bool scanned = a.metadataScannedAt != null ||
        (a.metadataVersion ?? 0) > 0;
    return <_MetaEntry>[
      _MetaEntry('文件名', a.fileName, key: const Key('viewer-meta-filename')),
      _MetaEntry('完整路径', a.filePath),
      _MetaEntry('文件大小', _formatFileSize(a.fileSize)),
      _MetaEntry('扩展名', a.fileExt.isEmpty ? '未提供' : a.fileExt),
      _MetaEntry('MIME', a.mimeType.isEmpty ? '未提供' : a.mimeType),
      _MetaEntry('素材类型', a.isVideo ? '视频' : '图片'),
      _MetaEntry(
        '入库时间',
        a.createdAt > 0 ? _formatDate(a.createdAt) : '未提供',
      ),
      _MetaEntry(
        '修改时间',
        a.modifiedAt > 0 ? _formatDate(a.modifiedAt) : '未提供',
      ),
      _MetaEntry(
        '元数据状态',
        failed ? '读取失败' : (scanned ? '已读取' : '未读取'),
      ),
      if (a.hasLocation)
        _MetaEntry(
          '位置',
          '${a.latitude!.toStringAsFixed(6)}, '
              '${a.longitude!.toStringAsFixed(6)}',
          key: const Key('viewer-meta-location'),
        ),
    ];
  }

  List<_MetaEntry> _imageFields(BuildContext context, ViewerAsset a) {
    return <_MetaEntry>[
      _MetaEntry(
        '分辨率',
        a.width != null && a.height != null
            ? '${a.width}×${a.height}'
            : '未提供',
      ),
      _MetaEntry('色彩空间', _orUnset(a.colorSpace)),
      _MetaEntry(
        '拍摄时间',
        (a.takenAt ?? 0) > 0 ? _formatDate(a.takenAt!) : '未提供',
      ),
      _MetaEntry('相机机身', _orUnset(a.camera)),
      _MetaEntry('镜头', _orUnset(a.lens)),
      _MetaEntry('焦距', a.focal != null ? '${a.focal}mm' : '未提供'),
      _MetaEntry('光圈', a.aperture != null ? 'f/${a.aperture}' : '未提供'),
      _MetaEntry('快门', a.shutter != null ? '${a.shutter}s' : '未提供'),
      _MetaEntry('ISO', a.iso != null ? '${a.iso}' : '未提供'),
    ];
  }

  List<_MetaEntry> _videoFields(BuildContext context, ViewerAsset a) {
    return <_MetaEntry>[
      _MetaEntry(
        '分辨率',
        a.width != null && a.height != null
            ? '${a.width}×${a.height}'
            : '未提供',
      ),
      _MetaEntry(
        '时长',
        a.durationMs != null
            ? formatViewerTime(a.durationMs! / 1000)
            : '未读取',
      ),
      _MetaEntry('容器格式', _orUnset(a.containerFormat)),
      _MetaEntry('视频编码', _orUnset(a.videoCodec)),
      _MetaEntry('Profile', _orUnset(a.videoProfile)),
      _MetaEntry(
        '帧率',
        a.frameRate != null ? '${a.frameRate!.toStringAsFixed(2)} fps' : '未提供',
      ),
      _MetaEntry(
        '视频码率',
        a.videoBitRate != null ? _formatBitRate(a.videoBitRate!) : '未提供',
      ),
      _MetaEntry('色彩范围', _orUnset(a.colorRange)),
      _MetaEntry('色彩空间', _orUnset(a.colorSpace)),
      _MetaEntry('传输曲线', _orUnset(a.colorTransfer)),
      _MetaEntry('色彩原色', _orUnset(a.colorPrimaries)),
      _MetaEntry('音频编码', _orUnset(a.audioCodec)),
      _MetaEntry(
        '采样率',
        a.audioSampleRate != null
            ? '${(a.audioSampleRate! / 1000).toStringAsFixed(1)} kHz'
            : '未提供',
      ),
      _MetaEntry('声道数', a.audioChannels != null ? '${a.audioChannels}' : '未提供'),
      _MetaEntry('声道布局', _orUnset(a.audioLayout)),
    ];
  }
}

String _orUnset(String? value) =>
    value == null || value.isEmpty ? '未提供' : value;

String _formatFileSize(int bytes) {
  if (bytes >= 1 << 30) {
    return '${(bytes / (1 << 30)).toStringAsFixed(1)} GB';
  }
  if (bytes >= 1 << 20) {
    return '${(bytes / (1 << 20)).toStringAsFixed(1)} MB';
  }
  if (bytes >= 1024) {
    return '${(bytes / 1024).toStringAsFixed(1)} KB';
  }
  return '$bytes B';
}

String _formatDate(int millis) {
  final DateTime d = DateTime.fromMillisecondsSinceEpoch(millis);
  String two(int v) => v.toString().padLeft(2, '0');
  return '${d.year}-${two(d.month)}-${two(d.day)} ${two(d.hour)}:${two(d.minute)}';
}

String _formatBitRate(int bitsPerSecond) {
  if (bitsPerSecond >= 1000000) {
    return '${(bitsPerSecond / 1000000).toStringAsFixed(2)} Mbps';
  }
  if (bitsPerSecond >= 1000) {
    return '${(bitsPerSecond / 1000).toStringAsFixed(0)} kbps';
  }
  return '$bitsPerSecond bps';
}

class _MetaEntry {
  const _MetaEntry(this.label, this.value, {this.key});

  final String label;
  final String value;
  final Key? key;
}

class _MetaRow extends StatelessWidget {
  const _MetaRow({required this.entry});

  final _MetaEntry entry;

  @override
  Widget build(BuildContext context) {
    final TeaThemeExtension tea = context.tea;
    return Row(
      key: entry.key,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        SizedBox(
          width: 80,
          child: Text(
            entry.label,
            style: teaTextStyle(
              context,
              fontSize: 11,
              color: tea.textSecondary,
            ),
          ),
        ),
        Expanded(
          child: Text(
            entry.value,
            style: teaTextStyle(context, fontSize: 11, color: tea.text),
          ),
        ),
      ],
    );
  }
}

class _SidebarTextButton extends StatelessWidget {
  const _SidebarTextButton({
    super.key,
    required this.label,
    required this.onPressed,
    this.tooltip,
    this.selected = false,
  });

  final String label;
  final VoidCallback? onPressed;
  final String? tooltip;
  final bool selected;

  @override
  Widget build(BuildContext context) {
    final TeaThemeExtension tea = context.tea;
    final bool enabled = onPressed != null;
    final String tip = tooltip ?? label;
    return Semantics(
      label: tip,
      button: true,
      enabled: enabled,
      selected: selected,
      child: Tooltip(
        message: tip,
        excludeFromSemantics: true,
        waitDuration: const Duration(milliseconds: 400),
        child: TeaPressable(
          onActivate: onPressed,
          enabled: enabled,
          builder: (BuildContext context, TeaPressableState state) {
            return Container(
              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 3),
              decoration: BoxDecoration(
                color: selected
                    ? tea.surface
                    : (state.hovered ? tea.surfaceHover : null),
                borderRadius: BorderRadius.circular(tea.radiusControl),
                boxShadow: state.focused ? teaFocusRing(tea) : null,
              ),
              child: Text(
                label,
                style: teaTextStyle(
                  context,
                  fontSize: 11,
                  fontWeight: selected ? FontWeight.w500 : FontWeight.w400,
                  color: !enabled
                      ? tea.textTertiary
                      : (selected ? tea.text : tea.textSecondary),
                ),
              ),
            );
          },
        ),
      ),
    );
  }
}

class _JsonDisclosure extends StatefulWidget {
  const _JsonDisclosure({required this.json});

  final String json;

  @override
  State<_JsonDisclosure> createState() => _JsonDisclosureState();
}

class _JsonDisclosureState extends State<_JsonDisclosure> {
  bool _expanded = false;

  @override
  Widget build(BuildContext context) {
    final TeaThemeExtension tea = context.tea;
    return Padding(
      padding: const EdgeInsets.only(top: 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          TeaPressable(
            onActivate: () => setState(() => _expanded = !_expanded),
            builder: (BuildContext context, TeaPressableState state) {
              return Container(
                padding: const EdgeInsets.symmetric(vertical: 2),
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(tea.radiusControl),
                  boxShadow: state.focused ? teaFocusRing(tea) : null,
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: <Widget>[
                    Icon(
                      _expanded ? Icons.expand_more : Icons.chevron_right,
                      size: 14,
                      color: tea.textSecondary,
                    ),
                    const SizedBox(width: 2),
                    Text(
                      '更多媒体元数据（原始 JSON）',
                      style: teaTextStyle(
                        context,
                        fontSize: 11,
                        color: tea.textSecondary,
                      ),
                    ),
                  ],
                ),
              );
            },
          ),
          if (_expanded)
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: DecoratedBox(
                decoration: BoxDecoration(
                  color: tea.surface,
                  borderRadius: BorderRadius.circular(tea.radiusControl),
                ),
                child: Padding(
                  padding: const EdgeInsets.all(8),
                  child: SelectableText(
                    widget.json,
                    style: teaTextStyle(
                      context,
                      fontSize: 10,
                      color: tea.textSecondary,
                      height: 1.4,
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}
