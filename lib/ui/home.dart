import 'dart:math' as math;

import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../data/catalog.dart';
import '../data/session.dart';
import 'library_pages.dart';
import 'search.dart';
import 'settings.dart';
import 'watch.dart';
import 'widgets.dart';

class HomePage extends StatelessWidget {
  const HomePage(this.library, {super.key});
  final LibraryState library;
  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (_, box) {
      final permanent = box.maxWidth >= 840;
      return CallbackShortcuts(
        bindings: {
          const SingleActivator(LogicalKeyboardKey.f5): library.refreshHome,
          const SingleActivator(LogicalKeyboardKey.keyK, control: true): () =>
              openSearch(context, library),
          const SingleActivator(LogicalKeyboardKey.keyK, meta: true): () =>
              openSearch(context, library),
        },
        child: Focus(
          autofocus: true,
          child: FutureBuilder(
            future: library.home,
            builder: (context, snapshot) {
              final feed = snapshot.connectionState == ConnectionState.done
                  ? snapshot.data
                  : null;
              Widget sidebar() => _Sidebar(library, feed, permanent: permanent);
              final colors = Theme.of(context).colorScheme;
              final content = Scaffold(
                drawer: permanent ? null : Drawer(width: 280, child: sidebar()),
                appBar: AppBar(
                  toolbarHeight: 64,
                  titleSpacing: permanent ? 16 : null,
                  title: Text.rich(
                    TextSpan(
                      style: TextStyle(
                        fontSize: 20,
                        fontWeight: FontWeight.bold,
                        color: colors.onSurface,
                      ),
                      children: [
                        TextSpan(
                          text: 'H',
                          style: TextStyle(color: colors.primary),
                        ),
                        const TextSpan(text: 'an1me'),
                        TextSpan(
                          text: 'Viewer',
                          style: TextStyle(
                            fontWeight: FontWeight.normal,
                            color: colors.onSurfaceVariant,
                          ),
                        ),
                      ],
                    ),
                  ),
                  actions: [
                    IconButton(
                      tooltip: '搜索',
                      icon: const Icon(Icons.search),
                      onPressed: () => openSearch(context, library),
                    ),
                    IconButton(
                      tooltip: '新番预览',
                      icon: const Icon(Icons.calendar_month_outlined),
                      onPressed: () => Navigator.push(
                        context,
                        MaterialPageRoute<void>(
                          builder: (_) => PreviewsPage(library),
                        ),
                      ),
                    ),
                  ],
                ),
                body: Column(
                  children: [
                    if (library.storageError != null)
                      Padding(
                        padding: const EdgeInsets.all(8),
                        child: Text(library.storageError!),
                      ),
                    Expanded(
                      child: feed != null
                          ? _HomeFeed(library, feed, wide: permanent)
                          : snapshot.hasError &&
                                snapshot.connectionState == ConnectionState.done
                          ? MessageView(
                              errorMessage(snapshot.error!),
                              onRetry: library.refreshHome,
                            )
                          : const Center(child: CircularProgressIndicator()),
                    ),
                  ],
                ),
              );
              return permanent
                  ? Row(
                      children: [
                        SizedBox(width: 280, child: sidebar()),
                        Expanded(child: content),
                      ],
                    )
                  : content;
            },
          ),
        ),
      );
    },
  );
}

