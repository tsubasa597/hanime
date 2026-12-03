import 'dart:async';
import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:media_kit/media_kit.dart';
import 'package:media_kit_video/media_kit_video.dart';

import '../data/catalog.dart';
import '../data/session.dart';
import '../player/anime4k.dart';
import '../player/mpv_log.dart';
import 'anime4k.dart';
import 'library_pages.dart';
import 'player_overlay.dart';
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
  // A block body: an arrow would hand setState the Future it assigns.
  void _reload() => setState(() {
    detail = widget.library.api.video(widget.id);
  });
  @override
  Widget build(BuildContext context) => Scaffold(
    // The body applies the safe area itself so fullscreen can ignore it.
    body: FutureBuilder(
      future: detail,
      builder: (_, snap) {
        if (snap.connectionState == ConnectionState.done && snap.hasData) {
          return _WatchBody(
            widget.library,
            snap.requireData,
            onReload: _reload,
          );
        }
        final failed =
            snap.connectionState == ConnectionState.done && snap.hasError;
        return _WatchSkeleton(
          library: widget.library,
          error: failed ? errorMessage(snap.error!) : null,
          onRetry: _reload,
        );
      },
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

  /// Whether the video has been opened. With autoplay off the original
  /// opens nothing, keeping the cover up, until 播放 is pressed.
  bool loaded = false;

  /// Offers 从头播放 for five seconds after resuming past the first five,
  /// as the original does.
  bool showRestart = false;
  Timer? restartTimer;
  VideoDetail get detail => widget.detail;
  @override
  void initState() {
    super.initState();
    if (detail.sources.isNotEmpty) _initialize();
  }

  void _initialize() {
    try {
      MediaKit.ensureInitialized();
      // mpv warnings go to the in-app playback log (Settings) and logcat,
      // for diagnosing playback and Anime4K problems on devices.
      final engine = Player(
        configuration: const PlayerConfiguration(logLevel: MPVLogLevel.warn),
      );
      player = engine;
      subscriptions.add(
        engine.stream.log.listen(
          (log) => MpvLog.instance.add(log.level, log.prefix, log.text),
        ),
      );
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
      saved = !widget.library.resumePlayback
          ? Duration.zero
          : widget.library.history
                    .where((e) => e.video.id == detail.item.id)
                    .firstOrNull
                    ?.position ??
                Duration.zero;
      showRestart = saved > const Duration(seconds: 5);
      quality = widget.library.qualityIndex(detail.sources);
      if (widget.library.autoPlay) _start();
    } catch (_) {
      playbackError = '无法初始化播放器，请检查本机的 media_kit 播放库。';
    }
  }

  /// Opens the video and plays it, from where it was left when resuming.
  Future<void> _start() async {
    if (loaded) return;
    setState(() => loaded = true);
    await _open(quality, start: saved, autoplay: true);
    if (!showRestart || !mounted) return;
    restartTimer = Timer(const Duration(seconds: 5), () {
      if (mounted) setState(() => showRestart = false);
    });
  }

  /// Picks a quality; before the video is opened it only sets the one
  /// 播放 opens.
  void _pickQuality(int index) {
    if (loaded) {
      _open(index);
    } else {
      setState(() => quality = index);
    }
  }

  /// Opens source [index]. [autoplay] overrides whether playback starts;
  /// by default a quality switch keeps the current playing state.
  Future<void> _open(int index, {Duration? start, bool? autoplay}) async {
    final engine = player;
    if (engine == null || opening) return;
    final position = start ?? engine.state.position;
    final play =
        autoplay ??
        (start != null || engine.state.playing || playbackError != null);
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
      MpvLog.instance.add(
        'info',
        'app',
        '打开 ${detail.item.id} ${detail.sources[index].label}'
            '（硬件解码 ${widget.library.hwdec}）',
      );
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
      MpvLog.instance.add('info', 'app', 'Anime4K → ${mode.label}');
      await mode.applyTo(native);
      if (mounted) setState(() => anime4k = mode);
    } catch (e) {
      MpvLog.instance.add('error', 'app', 'Anime4K: $e');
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

  static final _mobile = Platform.isAndroid || Platform.isIOS;

  /// [lock] turns the screen to fit the video; rotation-driven fullscreen
  /// skips it so that turning the phone back can leave again.
  void _toggleFull({bool lock = true}) {
    setState(() => fullscreen = !fullscreen);
    if (fullscreen) {
      _enterNativeFullscreen(lock: lock);
    } else {
      _exitNativeFullscreen();
    }
  }

  bool get _portraitVideo {
    final state = player?.state;
    final width = state?.width ?? 0, height = state?.height ?? 0;
    return width > 0 && height > width;
  }

  /// Hides the system bars and turns the screen to fit the video on phones,
  /// as the original does; on desktop the window itself goes fullscreen.
  Future<void> _enterNativeFullscreen({bool lock = true}) async {
    if (!_mobile) return defaultEnterNativeFullscreen();
    try {
      await SystemChrome.setEnabledSystemUIMode(SystemUiMode.immersiveSticky);
      if (!lock) return;
      await SystemChrome.setPreferredOrientations(
        _portraitVideo
            ? [DeviceOrientation.portraitUp]
            : [
                DeviceOrientation.landscapeLeft,
                DeviceOrientation.landscapeRight,
              ],
      );
    } catch (_) {
      // Fullscreen still fills the app when the system refuses.
    }
  }

  Future<void> _exitNativeFullscreen() async {
    if (!_mobile) return defaultExitNativeFullscreen();
    try {
      await SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
      await SystemChrome.setPreferredOrientations([]);
    } catch (_) {
      // Nothing to restore.
    }
  }

  Orientation? _orientation;

  /// Turning a phone sideways enters fullscreen and turning it back leaves,
  /// unless the video itself is portrait.
  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final orientation = MediaQuery.orientationOf(context);
    final previous = _orientation;
    _orientation = orientation;
    if (!_mobile || previous == null || previous == orientation) return;
    if (MediaQuery.sizeOf(context).shortestSide >= 600) return;
    if (player == null || _portraitVideo) return;
    final landscape = orientation == Orientation.landscape;
    if (landscape != fullscreen) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && landscape != fullscreen) _toggleFull(lock: false);
      });
    }
  }

  void _restart() {
    restartTimer?.cancel();
    setState(() => showRestart = false);
    player?.seek(Duration.zero);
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
    restartTimer?.cancel();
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
    if (fullscreen) _exitNativeFullscreen();
    super.dispose();
  }

  Widget _picture() => _PlayerPane(
    title: detail.item.title,
    poster: detail.item.cover,
    controller: controller,
    sources: detail.sources,
    index: quality,
    onQuality: opening ? null : _pickQuality,
    onStart: loaded ? null : _start,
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
    loading: opening,
    onRestart: showRestart && loaded ? _restart : null,
  );

  @override
  Widget build(BuildContext context) =>
      fullscreen ? _picture() : SafeArea(child: _layout());

  Widget _layout() => LayoutBuilder(
    builder: (_, box) {
      final wide = _isWide(box);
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
              height: _playerHeight(box, wide: wide, collapsed: collapsed),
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
  );
}

