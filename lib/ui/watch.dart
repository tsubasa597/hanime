import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:media_kit/media_kit.dart';
import 'package:media_kit_video/media_kit_video.dart';

import '../data/catalog.dart';
import '../data/session.dart';
import '../player/anime4k.dart';
import 'anime4k.dart';
import 'library_pages.dart';
import 'search.dart';
import 'widgets.dart';

Future<void> openWatch(
  BuildContext context,
  LibraryState library,
  String id, {
  bool replace = false,
}) {
  final route = MaterialPageRoute<void>(builder: (_) => WatchPage(library, id));
  return replace
      ? Navigator.pushReplacement(context, route)
      : Navigator.push(context, route);
}

class WatchPage extends StatefulWidget {
  const WatchPage(this.library, this.id, {super.key});
  final LibraryState library;
  final String id;
  @override
  State<WatchPage> createState() => _WatchPageState();
}

class _WatchPageState extends State<WatchPage> {
  late var detail = widget.library.api.video(widget.id);
  void _reload() =>
      setState(() => detail = widget.library.api.video(widget.id));
  @override
  Widget build(BuildContext context) => Scaffold(
    body: SafeArea(
      child: FutureBuilder(
        future: detail,
        builder: (_, snap) {
          if (snap.connectionState == ConnectionState.done && snap.hasData) {
            return _WatchBody(
              widget.library,
              snap.requireData,
              onReload: _reload,
            );
          }
          return Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const BackButton(),
              Expanded(
                child:
                    snap.connectionState == ConnectionState.done &&
                        snap.hasError
                    ? MessageView(errorMessage(snap.error!), onRetry: _reload)
                    : const Center(child: CircularProgressIndicator()),
              ),
            ],
          );
        },
      ),
    ),
  );
}

class _WatchBody extends StatefulWidget {
  const _WatchBody(this.library, this.detail, {required this.onReload});
  final LibraryState library;
  final VideoDetail detail;
  final VoidCallback onReload;
  @override
  State<_WatchBody> createState() => _WatchBodyState();
}

class _WatchBodyState extends State<_WatchBody> {
  late final api = widget.library.api;
  Player? player;
  VideoController? controller;
  final subscriptions = <StreamSubscription<dynamic>>[];
  late bool classic = widget.library.classic;
  bool collapsed = false, fullscreen = false, opening = false;
  bool started = false;
  String? playbackError;
  int quality = 0;
  Anime4kMode anime4k = Anime4kMode.off;
  bool changingAnime4k = false;
  Duration saved = Duration.zero;
  bool configured = false;
  VideoDetail get detail => widget.detail;
  @override
  void initState() {
    super.initState();
    if (detail.sources.isNotEmpty) _initialize();
  }

  void _initialize() {
    try {
      MediaKit.ensureInitialized();
      final engine = Player();
      player = engine;
      final hwdec = widget.library.hwdec;
      controller = VideoController(
        engine,
        configuration: VideoControllerConfiguration(
          enableHardwareAcceleration: hwdec != 'no',
          hwdec: hwdec == 'auto-copy' ? 'auto-copy' : null,
        ),
      );
      subscriptions.add(
        engine.stream.error.listen((error) {
          if (error.isNotEmpty && mounted) {
            setState(() => playbackError = '视频加载失败，请重试或切换清晰度。');
          }
        }),
      );
      subscriptions.add(
        engine.stream.position.listen((value) {
          if (opening || value <= Duration.zero) return;
          if (!started || (saved - value).abs().inSeconds >= 10) {
            started = true;
            saved = value;
            widget.library.rememberVideo(api, detail.item, value);
          }
        }),
      );
      saved =
          widget.library.history
              .where((e) => e.video.id == detail.item.id)
              .firstOrNull
              ?.position ??
          Duration.zero;
      _open(widget.library.qualityIndex(detail.sources), start: saved);
    } catch (_) {
      playbackError = '无法初始化播放器，请检查本机的 media_kit 播放库。';
    }
  }

  Future<void> _open(int index, {Duration? start}) async {
    final engine = player;
    if (engine == null || opening) return;
    final position = start ?? engine.state.position;
    final play = start != null || engine.state.playing || playbackError != null;
    setState(() {
      opening = true;
      quality = index;
      playbackError = null;
    });
    try {
      await controller!.platform.future;
      if (!mounted) return;
      if (!configured) await _configure(engine);
      if (!mounted) return;
      await engine.open(
        Media(
          detail.sources[index].url,
          start: position,
          httpHeaders: {
            'Referer': Uri.https(api.host, '/watch', {
              'v': detail.item.id,
            }).toString(),
          },
        ),
        play: play,
      );
    } catch (_) {
      if (mounted) setState(() => playbackError = '无法打开此视频源。');
    } finally {
      if (mounted) setState(() => opening = false);
    }
  }