class _Sidebar extends StatelessWidget {
  const _Sidebar(this.library, this.feed, {required this.permanent});
  final LibraryState library;
  final HomeFeed? feed;
  final bool permanent;
  @override
  Widget build(BuildContext context) {
    final account = feed?.account;
    final guestName = library.api.cookie.isEmpty
        ? '未登录'
        : (feed == null ? '会话待确认' : '登录已过期');
    final nav = Navigator.of(context);
    final colors = Theme.of(context).colorScheme;
    void open(Widget page) {
      if (!permanent) nav.pop();
      nav.push(MaterialPageRoute<void>(builder: (_) => page));
    }

    Widget dest(
      String title,
      IconData icon,
      VoidCallback tap, {
      bool selected = false,
    }) => Padding(
      padding: const EdgeInsets.symmetric(horizontal: 12),
      child: Material(
        color: selected ? colors.secondaryContainer : Colors.transparent,
        borderRadius: BorderRadius.circular(28),
        child: ListTile(
          shape: const StadiumBorder(),
          minTileHeight: 56,
          leading: Icon(icon, size: 22),
          title: Text(title, style: const TextStyle(fontSize: 16)),
          onTap: tap,
        ),
      ),
    );
    Widget label(String text) => Padding(
      padding: const EdgeInsets.fromLTRB(28, 8, 12, 10),
      child: Text(text, style: Theme.of(context).textTheme.titleSmall),
    );
    return Material(
      color: colors.surfaceContainerLow,
      child: SafeArea(
        child: ListView(
          padding: EdgeInsets.zero,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 16, 12, 16),
              child: Material(
                color: colors.surfaceContainer,
                borderRadius: BorderRadius.circular(28),
                clipBehavior: Clip.antiAlias,
                child: InkWell(
                  onTap: () => editCookie(context, library),
                  child: SizedBox(
                    height: 132,
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 14),
                      child: Row(
                        children: [
                          SizedBox.square(
                            dimension: 56,
                            child: ClipOval(
                              child: Cover(account?.avatar ?? '', avatar: true),
                            ),
                          ),
                          const SizedBox(width: 14),
                          Expanded(
                            child: Column(
                              mainAxisAlignment: MainAxisAlignment.center,
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  account?.name ?? guestName,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: Theme.of(context).textTheme.titleLarge,
                                ),
                                const SizedBox(height: 8),
                                Text(
                                  'https://${library.api.host}/',
                                  style: Theme.of(context).textTheme.bodySmall,
                                ),
                              ],
                            ),
                          ),
                          PopupMenuButton<String>(
                            tooltip: '切换站点',
                            onSelected: library.switchSite,
                            itemBuilder: (_) => [
                              for (final host in siteHosts)
                                CheckedPopupMenuItem(
                                  value: host,
                                  checked: host == library.api.host,
                                  child: Text(host),
                                ),
                            ],
                            child: SizedBox(
                              width: 50,
                              child: Column(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  const Icon(Icons.swap_horiz),
                                  const SizedBox(height: 3),
                                  Text(
                                    '切换站点',
                                    textAlign: TextAlign.center,
                                    style: Theme.of(context)
                                        .textTheme
                                        .labelSmall,
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
            dest('首页', Icons.home_outlined, () {
              if (!permanent) nav.pop();
              library.refreshHome();
            }, selected: true),
            dest(
              '设置',
              Icons.settings_outlined,
              () => open(SettingsPage(library)),
            ),
            dest(
              '冲了么',
              Icons.thumb_up_alt_outlined,
              () => open(CheckInPage(library)),
            ),
            const Divider(),
            label('我的清单'),
            for (final (title, icon, kind) in [
              ('稍后观看', Icons.schedule, 'saves'),
              ('喜欢的影片', Icons.favorite_border, 'likes'),
              ('播放清单', Icons.format_list_bulleted, 'playlists'),
              ('我的订阅', Icons.bookmark_add_outlined, 'subscriptions'),
            ])
              dest(
                title,
                icon,
                () => open(CollectionPage(library, title, kind)),
              ),
            const Divider(),
            label('影片'),
            dest(
              '观看记录',
              Icons.history,
              () => open(CollectionPage(library, '观看记录', 'history')),
            ),
            const SizedBox(height: 16),
          ],
        ),
      ),
    );
  }
}

class _HomeFeed extends StatelessWidget {
  const _HomeFeed(this.library, this.feed, {required this.wide});
  final LibraryState library;
  final HomeFeed feed;
  final bool wide;
  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final width = MediaQuery.sizeOf(context).width;
    final counts = library.cardCounts;
    final count = width < 350
        ? counts[0]
        : width < 600
        ? counts[1]
        : width < 840
        ? counts[2]
        : counts[3];
    final sections = library.arrange(feed.sections);
    final cardWidth = (width - 32 - 8 * (count - 1)) / count;
    final banner = feed.banner;
    return RefreshIndicator(
      onRefresh: () async {
        library.refreshHome();
        await library.home.then<void>((_) {}, onError: (_, _) {});
      },
      child: ListView(
        padding: const EdgeInsets.only(bottom: 16),
        children: [
          if (banner != null)
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 8, 12, 4),
              child: LayoutBuilder(
                builder: (_, box) => ClipRRect(
                  borderRadius: BorderRadius.circular(12),
                  child: SizedBox(
                    height: wide
                        ? math.min(240, box.maxWidth * 9 / 21)
                        : box.maxWidth * 9 / 16,
                    child: Stack(
                      fit: StackFit.expand,
                      children: [
                        Cover(banner.image),
                        const DecoratedBox(
                          decoration: BoxDecoration(
                            gradient: LinearGradient(
                              begin: Alignment.topCenter,
                              end: Alignment.bottomCenter,
                              colors: [Colors.transparent, Colors.black87],
                              stops: [.4, 1],
                            ),
                          ),
                        ),
                        Positioned(
                          left: 16,
                          bottom: 14,
                          right: 16,
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                banner.title,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  color: Colors.white,
                                  fontSize: 22,
                                  fontWeight: FontWeight.bold,
                                ),
                              ),
                              if (banner.subtitle.isNotEmpty)
                                Text(
                                  banner.subtitle,
                                  maxLines: 2,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(
                                    color: Colors.white70,
                                    fontSize: 12,
                                  ),
                                ),
                            ],
                          ),
                        ),
                        if (banner.video != null)
                          Positioned.fill(
                            child: Material(
                              color: Colors.transparent,
                              child: InkWell(
                                onTap: () =>
                                    openWatch(context, library, banner.video!),
                                child: Semantics(
                                  label: banner.title,
                                  button: true,
                                ),
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          Container(
            margin: const EdgeInsets.symmetric(horizontal: 12, vertical: 5),
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: colors.secondaryContainer,
              borderRadius: BorderRadius.circular(12),
            ),
            child: const Text(
              '请勿在公开平台宣传、搬运或引流。本应用免费开源，仅限 18 岁以上使用。',
              style: TextStyle(fontSize: 12),
            ),
          ),
          for (final section in sections)
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(12, 3, 12, 0),
                  child: Row(
                    children: [
                      Expanded(
                        child: Text(
                          section.title,
                          style: const TextStyle(
                            fontSize: 17,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                      ),
                      TextButton(
                        onPressed: () => openSearch(
                          context,
                          library,
                          filters: section.filters,
                        ),
                        child: const Text('更多'),
                      ),
                    ],
                  ),
                ),
                SizedBox(
                  height:
                      cardWidth / VideoTile.ratio(section.videos.first) +
                      (section.videos.first.portrait ? 50 : 87),
                  child: _Shelf(
                    section,
                    cardWidth: cardWidth,
                    onOpen: (video) => openWatch(context, library, video.id),
                  ),
                ),
              ],
            ),
          if (sections.isEmpty)
            const Padding(
              padding: EdgeInsets.all(32),
              child: MessageView('首页暂无视频'),
            ),
        ],
      ),
    );
  }
}

class _Shelf extends StatefulWidget {
  const _Shelf(this.section, {required this.cardWidth, required this.onOpen});
  final Section section;
  final double cardWidth;
  final ValueChanged<VideoItem> onOpen;
  @override
  State<_Shelf> createState() => _ShelfState();
}

class _ShelfState extends State<_Shelf> {
  final controller = ScrollController();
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
              itemCount: widget.section.videos.length,
              separatorBuilder: (_, _) => const SizedBox(width: 8),
              itemBuilder: (_, i) {
                final video = widget.section.videos[i];
                return SizedBox(
                  width: widget.cardWidth,
                  child: VideoTile(video, onTap: () => widget.onOpen(video)),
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
