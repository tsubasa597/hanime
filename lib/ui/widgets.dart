import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart' show listEquals;
import 'package:flutter/gestures.dart';
import 'package:flutter/rendering.dart';
import 'package:material_ui/material_ui.dart';

import '../data/catalog.dart';
import '../data/session.dart';

const avatarAsset = 'assets/images/h_chan_default_avatar.png';
const failedAsset = 'assets/images/h_chan_load_failed_small.png';
const loadingAsset = 'assets/images/h_chan_loading_small.png';

/// Exposes [LibraryState] to widgets deep in the tree, such as video tiles
/// that mark played videos.
class LibraryScope extends InheritedNotifier<LibraryState> {
  const LibraryScope({
    super.key,
    required LibraryState library,
    required super.child,
  }) : super(notifier: library);

  static LibraryState? maybeOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<LibraryScope>()?.notifier;
}

ThemeData viewerTheme(Brightness brightness, [String color = 'green']) {
  final scheme = ColorScheme.fromSeed(
    seedColor: Color(themeColors[color]?.$2 ?? 0xff8bc34a),
    brightness: brightness,
  );
  // The hand-tuned light palette only matches the default green seed.
  final colors = brightness == Brightness.dark || color != 'green'
      ? scheme
      : scheme.copyWith(
          primary: const Color(0xff4e6434),
          primaryContainer: const Color(0xffd5edb0),
          secondaryContainer: const Color(0xffdce6c8),
          surface: const Color(0xfffbfaf1),
          surfaceContainerLowest: const Color(0xfffffff9),
          surfaceContainerLow: const Color(0xfff4f4e9),
          surfaceContainer: const Color(0xffeeefe3),
          onSurface: const Color(0xff292d22),
          onSurfaceVariant: const Color(0xff53584b),
        );
  return ThemeData(
    colorScheme: colors,
    scaffoldBackgroundColor: colors.surface,
    appBarTheme: AppBarTheme(
      backgroundColor: colors.surfaceContainer,
      elevation: 0,
      centerTitle: false,
    ),
    tooltipTheme: const TooltipThemeData(
      waitDuration: Duration(milliseconds: 400),
    ),
  );
}

String errorMessage(Object error) => switch (error) {
  SiteError() => error.message,
  TimeoutException() => '请求超时，请重试。',
  FormatException() => '站点返回的数据格式已变化。',
  _ => '无法加载，请检查网络连接后重试。',
};

void showMessage(BuildContext context, String text) =>
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));

Future<bool> confirmAction(
  BuildContext context,
  String title, {
  String? content,
  String action = '确定',
  bool destructive = false,
}) async {
  final colors = Theme.of(context).colorScheme;
  final result = await showDialog<bool>(
    context: context,
    builder: (context) => AlertDialog(
      title: Text(title),
      content: content == null ? null : Text(content),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context, false),
          child: const Text('取消'),
        ),
        TextButton(
          style: destructive
              ? TextButton.styleFrom(foregroundColor: colors.error)
              : null,
          onPressed: () => Navigator.pop(context, true),
          child: Text(action),
        ),
      ],
    ),
  );
  return result ?? false;
}

class MessageView extends StatelessWidget {
  const MessageView(
    this.message, {
    super.key,
    this.onRetry,
    this.action = '重试',
  });
  final String message, action;
  final VoidCallback? onRetry;
  @override
  Widget build(BuildContext context) => Center(
    child: SingleChildScrollView(
      padding: const EdgeInsets.all(16),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Image.asset(
            failedAsset,
            width: 80,
            height: 80,
            excludeFromSemantics: true,
          ),
          const SizedBox(height: 10),
          Text(message, textAlign: TextAlign.center),
          if (onRetry != null)
            TextButton(onPressed: onRetry, child: Text(action)),
        ],
      ),
    ),
  );
}

class LoadView<T> extends StatelessWidget {
  const LoadView({
    super.key,
    required this.future,
    required this.retry,
    required this.buildData,
  });
  final Future<T> future;
  final VoidCallback retry;
  final Widget Function(T data) buildData;
  @override
  Widget build(BuildContext context) => FutureBuilder<T>(
    future: future,
    builder: (_, snapshot) {
      if (snapshot.connectionState != ConnectionState.done) {
        return const Center(child: CircularProgressIndicator());
      }
      if (snapshot.hasError) {
        return MessageView(errorMessage(snapshot.error!), onRetry: retry);
      }
      return buildData(snapshot.requireData);
    },
  );
}

