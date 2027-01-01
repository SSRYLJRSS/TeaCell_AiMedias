import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:media_kit/media_kit.dart';
import 'package:media_kit_video/media_kit_video.dart';

/// 播放时间格式化：`0:00`，超过 1 小时显示 `h:mm:ss`。
String formatViewerTime(double seconds) {
  final double safe = seconds.isFinite && seconds > 0 ? seconds : 0;
  final int total = safe.floor();
  final int h = total ~/ 3600;
  final int m = (total % 3600) ~/ 60;
  final int s = total % 60;
  String two(int v) => v.toString().padLeft(2, '0');
  if (h > 0) return '$h:${two(m)}:${two(s)}';
  return '$m:${two(s)}';
}

/// 与具体播放后端解耦的播放状态快照。
@immutable
class ViewerVideoPlaybackState {
  const ViewerVideoPlaybackState({
    this.initialized = false,
    this.playing = false,
    this.buffering = false,
    this.position = Duration.zero,
    this.duration = Duration.zero,
    this.volume = 1,
    this.muted = true,
    this.rate = 1,
    this.error,
  });

  final bool initialized;
  final bool playing;
  final bool buffering;
  final Duration position;
  final Duration duration;
  final double volume;
  final bool muted;
  final double rate;
  final String? error;

  bool get durationKnown => duration > Duration.zero;

  ViewerVideoPlaybackState copyWith({
    bool? initialized,
    bool? playing,
    bool? buffering,
    Duration? position,
    Duration? duration,
    double? volume,
    bool? muted,
    double? rate,
    String? error,
    bool clearError = false,
  }) {
    return ViewerVideoPlaybackState(
      initialized: initialized ?? this.initialized,
      playing: playing ?? this.playing,
      buffering: buffering ?? this.buffering,
      position: position ?? this.position,
      duration: duration ?? this.duration,
      volume: volume ?? this.volume,
      muted: muted ?? this.muted,
      rate: rate ?? this.rate,
      error: clearError ? null : (error ?? this.error),
    );
  }
}

/// 视频播放引擎抽象：生产实现是 media_kit，测试注入假引擎，
/// 让 widget 测试不加载原生 libmpv 库。
abstract interface class ViewerVideoEngine {
  ViewerVideoPlaybackState get state;

  /// 引擎状态变化（播放/暂停/进度/错误…）。
  Listenable get changes;

  Widget buildSurface(
    BuildContext context, {
    required Color fill,
    required BoxFit fit,
  });

  Future<void> open(String path, {bool play = true});
  Future<void> stop();
  Future<void> play();
  Future<void> pause();
  Future<void> seek(Duration position);
  Future<void> setRate(double rate);
  Future<void> setMuted(bool muted);
  Future<void> setVolume(double volume);
  Future<void> dispose();
}

/// 生产引擎：media_kit + media_kit_video。
///
/// 平台差异（libmpv / 解码器 / 纹理后端）全部由 media_kit 在库内部分派，
/// 业务代码不探测操作系统，也不做 `Platform.is*` 判断。
class MediaKitViewerVideoEngine implements ViewerVideoEngine {
  MediaKitViewerVideoEngine() {
    try {
      MediaKit.ensureInitialized();
      final Player player = Player();
      _player = player;
      _controller = VideoController(player);
      _bindStreams(player);
    } catch (error) {
      _initError = '播放器初始化失败：$error';
    }
  }

  final ValueNotifier<ViewerVideoPlaybackState> _state =
      ValueNotifier<ViewerVideoPlaybackState>(
        const ViewerVideoPlaybackState(),
      );
  final List<StreamSubscription<Object?>> _subscriptions =
      <StreamSubscription<Object?>>[];
  Player? _player;
  VideoController? _controller;
  String? _initError;
  bool _muted = true;
  double _volume = 1;
  double _rate = 1;

  @override
  ViewerVideoPlaybackState get state => _state.value;

  @override
  Listenable get changes => _state;

  void _set(ViewerVideoPlaybackState next) {
    _state.value = next;
  }

