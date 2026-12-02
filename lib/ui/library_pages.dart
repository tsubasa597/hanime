import 'package:material_ui/material_ui.dart';

import '../data/catalog.dart';
import '../data/session.dart';
import 'search.dart';
import 'watch.dart';
import 'widgets.dart';

Future<void> editCookie(BuildContext context, LibraryState library) =>
    showDialog<void>(context: context, builder: (_) => _CookieDialog(library));

class _CookieDialog extends StatefulWidget {
  const _CookieDialog(this.library);
  final LibraryState library;
  @override
  State<_CookieDialog> createState() => _CookieDialogState();
}

class _CookieDialogState extends State<_CookieDialog> {
  final input = TextEditingController();
  bool busy = false, hidden = true;
  String? error;
  Future<void> _submit({bool logout = false}) async {
    setState(() {
      busy = true;
      error = null;
    });
    try {
      if (logout) {
        await widget.library.logout();
      } else {
        await widget.library.login(input.text);
      }
      if (mounted) Navigator.pop(context);
    } catch (e) {
      if (mounted) {
        setState(() {
          busy = false;
          error = e is SiteError
              ? e.message
              : (logout ? '无法清除系统凭据。' : errorMessage(e));
        });
      }
    }
  }

  @override
  void dispose() {
    input.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: !busy,
    child: AlertDialog(
      scrollable: true,
      title: const Text('手动填写 Cookie'),
      content: SizedBox(
        width: 440,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('填写当前站点 ${widget.library.api.host} 的 Cookie。'),
            const SizedBox(height: 14),
            TextField(
              controller: input,
              obscureText: hidden,
              autocorrect: false,
              enableSuggestions: false,
              autofocus: true,
              enabled: !busy,
              onChanged: (_) => setState(() {}),
              onSubmitted: input.text.trim().isEmpty ? null : (_) => _submit(),
              decoration: InputDecoration(
                labelText: 'Cookie',
                hintText: 'name=value; name2=value2',
                border: const OutlineInputBorder(),
                suffixIcon: IconButton(
                  tooltip: hidden ? '显示' : '隐藏',
                  icon: Icon(
                    hidden
                        ? Icons.visibility_outlined
                        : Icons.visibility_off_outlined,
                  ),
                  onPressed: () => setState(() => hidden = !hidden),
                ),
              ),
            ),
            if (error != null)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Text(
                  error!,
                  style: TextStyle(color: Theme.of(context).colorScheme.error),
                ),
              ),
            if (busy)
              const Padding(
                padding: EdgeInsets.only(top: 12),
                child: LinearProgressIndicator(),
              ),
          ],
        ),
      ),
      actions: [
        if (widget.library.api.cookie.isNotEmpty)
          TextButton(
            onPressed: busy ? null : () => _submit(logout: true),
            child: const Text('退出登录'),
          ),
        TextButton(
          onPressed: busy ? null : () => Navigator.pop(context),
          child: const Text('取消'),
        ),
        FilledButton(
          onPressed: busy || input.text.trim().isEmpty ? null : _submit,
          child: const Text('验证并保存'),
        ),
      ],
    ),
  );
}

class CollectionPage extends StatefulWidget {
  const CollectionPage(
    this.library,
    this.title,
    this.kind, {
    super.key,
    this.playlist,
  });
  final LibraryState library;
  final String title, kind;
  final String? playlist;
  @override
  State<CollectionPage> createState() => _CollectionPageState();
}

class _CollectionPageState extends State<CollectionPage> {
  Future<List<PlaylistItem>>? lists;
  late String title = widget.title;
  String token = '', description = '';
  void _open(VideoItem v) => openWatch(context, widget.library, v.id);

  Future<void> _openPlaylist(PlaylistItem list) async {
    await Navigator.push(
      context,
      MaterialPageRoute<void>(
        builder: (_) => CollectionPage(
          widget.library,
          list.title,
          'playlist',
          playlist: list.id,
        ),
      ),
    );
    // Titles, counts and covers may have changed inside the playlist.
    if (mounted) setState(() => lists = null);
  }

  Future<void> _editPlaylist() async {
    final result = await showDialog<(String, String)>(
      context: context,
      builder: (_) => PlaylistDialog(
        heading: '编辑播放清单',
        title: title,
        description: description,
      ),
    );
    if (result == null || !mounted) return;
    try {
      await widget.library.api.editPlaylist(
        widget.playlist!,
        token,
        title: result.$1,
        description: result.$2,
      );
      if (!mounted) return;
      setState(() {
        title = result.$1;
        description = result.$2;
      });
      showMessage(context, '已保存');
    } catch (e) {
      if (mounted) showMessage(context, errorMessage(e));
    }
  }

  Future<void> _deletePlaylist() async {
    final ok = await confirmAction(
      context,
      '删除播放清单？',
      content: '「$title」将被删除，清单中的影片不受影响。',
      action: '删除',
      destructive: true,
    );
    if (!ok || !mounted) return;
    try {
      await widget.library.api.editPlaylist(
        widget.playlist!,
        token,
        title: title,
        description: description,
        delete: true,
      );
      if (mounted) Navigator.pop(context);
    } catch (e) {
      if (mounted) showMessage(context, errorMessage(e));
    }
  }

