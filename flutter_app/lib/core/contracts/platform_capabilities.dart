import 'package:flutter/foundation.dart' show TargetPlatform, defaultTargetPlatform;
import 'package:material_ui/material_ui.dart';

enum PlatformOs { windows, macos, linux, unknown }

enum PlatformArch { x86_64, aarch64, unknown }

/// 主修饰键：macOS 为 meta（⌘），其余为 ctrl。
enum PrimaryModifier { ctrl, meta }

/// 兼容视频代理的首选变体。
enum VideoProxyVariant { h264Mp4, vp8Webm }

/// 前端消费的平台能力（与后端 `services/platform.rs` 的 `PlatformCapabilities`
/// DTO 对齐，字段名 camelCase）。
///
/// 业务 UI 只读取本对象字段，禁止散落 `Platform.isWindows/isMacOS/isLinux`
/// 自行探测系统。真实值由 F2 桥接返回并经 [PlatformCapabilities.fromBridgeJson]
/// 解析；[PlatformCapabilities.placeholder] 只是 F3a 接线占位。
@immutable
class PlatformCapabilities {
  const PlatformCapabilities({
    required this.schemaVersion,
    required this.os,
    required this.arch,
    required this.managedOllama,
    required this.preferredVideoProxy,
    required this.nativeWindowControls,
    required this.primaryModifier,
    required this.libraryTransferVersion,
    required this.agentHost,
  });

  final int schemaVersion;
  final PlatformOs os;
  final PlatformArch arch;

  /// 仅 Windows 提供应用管理的 Ollama。
  final bool managedOllama;
  final VideoProxyVariant preferredVideoProxy;

  /// 后端是否提供系统原生窗口控制按钮；三端自绘标题栏为 false。
  final bool nativeWindowControls;

  /// 主修饰键，决定快捷键与界面上的 `⌘` / `Ctrl` 标注。
  final PrimaryModifier primaryModifier;

  /// 首阶段不承诺跨系统素材库搬迁。
  final int? libraryTransferVersion;

  /// 本平台是否提供 Agent Host（当前仅 Windows x64）；缺失按 false 处理。
  final bool agentHost;

  /// 解析 F2 桥接返回的平台能力 JSON；保持与后端 camelCase DTO 对齐。
  factory PlatformCapabilities.fromBridgeJson(Map<String, dynamic> json) {
    return PlatformCapabilities(
      schemaVersion: (json['schemaVersion'] as num?)?.toInt() ?? 1,
      os: switch (json['os']) {
        'windows' => PlatformOs.windows,
        'macos' => PlatformOs.macos,
        'linux' => PlatformOs.linux,
        _ => PlatformOs.unknown,
      },
      arch: switch (json['arch']) {
        'x86_64' => PlatformArch.x86_64,
        'aarch64' => PlatformArch.aarch64,
        _ => PlatformArch.unknown,
      },
      managedOllama: json['managedOllama'] == true,
      preferredVideoProxy: json['preferredVideoProxy'] == 'vp8_webm'
          ? VideoProxyVariant.vp8Webm
          : VideoProxyVariant.h264Mp4,
      nativeWindowControls: json['nativeWindowControls'] == true,
      primaryModifier: json['primaryModifier'] == 'meta'
          ? PrimaryModifier.meta
          : PrimaryModifier.ctrl,
      libraryTransferVersion:
          (json['libraryTransferVersion'] as num?)?.toInt(),
      agentHost: json['agentHost'] == true,
    );
  }

  /// 占位约定：F2 提供真实桥接值之前，按编译目标给出与后端一致的静态占位。
  ///
  /// 仅本工厂读取 [defaultTargetPlatform]；业务代码只消费返回值字段。
  /// 测试可显式传入 `platform` 或覆盖任一能力。
  factory PlatformCapabilities.placeholder({
    TargetPlatform? platform,
    PlatformOs? os,
    PlatformArch? arch,
    bool? managedOllama,
    VideoProxyVariant? preferredVideoProxy,
    bool? nativeWindowControls,
    PrimaryModifier? primaryModifier,
    int? libraryTransferVersion,
    bool? agentHost,
  }) {
    final target = platform ?? defaultTargetPlatform;
    final isWindows = target == TargetPlatform.windows;
    final isMacos = target == TargetPlatform.macOS;
    final isLinux = target == TargetPlatform.linux;
    final resolvedOs = os ??
        (isWindows
            ? PlatformOs.windows
            : isMacos
                ? PlatformOs.macos
                : isLinux
                    ? PlatformOs.linux
                    : PlatformOs.unknown);
    return PlatformCapabilities(
      schemaVersion: 1,
      os: resolvedOs,
      arch: arch ?? PlatformArch.unknown,
      managedOllama: managedOllama ?? isWindows,
      preferredVideoProxy: preferredVideoProxy ??
          (isLinux ? VideoProxyVariant.vp8Webm : VideoProxyVariant.h264Mp4),
      nativeWindowControls: nativeWindowControls ?? false,
      primaryModifier:
          primaryModifier ?? (isMacos ? PrimaryModifier.meta : PrimaryModifier.ctrl),
      libraryTransferVersion: libraryTransferVersion,
      agentHost: agentHost ?? isWindows,
    );
  }

  String get primaryModifierLabel =>
      primaryModifier == PrimaryModifier.meta ? '⌘' : 'Ctrl';

  /// 超级搜索快捷键文案：macOS `⌘+Shift+F`，其余 `Ctrl+Shift+F`。
  String get superSearchShortcutLabel => '$primaryModifierLabel+Shift+F';

  String get videoProxyLabel => preferredVideoProxy == VideoProxyVariant.vp8Webm
      ? 'VP8 / WebM'
      : 'H.264 / MP4';

  String get osLabel => switch (os) {
        PlatformOs.windows => 'Windows',
        PlatformOs.macos => 'macOS',
        PlatformOs.linux => 'Linux',
        PlatformOs.unknown => '未知平台',
      };

  @override
  bool operator ==(Object other) {
    return other is PlatformCapabilities &&
        other.schemaVersion == schemaVersion &&
        other.os == os &&
        other.arch == arch &&
        other.managedOllama == managedOllama &&
        other.preferredVideoProxy == preferredVideoProxy &&
        other.nativeWindowControls == nativeWindowControls &&
        other.primaryModifier == primaryModifier &&
        other.libraryTransferVersion == libraryTransferVersion &&
        other.agentHost == agentHost;
  }

  @override
  int get hashCode => Object.hash(
        schemaVersion,
        os,
        arch,
        managedOllama,
        preferredVideoProxy,
        nativeWindowControls,
        primaryModifier,
        libraryTransferVersion,
        agentHost,
      );
}
