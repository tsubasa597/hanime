import 'dart:async';
import 'dart:math' as math;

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
  });
  final VideoItem item;
  final VoidCallback onTap;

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
        onTap: onTap,
        onLongPress: onLongPress,
        onSecondaryTap: onLongPress,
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