  /// Applies the mpv options from settings once, before the first open.
  Future<void> _configure(Player engine) async {
    configured = true;
    final native = engine.platform;
    if (native is NativePlayer) {
      for (final e in widget.library.mpvProperties.entries) {
        try {
          await native.setProperty(e.key, e.value);
        } catch (_) {
          // An unknown custom property must not block playback.
        }
      }
    }
    await engine.setRate(widget.library.playerSpeed);
  }

  Future<void> _setAnime4k(Anime4kMode mode) async {
    final native = player?.platform;
    if (changingAnime4k || mode == anime4k || native is! NativePlayer) return;
    setState(() => changingAnime4k = true);
    try {
      await mode.applyTo(native);
      if (mounted) setState(() => anime4k = mode);
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('无法切换 Anime4K，请检查播放器着色器和图形驱动。')),
        );
      }
    } finally {
      if (mounted) setState(() => changingAnime4k = false);
    }
  }

  void _anime4kSizeError() {
    if (anime4k == Anime4kMode.off) return;
    _setAnime4k(Anime4kMode.off);
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('无法调整 Anime4K 输出尺寸，已请求恢复原始画面。')),
    );
  }

  void _toggleFull() {
    setState(() => fullscreen = !fullscreen);
    if (fullscreen) {
      defaultEnterNativeFullscreen();
    } else {
      defaultExitNativeFullscreen();
    }
  }

  void _back() {
    if (fullscreen) {
      _toggleFull();
    } else {
      Navigator.maybePop(context);
    }
  }

  void _next(VideoItem video) {
    if (video.id == detail.item.id) return;
    player?.pause();
    openWatch(context, widget.library, video.id, replace: true);
  }

  @override
  void dispose() {
    for (final sub in subscriptions) {
      sub.cancel();
    }
    final state = player?.state;
    if (started && state != null) {
      widget.library.rememberVideo(
        api,
        detail.item,
        state.completed ? Duration.zero : (opening ? saved : state.position),
      );
    }
    player?.dispose();
    if (fullscreen) defaultExitNativeFullscreen();
    super.dispose();
  }

  Widget _picture() => _PlayerPane(
    title: detail.item.title,
    poster: detail.item.cover,
    controller: controller,
    sources: detail.sources,
    index: quality,
    onQuality: opening ? null : _open,
    anime4k: anime4k,
    onAnime4k: changingAnime4k || opening ? null : _setAnime4k,
    onSizeError: _anime4kSizeError,
    error: playbackError,
    fullscreen: fullscreen,
    onFullscreen: _toggleFull,
    onBack: _back,
    onRetry: widget.onReload,
    longPressRate: widget.library.longPressRate,
    slideDivisor: widget.library.slideDivisor,
    bottomProgress: widget.library.bottomProgress,
  );

  @override
  Widget build(BuildContext context) => DefaultTabController(
    length: 2,
    child: LayoutBuilder(
      builder: (_, box) {
        final wide = box.maxWidth >= 840 && box.maxWidth > box.maxHeight;
        if (fullscreen) return _picture();
        final showRelated = wide && classic && detail.related.isNotEmpty;
        final info = _DetailTabs(
          detail: detail,
          api: api,
          showRelated: !showRelated,
          onVideo: _next,
          onSearch: (text) {
            player?.pause();
            openSearch(context, widget.library, text: text);
          },
          onLayout: wide
              ? () {
                  setState(() {
                    classic = !classic;
                    collapsed = false;
                  });
                  widget.library.setClassic(classic);
                }
              : null,
        );
        if (wide && !classic) {
          return Row(
            children: [
              Expanded(flex: 62, child: _picture()),
              Expanded(flex: 38, child: info),
            ],
          );
        }
        final mainWidth = showRelated && !collapsed
            ? box.maxWidth * .62
            : box.maxWidth;
        final main = SizedBox(
          width: mainWidth,
          child: Column(
            children: [
              SizedBox(
                height: math.min(mainWidth * 9 / 16, box.maxHeight * .62),
                child: _picture(),
              ),
              Expanded(child: info),
            ],
          ),
        );
        if (!showRelated) return main;
        return Row(
          children: [
            if (collapsed) Expanded(child: main) else main,
            SizedBox(
              width: 24,
              child: Center(
                child: IconButton(
                  padding: EdgeInsets.zero,
                  tooltip: collapsed ? '展开相关影片' : '收起相关影片',
                  onPressed: () => setState(() => collapsed = !collapsed),
                  icon: Icon(
                    collapsed ? Icons.chevron_left : Icons.chevron_right,
                    size: 18,
                  ),
                ),
              ),
            ),
            if (!collapsed)
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Padding(
                      padding: const EdgeInsets.fromLTRB(8, 10, 8, 4),
                      child: Text(
                        '相关影片',
                        style: Theme.of(context).textTheme.titleLarge,
                      ),
                    ),
                    Expanded(
                      child: VideoGrid(
                        detail.related,
                        onOpen: _next,
                        columns: detail.related.first.portrait ? 3 : 2,
                      ),
                    ),
                  ],
                ),
              ),
          ],
        );
      },
    ),
  );
}

