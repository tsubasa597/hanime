import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:http/http.dart' as http;
import 'package:http/io_client.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'catalog.dart';

String normalizeCookie(String input) {
  final header = input.trim().replaceFirst(
    RegExp(r'^Cookie:[ \t]*', caseSensitive: false),
    '',
  );
  final parts = header
      .split(';')
      .map((s) => s.trim())
      .where((s) => s.isNotEmpty)
      .toList();
  final pair = RegExp(r"^[!#$%&'*+.^_\x60|~a-zA-Z0-9-]+=[\x20-\x7e]*$");
  if (parts.isEmpty ||
      header.contains(RegExp(r'[\r\n]')) ||
      parts.any((p) => !pair.hasMatch(p))) {
    throw const SiteError('请输入 name=value 格式的 Cookie，多项用分号分隔。');
  }
  return parts.join('; ');
}

/// Parses `host:port`; returns null for anything else.
({String host, int port})? parseProxy(String input) {
  final match = RegExp(r'^\[?([\w.\-:]+?)\]?:(\d{1,5})$')
      .firstMatch(input.trim());
  final port = int.tryParse(match?.group(2) ?? '');
  if (match == null || port == null || port < 1 || port > 65535) return null;
  return (host: match.group(1)!, port: port);
}

http.Client _networkClient(String proxy) {
  final target = parseProxy(proxy);
  final client = HttpClient();
  if (target != null) {
    final host = target.host.contains(':') ? '[${target.host}]' : target.host;
    client.findProxy = (_) => 'PROXY $host:${target.port}';
  }
  return IOClient(client);
}

const playerSpeeds = [
  0.5,
  0.75,
  1.0,
  1.25,
  1.5,
  1.75,
  2.0,
  2.25,
  2.5,
  2.75,
  3.0,
];
const qualityOptions = ['1080P', '720P', '480P', '360P'];
const themeColors = {
  'green': ('嫩绿', 0xff8bc34a),
  'blue': ('天蓝', 0xff2196f3),
  'pink': ('樱粉', 0xffe91e63),
  'purple': ('藤紫', 0xff9c27b0),
  'orange': ('橙黄', 0xffff9800),
};

typedef HistoryItem = ({VideoItem video, Duration position});
typedef SearchCombination = ({String query, SearchFilters filters});

class LibraryState extends ChangeNotifier {
  LibraryState._(
    this._prefs,
    this._vault,
    this._client,
    this.api,
    this._ownsClient,
  );
  final SharedPreferences _prefs;
  final FlutterSecureStorage _vault;
  http.Client _client;

  /// False when a test injects the client; proxy changes then leave it alone.
  final bool _ownsClient;
  Catalog api;
  Future<HomeFeed>? _home;
  int _siteChange = 0;
  String? storageError;

  static Future<LibraryState> load({http.Client? client}) async {
    final prefs = await SharedPreferences.getInstance();
    const vault = FlutterSecureStorage(
      mOptions: MacOsOptions(
        accountName: 'io.github.tsubasa597.hanime',
        usesDataProtectionKeychain: false,
      ),
    );
    final saved = prefs.getString('site');
    final host = siteHosts.contains(saved) ? saved! : siteHosts.first;
    final network =
        client ?? _networkClient(prefs.getString('net.proxy') ?? '');
    String? cookie, error;
    try {
      cookie = await vault.read(key: 'session.$host');
    } catch (_) {
      error = '无法读取系统凭据库，已进入访客模式。';
    }
    return LibraryState._(
      prefs,
      vault,
      network,
      Catalog(host, cookie ?? '', network),
      client == null,
    )..storageError = error;
  }

  Future<HomeFeed> get home => _home ??= api.home();
  void refreshHome() {
    _home = null;
    notifyListeners();
  }