enum _Panel { speed, quality, anime4k }

class _PlayerPane extends StatefulWidget {
  const _PlayerPane({
    required this.title,
    required this.poster,
    this.controller,
    required this.sources,
    required this.index,
    this.onQuality,
    this.onStart,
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
    this.loading = false,
    this.onRestart,
  });
  final String title, poster;
  final double longPressRate, slideDivisor;
  final bool bottomProgress;
  final VideoController? controller;
  final List<Source> sources;
  final int index;
  final ValueChanged<int>? onQuality;

  /// Opens the video when 播放 is pressed; null once it is open.
  final VoidCallback? onStart;
  final Anime4kMode anime4k;
  final ValueChanged<Anime4kMode>? onAnime4k;
  final VoidCallback onSizeError;
  final String? error;
  final bool fullscreen;
  final VoidCallback onFullscreen, onBack, onRetry;

  /// A source is being opened; a spinner replaces the play button.
  final bool loading;

  /// Shows the 从头播放 button while resumed playback has just started.
  final VoidCallback? onRestart;
  @override
  State<_PlayerPane> createState() => _PlayerPaneState();
}

class _PlayerPaneState extends State<_PlayerPane> {
  bool visible = true;
  Timer? timer, unlockTimer, clockTimer;
  double? drag;

  /// Side panel being shown; [shownPanel] keeps its content while it slides out.
  _Panel? panel, shownPanel;