class _PlayerPane extends StatefulWidget {
  const _PlayerPane({
    required this.title,
    required this.poster,
    this.controller,
    required this.sources,
    required this.index,
    this.onQuality,
    required this.anime4k,
    this.onAnime4k,
    required this.onSizeError,
    this.error,
    required this.fullscreen,
    required this.onFullscreen,
    required this.onBack,
    required this.onRetry,
    this.longPressRate = 2.5,
    this.slideDivisor = 5,
    this.bottomProgress = true,
  });
  final String title, poster;
  final double longPressRate, slideDivisor;
  final bool bottomProgress;
  final VideoController? controller;
  final List<Source> sources;
  final int index;
  final ValueChanged<int>? onQuality;
  final Anime4kMode anime4k;
  final ValueChanged<Anime4kMode>? onAnime4k;
  final VoidCallback onSizeError;
  final String? error;
  final bool fullscreen;
  final VoidCallback onFullscreen, onBack, onRetry;
  @override
  State<_PlayerPane> createState() => _PlayerPaneState();
}

class _PlayerPaneState extends State<_PlayerPane> {
  bool visible = true;
  Timer? timer;
  double? drag;

  /// Text shown in the middle of the picture during a gesture.
  String? hint;
  double? boostFrom, swipeFrom, volumeFrom;
  double swipeDistance = 0;
  Duration? swipeTarget;
  Player? get engine => widget.controller?.player;
  @override
  void initState() {
    super.initState();
    if (engine != null) _reveal();
  }

  void _reveal() {
    timer?.cancel();
    if (!visible) setState(() => visible = true);
    timer = Timer(const Duration(seconds: 3), () {
      if (mounted && engine?.state.playing == true && drag == null) {
        setState(() => visible = false);
      }
    });
  }

  String _time(Duration d) =>
      '${d.inMinutes}:${(d.inSeconds % 60).toString().padLeft(2, '0')}';
  void _seek(int seconds) {
    final p = engine;
    if (p == null) return;
    p.seek(
      Duration(
        seconds: (p.state.position.inSeconds + seconds).clamp(
          0,
          p.state.duration.inSeconds,
        ),
      ),
    );
    _reveal();
  }

  void _boost(bool on) {
    final p = engine;
    if (p == null || widget.sources.isEmpty) return;
    if (on && boostFrom == null) {
      boostFrom = p.state.rate;
      p.setRate(boostFrom! * widget.longPressRate);
      HapticFeedback.mediumImpact();
      setState(() => hint = '${_rate(boostFrom! * widget.longPressRate)}× 快进中');
    } else if (!on && boostFrom != null) {
      p.setRate(boostFrom!);
      setState(() {
        boostFrom = null;
        hint = null;
      });
    }
  }

  String _rate(double v) =>
      v == v.roundToDouble() ? v.toStringAsFixed(1) : '$v';

  void _swipeStart() {
    final p = engine;
    if (p == null || p.state.duration <= Duration.zero) return;
    swipeFrom = p.state.position.inMilliseconds.toDouble();
    swipeDistance = 0;
  }

  void _swipeUpdate(double dx) {
    final p = engine, from = swipeFrom;
    final width = context.size?.width ?? 0;
    if (p == null || from == null || width <= 0) return;
    swipeDistance += dx;
    final total = p.state.duration.inMilliseconds;
    final target =
        (from + swipeDistance * total / (width * widget.slideDivisor))
            .clamp(0, total)
            .round();
    final delta = ((target - from) / 1000).round();
    setState(() {
      swipeTarget = Duration(milliseconds: target);
      hint =
          '${_time(swipeTarget!)} / ${_time(p.state.duration)}'
          '\n${delta >= 0 ? '+' : ''}$delta 秒';
    });
  }