class Cover extends StatelessWidget {
  const Cover(this.url, {super.key, this.avatar = false});
  final String url;
  final bool avatar;
  @override
  Widget build(BuildContext context) {
    Widget placeholder(bool failed) => ColoredBox(
      color: Theme.of(context).colorScheme.surfaceContainer,
      child: Image.asset(
        avatar ? avatarAsset : (failed ? failedAsset : loadingAsset),
        fit: BoxFit.contain,
        excludeFromSemantics: true,
      ),
    );
    if (url.isEmpty) return placeholder(true);
    return Image.network(
      url,
      fit: BoxFit.cover,
      excludeFromSemantics: true,
      frameBuilder: (_, child, frame, sync) =>
          sync || frame != null ? child : placeholder(false),
      errorBuilder: (_, _, _) => placeholder(true),
    );
  }
}

class VideoTile extends StatelessWidget {
  const VideoTile(
    this.item, {
    super.key,
    required this.onTap,
    this.onLongPress,
    this.playing = false,
  });
  final VideoItem item;
  final VoidCallback onTap;

  /// Marks the video on screen; the card then ignores taps.
  final bool playing;

  /// Also fires on right click, so desktop users reach the same action.
  final VoidCallback? onLongPress;
  static double ratio(VideoItem item) => item.portrait ? 3 / 4 : 16 / 9;
  bool _played(BuildContext context) {
    final library = LibraryScope.maybeOf(context);
    return library != null &&
        library.showPlayed &&
        library.playedIds.contains(item.id);
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    const small = TextStyle(fontSize: 11);
    Widget stat(IconData icon, String text) => Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(icon, size: 13, color: Colors.white),
        const SizedBox(width: 2),
        Text(text, style: const TextStyle(color: Colors.white, fontSize: 11)),
      ],
    );
    return Material(
      color: colors.surfaceContainerLow,
      clipBehavior: Clip.antiAlias,
      borderRadius: BorderRadius.circular(20),
      child: InkWell(
        onTap: playing ? null : onTap,
        onLongPress: playing ? null : onLongPress,
        onSecondaryTap: playing ? null : onLongPress,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: Stack(
                fit: StackFit.expand,
                children: [
                  Cover(item.cover),
                  if (_played(context))
                    Positioned(
                      left: 6,
                      top: 6,
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 6,
                          vertical: 2,
                        ),
                        decoration: BoxDecoration(
                          color: Colors.black.withValues(alpha: .65),
                          borderRadius: BorderRadius.circular(8),
                        ),
                        child: const Text(
                          '已看过',
                          style: TextStyle(color: Colors.white, fontSize: 11),
                        ),
                      ),
                    ),
                  if (item.views.isNotEmpty || item.duration.isNotEmpty)
                    Align(
                      alignment: Alignment.bottomCenter,
                      child: Container(
                        padding: const EdgeInsets.fromLTRB(7, 12, 7, 4),
                        decoration: const BoxDecoration(
                          gradient: LinearGradient(
                            begin: Alignment.topCenter,
                            end: Alignment.bottomCenter,
                            colors: [Colors.transparent, Colors.black87],
                          ),
                        ),
                        child: Row(
                          children: [
                            if (item.views.isNotEmpty)
                              stat(Icons.play_circle_outline, item.views),
                            const Spacer(),
                            if (item.duration.isNotEmpty)
                              stat(Icons.schedule, item.duration),
                          ],
                        ),
                      ),
                    ),
                  if (playing)
                    ColoredBox(
                      color: Colors.black.withValues(alpha: .55),
                      child: Center(
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 12,
                            vertical: 6,
                          ),
                          decoration: BoxDecoration(
                            color: colors.primary.withValues(alpha: .85),
                            borderRadius: BorderRadius.circular(20),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(
                                Icons.play_circle_outline,
                                size: 16,
                                color: colors.onPrimary,
                              ),
                              const SizedBox(width: 4),
                              Text(
                                '现正播放',
                                style: TextStyle(
                                  color: colors.onPrimary,
                                  fontSize: 12,
                                  fontWeight: FontWeight.bold,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(10, 5, 10, 6),
              child: SizedBox(
                height: item.portrait ? 39 : 76,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      item.title,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                    if (!item.portrait) ...[
                      const Spacer(),
                      Text(
                        item.artist,
                        style: small,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                      Row(
                        children: [
                          if (item.rating.isNotEmpty)
                            Icon(
                              Icons.thumb_up_outlined,
                              size: 12,
                              color: colors.onSurfaceVariant,
                            ),
                          Text(item.rating, style: small),
                          const Spacer(),
                          Flexible(
                            child: Text(
                              item.date,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: small,
                            ),
                          ),
                        ],
                      ),
                    ],
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

int gridColumns(double width, [List<int> columns = const [2, 3, 4, 5]]) =>
    width <= 600
    ? columns[0]
    : width <= 900
    ? columns[1]
    : width <= 1200
    ? columns[2]
    : columns[3];

class VideoGrid extends StatelessWidget {
  const VideoGrid(
    this.items, {
    super.key,
    required this.onOpen,
    this.onLongPress,
    this.footer,
    this.controller,
    this.columns,
  });
  final List<VideoItem> items;
  final ValueChanged<VideoItem> onOpen;
  final ValueChanged<VideoItem>? onLongPress;
  final Widget? footer;
  final ScrollController? controller;
  final int? columns;
  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) {
      final saved = LibraryScope.maybeOf(context)?.searchColumns;
      final count =
          columns ??
          (saved == null
              ? gridColumns(box.maxWidth)
              : gridColumns(box.maxWidth, saved));
      final w = (box.maxWidth - 16 - (count - 1) * 8) / count;
      final item = items.firstOrNull;
      final height = item == null
          ? 1.0
          : w / VideoTile.ratio(item) + (item.portrait ? 50 : 87);
      return CustomScrollView(
        controller: controller,
        slivers: [
          SliverPadding(
            padding: const EdgeInsets.all(8),
            sliver: SliverGrid.builder(
              gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                crossAxisCount: count,
                crossAxisSpacing: 8,
                mainAxisSpacing: 8,
                mainAxisExtent: math.max(1, height),
              ),
              itemCount: items.length,
              itemBuilder: (_, index) => VideoTile(
                items[index],
                onTap: () => onOpen(items[index]),
                onLongPress: onLongPress == null
                    ? null
                    : () => onLongPress!(items[index]),
              ),
            ),
          ),
          if (footer != null) SliverToBoxAdapter(child: footer),
        ],
      );
    },
  );
}

class PagedVideos extends StatefulWidget {
  const PagedVideos({
    super.key,
    required this.load,
    required this.onOpen,
    this.onRemove,
    this.removeAction = '移除',
    this.header,
  });
  final Future<List<VideoItem>> Function(int page) load;
  final ValueChanged<VideoItem> onOpen;

  /// When set, long press or right click offers to remove a video.
  final Future<void> Function(VideoItem)? onRemove;
  final String removeAction;
  final Widget? header;
  @override
  State<PagedVideos> createState() => _PagedVideosState();
}

class _PagedVideosState extends State<PagedVideos> {
  final items = <VideoItem>[];
  final seen = <String>{};
  final scroll = ScrollController();
  int page = 0;
  bool loading = false, done = false;
  Object? error;
  @override
  void initState() {
    super.initState();
    scroll.addListener(_onScroll);
    _load();
  }

  void _onScroll() {
    if (scroll.position.extentAfter < 250 && error == null) _load();
  }

  Future<void> _load() async {
    if (loading || done) return;
    setState(() {
      loading = true;
      error = null;
    });
    try {
      final next = await widget.load(page + 1);
      if (!mounted) return;
      final fresh = next.where((e) => seen.add(e.id)).toList();
      setState(() {
        items.addAll(fresh);
        done = fresh.isEmpty;
        page++;
      });
    } catch (e) {
      if (mounted) setState(() => error = e);
    } finally {
      if (mounted) setState(() => loading = false);
    }
  }

  Future<void> _remove(VideoItem item) async {
    final remove = widget.onRemove!;
    final ok = await confirmAction(
      context,
      '${widget.removeAction}这部影片？',
      content: item.title,
      action: widget.removeAction,
      destructive: true,
    );
    if (!ok || !mounted) return;
    try {
      await remove(item);
      if (!mounted) return;
      setState(() {
        items.removeWhere((e) => e.id == item.id);
        seen.remove(item.id);
      });
      showMessage(context, '已${widget.removeAction}');
    } catch (e) {
      if (mounted) showMessage(context, errorMessage(e));
    }
  }

  @override
  void dispose() {
    scroll.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final header = widget.header;
    Widget body;
    if (items.isEmpty) {
      body = error != null
          ? MessageView(errorMessage(error!), onRetry: _load)
          : done
          ? const MessageView('暂无视频')
          : const Center(child: CircularProgressIndicator());
    } else {
      body = _grid(context);
    }
    if (header == null) return body;
    return Column(
      children: [
        header,
        Expanded(child: body),
      ],
    );
  }

  Widget _grid(BuildContext context) {
    return VideoGrid(
      items,
      onOpen: widget.onOpen,
      onLongPress: widget.onRemove == null ? null : _remove,
      controller: scroll,
      footer: Center(
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: loading
              ? const CircularProgressIndicator()
              : done
              ? Text('已加载全部', style: Theme.of(context).textTheme.bodySmall)
              : TextButton(
                  onPressed: _load,
                  child: Text(error == null ? '加载更多' : '加载失败，重试'),
                ),
        ),
      ),
    );
  }
}

/// A horizontal row of [VideoTile]s with hover arrows for mouse users.
class VideoShelf extends StatefulWidget {
  const VideoShelf(
    this.videos, {
    super.key,
    required this.cardWidth,
    required this.onOpen,
    this.playingId,
  });
  final List<VideoItem> videos;
  final double cardWidth;
  final ValueChanged<VideoItem> onOpen;

  /// The video on screen: marked as playing and centred when first shown.
  final String? playingId;
  @override
  State<VideoShelf> createState() => _VideoShelfState();
}

class _VideoShelfState extends State<VideoShelf> {
  late final controller = ScrollController(
    initialScrollOffset: _initialOffset(),
  );

  double _initialOffset() {
    final index = widget.videos.indexWhere((v) => v.id == widget.playingId);
    if (index <= 0) return 0;
    // Keeps one card before it in view; scrolling clamps past the end.
    return (index - 1) * (widget.cardWidth + 8);
  }

  bool hovering = false;
  @override
  void dispose() {
    controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    void slide(int direction) => controller.animateTo(
      (controller.offset + direction * (widget.cardWidth + 8) * 2)
          .clamp(0, controller.position.maxScrollExtent)
          .toDouble(),
      duration: const Duration(milliseconds: 220),
      curve: Curves.easeOut,
    );
    return MouseRegion(
      onEnter: (_) => setState(() => hovering = true),
      onExit: (_) => setState(() => hovering = false),
      child: Stack(
        children: [
          ScrollConfiguration(
            behavior: ScrollConfiguration.of(context).copyWith(
              scrollbars: false,
              dragDevices: {
                PointerDeviceKind.mouse,
                PointerDeviceKind.touch,
                PointerDeviceKind.trackpad,
              },
            ),
            child: ListView.separated(
              controller: controller,
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: 16),
              itemCount: widget.videos.length,
              separatorBuilder: (_, _) => const SizedBox(width: 8),
              itemBuilder: (_, i) {
                final video = widget.videos[i];
                return SizedBox(
                  width: widget.cardWidth,
                  child: VideoTile(
                    video,
                    playing: video.id == widget.playingId,
                    onTap: () => widget.onOpen(video),
                  ),
                );
              },
            ),
          ),
          if (hovering &&
              controller.hasClients &&
              controller.position.maxScrollExtent > 0)
            for (final direction in [-1, 1])
              Align(
                alignment: direction < 0
                    ? Alignment.centerLeft
                    : Alignment.centerRight,
                child: IconButton.filledTonal(
                  tooltip: direction < 0 ? '向左滚动' : '向右滚动',
                  onPressed: () => slide(direction),
                  icon: Icon(
                    direction < 0 ? Icons.chevron_left : Icons.chevron_right,
                  ),
                ),
              ),
        ],
      ),
    );
  }
}

/// Tag chips that fold to [collapsedLines] rows, ending with an arrow that
/// unfolds them, as the original's tag group does.
class CollapsibleTags extends StatefulWidget {
  const CollapsibleTags(
    this.tags, {
    super.key,
    required this.onTap,
    this.collapsedLines = 2,
  });
  final List<String> tags;
  final ValueChanged<String> onTap;
  final int collapsedLines;
  @override
  State<CollapsibleTags> createState() => _CollapsibleTagsState();
}

class _CollapsibleTagsState extends State<CollapsibleTags> {
  bool expanded = false;

  @override
  void didUpdateWidget(CollapsibleTags old) {
    super.didUpdateWidget(old);
    if (!listEquals(old.tags, widget.tags)) expanded = false;
  }

  @override
  Widget build(BuildContext context) => AnimatedSize(
    duration: const Duration(milliseconds: 240),
    alignment: Alignment.topCenter,
    child: _TagFlow(
      lines: widget.collapsedLines,
      expanded: expanded,
      children: [
        for (final tag in widget.tags)
          ActionChip(label: Text(tag), onPressed: () => widget.onTap(tag)),
        IconButton(
          tooltip: expanded ? '收起' : '展开',
          onPressed: () => setState(() => expanded = !expanded),
          icon: AnimatedRotation(
            turns: expanded ? .5 : 0,
            duration: const Duration(milliseconds: 240),
            child: const Icon(Icons.keyboard_arrow_down),
          ),
        ),
      ],
    ),
  );
}

/// Lays chips out in rows; the last child is the fold toggle, shown only
/// when the chips need more than the collapsed rows.
class _TagFlow extends MultiChildRenderObjectWidget {
  const _TagFlow({
    required this.lines,
    required this.expanded,
    required super.children,
  });

  /// Rows shown while folded.
  final int lines;
  final bool expanded;

  @override
  RenderObject createRenderObject(BuildContext context) =>
      _RenderTagFlow(lines, expanded);

  @override
  void updateRenderObject(BuildContext context, _RenderTagFlow renderObject) {
    renderObject
      ..lines = lines
      ..expanded = expanded;
  }
}

class _TagFlowData extends ContainerBoxParentData<RenderBox> {
  bool shown = false;
}

class _RenderTagFlow extends RenderBox
    with
        ContainerRenderObjectMixin<RenderBox, _TagFlowData>,
        RenderBoxContainerDefaultsMixin<RenderBox, _TagFlowData> {
  _RenderTagFlow(this._lines, this._expanded);

  static const _spacing = 8.0;

  int _lines;
  set lines(int value) {
    if (value == _lines) return;
    _lines = value;
    markNeedsLayout();
  }

  bool _expanded;
  set expanded(bool value) {
    if (value == _expanded) return;
    _expanded = value;
    markNeedsLayout();
  }

  @override
  void setupParentData(RenderBox child) {
    if (child.parentData is! _TagFlowData) child.parentData = _TagFlowData();
  }

  /// Positions [boxes] in rows [width] wide; returns the offsets, the
  /// number of rows and the height.
  (List<Offset>, int, double) _flow(List<RenderBox> boxes, double width) {
    final offsets = <Offset>[];
    var x = 0.0, y = 0.0, line = 0.0, lines = boxes.isEmpty ? 0 : 1;
    for (final box in boxes) {
      final size = box.size;
      if (x > 0 && x + size.width > width) {
        y += line + _spacing;
        x = 0;
        line = 0;
        lines++;
      }
      offsets.add(Offset(x, y));
      line = math.max(line, size.height);
      x += size.width + _spacing;
    }
    return (offsets, lines, boxes.isEmpty ? 0 : y + line);
  }

  @override
  void performLayout() {
    final width = constraints.maxWidth;
    final children = getChildrenAsList();
    for (final child in children) {
      child.layout(BoxConstraints(maxWidth: width), parentUsesSize: true);
      (child.parentData! as _TagFlowData).shown = false;
    }
    if (children.isEmpty) {
      size = constraints.smallest;
      return;
    }
    final chips = children.sublist(0, children.length - 1);
    final toggle = children.last;
    var shown = chips;
    if (_flow(chips, width).$2 > _lines) {
      // Folded: as many chips as fit in the rows together with the toggle.
      var count = chips.length;
      while (!_expanded &&
          count > 0 &&
          _flow([...chips.take(count), toggle], width).$2 > _lines) {
        count--;
      }
      shown = [...chips.take(count), toggle];
    }
    final (offsets, _, height) = _flow(shown, width);
    for (var i = 0; i < shown.length; i++) {
      final data = shown[i].parentData! as _TagFlowData;
      data
        ..shown = true
        ..offset = offsets[i];
    }
    size = constraints.constrain(Size(width, height));
  }

  @override
  void paint(PaintingContext context, Offset offset) {
    for (final child in getChildrenAsList()) {
      final data = child.parentData! as _TagFlowData;
      if (data.shown) context.paintChild(child, data.offset + offset);
    }
  }

  @override
  bool hitTestChildren(BoxHitTestResult result, {required Offset position}) {
    for (final child in getChildrenAsList().reversed) {
      final data = child.parentData! as _TagFlowData;
      if (!data.shown) continue;
      final hit = result.addWithPaintOffset(
        offset: data.offset,
        position: position,
        hitTest: (result, transformed) =>
            child.hitTest(result, position: transformed),
      );
      if (hit) return true;
    }
    return false;
  }

  @override
  void visitChildrenForSemantics(RenderObjectVisitor visitor) {
    for (final child in getChildrenAsList()) {
      if ((child.parentData! as _TagFlowData).shown) visitor(child);
    }
  }
}