  /// Locked players ignore every gesture; a tap only shows the unlock button.
  bool locked = false, showUnlock = false;
  GestureState? gesture;
  double? boostFrom, swipeFrom, volumeFrom;
  double swipeDistance = 0;
  Duration? swipeTarget;
  DateTime now = DateTime.now();
  Player? get engine => widget.controller?.player;
  bool get playable => engine != null && widget.sources.isNotEmpty;
  @override
  void initState() {
    super.initState();
    if (engine != null) _reveal();
    // The clock only shows in fullscreen, which builds a new pane.
    if (widget.fullscreen) {
      clockTimer = Timer.periodic(const Duration(seconds: 20), (_) {
        if (mounted) setState(() => now = DateTime.now());
      });
    }
  }

  void _reveal() {
    timer?.cancel();
    if (locked) return;
    if (!visible) setState(() => visible = true);
    timer = Timer(const Duration(seconds: 3), () {
      if (mounted &&
          engine?.state.playing == true &&
          drag == null &&
          panel == null) {
        setState(() => visible = false);
      }
    });
  }

  void _playOrPause() {
    final start = widget.onStart;
    if (start != null) {
      start();
    } else {
      engine?.playOrPause();
    }
  }

  void _tap() {
    if (locked) return _flashUnlock();
    if (visible && engine?.state.playing == true) {
      timer?.cancel();
      setState(() => visible = false);
    } else {
      _reveal();
    }
  }

  void _flashUnlock() {
    unlockTimer?.cancel();
    setState(() => showUnlock = true);
    unlockTimer = Timer(const Duration(seconds: 3), () {
      if (mounted) setState(() => showUnlock = false);
    });
  }

  void _toggleLock() {
    setState(() {
      locked = !locked;
      panel = null;
      visible = !locked;
    });
    if (locked) {
      timer?.cancel();
      _flashUnlock();
    } else {
      unlockTimer?.cancel();
      showUnlock = false;
      _reveal();
    }
  }

  void _openPanel(_Panel value) {
    timer?.cancel();
    setState(() => panel = shownPanel = value);
  }