  void _swipeEnd() {
    final target = swipeTarget;
    if (target != null) engine?.seek(target);
    setState(() {
      swipeFrom = null;
      swipeTarget = null;
      hint = null;
    });
    _reveal();
  }

  void _volumeStart() => volumeFrom = engine?.state.volume;

  void _volumeUpdate(double dy) {
    final p = engine, from = volumeFrom;
    final height = context.size?.height ?? 0;
    if (p == null || from == null || height <= 0) return;
    final next = (from - dy / height * 100).clamp(0.0, 100.0);
    volumeFrom = next;
    p.setVolume(next);
    setState(() => hint = '音量 ${next.round()}%');
  }

  void _volumeEnd() => setState(() {
    volumeFrom = null;
    hint = null;
  });

  @override
  void dispose() {
    timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final p = engine;
    final controller = widget.controller;
    final playable = p != null && widget.sources.isNotEmpty;
    return CallbackShortcuts(
      bindings: {
        const SingleActivator(LogicalKeyboardKey.space): () {
          p?.playOrPause();
          _reveal();
        },
        const SingleActivator(LogicalKeyboardKey.arrowLeft): () => _seek(-5),
        const SingleActivator(LogicalKeyboardKey.arrowRight): () => _seek(5),
        const SingleActivator(LogicalKeyboardKey.keyF): widget.onFullscreen,
        const SingleActivator(LogicalKeyboardKey.escape): widget.onBack,
      },
      child: Focus(
        autofocus: true,
        child: MouseRegion(
          onHover: (_) => _reveal(),
          child: ColoredBox(
            color: Colors.black,
            child: StreamBuilder<bool>(
              stream: p?.stream.playing,
              initialData: p?.state.playing ?? false,
              builder: (_, playing) {
                final show =
                    visible || playing.data != true || widget.error != null;
                return Stack(
                  fit: StackFit.expand,
                  children: [
                    if (controller != null)
                      Anime4kVideo(
                        controller,
                        key: ObjectKey(controller),
                        enabled: widget.anime4k != Anime4kMode.off,
                        onSizeError: widget.onSizeError,
                      ),
                    if (widget.poster.isNotEmpty &&
                        widget.sources.isNotEmpty &&
                        p != null)
                      StreamBuilder<int?>(
                        stream: p.stream.width,
                        initialData: p.state.width,
                        builder: (_, width) => (width.data ?? 0) > 0
                            ? const SizedBox.shrink()
                            : Image.network(
                                widget.poster,
                                fit: BoxFit.contain,
                                excludeFromSemantics: true,
                                errorBuilder: (_, _, _) =>
                                    const SizedBox.shrink(),
                              ),
                      ),
                    GestureDetector(
                      behavior: HitTestBehavior.opaque,
                      onTap: _reveal,
                      onDoubleTap: widget.onFullscreen,
                      onLongPressStart: playable ? (_) => _boost(true) : null,
                      onLongPressEnd: playable ? (_) => _boost(false) : null,
                      onLongPressCancel: playable ? () => _boost(false) : null,
                      onHorizontalDragStart: playable
                          ? (_) => _swipeStart()
                          : null,
                      onHorizontalDragUpdate: playable
                          ? (d) => _swipeUpdate(d.delta.dx)
                          : null,
                      onHorizontalDragEnd: playable ? (_) => _swipeEnd() : null,
                      onHorizontalDragCancel: playable ? _swipeEnd : null,
                      onVerticalDragStart: playable
                          ? (_) => _volumeStart()
                          : null,
                      onVerticalDragUpdate: playable
                          ? (d) => _volumeUpdate(d.delta.dy)
                          : null,
                      onVerticalDragEnd: playable ? (_) => _volumeEnd() : null,
                      onVerticalDragCancel: playable ? _volumeEnd : null,
                    ),
                    if (hint != null)
                      Align(
                        alignment: const Alignment(0, -.45),
                        child: IgnorePointer(
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 14,
                              vertical: 8,
                            ),
                            decoration: BoxDecoration(
                              color: Colors.black.withValues(alpha: .7),
                              borderRadius: BorderRadius.circular(12),
                            ),
                            child: Text(
                              hint!,
                              textAlign: TextAlign.center,
                              style: const TextStyle(color: Colors.white),
                            ),
                          ),
                        ),
                      ),
                    if (!show && widget.bottomProgress && playable)
                      Align(
                        alignment: Alignment.bottomCenter,
                        child: IgnorePointer(
                          child: StreamBuilder<Duration>(
                            stream: p.stream.position,
                            initialData: p.state.position,
                            builder: (_, position) {
                              final total = p.state.duration.inMilliseconds;
                              return LinearProgressIndicator(
                                minHeight: 2,
                                backgroundColor: Colors.white24,
                                value: total <= 0
                                    ? 0
                                    : ((position.data?.inMilliseconds ?? 0) /
                                              total)
                                          .clamp(0.0, 1.0),
                              );
                            },
                          ),
                        ),
                      ),
                    if (widget.error != null || widget.sources.isEmpty)
                      Center(
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(
                              widget.error ?? '此视频暂无可播放源',
                              style: const TextStyle(color: Colors.white),
                            ),
                            if (widget.error != null)
                              TextButton(
                                onPressed: widget.onRetry,
                                child: const Text('重试'),
                              ),
                          ],
                        ),
                      )
                    else if (show)
                      Center(
                        child: IconButton.filledTonal(
                          iconSize: 32,
                          tooltip: playing.data == true ? '暂停' : '播放',
                          icon: Icon(
                            playing.data == true
                                ? Icons.pause
                                : Icons.play_arrow,
                          ),
                          onPressed: () {
                            p?.playOrPause();
                            _reveal();
                          },
                        ),
                      ),
                    if (show)
                      Align(
                        alignment: Alignment.topCenter,
                        child: Container(
                          decoration: const BoxDecoration(
                            gradient: LinearGradient(
                              begin: Alignment.topCenter,
                              end: Alignment.bottomCenter,
                              colors: [Colors.black87, Colors.transparent],
                            ),
                          ),
                          child: Row(
                            children: [
                              BackButton(
                                color: Colors.white,
                                onPressed: widget.onBack,
                              ),
                              IconButton(
                                tooltip: '返回首页',
                                color: Colors.white,
                                icon: const Icon(Icons.home_outlined),
                                onPressed: () => Navigator.popUntil(
                                  context,
                                  (route) => route.isFirst,
                                ),
                              ),
                              Expanded(
                                child: Text(
                                  widget.title,
                                  style: const TextStyle(color: Colors.white),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ),
                              if (p?.platform is NativePlayer &&
                                  widget.sources.isNotEmpty)
                                Anime4kMenu(
                                  mode: widget.anime4k,
                                  onSelected: widget.onAnime4k,
                                ),
                              const SizedBox(width: 12),
                            ],
                          ),
                        ),
                      ),
                    if (show && p != null && widget.sources.isNotEmpty)
                      Align(
                        alignment: Alignment.bottomCenter,
                        child: Container(
                          margin: const EdgeInsets.all(10),
                          padding: const EdgeInsets.symmetric(horizontal: 10),
                          decoration: BoxDecoration(
                            color: Colors.black.withValues(alpha: .72),
                            borderRadius: BorderRadius.circular(16),
                          ),
                          child: StreamBuilder<Duration>(
                            stream: p.stream.position,
                            initialData: p.state.position,
                            builder: (_, snapshot) {
                              final total = p.state.duration.inMilliseconds;
                              final pos =
                                  (drag ??
                                          (snapshot.data ?? Duration.zero)
                                              .inMilliseconds
                                              .toDouble())
                                      .clamp(
                                        0.0,
                                        math.max(1, total).toDouble(),
                                      );
                              return Column(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  SizedBox(
                                    height: 24,
                                    child: Slider(
                                      padding: EdgeInsets.zero,
                                      value: pos,
                                      max: math.max(1, total).toDouble(),
                                      onChanged: total > 0
                                          ? (v) => setState(() => drag = v)
                                          : null,
                                      onChangeEnd: (v) {
                                        p.seek(
                                          Duration(milliseconds: v.round()),
                                        );
                                        setState(() => drag = null);
                                        _reveal();
                                      },
                                    ),
                                  ),
                                  Row(
                                    children: [
                                      Expanded(
                                        child: Text(
                                          '${_time(Duration(milliseconds: pos.round()))} / ${_time(p.state.duration)}',
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: const TextStyle(
                                            color: Colors.white,
                                            fontSize: 11,
                                          ),
                                        ),
                                      ),
                                      IconButton(
                                        tooltip: p.state.volume == 0
                                            ? '取消静音'
                                            : '静音',
                                        color: Colors.white,
                                        onPressed: () async {
                                          await p.setVolume(
                                            p.state.volume == 0 ? 100 : 0,
                                          );
                                          if (mounted) setState(() {});
                                        },
                                        icon: Icon(
                                          p.state.volume == 0
                                              ? Icons.volume_off
                                              : Icons.volume_up,
                                          size: 18,
                                        ),
                                      ),
                                      PopupMenuButton<double>(
                                        tooltip: '播放速度',
                                        onSelected: (v) async {
                                          await p.setRate(v);
                                          if (mounted) setState(() {});
                                        },
                                        itemBuilder: (_) => [
                                          for (final v in playerSpeeds)
                                            PopupMenuItem(
                                              value: v,
                                              child: Text('$v×'),
                                            ),
                                        ],
                                        child: Padding(
                                          padding: const EdgeInsets.all(6),
                                          child: Text(
                                            '${p.state.rate}×',
                                            style: const TextStyle(
                                              color: Colors.white,
                                            ),
                                          ),
                                        ),
                                      ),
                                      PopupMenuButton<int>(
                                        tooltip: '清晰度',
                                        enabled: widget.onQuality != null,
                                        onSelected: widget.onQuality,
                                        itemBuilder: (_) => [
                                          for (
                                            var i = 0;
                                            i < widget.sources.length;
                                            i++
                                          )
                                            PopupMenuItem(
                                              value: i,
                                              child: Text(
                                                widget.sources[i].label,
                                              ),
                                            ),
                                        ],
                                        child: Padding(
                                          padding: const EdgeInsets.all(6),
                                          child: Text(
                                            widget.sources[widget.index].label,
                                            style: const TextStyle(
                                              color: Colors.white,
                                            ),
                                          ),
                                        ),
                                      ),
                                      IconButton(
                                        tooltip: widget.fullscreen
                                            ? '退出全屏'
                                            : '全屏',
                                        onPressed: widget.onFullscreen,
                                        icon: Icon(
                                          widget.fullscreen
                                              ? Icons.fullscreen_exit
                                              : Icons.fullscreen,
                                          color: Colors.white,
                                        ),
                                      ),
                                    ],
                                  ),
                                ],
                              );
                            },
                          ),
                        ),
                      ),
                  ],
                );
              },
            ),
          ),
        ),
      ),
    );
  }
}