  Future<void> _forget(VideoItem v) async {
    final ok = await confirmAction(
      context,
      '删除这条观看记录？',
      content: v.title,
      action: '删除',
      destructive: true,
    );
    if (ok) await widget.library.forgetVideo(v.id);
    if (mounted) setState(() {});
  }

  Future<void> _clearHistory() async {
    final ok = await confirmAction(
      context,
      '清空观看记录？',
      content: '将删除本机在 ${widget.library.api.host} 的全部观看记录。',
      action: '清空',
      destructive: true,
    );
    if (ok) await widget.library.clearHistory();
    if (mounted) setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final library = widget.library;
    Widget accountContent(HomeFeed home) {
      final user = home.account;
      if (user == null) {
        return MessageView(
          '请先登录以查看${widget.title}',
          action: '填写 Cookie',
          onRetry: () => editCookie(context, library),
        );
      }
      if (widget.kind == 'playlists') {
        return LoadView(
          future: lists ??= library.api.playlists(user.id),
          retry: () => setState(() => lists = null),
          buildData: (items) {
            if (items.isEmpty) return const MessageView('暂无播放清单');
            return GridView.extent(
              maxCrossAxisExtent: 228,
              childAspectRatio: 1.4,
              padding: const EdgeInsets.all(12),
              mainAxisSpacing: 8,
              crossAxisSpacing: 8,
              children: [
                for (final list in items)
                  Material(
                    color: Theme.of(context).colorScheme.surfaceContainerLow,
                    clipBehavior: Clip.antiAlias,
                    borderRadius: BorderRadius.circular(18),
                    child: InkWell(
                      onTap: () => _openPlaylist(list),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Expanded(
                            child: Stack(
                              fit: StackFit.expand,
                              children: [
                                Cover(list.cover),
                                if (list.count.isNotEmpty)
                                  Positioned(
                                    right: 4,
                                    bottom: 4,
                                    child: ColoredBox(
                                      color: Colors.black54,
                                      child: Padding(
                                        padding: const EdgeInsets.symmetric(
                                          horizontal: 4,
                                        ),
                                        child: Text(
                                          list.count,
                                          style: const TextStyle(
                                            color: Colors.white,
                                          ),
                                        ),
                                      ),
                                    ),
                                  ),
                              ],
                            ),
                          ),
                          Padding(
                            padding: const EdgeInsets.all(8),
                            child: Text(
                              list.title,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
              ],
            );
          },
        );
      }
      final path = switch (widget.kind) {
        'subscriptions' => '/subscriptions',
        'playlist' => '/playlist',
        _ => '/user/${user.id}/${widget.kind}',
      };
      final api = library.api;
      final (remove, action) = switch (widget.kind) {
        'saves' => (
          (VideoItem v) => api.removeFromList('saves', v.id, token),
          '移除',
        ),
        'likes' => ((VideoItem v) => api.unlike(v.id, user.id, token), '取消喜欢'),
        'playlist' => (
          (VideoItem v) => api.removeFromList(widget.playlist!, v.id, token),
          '移出清单',
        ),
        _ => (null, '移除'),
      };
      return PagedVideos(
        load: (page) async {
          final result = await api.listPage(path, page, {
            if (widget.playlist != null) 'list': widget.playlist,
          });
          if (page == 1 && mounted) {
            setState(() {
              token = result.token;
              description = result.description;
            });
          }
          return result.videos;
        },
        onOpen: _open,
        onRemove: remove,
        removeAction: action,
        header: widget.kind == 'playlist' && description.isNotEmpty
            ? Padding(
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
                child: Align(
                  alignment: Alignment.centerLeft,
                  child: Text(
                    description,
                    style: Theme.of(context).textTheme.bodyMedium,
                  ),
                ),
              )
            : null,
      );
    }

    final local = widget.kind == 'history';
    final editable = widget.kind == 'playlist' && token.isNotEmpty;
    return Scaffold(
      appBar: AppBar(
        title: Text(title),
        actions: [
          if (editable) ...[
            IconButton(
              tooltip: '编辑清单',
              icon: const Icon(Icons.edit_outlined),
              onPressed: _editPlaylist,
            ),
            IconButton(
              tooltip: '删除清单',
              icon: const Icon(Icons.delete_outline),
              onPressed: _deletePlaylist,
            ),
          ],
          if (local && library.history.isNotEmpty)
            IconButton(
              tooltip: '清空观看记录',
              icon: const Icon(Icons.delete_sweep_outlined),
              onPressed: _clearHistory,
            ),
        ],
      ),
      body: local
          ? (library.history.isEmpty
                ? const MessageView('暂无观看记录')
                : VideoGrid(
                    library.history.map((e) => e.video).toList(),
                    onOpen: (v) async {
                      await openWatch(context, library, v.id);
                      if (mounted) setState(() {});
                    },
                    onLongPress: _forget,
                  ))
          : (library.api.cookie.isEmpty
                ? MessageView(
                    '请先登录以查看${widget.title}',
                    action: '填写 Cookie',
                    onRetry: () => editCookie(context, library),
                  )
                : LoadView(
                    future: library.home,
                    retry: () => setState(library.refreshHome),
                    buildData: accountContent,
                  )),
    );
  }
}

class PreviewsPage extends StatefulWidget {
  const PreviewsPage(this.library, {super.key});
  final LibraryState library;
  @override
  State<PreviewsPage> createState() => _PreviewsPageState();
}

class _PreviewsPageState extends State<PreviewsPage> {
  var month = DateTime.now();
  late var data = widget.library.api.previews(month);
  void _move(int delta) => setState(() {
    month = DateTime(month.year, month.month + delta);
    data = widget.library.api.previews(month);
  });
  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('新番预览')),
    body: Column(
      children: [
        Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            IconButton(
              onPressed: () => _move(-1),
              tooltip: '上个月',
              icon: const Icon(Icons.chevron_left),
            ),
            Text('${month.year} 年 ${month.month} 月'),
            IconButton(
              onPressed: () => _move(1),
              tooltip: '下个月',
              icon: const Icon(Icons.chevron_right),
            ),
          ],
        ),
        Expanded(
          child: LoadView(
            future: data,
            retry: () => _move(0),
            buildData: (items) => items.isEmpty
                ? const MessageView('本月暂无预览')
                : ListView.builder(
                    padding: const EdgeInsets.all(12),
                    itemCount: items.length,
                    itemBuilder: (_, i) {
                      final item = items[i];
                      return Card(
                        child: ListTile(
                          leading: SizedBox(
                            width: 76,
                            child: Cover(item.cover),
                          ),
                          title: Text(item.title),
                          subtitle: Text(
                            [
                              item.brand,
                              item.date,
                              item.description,
                            ].where((s) => s.isNotEmpty).join('\n'),
                            maxLines: 3,
                            overflow: TextOverflow.ellipsis,
                          ),
                          onTap: () => openSearch(
                            context,
                            widget.library,
                            text: item.title,
                          ),
                        ),
                      );
                    },
                  ),
          ),
        ),
      ],
    ),
  );
}

