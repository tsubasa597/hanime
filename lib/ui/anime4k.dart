import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:media_kit/media_kit.dart';
import 'package:media_kit_video/media_kit_video.dart';

import '../player/anime4k.dart';

const _androidOutput = MethodChannel('com.alexmercerind/media_kit_video');

/// The screen in physical pixels.
Size displaySizeOf(BuildContext context) {
  final view = View.of(context);
  final size = view.display.size;
  return size.isEmpty ? view.physicalSize : size;
}

/// Android output surface for the video.
///
/// With Anime4K on it is sized for the whole [display], turned to match
/// the video, rather than for the widget: media_kit rebuilds mpv's renderer
/// on every surface resize, which compiles every shader again and seeks, so
/// rotating or entering fullscreen must not resize it.
Size? androidSurfaceSize(
  Size display,
  VideoParams params, {
  required bool enabled,
}) {
  final source = videoDisplaySize(params);
  if (source == null || !enabled) return source;
  final long = math.max(display.width, display.height);
  final short = math.min(display.width, display.height);
  final screen = source.height > source.width
      ? Size(short, long)
      : Size(long, short);
  return anime4kOutputSize(screen, 1, params) ?? source;
}

/// Resizes the Android output surface through media_kit_video 2.0.1's
/// SurfaceProducer; does nothing when it already has [size].
Future<void> setAndroidSurfaceSize(VideoController controller, Size size) async {
  await controller.platform.future;
  final handle = await controller.player.handle;
  if (controller.rect.value?.size == size) return;
  await _androidOutput.invokeMethod<void>(
    'VideoOutputManager.SetSurfaceSize',
    {
      'handle': handle.toString(),
      'width': size.width.toInt().toString(),
      'height': size.height.toInt().toString(),
    },
  );
}

class Anime4kVideo extends StatefulWidget {
  const Anime4kVideo(
    this.controller, {
    super.key,
    required this.enabled,
    required this.onSizeError,
  });
  final VideoController controller;
  final bool enabled;
  final VoidCallback onSizeError;

  @override
  State<Anime4kVideo> createState() => _Anime4kVideoState();
}

class _Anime4kVideoState extends State<Anime4kVideo> {
  Timer? _resize;
  ({Size? source, Size? target})? _requested;
  Size? _appliedSource;

  void _sizeVideo(
    Size viewport,
    double pixelRatio,
    Size display,
    VideoParams params,
  ) {
    final android = defaultTargetPlatform == TargetPlatform.android;
    final target = !widget.enabled
        ? null
        : android
        ? androidSurfaceSize(display, params, enabled: true)
        : anime4kOutputSize(viewport, pixelRatio, params);
    final source = android || target != null ? videoDisplaySize(params) : null;
    final request = (source: source, target: target);
    if (_requested == request) return;
    _requested = request;
    _resize?.cancel();
    _resize = Timer(const Duration(milliseconds: 80), () async {
      try {
        if (android) {
          // Switching Anime4K resizes the surface itself, before loading
          // the shaders; this follows source changes such as a new quality.
          final size = target ?? source;
          if (size == null || !mounted || request != _requested) return;
          await setAndroidSurfaceSize(widget.controller, size);
          return;
        }
        // media_kit resets its texture to the source size when the track changes.
        if (target == null || source != _appliedSource) {
          await widget.controller.setSize();
        }
        if (!mounted || request != _requested) return;
        if (target != null) {
          await widget.controller.setSize(
            width: target.width.toInt(),
            height: target.height.toInt(),
          );
        }
        if (mounted && request == _requested) _appliedSource = source;
      } catch (_) {
        if (mounted && request == _requested && target != null) {
          widget.onSizeError();
        }
      }
    });
  }

  @override
  void dispose() {
    _resize?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) => StreamBuilder<VideoParams>(
      stream: widget.controller.player.stream.videoParams,
      initialData: widget.controller.player.state.videoParams,
      builder: (context, snapshot) {
        _sizeVideo(
          box.biggest,
          MediaQuery.devicePixelRatioOf(context),
          displaySizeOf(context),
          snapshot.requireData,
        );
        return Video(controller: widget.controller, controls: NoVideoControls);
      },
    ),
  );
}