class _DetailTabs extends StatelessWidget {
  const _DetailTabs({
    required this.detail,
    required this.api,
    required this.showRelated,
    required this.onVideo,
    required this.onSearch,
    this.onLayout,
  });
  final VideoDetail detail;
  final Catalog api;
  final bool showRelated;
  final ValueChanged<VideoItem> onVideo;
  final ValueChanged<String> onSearch;
  final VoidCallback? onLayout;
  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final item = detail.item;
    return Column(
      children: [
        Row(
          children: [
            const Expanded(
              child: TabBar(
                tabs: [
                  Tab(text: '简介'),
                  Tab(text: '留言'),
                ],
              ),
            ),
            if (onLayout != null)
              IconButton(
                tooltip: '切换平板布局',
                icon: const Icon(Icons.view_quilt_outlined, size: 18),
                onPressed: onLayout,
              ),
          ],
        ),
        Expanded(
          child: TabBarView(
            children: [
              ListView(
                padding: const EdgeInsets.all(10),
                children: [
                  if (item.artist.isNotEmpty)
                    _ArtistCard(detail: detail, api: api, onSearch: onSearch),
                  const SizedBox(height: 8),
                  SelectableText(
                    detail.subtitle.isEmpty ? item.title : detail.subtitle,
                    style: Theme.of(context).textTheme.headlineSmall
                        ?.copyWith(fontWeight: FontWeight.bold),
                  ),
                  if (detail.subtitle.isNotEmpty &&
                      detail.subtitle != item.title)
                    SelectableText(item.title),
                  if (item.views.isNotEmpty || item.date.isNotEmpty)
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 10),
                      child: Text(
                        [
                          item.views,
                          item.date,
                        ].where((e) => e.isNotEmpty).join('    ·    '),
                      ),
                    ),
                  _VideoActions(detail: detail, api: api),
                  const SizedBox(height: 8),
                  if (detail.description.isNotEmpty)
                    Card(
                      color: colors.surfaceContainerLow,
                      child: Padding(
                        padding: const EdgeInsets.all(12),
                        child: SelectableText(detail.description),
                      ),
                    ),
                  if (detail.tags.isNotEmpty)
                    Wrap(
                      spacing: 5,
                      children: [
                        for (final tag in detail.tags)
                          ActionChip(
                            label: Text(tag),
                            onPressed: () => onSearch(tag),
                          ),
                      ],
                    ),
                  for (final group in [
                    ('系列影片', detail.episodes),
                    if (showRelated) ('相关影片', detail.related),
                  ])
                    if (group.$2.isNotEmpty) ...[
                      Padding(
                        padding: const EdgeInsets.symmetric(vertical: 10),
                        child: Text(
                          group.$1,
                          style: Theme.of(context).textTheme.titleMedium,
                        ),
                      ),
                      for (final video in group.$2)
                        ListTile(
                          contentPadding: EdgeInsets.zero,
                          leading: SizedBox(
                            width: 86,
                            height: 52,
                            child: ClipRRect(
                              borderRadius: BorderRadius.circular(8),
                              child: Cover(video.cover),
                            ),
                          ),
                          title: Text(
                            video.title,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                          ),
                          onTap: () => onVideo(video),
                        ),
                    ],
                ],
              ),
              _Comments(api, item.id),
            ],
          ),
        ),
      ],
    );
  }
}

