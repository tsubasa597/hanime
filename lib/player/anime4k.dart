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

  Iterable<String> get assets =>
      _passes.map((p) => 'assets/shaders/Anime4K_$p.glsl');

  Future<void> applyTo(
    NativePlayer player, {
    String Function(String) resolveAsset = Media.normalizeURI,
  }) async {
    final paths = [for (final asset in assets) resolveAsset('asset:///$asset')];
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
    // media_kit's command() logs mpv errors without throwing.
    final active = await player.getProperty('glsl-shaders');
    if (active != paths.join(',') &&
        active != list &&
        active != paths.join(separator)) {
      throw StateError('mpv 未能应用 Anime4K 着色器。');
    }
  }
}

Size? videoDisplaySize(VideoParams params) {
  final width = params.dw ?? 0;
  final height = params.dh ?? 0;
  if (width <= 0 || height <= 0) return null;
  final rotated = params.rotate == 90 || params.rotate == 270;
  return rotated
      ? Size(height.toDouble(), width.toDouble())
      : Size(width.toDouble(), height.toDouble());
}

Size? anime4kOutputSize(Size viewport, double pixelRatio, VideoParams params) {
  final source = videoDisplaySize(params);
  if (source == null || viewport.isEmpty) return null;
  final scale =
      math.min(viewport.width / source.width, viewport.height / source.height) *
      pixelRatio;
  return Size(
    math.max(1, (source.width * scale).round()).toDouble(),
    math.max(1, (source.height * scale).round()).toDouble(),
  );
}