  Future<void> login(String input) async {
    final previous = api;
    final candidate = Catalog(previous.host, normalizeCookie(input), _client);
    final feed = await candidate.home();
    if (feed.account == null) {
      throw const SiteError('站点未识别登录状态，请确认 Cookie 属于当前站点且未过期。');
    }
    if (previous != api) return;
    try {
      await _vault.write(
        key: 'session.${candidate.host}',
        value: candidate.cookie,
      );
    } catch (_) {
      throw const SiteError('无法保存 Cookie，请检查系统凭据库是否已解锁。');
    }
    if (previous != api) return;
    api = candidate;
    _home = Future.value(feed);
    storageError = null;
    notifyListeners();
  }

  Future<void> logout() async {
    final previous = api;
    await _vault.delete(key: 'session.${previous.host}');
    if (previous != api) return;
    api = Catalog(previous.host, '', _client);
    storageError = null;
    refreshHome();
  }

  Future<void> switchSite(String host) async {
    if (!siteHosts.contains(host)) return;
    final change = ++_siteChange;
    if (host == api.host) return;
    String? cookie, error;
    try {
      cookie = await _vault.read(key: 'session.$host');
    } catch (_) {
      error = '无法读取系统凭据库，已进入访客模式。';
    }
    if (change != _siteChange) return;
    final saved = _prefs.setString('site', host);
    api = Catalog(host, cookie ?? '', _client);
    _played = null;
    storageError = error;
    refreshHome();
    await saved;
  }

  Future<void> _put(String key, Object value) async {
    switch (value) {
      case bool v:
        await _prefs.setBool(key, v);
      case int v:
        await _prefs.setInt(key, v);
      case double v:
        await _prefs.setDouble(key, v);
      case String v:
        await _prefs.setString(key, v);
      case List<String> v:
        await _prefs.setStringList(key, v);
    }
    notifyListeners();
  }

  // Player
  double get playerSpeed => _prefs.getDouble('player.speed') ?? 1.0;
  Future<void> setPlayerSpeed(double v) => _put('player.speed', v);
  double get longPressRate => _prefs.getDouble('player.longPress') ?? 2.5;
  Future<void> setLongPressRate(double v) => _put('player.longPress', v);

  /// 1–9; larger values make horizontal swipes seek more slowly.
  int get slideSensitivity => _prefs.getInt('player.slide') ?? 5;
  Future<void> setSlideSensitivity(int v) => _put('player.slide', v);

  /// Screen widths a full swipe spans, following the original's curve.
  double get slideDivisor => const [
    1,
    2,
    3,
    4,
    5,
    7,
    10,
    20,
    40,
  ][(slideSensitivity - 1).clamp(0, 8)].toDouble();

  /// Starts playback as soon as the watch page opens.
  bool get autoPlay => _prefs.getBool('player.autoPlay') ?? true;
  Future<void> setAutoPlay(bool v) => _put('player.autoPlay', v);

  /// Continues from the position saved in the local watch history.
  bool get resumePlayback => _prefs.getBool('player.resume') ?? true;
  Future<void> setResumePlayback(bool v) => _put('player.resume', v);
  bool get bottomProgress => _prefs.getBool('player.bottomProgress') ?? true;
  Future<void> setBottomProgress(bool v) => _put('player.bottomProgress', v);
  String get quality => _prefs.getString('player.quality') ?? '1080P';
  Future<void> setQuality(String v) => _put('player.quality', v);

  /// Index of the preferred quality, falling back to the closest lower one.
  int qualityIndex(List<Source> sources) {
    int height(String label) =>
        int.tryParse(RegExp(r'^\d+').stringMatch(label) ?? '') ?? 0;
    final want = height(quality);
    if (sources.isEmpty || want == 0) return 0;
    final exact = sources.indexWhere((s) => height(s.label) == want);
    if (exact >= 0) return exact;
    final lower = sources.indexWhere((s) => height(s.label) < want);
    return lower >= 0 ? lower : sources.length - 1;
  }

