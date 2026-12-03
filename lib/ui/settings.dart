import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../data/session.dart';
import '../player/mpv_log.dart';
import 'library_pages.dart';
import 'widgets.dart';

class SettingsPage extends StatelessWidget {
  const SettingsPage(this.library, {super.key});
  final LibraryState library;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: library,
    builder: (context, _) => Scaffold(
      appBar: AppBar(title: const Text('设置')),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 760),
          child: ListView(
            padding: const EdgeInsets.all(12),
            children: [
              _Group('通用', [
                ListTile(
                  leading: const Icon(Icons.person_outline),
                  title: const Text('账号'),
                  subtitle: Text(library.api.host),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: () => editCookie(context, library),
                ),
                _Choice(
                  icon: Icons.dark_mode_outlined,
                  title: '外观',
                  value: library.theme,
                  options: const {
                    'system': '跟随系统',
                    'light': '浅色',
                    'dark': '深色',
                  },
                  onChanged: library.setTheme,
                ),
                _Choice(
                  icon: Icons.palette_outlined,
                  title: '主题色',
                  value: library.themeColor,
                  options: {
                    for (final e in themeColors.entries) e.key: e.value.$1,
                  },
                  onChanged: library.setThemeColor,
                ),
                SwitchListTile(
                  secondary: const Icon(Icons.view_quilt_outlined),
                  title: const Text('经典平板布局'),
                  subtitle: const Text('播放器下方显示简介，右侧显示相关影片'),
                  value: library.classic,
                  onChanged: library.setClassic,
                ),
                SwitchListTile(
                  secondary: const Icon(Icons.done_all),
                  title: const Text('标记已看过的影片'),
                  subtitle: const Text('在封面左上角显示「已看过」'),
                  value: library.showPlayed,
                  onChanged: library.setShowPlayed,
                ),
              ]),
              _Group('首页与列表', [
                ListTile(
                  leading: const Icon(Icons.reorder),
                  title: const Text('首页分类'),
                  subtitle: Text(
                    library.hiddenCategories.isEmpty
                        ? '调整顺序或隐藏分类'
                        : '已隐藏 ${library.hiddenCategories.length} 个分类',
                  ),
                  onTap: () => showDialog<void>(
                    context: context,
                    builder: (_) => _CategoryDialog(library),
                  ),
                ),
                ListTile(
                  leading: const Icon(Icons.view_carousel_outlined),
                  title: const Text('首页每行卡片数'),
                  subtitle: Text(library.cardCounts.join(' / ')),
                  onTap: () => showDialog<void>(
                    context: context,
                    builder: (_) => _NumbersDialog(
                      title: '首页每行卡片数',
                      hint: '小数部分会露出下一张卡片，提示可以横向滑动。',
                      labels: const ['极窄', '窄屏', '中等', '宽屏'],
                      values: library.cardCounts,
                      min: 1,
                      max: 8,
                      step: .1,
                      onSave: (v) => library.setCardCounts(v),
                    ),
                  ),
                ),
                ListTile(
                  leading: const Icon(Icons.grid_view),
                  title: const Text('列表网格列数'),
                  subtitle: Text(library.searchColumns.join(' / ')),
                  onTap: () => showDialog<void>(
                    context: context,
                    builder: (_) => _NumbersDialog(
                      title: '列表网格列数',
                      hint: '用于搜索结果、清单和观看记录。',
                      labels: const ['窄屏', '中等', '宽屏', '超宽'],
                      values: [
                        for (final n in library.searchColumns) n.toDouble(),
                      ],
                      min: 1,
                      max: 8,
                      step: 1,
                      onSave: (v) => library.setSearchColumns([
                        for (final n in v) n.round(),
                      ]),
                    ),
                  ),
                ),
              ]),
              _Group('播放', [
                SwitchListTile(
                  secondary: const Icon(Icons.play_circle_outline),
                  title: const Text('自动播放'),
                  subtitle: const Text('进入播放页后自动开始播放'),
                  value: library.autoPlay,
                  onChanged: library.setAutoPlay,
                ),
                SwitchListTile(
                  secondary: const Icon(Icons.history),
                  title: const Text('续播'),
                  subtitle: const Text('有观看记录时从上次的位置继续'),
                  value: library.resumePlayback,
                  onChanged: library.setResumePlayback,
                ),
                _Choice(
                  icon: Icons.high_quality_outlined,
                  title: '默认清晰度',
                  value: library.quality,
                  options: {for (final q in qualityOptions) q: q},
                  onChanged: library.setQuality,
                ),
                _Choice(
                  icon: Icons.speed,
                  title: '默认倍速',
                  value: library.playerSpeed,
                  options: {for (final v in playerSpeeds) v: '$v×'},
                  onChanged: library.setPlayerSpeed,
                ),
                _Choice(
                  icon: Icons.fast_forward_outlined,
                  title: '长按倍速',
                  subtitle: '长按画面时临时使用当前倍速的几倍',
                  value: library.longPressRate,
                  options: {
                    for (final v in [1.5, 2.0, 2.5, 3.0, 4.0]) v: '$v 倍',
                  },
                  onChanged: library.setLongPressRate,
                ),
                ListTile(
                  leading: const Icon(Icons.swipe),
                  title: const Text('滑动调节进度的灵敏度'),
                  subtitle: Slider(
                    value: library.slideSensitivity.toDouble(),
                    min: 1,
                    max: 9,
                    divisions: 8,
                    label: switch (library.slideSensitivity) {
                      1 => '1（最快）',
                      9 => '9（最慢）',
                      final n => '$n',
                    },
                    onChanged: (v) => library.setSlideSensitivity(v.round()),
                  ),
                ),
                SwitchListTile(
                  secondary: const Icon(Icons.linear_scale),
                  title: const Text('底部进度条'),
                  subtitle: const Text('控件隐藏时在画面底部显示细进度条'),
                  value: library.bottomProgress,
                  onChanged: library.setBottomProgress,
                ),
              ]),
              _Group('mpv 高级设置', [
                const ListTile(dense: true, title: Text('以下设置在下次打开视频时生效。')),
                _Choice(
                  icon: Icons.memory,
                  title: '硬件解码',
                  value: library.hwdec,
                  options: const {
                    'auto': '自动',
                    'auto-copy': '自动（复制回内存）',
                    'no': '关闭',
                  },
                  onChanged: library.setHwdec,
                ),
                SwitchListTile(
                  secondary: const Icon(Icons.gradient),
                  title: const Text('去色带'),
                  subtitle: const Text('减少画面中的色带，略增 GPU 负担'),
                  value: library.deband,
                  onChanged: library.setDeband,
                ),
                SwitchListTile(
                  secondary: const Icon(Icons.animation),
                  title: const Text('插帧'),
                  subtitle: const Text('让画面更平滑，可能导致部分设备卡顿'),
                  value: library.interpolation,
                  onChanged: library.setInterpolation,
                ),
                SwitchListTile(
                  secondary: const Icon(Icons.skip_next_outlined),
                  title: const Text('允许丢帧'),
                  subtitle: const Text('解码跟不上时丢帧以保持音画同步'),
                  value: library.framedrop,
                  onChanged: library.setFramedrop,
                ),
                _Choice(
                  icon: Icons.storage,
                  title: '缓存时长',
                  value: library.cacheSecs,
                  options: {
                    for (final v in [10, 30, 60, 120, 300]) v: '$v 秒',
                  },
                  onChanged: library.setCacheSecs,
                ),
                ListTile(
                  leading: const Icon(Icons.code),
                  title: const Text('自定义参数'),
                  subtitle: Text(
                    library.mpvCustom.trim().isEmpty
                        ? '每行一个 name=value'
                        : library.mpvCustom.trim().replaceAll('\n', '  '),
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                  ),
                  onTap: () => _editText(
                    context,
                    title: 'mpv 自定义参数',
                    hint: '每行一个，例如：\nvolume-max=150\nsub-auto=fuzzy',
                    value: library.mpvCustom,
                    lines: 6,
                    onSave: library.setMpvCustom,
                  ),
                ),
              ]),
              _Group('网络', [
                ListTile(
                  leading: const Icon(Icons.vpn_lock_outlined),
                  title: const Text('HTTP 代理'),
                  subtitle: Text(library.proxy.isEmpty ? '直连' : library.proxy),
                  onTap: () => _editText(
                    context,
                    title: 'HTTP 代理',
                    hint: '主机:端口，例如 127.0.0.1:7890。留空表示直连。',
                    value: library.proxy,
                    onSave: library.setProxy,
                  ),
                ),
              ]),
              _Group('诊断', [
                ListTile(
                  leading: const Icon(Icons.receipt_long_outlined),
                  title: const Text('播放日志'),
                  subtitle: const Text('mpv 最近的警告和错误，可复制后反馈'),
                  onTap: () => Navigator.push(
                    context,
                    MaterialPageRoute<void>(
                      builder: (_) => MpvLogPage(MpvLog.instance),
                    ),
                  ),
                ),
              ]),
              _Group('关于', [
                ListTile(
                  leading: const Icon(Icons.description_outlined),
                  title: const Text('开源许可'),
                  onTap: () => showLicensePage(
                    context: context,
                    applicationName: 'Han1meViewer',
                  ),
                ),
              ]),
            ],
          ),
        ),
      ),
    ),
  );
}