  void _closePanel() {
    setState(() => panel = null);
    _reveal();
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
    if (on && boostFrom == null && p.state.playing) {
      boostFrom = p.state.rate;
      p.setRate(boostFrom! * widget.longPressRate);
      HapticFeedback.mediumImpact();
      timer?.cancel();
      setState(() => visible = false);
    } else if (!on && boostFrom != null) {
      p.setRate(boostFrom!);
      setState(() => boostFrom = null);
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
      gesture = (
        icon: delta < 0 ? Icons.fast_rewind : Icons.fast_forward,
        label: '进度',
        percent: total <= 0 ? 0 : target / total,
        text:
            '${_time(swipeTarget!)} / ${_time(p.state.duration)}'
            '\n${delta >= 0 ? '+' : ''}$delta 秒',
      );
    });
  }

  /// Also runs as the drag's cancel callback, which Flutter fires when a
  /// plain tap ends; that must not reveal the controls, or the tap's own
  /// handler, arriving after the double-tap wait, hides them again.
  void _swipeEnd() {
    if (swipeFrom == null) return;
    final target = swipeTarget;
    if (target != null) engine?.seek(target);
    setState(() {
      swipeFrom = null;
      swipeTarget = null;
      gesture = null;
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
    setState(
      () => gesture = (
        icon: next == 0 ? Icons.volume_off : Icons.volume_up,
        label: '音量',
        percent: next / 100,
        text: '${next.round()}%',
      ),
    );
  }

  void _volumeEnd() {
    if (volumeFrom == null) return;
    setState(() {
      volumeFrom = null;
      gesture = null;
    });
  }

  @override
  void dispose() {
    timer?.cancel();
    unlockTimer?.cancel();
    clockTimer?.cancel();
    super.dispose();
  }

  Widget _sidePanel(Player p) {
    final kind = shownPanel;
    if (kind == null) return const SizedBox.shrink();
    final List<String> options;
    final int selected;
    final ValueChanged<int>? pick;
    switch (kind) {
      case _Panel.speed:
        options = [for (final v in playerSpeeds) '$v×'];
        selected = playerSpeeds.indexOf(p.state.rate);
        pick = (int i) => p.setRate(playerSpeeds[i]).then((_) {
          if (mounted) setState(() {});
        });
      case _Panel.quality:
        options = [for (final s in widget.sources) s.label];
        selected = widget.index;
        pick = widget.onQuality;
      case _Panel.anime4k:
        options = [for (final m in Anime4kMode.values) m.label];
        selected = widget.anime4k.index;
        final choose = widget.onAnime4k;
        pick = choose == null ? null : (int i) => choose(Anime4kMode.values[i]);
    }
    return PlayerSidePanel(
      options: options,
      selected: selected < 0 ? null : selected,
      onSelected: (i) {
        _closePanel();
        pick?.call(i);
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final p = engine;
    final controller = widget.controller;
    final playable = this.playable;
    return CallbackShortcuts(
      bindings: {
        if (!locked) ...{
          const SingleActivator(LogicalKeyboardKey.space): () {
            _playOrPause();
            _reveal();
          },
          const SingleActivator(LogicalKeyboardKey.arrowLeft): () => _seek(-5),
          const SingleActivator(LogicalKeyboardKey.arrowRight): () => _seek(5),
          const SingleActivator(LogicalKeyboardKey.keyF): widget.onFullscreen,
        },
        const SingleActivator(LogicalKeyboardKey.escape): panel != null
            ? _closePanel
            : widget.onBack,
      },
      child: Focus(
        autofocus: true,
        child: MouseRegion(
          onHover: (_) {
            if (!locked) _reveal();
          },
          child: ColoredBox(
            color: Colors.black,
            child: StreamBuilder<bool>(
              stream: p?.stream.playing,
              initialData: p?.state.playing ?? false,
              builder: (_, playing) {
                final show =
                    !locked &&
                    panel == null &&
                    boostFrom == null &&
                    (visible || playing.data != true || widget.error != null);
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
                    if (widget.poster.isNotEmpty && playable)
                      StreamBuilder<int?>(
                        stream: p!.stream.width,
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
                      onTap: _tap,
                      onDoubleTap: playable && !locked
                          ? () {
                              _playOrPause();
                              _reveal();
                            }
                          : null,
                      onLongPressStart: playable && !locked
                          ? (_) => _boost(true)
                          : null,
                      onLongPressEnd: playable && !locked
                          ? (_) => _boost(false)
                          : null,
                      onLongPressCancel: playable && !locked
                          ? () => _boost(false)
                          : null,
                      onHorizontalDragStart: playable && !locked
                          ? (_) => _swipeStart()
                          : null,
                      onHorizontalDragUpdate: playable && !locked
                          ? (d) => _swipeUpdate(d.delta.dx)
                          : null,
                      onHorizontalDragEnd: playable && !locked
                          ? (_) => _swipeEnd()
                          : null,
                      onHorizontalDragCancel: playable && !locked
                          ? _swipeEnd
                          : null,
                      onVerticalDragStart: playable && !locked
                          ? (_) => _volumeStart()
                          : null,
                      onVerticalDragUpdate: playable && !locked
                          ? (d) => _volumeUpdate(d.delta.dy)
                          : null,
                      onVerticalDragEnd: playable && !locked
                          ? (_) => _volumeEnd()
                          : null,
                      onVerticalDragCancel: playable && !locked
                          ? _volumeEnd
                          : null,
                    ),
                    if (gesture != null) Center(child: GestureIndicator(gesture!)),
                    if (boostFrom != null)
                      Align(
                        alignment: Alignment.centerLeft,
                        child: IgnorePointer(
                          child: Container(
                            margin: const EdgeInsets.only(left: 24),
                            padding: const EdgeInsets.all(8),
                            decoration: BoxDecoration(
                              color: Colors.black.withValues(alpha: .46),
                              borderRadius: BorderRadius.circular(12),
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                const Icon(
                                  Icons.fast_forward,
                                  color: Colors.white,
                                  size: 20,
                                ),
                                const SizedBox(width: 4),
                                Text(
                                  '${_rate(boostFrom! * widget.longPressRate)}×',
                                  style: const TextStyle(color: Colors.white),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    if (!show && widget.bottomProgress && playable)
                      Align(
                        alignment: Alignment.bottomCenter,
                        child: IgnorePointer(
                          child: StreamBuilder<Duration>(
                            stream: p!.stream.position,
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
                        child: Card(
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(28),
                          ),
                          child: Padding(
                            padding: const EdgeInsets.all(20),
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Text(
                                  widget.error ?? '此视频暂无可播放源',
                                  style: Theme.of(
                                    context,
                                  ).textTheme.titleMedium,
                                ),
                                if (widget.error != null) ...[
                                  const SizedBox(height: 12),
                                  FilledButton.tonalIcon(
                                    onPressed: widget.onRetry,
                                    icon: const Icon(Icons.refresh),
                                    label: const Text('重试'),
                                  ),
                                ],
                              ],
                            ),
                          ),
                        ),
                      )
                    else if (gesture == null && !locked && panel == null)
                      Center(
                        child: StreamBuilder<bool>(
                          stream: p?.stream.buffering,
                          initialData: p?.state.buffering ?? false,
                          builder: (_, buffering) {
                            if (widget.loading || buffering.data == true) {
                              return const IgnorePointer(
                                child: SizedBox.square(
                                  dimension: 48,
                                  child: CircularProgressIndicator(),
                                ),
                              );
                            }
                            if (!show) return const SizedBox.shrink();
                            return IconButton.filledTonal(
                              iconSize: 42,
                              tooltip: playing.data == true ? '暂停' : '播放',
                              icon: Icon(
                                playing.data == true
                                    ? Icons.pause
                                    : Icons.play_arrow,
                              ),
                              onPressed: () {
                                _playOrPause();
                                _reveal();
                              },
                            );
                          },
                        ),
                      ),
                    if (widget.onRestart != null && panel == null && !locked)
                      Align(
                        alignment: const Alignment(0, .45),
                        child: ElevatedButton(
                          onPressed: widget.onRestart,
                          child: const Text('从头播放'),
                        ),
                      ),
                    if (playable &&
                        (locked ? showUnlock : show && panel == null))
                      Align(
                        alignment: Alignment.centerRight,
                        child: Padding(
                          padding: const EdgeInsets.only(right: 16),
                          child: IconButton.filled(
                            tooltip: locked ? '解锁' : '锁定',
                            style: IconButton.styleFrom(
                              backgroundColor: Colors.black.withValues(
                                alpha: .45,
                              ),
                              foregroundColor: Colors.white,
                            ),
                            onPressed: _toggleLock,
                            icon: Icon(locked ? Icons.lock : Icons.lock_open),
                          ),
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
                              if (p?.platform is NativePlayer && playable)
                                PlayerChip(
                                  label: 'Anime4K',
                                  tooltip: 'Anime4K',
                                  highlighted:
                                      widget.anime4k != Anime4kMode.off,
                                  onPressed: widget.onAnime4k == null
                                      ? null
                                      : () => _openPanel(_Panel.anime4k),
                                ),
                              if (widget.fullscreen)
                                Padding(
                                  padding: const EdgeInsets.only(left: 10),
                                  child: Text(
                                    '${now.hour.toString().padLeft(2, '0')}:'
                                    '${now.minute.toString().padLeft(2, '0')}',
                                    style: TextStyle(
                                      color: Colors.white.withValues(
                                        alpha: .72,
                                      ),
                                      fontSize: 12,
                                    ),
                                  ),
                                ),
                              const SizedBox(width: 12),
                            ],
                          ),
                        ),
                      ),
                    if (show && playable)
                      Align(
                        alignment: Alignment.bottomCenter,
                        child: Container(
                          margin: const EdgeInsets.symmetric(
                            horizontal: 18,
                            vertical: 6,
                          ),
                          padding: const EdgeInsets.symmetric(horizontal: 12),
                          decoration: BoxDecoration(
                            color: Colors.black.withValues(alpha: .5),
                            borderRadius: BorderRadius.circular(18),
                            border: Border.all(
                              color: Colors.white.withValues(alpha: .06),
                            ),
                          ),
                          child: StreamBuilder<Duration>(
                            stream: p!.stream.position,
                            initialData: p.state.position,
                            builder: (_, snapshot) {
                              final total = p.state.duration.inMilliseconds;
                              final max = math.max(1, total).toDouble();
                              final pos =
                                  (drag ??
                                          (snapshot.data ?? Duration.zero)
                                              .inMilliseconds
                                              .toDouble())
                                      .clamp(0.0, max);
                              return Column(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  SizedBox(
                                    height: 24,
                                    child: Slider(
                                      padding: EdgeInsets.zero,
                                      value: pos,
                                      max: max,
                                      // How far the stream has buffered.
                                      secondaryTrackValue: p
                                          .state
                                          .buffer
                                          .inMilliseconds
                                          .toDouble()
                                          .clamp(0.0, max),
                                      secondaryActiveColor: Colors.white38,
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
                                      IconButton(
                                        tooltip: playing.data == true
                                            ? '暂停'
                                            : '播放',
                                        color: Colors.white,
                                        visualDensity: VisualDensity.compact,
                                        onPressed: () {
                                          _playOrPause();
                                          _reveal();
                                        },
                                        icon: Icon(
                                          playing.data == true
                                              ? Icons.pause
                                              : Icons.play_arrow,
                                          size: 20,
                                        ),
                                      ),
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
                                        visualDensity: VisualDensity.compact,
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
                                      PlayerChip(
                                        label: '${_rate(p.state.rate)}×',
                                        tooltip: '播放速度',
                                        onPressed: () =>
                                            _openPanel(_Panel.speed),
                                      ),
                                      PlayerChip(
                                        label:
                                            widget.sources[widget.index].label,
                                        tooltip: '清晰度',
                                        onPressed: widget.onQuality == null
                                            ? null
                                            : () => _openPanel(_Panel.quality),
                                      ),
                                      IconButton(
                                        tooltip: widget.fullscreen
                                            ? '退出全屏'
                                            : '全屏',
                                        visualDensity: VisualDensity.compact,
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
                    if (panel != null)
                      Positioned.fill(
                        child: GestureDetector(
                          behavior: HitTestBehavior.opaque,
                          onTap: _closePanel,
                        ),
                      ),
                    if (p != null)
                      Align(
                        alignment: Alignment.centerRight,
                        child: AnimatedSlide(
                          offset: panel == null
                              ? const Offset(1.05, 0)
                              : Offset.zero,
                          duration: const Duration(milliseconds: 200),
                          curve: Curves.easeOut,
                          child: IgnorePointer(
                            ignoring: panel == null,
                            child: _sidePanel(p),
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

/// The original's fixed player heights: 250 on phones; 400 on tablets,
/// 500 with the related list folded away.
double _playerHeight(
  BoxConstraints box, {
  required bool wide,
  bool collapsed = false,
}) => math.min(wide ? (collapsed ? 500.0 : 400.0) : 250.0, box.maxHeight * .62);

/// Phones get the stacked layout; wide landscape windows the tablet ones.
bool _isWide(BoxConstraints box) =>
    box.maxWidth >= 840 && box.maxWidth > box.maxHeight;

/// The 简介 tab header above the details.
class _IntroHeader extends StatelessWidget {
  const _IntroHeader({this.onLayout});
  final VoidCallback? onLayout;

  @override
  Widget build(BuildContext context) => Row(
    children: [
      Expanded(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 8, 4),
          child: Text('简介', style: Theme.of(context).textTheme.titleMedium),
        ),
      ),
      if (onLayout != null)
        IconButton(
          tooltip: '切换平板布局',
          icon: const Icon(Icons.view_quilt_outlined, size: 18),
          onPressed: onLayout,
        ),
    ],
  );
}

/// The page while its details load or after they fail, keeping the
/// original's frame: the player with its back and home buttons and a
/// spinner, and the 简介 tab with a loading message or the error.
class _WatchSkeleton extends StatelessWidget {
  const _WatchSkeleton({
    required this.library,
    required this.error,
    required this.onRetry,
  });
  final LibraryState library;
  final String? error;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) => SafeArea(
    child: LayoutBuilder(
      builder: (context, box) {
        final wide = _isWide(box);
        final player = ColoredBox(
          color: Colors.black,
          child: Stack(
            fit: StackFit.expand,
            children: [
              if (error == null)
                const Center(
                  child: SizedBox.square(
                    dimension: 48,
                    child: CircularProgressIndicator(),
                  ),
                ),
              Align(
                alignment: Alignment.topLeft,
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    BackButton(
                      color: Colors.white,
                      onPressed: () => Navigator.maybePop(context),
                    ),
                    IconButton(
                      tooltip: '返回首页',
                      color: Colors.white,
                      icon: const Icon(Icons.home_outlined),
                      onPressed: () =>
                          Navigator.popUntil(context, (route) => route.isFirst),
                    ),
                  ],
                ),
              ),
            ],
          ),
        );
        final info = Column(
          children: [
            const _IntroHeader(),
            Expanded(
              child: error != null
                  ? MessageView(error!, onRetry: onRetry)
                  : const Center(
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          CircularProgressIndicator(),
                          SizedBox(height: 12),
                          Text('加载中...'),
                        ],
                      ),
                    ),
            ),
          ],
        );
        if (wide && !library.classic) {
          return Row(
            children: [
              Expanded(flex: 62, child: player),
              Expanded(flex: 38, child: info),
            ],
          );
        }
        return Column(
          children: [
            SizedBox(height: _playerHeight(box, wide: wide), child: player),
            Expanded(child: info),
          ],
        );
      },
    ),
  );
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
        _IntroHeader(onLayout: onLayout),
        Expanded(
          child: ListView(
            // The original's intro list padding.
            padding: const EdgeInsets.fromLTRB(6, 12, 6, 24),
            children: [
              if (item.artist.isNotEmpty)
                _ArtistCard(detail: detail, api: api, onSearch: onSearch),
              const SizedBox(height: 8),
              SelectableText(
                detail.subtitle.isEmpty ? item.title : detail.subtitle,
                style: Theme.of(context).textTheme.headlineSmall
                    ?.copyWith(fontWeight: FontWeight.bold),
              ),
              if (detail.subtitle.isNotEmpty && detail.subtitle != item.title)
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
              if (detail.tags.isNotEmpty) ...[
                const SizedBox(height: 8),
                CollapsibleTags(detail.tags, onTap: onSearch),
              ],
              if (detail.episodes.isNotEmpty) ...[
                const SizedBox(height: 16),
                _SectionHeader(
                  '系列影片',
                  subtitle: detail.seriesName,
                  action: TextButton(
                    onPressed: () => _showSeries(context, detail, onVideo),
                    child: const Text('更多'),
                  ),
                ),
                LayoutBuilder(
                  builder: (context, box) {
                    final counts =
                        LibraryScope.maybeOf(context)?.cardCounts ??
                        const [1.5, 2.1, 4.1, 5.1];
                    final width = box.maxWidth;
                    final count = width < 350
                        ? counts[0]
                        : width < 600
                        ? counts[1]
                        : width < 840
                        ? counts[2]
                        : counts[3];
                    final cardWidth = (width - 32 - 8 * (count - 1)) / count;
                    final first = detail.episodes.first;
                    return SizedBox(
                      height:
                          cardWidth / VideoTile.ratio(first) +
                          (first.portrait ? 50 : 87),
                      child: VideoShelf(
                        detail.episodes,
                        cardWidth: cardWidth,
                        playingId: item.id,
                        onOpen: onVideo,
                      ),
                    );
                  },
                ),
              ],
              if (showRelated && detail.related.isNotEmpty) ...[
                const SizedBox(height: 16),
                const _SectionHeader('相关影片'),
                LayoutBuilder(
                  builder: (context, box) {
                    final first = detail.related.first;
                    // Adaptive columns from the original's minimum card
                    // widths: 145 for landscape covers, 95 for portrait.
                    final count = math.max(
                      2,
                      ((box.maxWidth + 8) / ((first.portrait ? 95 : 145) + 8))
                          .floor(),
                    );
                    final w = (box.maxWidth - (count - 1) * 8) / count;
                    return GridView.builder(
                      shrinkWrap: true,
                      physics: const NeverScrollableScrollPhysics(),
                      padding: EdgeInsets.zero,
                      gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                        crossAxisCount: count,
                        crossAxisSpacing: 8,
                        mainAxisSpacing: 8,
                        mainAxisExtent:
                            w / VideoTile.ratio(first) +
                            (first.portrait ? 50 : 87),
                      ),
                      itemCount: detail.related.length,
                      itemBuilder: (_, i) => VideoTile(
                        detail.related[i],
                        playing: detail.related[i].id == item.id,
                        onTap: () => onVideo(detail.related[i]),
                      ),
                    );
                  },
                ),
              ],
            ],
          ),
        ),
      ],
    );
  }
}

/// The full series list in a bottom sheet, opened at the current video.
void _showSeries(
  BuildContext context,
  VideoDetail detail,
  ValueChanged<VideoItem> onVideo,
) {
  final current = detail.item.id;
  final videos = detail.episodes;
  final index = math.max(0, videos.indexWhere((v) => v.id == current));
  showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    constraints: const BoxConstraints(maxWidth: 640),
    builder: (context) {
      final colors = Theme.of(context).colorScheme;
      final text = Theme.of(context).textTheme;
      return SizedBox(
        height: MediaQuery.sizeOf(context).height * .6,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text('系列影片', style: text.headlineSmall),
                        if (detail.seriesName.isNotEmpty)
                          Text(
                            detail.seriesName,
                            style: text.bodyMedium?.copyWith(
                              color: colors.onSurfaceVariant,
                            ),
                          ),
                      ],
                    ),
                  ),
                  Text(
                    '(${videos.length})',
                    style: text.titleMedium?.copyWith(
                      color: colors.onSurfaceVariant,
                    ),
                  ),
                ],
              ),
            ),
            Expanded(
              child: ListView.builder(
                controller: ScrollController(
                  initialScrollOffset: index * _seriesRowHeight,
                ),
                padding: const EdgeInsets.fromLTRB(12, 0, 12, 16),
                itemExtent: _seriesRowHeight,
                itemCount: videos.length,
                itemBuilder: (context, i) {
                  final video = videos[i];
                  final playing = video.id == current;
                  final meta = playing
                      ? colors.onPrimaryContainer.withValues(alpha: .75)
                      : colors.onSurfaceVariant;
                  return Padding(
                    padding: const EdgeInsets.only(bottom: 8),
                    child: Material(
                      color: playing
                          ? colors.primaryContainer.withValues(alpha: .65)
                          : colors.surface,
                      borderRadius: BorderRadius.circular(12),
                      clipBehavior: Clip.antiAlias,
                      child: InkWell(
                        onTap: playing
                            ? null
                            : () {
                                Navigator.pop(context);
                                onVideo(video);
                              },
                        child: Padding(
                          padding: const EdgeInsets.all(8),
                          child: Row(
                            children: [
                              SizedBox(
                                width: 100,
                                height: 66,
                                child: ClipRRect(
                                  borderRadius: BorderRadius.circular(10),
                                  child: Cover(video.cover),
                                ),
                              ),
                              const SizedBox(width: 10),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment:
                                      CrossAxisAlignment.start,
                                  mainAxisAlignment: MainAxisAlignment.center,
                                  children: [
                                    Text(
                                      video.title,
                                      maxLines: 2,
                                      overflow: TextOverflow.ellipsis,
                                      style: text.titleSmall?.copyWith(
                                        color: playing
                                            ? colors.onPrimaryContainer
                                            : colors.onSurface,
                                      ),
                                    ),
                                    if (video.artist.isNotEmpty)
                                      Text(
                                        video.artist,
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: text.bodySmall?.copyWith(
                                          color: meta,
                                        ),
                                      ),
                                    if (video.duration.isNotEmpty)
                                      Row(
                                        children: [
                                          Icon(
                                            Icons.schedule,
                                            size: 13,
                                            color: meta,
                                          ),
                                          const SizedBox(width: 3),
                                          Text(
                                            video.duration,
                                            style: text.bodySmall?.copyWith(
                                              color: meta,
                                            ),
                                          ),
                                        ],
                                      ),
                                  ],
                                ),
                              ),
                              if (playing)
                                Padding(
                                  padding: const EdgeInsets.only(left: 10),
                                  child: Text(
                                    '现正播放',
                                    style: text.labelMedium?.copyWith(
                                      fontWeight: FontWeight.bold,
                                      color: colors.primary,
                                    ),
                                  ),
                                ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  );
                },
              ),
            ),
          ],
        ),
      );
    },
  );
}

// Fits a two-line title, the artist and the duration beside the cover.
const _seriesRowHeight = 104.0;

/// Section title with an optional subtitle and action, over a divider.
class _SectionHeader extends StatelessWidget {
  const _SectionHeader(this.title, {this.subtitle = '', this.action});
  final String title, subtitle;
  final Widget? action;
  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return Padding(
      padding: const EdgeInsets.only(left: 6, bottom: 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      style: text.titleLarge?.copyWith(
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    if (subtitle.isNotEmpty)
                      Text(
                        subtitle,
                        style: text.bodySmall?.copyWith(
                          color: Theme.of(context).colorScheme.onSurfaceVariant,
                        ),
                      ),
                  ],
                ),
              ),
              ?action,
            ],
          ),
          const SizedBox(height: 8),
          const Divider(height: 1),
        ],
      ),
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
