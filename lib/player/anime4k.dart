import 'dart:io';
import 'dart:math' as math;
import 'dart:ui';

import 'package:media_kit/media_kit.dart';

enum Anime4kMode {
  off('关闭', []),
  performance('性能优先', [
    'Clamp_Highlights',
    'Restore_CNN_M',
    'Restore_CNN_S',
    'Upscale_CNN_x2_M',
    'AutoDownscalePre_x2',
    'AutoDownscalePre_x4',
    'Upscale_CNN_x2_S',
  ]),
  quality('质量优先', [
    'Clamp_Highlights',
    'Restore_CNN_VL',
    'Upscale_CNN_x2_VL',
    'AutoDownscalePre_x2',
    'AutoDownscalePre_x4',
    'Upscale_CNN_x2_M',
  ]);

  const Anime4kMode(this.label, this._passes);
  final String label;
  final List<String> _passes;

  /// The original's presets, run on desktop.
  Iterable<String> get assets => _files(_passes);

  /// Shaders for this mode on a phone, for a source [sourceHeight] tall
  /// (0 when unknown).
  ///
  /// Phone GPUs cannot keep up with the desktop presets: the M and VL
  /// networks stall the picture while the audio goes on. Phones run one
  /// lighter restore and one x2 upscale instead, and skip the restore for
  /// 1080p and taller sources, where it runs on every source pixel and a
  /// phone screen shows little of what it adds.
  Iterable<String> mobileAssets(int sourceHeight) {
    final light = this == performance;
    return _files([
      if (this != off) ...[
        'Clamp_Highlights',
        if (sourceHeight < 1080) light ? 'Restore_CNN_S' : 'Restore_CNN_M',
        light ? 'Upscale_CNN_x2_S' : 'Upscale_CNN_x2_M',
      ],
    ]);
  }

  static Iterable<String> _files(List<String> passes) =>
      passes.map((p) => 'assets/shaders/Anime4K_$p.glsl');

  /// Replaces mpv's shader list with this mode's passes.
  ///
  /// Nothing reads the result back: mpv answers property reads only after
  /// its core is free, which can take seconds while the shaders compile, and
  /// the read runs on the UI thread. Missing shader files are the failure
  /// worth catching, so they are checked before mpv is asked.
  ///
  /// [mobile] picks [mobileAssets] for a source [sourceHeight] tall.
  Future<void> applyTo(
    NativePlayer player, {
    bool? mobile,
    int sourceHeight = 0,
    String Function(String) resolveAsset = Media.normalizeURI,
    bool Function(String) exists = _fileExists,
  }) async {
    final files = (mobile ?? (Platform.isAndroid || Platform.isIOS))
        ? mobileAssets(sourceHeight)
        : assets;
    final paths = [for (final asset in files) resolveAsset('asset:///$asset')];
    final missing = paths.where((p) => !exists(p));
    if (missing.isNotEmpty) {
      throw StateError('找不到 Anime4K 着色器：${missing.first}');
    }
    final separator = Platform.isWindows ? ';' : ':';
    final list = paths
        .map((p) => p.replaceAll(separator, '\\$separator'))
        .join(separator);
    await player.command([
      'change-list',
      'glsl-shaders',
      paths.isEmpty ? 'clr' : 'set',
      list,
    ]);
  }
}

bool _fileExists(String path) => File(path).existsSync();

Size? videoDisplaySize(VideoParams params) {
  final width = params.dw ?? 0;
  final height = params.dh ?? 0;
  if (width <= 0 || height <= 0) return null;
  final rotated = params.rotate == 90 || params.rotate == 270;
  return rotated
      ? Size(height.toDouble(), width.toDouble())
      : Size(width.toDouble(), height.toDouble());
}

/// Largest output size, relative to the source, that Anime4K renders at.
const maxAnime4kScale = 2.0;

Size? anime4kOutputSize(Size viewport, double pixelRatio, VideoParams params) {
  final source = videoDisplaySize(params);
  if (source == null || viewport.isEmpty) return null;
  // Past twice the source the presets run a second, four times dearer CNN
  // upscale; that pass saturates the GPU and stalls the whole app.
  final scale = math.min(
    math.min(viewport.width / source.width, viewport.height / source.height) *
        pixelRatio,
    maxAnime4kScale,
  );
  return Size(
    math.max(1, (source.width * scale).round()).toDouble(),
    math.max(1, (source.height * scale).round()).toDouble(),
  );
}