  // mpv
  String get hwdec => _prefs.getString('mpv.hwdec') ?? 'auto';
  Future<void> setHwdec(String v) => _put('mpv.hwdec', v);
  bool get deband => _prefs.getBool('mpv.deband') ?? true;
  Future<void> setDeband(bool v) => _put('mpv.deband', v);
  bool get interpolation => _prefs.getBool('mpv.interpolation') ?? false;
  Future<void> setInterpolation(bool v) => _put('mpv.interpolation', v);
  bool get framedrop => _prefs.getBool('mpv.framedrop') ?? true;
  Future<void> setFramedrop(bool v) => _put('mpv.framedrop', v);
  int get cacheSecs => _prefs.getInt('mpv.cacheSecs') ?? 60;
  Future<void> setCacheSecs(int v) => _put('mpv.cacheSecs', v);
  String get mpvCustom => _prefs.getString('mpv.custom') ?? '';
  Future<void> setMpvCustom(String v) => _put('mpv.custom', v);

  /// mpv properties applied before each video opens. Custom lines use
  /// `name=value` and override the switches above.
  Map<String, String> get mpvProperties {
    final proxy = parseProxy(this.proxy);
    return {
      'deband': deband ? 'yes' : 'no',
      'interpolation': interpolation ? 'yes' : 'no',
      if (interpolation) 'video-sync': 'display-resample',
      'framedrop': framedrop ? 'vo' : 'no',
      'cache-secs': '$cacheSecs',
      if (proxy != null) 'http-proxy': 'http://${this.proxy.trim()}',
      for (final line in mpvCustom.split('\n'))
        if (line.indexOf('=') case final i when i > 0)
          line.substring(0, i).trim().replaceFirst(RegExp('^--'), ''): line
              .substring(i + 1)
              .trim(),
    };
  }

  // Home and lists
  static const _columnDefaults = [2, 3, 4, 5];
  static const _cardDefaults = [1.5, 2.1, 4.1, 5.1];

  /// Grid columns for widths up to 600, 900, 1200 and beyond.
  List<int> get searchColumns => _numbers('grid.columns', _columnDefaults);
  Future<void> setSearchColumns(List<int> v) =>
      _put('grid.columns', [for (final n in v) '$n']);

  /// Home cards visible per row below 350, 600, 840 and beyond.
  List<double> get cardCounts => _numbers('home.cards', _cardDefaults);
  Future<void> setCardCounts(List<double> v) =>
      _put('home.cards', [for (final n in v) '$n']);

  List<T> _numbers<T extends num>(String key, List<T> defaults) {
    final saved = _prefs.getStringList(key);
    if (saved == null || saved.length != defaults.length) return defaults;
    return [
      for (var i = 0; i < defaults.length; i++)
        (T == int ? int.tryParse(saved[i]) : double.tryParse(saved[i])) as T? ??
            defaults[i],
    ];
  }

  /// Home row keys in display order; rows missing here keep site order.
  List<int> get categoryOrder => [
    for (final s in _prefs.getStringList('home.order') ?? <String>[])
      ?int.tryParse(s),
  ];
  Set<int> get hiddenCategories => {
    for (final s in _prefs.getStringList('home.hidden') ?? <String>[])
      ?int.tryParse(s),
  };
  Future<void> setCategories(List<int> order, Set<int> hidden) async {
    await _prefs.setStringList('home.hidden', [for (final k in hidden) '$k']);
    await _put('home.order', [for (final k in order) '$k']);
  }

  List<Section> arrange(List<Section> sections) {
    final order = categoryOrder, hidden = hiddenCategories;
    int rank(Section s) {
      final i = order.indexOf(s.key);
      return i < 0 ? order.length + sections.indexOf(s) : i;
    }

    return sections.where((s) => !hidden.contains(s.key)).toList()
      ..sort((a, b) => rank(a).compareTo(rank(b)));
  }

  bool get showPlayed => _prefs.getBool('list.played') ?? true;
  Future<void> setShowPlayed(bool v) => _put('list.played', v);
  Set<String>? _played;

  /// Cached because every visible tile asks for it.
  Set<String> get playedIds =>
      _played ??= {for (final e in history) e.video.id};

  // Network
  String get proxy => _prefs.getString('net.proxy') ?? '';