Future<void> _editText(
  BuildContext context, {
  required String title,
  required String hint,
  required String value,
  required Future<void> Function(String) onSave,
  int lines = 1,
}) => showDialog<void>(
  context: context,
  builder: (_) => _TextDialog(
    title: title,
    hint: hint,
    value: value,
    lines: lines,
    onSave: onSave,
  ),
);

class _Group extends StatelessWidget {
  const _Group(this.title, this.children);
  final String title;
  final List<Widget> children;
  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Padding(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 6),
        child: Text(
          title,
          style: Theme.of(context).textTheme.titleSmall
              ?.copyWith(color: Theme.of(context).colorScheme.primary),
        ),
      ),
      Card(child: Column(children: children)),
    ],
  );
}

class _Choice<T> extends StatelessWidget {
  const _Choice({
    required this.icon,
    required this.title,
    required this.value,
    required this.options,
    required this.onChanged,
    this.subtitle,
  });
  final IconData icon;
  final String title;
  final String? subtitle;
  final T value;
  final Map<T, String> options;
  final ValueChanged<T> onChanged;
  @override
  Widget build(BuildContext context) => ListTile(
    leading: Icon(icon),
    title: Text(title),
    subtitle: subtitle == null ? null : Text(subtitle!),
    trailing: DropdownButton<T>(
      value: options.containsKey(value) ? value : null,
      underline: const SizedBox.shrink(),
      onChanged: (v) {
        if (v != null) onChanged(v);
      },
      items: [
        for (final e in options.entries)
          DropdownMenuItem(value: e.key, child: Text(e.value)),
      ],
    ),
  );
}