void _askLogin(BuildContext context) =>
    showMessage(context, '请先在侧栏点击头像填写 Cookie 登录。');

class _ArtistCard extends StatefulWidget {
  const _ArtistCard({
    required this.detail,
    required this.api,
    required this.onSearch,
  });
  final VideoDetail detail;
  final Catalog api;
  final ValueChanged<String> onSearch;
  @override
  State<_ArtistCard> createState() => _ArtistCardState();
}

class _ArtistCardState extends State<_ArtistCard> {
  late Subscription? sub = widget.detail.subscription;
  bool busy = false;

  Future<void> _toggle() async {
    final current = sub;
    if (current == null || !widget.detail.signedIn) return _askLogin(context);
    final target = !current.subscribed;
    if (!target) {
      final ok = await confirmAction(
        context,
        '取消订阅 ${widget.detail.item.artist}？',
        action: '取消订阅',
        destructive: true,
      );
      if (!ok || !mounted) return;
    }
    setState(() => busy = true);
    try {
      await widget.api.setSubscribed(current, target, widget.detail.token);
      if (!mounted) return;
      setState(
        () => sub = (
          userId: current.userId,
          artistId: current.artistId,
          subscribed: target,
        ),
      );
      showMessage(context, target ? '已订阅' : '已取消订阅');
    } catch (e) {
      if (mounted) showMessage(context, errorMessage(e));
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final detail = widget.detail;
    final subscribed = sub?.subscribed ?? false;
    return Card(
      color: Theme.of(context).colorScheme.surfaceContainerLow,
      child: ListTile(
        leading: CircleAvatar(
          child: ClipOval(
            child: SizedBox.expand(
              child: Cover(detail.artistAvatar, avatar: true),
            ),
          ),
        ),
        title: Text(detail.item.artist),
        onTap: () => widget.onSearch(detail.item.artist),
        trailing: subscribed
            ? OutlinedButton(
                onPressed: busy ? null : _toggle,
                child: const Text('已订阅'),
              )
            : FilledButton.tonal(
                onPressed: busy ? null : _toggle,
                child: const Text('订阅'),
              ),
      ),
    );
  }
}

class _VideoActions extends StatefulWidget {
  const _VideoActions({required this.detail, required this.api});
  final VideoDetail detail;
  final Catalog api;
  @override
  State<_VideoActions> createState() => _VideoActionsState();
}

class _VideoActionsState extends State<_VideoActions> {
  late bool liked = widget.detail.liked;
  late var lists = [...widget.detail.lists];
  bool liking = false;