class CheckInPage extends StatefulWidget {
  const CheckInPage(this.library, {super.key});
  final LibraryState library;
  @override
  State<CheckInPage> createState() => _CheckInPageState();
}

class _CheckInPageState extends State<CheckInPage> {
  DateTime date = DateTime.now();
  @override
  Widget build(BuildContext context) {
    final day = date.toIso8601String().split('T').first;
    final records = widget.library.checkIns(day);
    Future<void> save(List<String> updated) async {
      await widget.library.setCheckIns(day, updated);
      if (mounted) setState(() {});
    }

    return Scaffold(
      appBar: AppBar(title: const Text('冲了么')),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 560),
          child: ListView(
            padding: const EdgeInsets.all(16),
            children: [
              CalendarDatePicker(
                initialDate: date,
                firstDate: DateTime(2000),
                lastDate: DateTime.now(),
                onDateChanged: (d) => setState(() => date = d),
              ),
              Text(day, style: Theme.of(context).textTheme.titleLarge),
              Wrap(
                spacing: 6,
                children: [
                  for (final type in ['自慰', '梦遗', '做爱', '口交', '其它'])
                    ActionChip(
                      label: Text(type),
                      onPressed: () => save([...records, type]),
                    ),
                ],
              ),
              for (var i = 0; i < records.length; i++)
                ListTile(
                  title: Text(records[i]),
                  trailing: IconButton(
                    tooltip: '删除记录',
                    icon: const Icon(Icons.delete_outline),
                    onPressed: () => save([...records]..removeAt(i)),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Collects a playlist title and description; pops `(title, description)`.
class PlaylistDialog extends StatefulWidget {
  const PlaylistDialog({
    super.key,
    required this.heading,
    this.title = '',
    this.description = '',
  });
  final String heading, title, description;
  @override
  State<PlaylistDialog> createState() => _PlaylistDialogState();
}

class _PlaylistDialogState extends State<PlaylistDialog> {
  late final title = TextEditingController(text: widget.title);
  late final description = TextEditingController(text: widget.description);

  @override
  void dispose() {
    title.dispose();
    description.dispose();
    super.dispose();
  }

  void _submit() {
    final name = title.text.trim();
    if (name.isEmpty) return;
    Navigator.pop(context, (name, description.text.trim()));
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: Text(widget.heading),
    content: SizedBox(
      width: 400,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          TextField(
            controller: title,
            autofocus: true,
            maxLength: 50,
            decoration: const InputDecoration(labelText: '标题'),
            onChanged: (_) => setState(() {}),
            onSubmitted: (_) => _submit(),
          ),
          TextField(
            controller: description,
            maxLines: 3,
            minLines: 1,
            maxLength: 200,
            decoration: const InputDecoration(labelText: '简介（可选）'),
          ),
        ],
      ),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('取消'),
      ),
      TextButton(
        onPressed: title.text.trim().isEmpty ? null : _submit,
        child: const Text('保存'),
      ),
    ],
  );
}