class _TextDialog extends StatefulWidget {
  const _TextDialog({
    required this.title,
    required this.hint,
    required this.value,
    required this.lines,
    required this.onSave,
  });
  final String title, hint, value;
  final int lines;
  final Future<void> Function(String) onSave;
  @override
  State<_TextDialog> createState() => _TextDialogState();
}

class _TextDialogState extends State<_TextDialog> {
  late final text = TextEditingController(text: widget.value);
  String? error;
  bool busy = false;

  @override
  void dispose() {
    text.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    setState(() {
      busy = true;
      error = null;
    });
    try {
      await widget.onSave(text.text);
      if (mounted) Navigator.pop(context);
    } catch (e) {
      if (mounted) setState(() => error = errorMessage(e));
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: Text(widget.title),
    content: SizedBox(
      width: 420,
      child: TextField(
        controller: text,
        autofocus: true,
        maxLines: widget.lines,
        minLines: widget.lines == 1 ? 1 : 3,
        decoration: InputDecoration(
          helperText: widget.hint,
          helperMaxLines: 4,
          errorText: error,
          errorMaxLines: 3,
        ),
        onSubmitted: widget.lines == 1 ? (_) => _save() : null,
      ),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('取消'),
      ),
      TextButton(onPressed: busy ? null : _save, child: const Text('保存')),
    ],
  );
}

class _NumbersDialog extends StatefulWidget {
  const _NumbersDialog({
    required this.title,
    required this.hint,
    required this.labels,
    required this.values,
    required this.min,
    required this.max,
    required this.step,
    required this.onSave,
  });
  final String title, hint;
  final List<String> labels;
  final List<double> values;
  final double min, max, step;
  final Future<void> Function(List<double>) onSave;
  @override
  State<_NumbersDialog> createState() => _NumbersDialogState();
}