  Future<void> _like() async {
    if (!widget.detail.signedIn) return _askLogin(context);
    setState(() => liking = true);
    try {
      await widget.api.setLiked(widget.detail, !liked);
      if (!mounted) return;
      setState(() => liked = !liked);
      showMessage(context, liked ? '已加入喜欢的影片' : '已取消喜欢');
    } catch (e) {
      if (mounted) showMessage(context, errorMessage(e));
    } finally {
      if (mounted) setState(() => liking = false);
    }
  }

  Future<void> _lists() async {
    if (!widget.detail.signedIn) return _askLogin(context);
    await showDialog<void>(
      context: context,
      builder: (_) => _ListDialog(
        detail: widget.detail,
        api: widget.api,
        lists: lists,
        onChanged: (updated) => setState(() => lists = updated),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final saved = lists.where((e) => e.checked).length;
    return Wrap(
      spacing: 8,
      runSpacing: 8,
      children: [
        FilledButton.tonalIcon(
          onPressed: liking ? null : _like,
          icon: Icon(liked ? Icons.favorite : Icons.favorite_border),
          label: Text(liked ? '已喜欢' : '喜欢'),
        ),
        FilledButton.tonalIcon(
          onPressed: _lists,
          icon: Icon(saved > 0 ? Icons.playlist_add_check : Icons.playlist_add),
          label: Text(saved > 0 ? '已加入 $saved 个清单' : '加入清单'),
        ),
      ],
    );
  }
}

/// Toggles membership in watch later and the user's playlists. Each change
/// is sent right away, as on the site.
class _ListDialog extends StatefulWidget {
  const _ListDialog({
    required this.detail,
    required this.api,
    required this.lists,
    required this.onChanged,
  });
  final VideoDetail detail;
  final Catalog api;
  final List<ListChoice> lists;
  final ValueChanged<List<ListChoice>> onChanged;
  @override
  State<_ListDialog> createState() => _ListDialogState();
}

class _ListDialogState extends State<_ListDialog> {
  late var lists = widget.lists;
  final pending = <String>{};

  void _set(List<ListChoice> updated) {
    setState(() => lists = updated);
    widget.onChanged(updated);
  }

  List<ListChoice> _with(String id, bool checked) => [
    for (final e in lists)
      e.id == id ? (id: e.id, title: e.title, checked: checked) : e,
  ];

  Future<void> _toggle(ListChoice list, bool checked) async {
    setState(() => pending.add(list.id));
    _set(_with(list.id, checked));
    try {
      await widget.api.setInList(
        list.id,
        widget.detail.item.id,
        checked,
        widget.detail.token,
      );
    } catch (e) {
      if (!mounted) return;
      _set(_with(list.id, !checked));
      showMessage(context, errorMessage(e));
    } finally {
      if (mounted) setState(() => pending.remove(list.id));
    }
  }

  Future<void> _create() async {
    final result = await showDialog<(String, String)>(
      context: context,
      builder: (_) => const PlaylistDialog(heading: '新建播放清单'),
    );
    if (result == null || !mounted) return;
    try {
      await widget.api.createPlaylist(
        widget.detail.item.id,
        result.$1,
        result.$2,
        widget.detail.token,
      );
      if (!mounted) return;
      final messenger = ScaffoldMessenger.of(context);
      Navigator.pop(context);
      messenger.showSnackBar(
        SnackBar(content: Text('已新建「${result.$1}」并加入此影片')),
      );
    } catch (e) {
      if (mounted) showMessage(context, errorMessage(e));
    }
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('加入清单'),
    contentPadding: const EdgeInsets.symmetric(vertical: 12),
    content: SizedBox(
      width: 400,
      child: lists.isEmpty
          ? const Padding(
              padding: EdgeInsets.symmetric(horizontal: 24),
              child: Text('页面没有提供可用的清单，可以新建一个。'),
            )
          : ListView(
              shrinkWrap: true,
              children: [
                for (final list in lists)
                  CheckboxListTile(
                    value: list.checked,
                    title: Text(list.title.isEmpty ? list.id : list.title),
                    onChanged: pending.contains(list.id)
                        ? null
                        : (v) => _toggle(list, v ?? false),
                  ),
              ],
            ),
    ),
    actions: [
      TextButton.icon(
        onPressed: _create,
        icon: const Icon(Icons.add),
        label: const Text('新建播放清单'),
      ),
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('完成'),
      ),
    ],
  );
}

class _Comments extends StatefulWidget {
  const _Comments(this.api, this.id);
  final Catalog api;
  final String id;
  @override
  State<_Comments> createState() => _CommentsState();
}

class _CommentsState extends State<_Comments> {
  late var comments = widget.api.comments(widget.id);
  @override
  Widget build(BuildContext context) => LoadView(
    future: comments,
    retry: () => setState(() => comments = widget.api.comments(widget.id)),
    buildData: (items) {
      if (items.isEmpty) return const MessageView('暂无留言');
      return ListView.builder(
        padding: const EdgeInsets.all(6),
        itemCount: items.length,
        itemBuilder: (_, i) {
          final c = items[i];
          return Card(
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      CircleAvatar(
                        child: ClipOval(
                          child: SizedBox.expand(
                            child: Cover(c.avatar, avatar: true),
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(c.author),
                            Text(
                              c.date,
                              style: Theme.of(context).textTheme.bodySmall,
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  SelectableText(c.text),
                ],
              ),
            ),
          );
        },
      );
    },
  );
}
