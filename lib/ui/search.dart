import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../data/catalog.dart';
import '../data/session.dart';
import 'watch.dart';
import 'widgets.dart';

Future<void> openSearch(
  BuildContext context,
  LibraryState library, {
  String text = '',
  SearchFilters filters = const {},
}) => Navigator.push(
  context,
  MaterialPageRoute<void>(
    builder: (_) => SearchPage(library, text: text, filters: filters),
  ),
);

const _fields = {
  'genre': ('类型', 'genre'),
  'sort': ('排序方式', 'sort_option'),
  'tags[]': ('标签', 'tags'),
  'date': ('发布日期', 'release_date'),
  'duration': ('影片时长', 'duration'),
  'brands[]': ('制作商', 'brands'),
};
typedef _Option = ({String key, String label});

Future<List<_Option>> _options(String field, String host) async {
  final file = field == 'genre' && host == 'javchu.com'
      ? 'genre_av'
      : _fields[field]!.$2;
  final data = jsonDecode(
    await rootBundle.loadString('assets/search_options/$file.json'),
  );
  final rows = data is Map
      ? data.values.expand((v) => v as List)
      : data as List;
  return [
    for (final row in rows)
      (
        key: row['search_key'] as String? ?? '',
        label:
            (row['lang']?['zh-rCN'] ?? row['name'] ?? row['search_key'] ?? '全部')
                as String,
      ),
  ];
}

class SearchPage extends StatefulWidget {
  const SearchPage(
    this.library, {
    super.key,
    this.text = '',
    this.filters = const {},
  });
  final LibraryState library;
  final String text;
  final SearchFilters filters;
  @override
  State<SearchPage> createState() => _SearchPageState();
}

class _SearchPageState extends State<SearchPage> {
  late final input = TextEditingController(text: widget.text);
  late var query = widget.text;
  late SearchFilters filters = Map.of(widget.filters);
  var revision = 0;
  bool editing = false;
  void _submit() {
    FocusScope.of(context).unfocus();
    setState(() {
      query = input.text.trim();
      editing = false;
      revision++;
    });
    widget.library.rememberSearch(query);
  }