class _NumbersDialogState extends State<_NumbersDialog> {
  late final values = [...widget.values];
  String format(double v) =>
      widget.step >= 1 ? '${v.round()}' : v.toStringAsFixed(1);

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: Text(widget.title),
    content: SizedBox(
      width: 420,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(widget.hint, style: Theme.of(context).textTheme.bodySmall),
          for (var i = 0; i < values.length; i++)
            Row(
              children: [
                SizedBox(width: 44, child: Text(widget.labels[i])),
                Expanded(
                  child: Slider(
                    value: values[i].clamp(widget.min, widget.max),
                    min: widget.min,
                    max: widget.max,
                    divisions: ((widget.max - widget.min) / widget.step)
                        .round(),
                    label: format(values[i]),
                    onChanged: (v) => setState(
                      () => values[i] = double.parse(v.toStringAsFixed(1)),
                    ),
                  ),
                ),
                SizedBox(width: 32, child: Text(format(values[i]))),
              ],
            ),
        ],
      ),
    ),
    actions: [
      TextButton(
        onPressed: () => setState(() {
          values
            ..clear()
            ..addAll(widget.values);
        }),
        child: const Text('还原'),
      ),
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('取消'),
      ),
      TextButton(
        onPressed: () async {
          await widget.onSave(values);
          if (context.mounted) Navigator.pop(context);
        },
        child: const Text('保存'),
      ),
    ],
  );
}

class _CategoryDialog extends StatefulWidget {
  const _CategoryDialog(this.library);
  final LibraryState library;
  @override
  State<_CategoryDialog> createState() => _CategoryDialogState();
}

class _CategoryDialogState extends State<_CategoryDialog> {
  late final rows = {for (final (k, t) in widget.library.api.homeRows) k: t};
  late final order = _initialOrder();
  late final hidden = {...widget.library.hiddenCategories};

  List<int> _initialOrder() {
    final saved = widget.library.categoryOrder.where(rows.containsKey);
    return [...saved, ...rows.keys.where((k) => !saved.contains(k))];
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('首页分类'),
    contentPadding: const EdgeInsets.fromLTRB(0, 12, 0, 0),
    content: SizedBox(
      width: 400,
      height: 480,
      child: ReorderableListView(
        buildDefaultDragHandles: false,
        onReorderItem: (from, to) =>
            setState(() => order.insert(to, order.removeAt(from))),
        children: [
          for (var i = 0; i < order.length; i++)
            CheckboxListTile(
              key: ValueKey(order[i]),
              controlAffinity: ListTileControlAffinity.leading,
              value: !hidden.contains(order[i]),
              title: Text(rows[order[i]]!),
              secondary: ReorderableDragStartListener(
                index: i,
                child: const Icon(Icons.drag_handle),
              ),
              onChanged: (v) => setState(() {
                if (v ?? false) {
                  hidden.remove(order[i]);
                } else {
                  hidden.add(order[i]);
                }
              }),
            ),
        ],
      ),
    ),
    actions: [
      TextButton(
        onPressed: () => setState(() {
          order
            ..clear()
            ..addAll(rows.keys);
          hidden.clear();
        }),
        child: const Text('恢复默认'),
      ),
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('取消'),
      ),
      TextButton(
        onPressed: () async {
          await widget.library.setCategories(order, hidden);
          if (context.mounted) Navigator.pop(context);
        },
        child: const Text('保存'),
      ),
    ],
  );
}

/// The in-app playback log, newest last, with copy and clear.
class MpvLogPage extends StatelessWidget {
  const MpvLogPage(this.log, {super.key});
  final MpvLog log;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: log,
    builder: (context, _) {
      final lines = log.lines;
      return Scaffold(
        appBar: AppBar(
          title: const Text('播放日志'),
          actions: [
            IconButton(
              tooltip: '复制全部',
              icon: const Icon(Icons.copy_all_outlined),
              onPressed: lines.isEmpty
                  ? null
                  : () async {
                      await Clipboard.setData(
                        ClipboardData(text: lines.join('\n')),
                      );
                      if (!context.mounted) return;
                      ScaffoldMessenger.of(context).showSnackBar(
                        SnackBar(content: Text('已复制 ${lines.length} 条日志')),
                      );
                    },
            ),
            IconButton(
              tooltip: '清空',
              icon: const Icon(Icons.delete_outline),
              onPressed: lines.isEmpty ? null : log.clear,
            ),
          ],
        ),
        body: lines.isEmpty
            ? const Center(child: Text('暂无日志。播放视频后再来查看。'))
            : SelectionArea(
                child: ListView.builder(
                  padding: const EdgeInsets.all(12),
                  itemCount: lines.length,
                  itemBuilder: (_, i) => Padding(
                    padding: const EdgeInsets.only(bottom: 4),
                    child: Text(
                      lines[i],
                      style: const TextStyle(
                        fontFamily: 'monospace',
                        fontSize: 12,
                      ),
                    ),
                  ),
                ),
              ),
      );
    },
  );
}