  /// Rebuilds the HTTP client; an empty value connects directly.
  Future<void> setProxy(String value) async {
    final trimmed = value.trim();
    if (trimmed.isNotEmpty && parseProxy(trimmed) == null) {
      throw const SiteError('请输入 主机:端口 格式的 HTTP 代理，例如 127.0.0.1:7890。');
    }
    await _prefs.setString('net.proxy', trimmed);
    if (_ownsClient) {
      final old = _client;
      _client = _networkClient(trimmed);
      api.client = _client;
      old.close();
    }
    refreshHome();
  }

  String get themeColor =>
      themeColors.containsKey(_prefs.getString('theme.color'))
      ? _prefs.getString('theme.color')!
      : 'green';
  Future<void> setThemeColor(String v) => _put('theme.color', v);

  bool get classic => _prefs.getBool('classicPlayer') ?? true;
  String get theme => _prefs.getString('theme') ?? 'system';
  Future<void> setClassic(bool value) async {
    await _prefs.setBool('classicPlayer', value);
    notifyListeners();
  }

  Future<void> setTheme(String value) async {
    await _prefs.setString('theme', value);
    notifyListeners();
  }

  List<String> get recentSearches =>
      _prefs.getStringList('search.${api.host}') ?? [];
  String get _combinationsKey => 'filters.${api.host}';
  List<SearchCombination> get combinations => [
    for (final row in _prefs.getStringList(_combinationsKey) ?? <String>[])
      _combination(jsonDecode(row) as Map<String, dynamic>),
  ];

  SearchCombination _combination(Map<String, dynamic> json) => (
    query: json['query'] as String,
    filters: (json['filters'] as Map<String, dynamic>).map(
      (k, v) => MapEntry(k, List<String>.from(v as List)),
    ),
  );

  Future<void> rememberCombination(SearchCombination item) async {
    if (item.filters.isEmpty) return;
    final saved = _prefs.getStringList(_combinationsKey) ?? [];
    final entry = _encodeCombination(item);
    await _prefs.setStringList(
      _combinationsKey,
      [entry, ...saved.where((s) => s != entry)].take(12).toList(),
    );
  }

  String _encodeCombination(SearchCombination item) =>
      jsonEncode({'query': item.query, 'filters': item.filters});
  Future<void> removeCombination(SearchCombination item) async {
    final rows = [...?_prefs.getStringList(_combinationsKey)]
      ..remove(_encodeCombination(item));
    await _prefs.setStringList(_combinationsKey, rows);
  }

  Future<void> rememberSearch(String query) async {
    if (query.isEmpty) return;
    await _prefs.setStringList(
      'search.${api.host}',
      [query, ...recentSearches.where((s) => s != query)].take(30).toList(),
    );
  }

  List<HistoryItem> get history => [
    for (final row in _prefs.getStringList('history.${api.host}') ?? <String>[])
      _decodeHistory(jsonDecode(row) as Map<String, dynamic>),
  ];

  HistoryItem _decodeHistory(Map<String, dynamic> row) => (
    video: VideoItem(
      row['id'] as String,
      row['title'] as String,
      row['cover'] as String,
      artist: row['artist'] as String? ?? '',
    ),
    position: Duration(milliseconds: row['position'] as int? ?? 0),
  );

  Future<void> rememberVideo(
    Catalog source,
    VideoItem video,
    Duration position,
  ) async {
    if (source != api) return;
    await _saveHistory([
      (video: video, position: position),
      ...history.where((e) => e.video.id != video.id),
    ]);
  }

  Future<void> forgetVideo(String id) async {
    await _saveHistory(history.where((e) => e.video.id != id).toList());
    notifyListeners();
  }

  Future<void> clearHistory() async {
    _played = null;
    await _prefs.remove('history.${api.host}');
    notifyListeners();
  }

  Future<void> _saveHistory(List<HistoryItem> entries) async {
    _played = null;
    await _prefs.setStringList(
      'history.${api.host}',
      entries
          .take(150)
          .map(
            (entry) => jsonEncode({
              'id': entry.video.id,
              'title': entry.video.title,
              'cover': entry.video.cover,
              'artist': entry.video.artist,
              'position': entry.position.inMilliseconds,
            }),
          )
          .toList(),
    );
  }

  @override
  void dispose() {
    _client.close();
    super.dispose();
  }
}