  void _bindStreams(Player player) {
    _subscriptions.add(
      player.stream.playing.listen((bool value) {
        _set(state.copyWith(playing: value, buffering: false));
      }),
    );
    _subscriptions.add(
      player.stream.position.listen((Duration value) {
        _set(state.copyWith(position: value));
      }),
    );
    _subscriptions.add(
      player.stream.duration.listen((Duration value) {
        _set(
          state.copyWith(
            duration: value,
            initialized: value > Duration.zero || state.initialized,
          ),
        );
      }),
    );
    _subscriptions.add(
      player.stream.buffering.listen((bool value) {
        _set(state.copyWith(buffering: value));
      }),
    );
    _subscriptions.add(
      player.stream.volume.listen((double value) {
        if (!_muted) {
          _set(state.copyWith(volume: (value / 100).clamp(0, 1).toDouble()));
        }
      }),
    );
    _subscriptions.add(
      player.stream.rate.listen((double value) {
        _set(state.copyWith(rate: value <= 0 ? _rate : value));
      }),
    );
    _subscriptions.add(
      player.stream.completed.listen((bool value) {
        if (value) _set(state.copyWith(playing: false));
      }),
    );
    _subscriptions.add(
      player.stream.error.listen((String value) {
        _set(
          state.copyWith(
            error: value.isEmpty ? '播放失败' : value,
            playing: false,
          ),
        );
      }),
    );
  }

  @override
  Widget buildSurface(
    BuildContext context, {
    required Color fill,
    required BoxFit fit,
  }) {
    final VideoController? controller = _controller;
    if (controller == null) {
      return ColoredBox(color: fill, child: const SizedBox.expand());
    }
    return Video(
      controller: controller,
      controls: null,
      fit: fit,
      fill: fill,
    );
  }

  @override
  Future<void> open(String path, {bool play = true}) async {
    final Player? player = _player;
    if (player == null) {
      _set(state.copyWith(error: _initError ?? '播放器初始化失败'));
      return;
    }
    _muted = true;
    _volume = 1;
    _rate = 1;
    _set(const ViewerVideoPlaybackState());
    try {
      await player.setVolume(0);
      await player.setRate(1);
      await player.open(Media(path), play: play);
      if (!play) await player.pause();
    } catch (error) {
      _set(state.copyWith(error: '$error'));
    }
  }

  @override
  Future<void> stop() async {
    await _player?.stop();
  }

  @override
  Future<void> play() async {
    await _player?.play();
  }

  @override
  Future<void> pause() async {
    await _player?.pause();
  }

  @override
  Future<void> seek(Duration position) async {
    final Player? player = _player;
    if (player == null) return;
    Duration target = position;
    if (target < Duration.zero) target = Duration.zero;
    if (state.durationKnown && target > state.duration) {
      target = state.duration;
    }
    await player.seek(target);
    _set(state.copyWith(position: target));
  }

  @override
  Future<void> setRate(double rate) async {
    final double safe = rate <= 0 ? 1 : rate;
    _rate = safe;
    await _player?.setRate(safe);
    _set(state.copyWith(rate: safe));
  }

  @override
  Future<void> setMuted(bool muted) async {
    _muted = muted;
    await _player?.setVolume(muted ? 0 : _volume * 100);
    _set(state.copyWith(muted: muted));
  }

  @override
  Future<void> setVolume(double volume) async {
    final double safe = volume.isFinite
        ? volume.clamp(0, 1).toDouble()
        : 0;
    _volume = safe;
    if (safe > 0 && _muted) _muted = false;
    await _player?.setVolume(safe * 100);
    _set(state.copyWith(volume: safe, muted: _muted));
  }

  @override
  Future<void> dispose() async {
    for (final StreamSubscription<Object?> subscription in _subscriptions) {
      await subscription.cancel();
    }
    _subscriptions.clear();
    await _player?.dispose();
    _player = null;
    _controller = null;
    _state.dispose();
  }
}

/// 播放引擎工厂：每个视频播放器实例按需创建/销毁一个引擎。
final Provider<ViewerVideoEngine Function()> viewerVideoEngineFactoryProvider =
    Provider<ViewerVideoEngine Function()>(
      (Ref ref) => MediaKitViewerVideoEngine.new,
    );
