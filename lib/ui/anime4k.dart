import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:media_kit/media_kit.dart';
import 'package:media_kit_video/media_kit_video.dart';

import '../player/anime4k.dart';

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
  static const _androidOutput = MethodChannel(
    'com.alexmercerind/media_kit_video',
  );
  Timer? _resize;
  ({Size? source, Size? target})? _requested;
  Size? _appliedSource;

  void _sizeVideo(Size viewport, double pixelRatio, VideoParams params) {
    final android = defaultTargetPlatform == TargetPlatform.android;
    final target = widget.enabled
        ? anime4kOutputSize(viewport, pixelRatio, params)
        : null;
    final source = android || target != null ? videoDisplaySize(params) : null;
    final request = (source: source, target: target);
    if (_requested == request) return;
    _requested = request;
    _resize?.cancel();
    _resize = Timer(const Duration(milliseconds: 80), () async {
      try {
        if (android) {
          // media_kit_video 2.0.1 exposes Android resizing through SurfaceProducer.
          final size = target ?? source;
          if (size == null) return;
          final controller = widget.controller;
          await controller.platform.future;
          final handle = await controller.player.handle;
          if (!mounted ||
              request != _requested ||
              controller.rect.value?.size == size) {
            return;
          }
          await _androidOutput.invokeMethod<void>(
            'VideoOutputManager.SetSurfaceSize',
            {
              'handle': handle.toString(),
              'width': size.width.toInt().toString(),
              'height': size.height.toInt().toString(),
            },
          );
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
          snapshot.requireData,
        );
        return Video(controller: widget.controller, controls: NoVideoControls);
      },
    ),
  );
}