  Future<void> _filter() async {
    final result = await showModalBottomSheet<SearchCombination>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      constraints: const BoxConstraints(maxWidth: 640),
      builder: (_) => _FilterSheet(widget.library, (
        query: input.text.trim(),
        filters: filters,
      )),
    );
    if (result == null || !mounted) return;
    input.text = result.query;
    filters = result.filters;
    widget.library.rememberCombination(result);
    _submit();
  }

  @override
  void dispose() {
    input.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Scaffold(
      body: SafeArea(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.all(12),
              child: Material(
                color: colors.surfaceContainerLow,
                shape: const StadiumBorder(),
                elevation: 2,
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 6,
                    vertical: 4,
                  ),
                  child: Row(
                    children: [
                      const BackButton(),
                      const SizedBox(width: 8),
                      Expanded(
                        child: TextField(
                          controller: input,
                          textInputAction: TextInputAction.search,
                          onTap: () => setState(() => editing = true),
                          onSubmitted: (_) => _submit(),
                          decoration: const InputDecoration(
                            hintText: '请输入关键字',
                            border: InputBorder.none,
                          ),
                        ),
                      ),
                      IconButton(
                        onPressed: _submit,
                        tooltip: '搜索',
                        icon: const Icon(Icons.search),
                      ),
                      IconButton.filled(
                        onPressed: _filter,
                        tooltip: '高级搜索',
                        icon: const Icon(Icons.filter_list),
                      ),
                    ],
                  ),
                ),
              ),
            ),
            if (editing && widget.library.recentSearches.isNotEmpty)
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 12),
                child: Wrap(
                  spacing: 6,
                  children: [
                    for (final word in widget.library.recentSearches.take(8))
                      ActionChip(
                        label: Text(word),
                        onPressed: () {
                          input.text = word;
                          _submit();
                        },
                      ),
                  ],
                ),
              ),
            if (filters.isNotEmpty)
              SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.fromLTRB(12, 2, 12, 8),
                child: Row(
                  spacing: 6,
                  children: [
                    for (final entry in filters.entries)
                      InputChip(
                        label: Text(
                          '${_fields[entry.key]?.$1 ?? entry.key} · ${entry.value.length == 1 ? entry.value.first : entry.value.length}',
                        ),
                        onPressed: _filter,
                        onDeleted: () {
                          filters = {...filters}..remove(entry.key);
                          _submit();
                        },
                      ),
                    ActionChip(
                      label: const Text('重设'),
                      onPressed: () {
                        filters = {};
                        _submit();
                      },
                    ),
                  ],
                ),
              ),
            Expanded(
              child: PagedVideos(
                key: ValueKey(revision),
                load: (page) => widget.library.api.search(query, filters, page),
                onOpen: (item) => openWatch(context, widget.library, item.id),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _FilterSheet extends StatefulWidget {
  const _FilterSheet(this.library, this.initial);
  final LibraryState library;
  final SearchCombination initial;
  @override
  State<_FilterSheet> createState() => _FilterSheetState();
}

class _FilterSheetState extends State<_FilterSheet> {
  late final SearchFilters draft = {...widget.initial.filters};
  Future<void> _pick(String key) async {
    if (key == 'tags[]') {
      final group = await showDialog<String>(
        context: context,
        builder: (context) => SimpleDialog(
          title: const Text('标签'),
          children: [
            for (final category in ['tags[]', 'brands[]'])
              SimpleDialogOption(
                onPressed: () => Navigator.pop(context, category),
                child: Text(_fields[category]!.$1),
              ),
          ],
        ),
      );
      if (group == null || !mounted) return;
      key = group;
    }
    final options = await _options(key, widget.library.api.host);
    if (!mounted) return;
    final picked = await showDialog<List<String>>(
      context: context,
      builder: (_) => _OptionDialog(
        _fields[key]!.$1,
        options,
        draft[key] ?? [],
        multiple: key.endsWith('[]'),
      ),
    );
    if (picked == null || !mounted) return;
    setState(() {
      if (picked.isEmpty || picked.singleOrNull == '全部') {
        draft.remove(key);
      } else {
        draft[key] = picked;
      }
    });
  }

  String _buttonLabel(String key) {
    final label = _fields[key]!.$1;
    if (key == 'tags[]') {
      final count =
          (draft[key]?.length ?? 0) + (draft['brands[]']?.length ?? 0);
      return count == 0 ? label : '$label ($count)';
    }
    return draft[key]?.firstOrNull == null
        ? label
        : '$label · ${draft[key]!.first}';
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final recent = widget.library.combinations;
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(8, 0, 8, 8),
        child: Material(
          color: colors.surface,
          borderRadius: BorderRadius.circular(28),
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text('高级搜索', style: Theme.of(context).textTheme.headlineSmall),
                if (recent.isNotEmpty) ...[
                  const SizedBox(height: 12),
                  Text(
                    '高级搜索组合',
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                  const SizedBox(height: 6),
                  ConstrainedBox(
                    constraints: const BoxConstraints(maxHeight: 128),
                    child: ListView(
                      shrinkWrap: true,
                      children: [
                        for (final item in recent)
                          Card(
                            elevation: 0,
                            color: colors.surfaceContainerLow,
                            child: ListTile(
                              title: Text(
                                [
                                  if (item.query.isNotEmpty) item.query,
                                  for (final e in item.filters.entries)
                                    '${_fields[e.key]?.$1 ?? e.key} · ${e.value.join('、')}',
                                ].join('  |  '),
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                              ),
                              onTap: () => Navigator.pop(context, item),
                              trailing: IconButton(
                                tooltip: '删除组合',
                                icon: const Icon(Icons.delete_outline),
                                onPressed: () async {
                                  await widget.library.removeCombination(item);
                                  if (mounted) setState(() {});
                                },
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
                ],
                const SizedBox(height: 12),
                LayoutBuilder(
                  builder: (_, box) => Wrap(
                    spacing: 16,
                    runSpacing: 12,
                    children: [
                      for (final field in _fields.keys.where(
                        (k) => k != 'brands[]',
                      ))
                        SizedBox(
                          width: (box.maxWidth - 16) / 2,
                          child: FilledButton.tonal(
                            style: FilledButton.styleFrom(
                              minimumSize: const Size(0, 52),
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(12),
                              ),
                              backgroundColor:
                                  draft.containsKey(field) ||
                                      (field == 'tags[]' &&
                                          draft.containsKey('brands[]'))
                                  ? colors.primary
                                  : colors.primaryContainer,
                              foregroundColor:
                                  draft.containsKey(field) ||
                                      (field == 'tags[]' &&
                                          draft.containsKey('brands[]'))
                                  ? colors.onPrimary
                                  : colors.onPrimaryContainer,
                            ),
                            onPressed: () => _pick(field),
                            onLongPress: () => setState(() {
                              draft.remove(field);
                              if (field == 'tags[]') draft.remove('brands[]');
                            }),
                            child: Text(
                              _buttonLabel(field),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
                const SizedBox(height: 12),
                const Text('长按选项可清除该项筛选', textAlign: TextAlign.center),
                const SizedBox(height: 10),
                Center(
                  child: IconButton.filled(
                    tooltip: '应用筛选',
                    style: IconButton.styleFrom(
                      fixedSize: const Size.square(56),
                    ),
                    icon: const Icon(Icons.search),
                    onPressed: () => Navigator.pop(context, (
                      query: widget.initial.query,
                      filters: draft,
                    )),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _OptionDialog extends StatefulWidget {
  const _OptionDialog(
    this.title,
    this.options,
    this.initial, {
    required this.multiple,
  });
  final String title;
  final List<_Option> options;
  final List<String> initial;
  final bool multiple;
  @override
  State<_OptionDialog> createState() => _OptionDialogState();
}

class _OptionDialogState extends State<_OptionDialog> {
  late final selected = widget.initial.toSet();
  String query = '';
  @override
  Widget build(BuildContext context) {
    final visible = widget.options
        .where((o) => o.label.contains(query) || o.key.contains(query))
        .toList();
    return AlertDialog(
      title: Text(widget.title),
      content: SizedBox(
        width: 410,
        height: 340,
        child: Column(
          children: [
            if (widget.options.length > 15)
              TextField(
                decoration: const InputDecoration(
                  hintText: '查找选项',
                  prefixIcon: Icon(Icons.search),
                ),
                onChanged: (s) => setState(() => query = s),
              ),
            Expanded(
              child: ListView.builder(
                itemCount: visible.length,
                itemBuilder: (_, i) {
                  final o = visible[i];
                  final checked = selected.contains(o.key);
                  return ListTile(
                    title: Text(o.label),
                    trailing: checked ? const Icon(Icons.check) : null,
                    onTap: () {
                      if (!widget.multiple) {
                        Navigator.pop(context, [if (o.key.isNotEmpty) o.key]);
                        return;
                      }
                      setState(() {
                        if (checked) {
                          selected.remove(o.key);
                        } else {
                          selected.add(o.key);
                        }
                      });
                    },
                  );
                },
              ),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('取消'),
        ),
        if (widget.multiple)
          FilledButton(
            onPressed: () => Navigator.pop(context, selected.toList()),
            child: const Text('确定'),
          ),
      ],
    );
  }
}
