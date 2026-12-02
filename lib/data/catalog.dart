import 'dart:convert';

import 'package:html/dom.dart';
import 'package:html/parser.dart' as html;
import 'package:http/http.dart' as http;

const siteHosts = ['hanime1.me', 'hanime1.com', 'hanimeone.me', 'javchu.com'];
typedef SearchFilters = Map<String, List<String>>;

class SiteError implements Exception {
  const SiteError(this.message);
  final String message;
  @override
  String toString() => message;
}

class VideoItem {
  const VideoItem(
    this.id,
    this.title,
    this.cover, {
    this.artist = '',
    this.duration = '',
    this.views = '',
    this.rating = '',
    this.date = '',
    this.portrait = false,
  });
  final String id, title, cover, artist, duration, views, rating, date;
  final bool portrait;
}

/// [key] identifies the home row independently of its per-site title.
typedef Section = ({
  int key,
  String title,
  SearchFilters filters,
  List<VideoItem> videos,
});
typedef Account = ({String id, String name, String avatar});
typedef BannerItem = ({
  String title,
  String image,
  String subtitle,
  String? video,
});
typedef Source = ({String label, String url});
typedef Comment = ({String author, String avatar, String date, String text});
typedef PlaylistItem = ({String id, String title, String cover, String count});
typedef ListChoice = ({String id, String title, bool checked});
typedef Subscription = ({String userId, String artistId, bool subscribed});

/// Videos on a list page together with the form token the page carries.
typedef ListPage = ({List<VideoItem> videos, String token, String description});
typedef PreviewItem = ({
  String title,
  String cover,
  String brand,
  String date,
  String description,
});

class HomeFeed {
  const HomeFeed(this.account, this.banner, this.sections);
  final Account? account;
  final BannerItem? banner;
  final List<Section> sections;
}

class VideoDetail {
  const VideoDetail(
    this.item,
    this.subtitle,
    this.description,
    this.tags,
    this.sources,
    this.related,
    this.episodes,
    this.artistAvatar, {
    this.token = '',
    this.userId = '',
    this.liked = false,
    this.lists = const [],
    this.subscription,
  });
  final VideoItem item;
  final String subtitle, description, artistAvatar;
  final List<String> tags;
  final List<Source> sources;
  final List<VideoItem> related, episodes;

  /// Form token and user id; both are empty for guests.
  final String token, userId;
  final bool liked;
  final List<ListChoice> lists;
  final Subscription? subscription;
  bool get signedIn => token.isNotEmpty && userId.isNotEmpty;
}

String _text(Element? e, String selector) =>
    e?.querySelector(selector)?.text.trim() ?? '';
String _attr(Element? e, String name) => e?.attributes[name]?.trim() ?? '';

String _url(Uri page, String value) {
  if (value.isEmpty) return '';
  final uri = Uri.tryParse(value);
  if (uri == null) return '';
  final resolved = page.resolveUri(uri);
  return (resolved.isScheme('https') || resolved.isScheme('http')) &&
          resolved.host.isNotEmpty
      ? resolved.toString()
      : '';
}

String _image(Uri page, Element? img) =>
    _url(page, img?.attributes['data-src'] ?? _attr(img, 'src'));
String? _videoId(String href) =>
    RegExp(r'watch\?[^#]*?\bv=(\d+)(?:[&#]|$)').firstMatch(href)?.group(1);

List<VideoItem> _cards(Element? root, Uri page) {
  if (root == null) return [];
  const selectors =
      'div[class^="horizontal-card"], div[class^="user-tab-item-wrapper"], '
      'div[class^="video-item-container"], .playlist-hover-wrap, a[href*="watch?v="]';
  final result = <String, VideoItem>{};
  final series = root.id == 'playlist-scroll';
  for (final card
      in series ? root.children : root.querySelectorAll(selectors)) {
    final simple = card.localName == 'a';
    final link = simple ? card : card.querySelector('a[href*="watch?v="]');
    final id = _videoId(card.attributes['data-href'] ?? _attr(link, 'href'));
    if (id == null || result.containsKey(id)) continue;
    var title = _text(
      card,
      '.title, .video-title, .home-rows-videos-title, .card-mobile-title',
    );
    final legacyPanel = series
        ? card.querySelector('[class^="card-mobile-panel"]')
        : null;
    final thumb =
        legacyPanel?.querySelectorAll('img').elementAtOrNull(1) ??
        card.querySelector('img.main-thumb') ??
        card.querySelector('img');
    if (title.isEmpty) title = _attr(card, 'title');
    if (title.isEmpty && legacyPanel != null) title = _attr(thumb, 'alt');
    if (title.isEmpty) continue;
    final stats = card.querySelectorAll(
      '.stats-container .stat-item, .thumb-container .stat-item',
    );
    final meta = _text(card, '.subtitle, .video-meta-data').split('•');
    result[id] = VideoItem(
      id,
      title,
      _image(page, thumb),
      artist: meta.first.trim().isNotEmpty
          ? meta.first.trim()
          : _text(card, '.meta-author a, .card-mobile-user'),
      date: meta.length > 1
          ? meta.last.trim()
          : _text(card, '.meta-stats span'),
      duration: _text(
        card,
        '[class^="duration"], [class*="card-mobile-duration"]',
      ),
      views: stats.length > 1 ? stats[1].text.trim() : '',
      rating: stats.firstOrNull?.text.trim() ?? '',
      portrait: simple,
    );
  }
  return result.values.toList();
}

class Catalog {
  Catalog(this.host, this.cookie, this.client);
  final String host, cookie;

  /// Replaced in place when the proxy changes, so the session keeps its
  /// identity and open pages stay put.
  http.Client client;
  Uri get origin => Uri.https(host);

  Future<String> _get(String path, [Map<String, dynamic>? query]) async {
    var uri = Uri.https(host, path, query);
    for (var i = 0; i <= 5; i++) {
      final request = http.Request('GET', uri)..followRedirects = false;
      request.headers['Accept-Language'] = 'zh-CN,zh;q=0.9';
      if (cookie.isNotEmpty) request.headers['Cookie'] = cookie;
      final response = await client
          .send(request)
          .timeout(const Duration(seconds: 20));
      final location = response.headers['location'];
      if (response.isRedirect && location != null) {
        await response.stream.drain<void>().timeout(
          const Duration(seconds: 20),
        );
        uri = uri.resolve(location);
        if (uri.origin != origin.origin || uri.userInfo.isNotEmpty) {
          throw const SiteError('站点跳转到了其他域名，请在侧栏切换站点。');
        }
        if (uri.path == '/login') {
          throw const SiteError('当前会话已过期，请重新填写 Cookie。');
        }
        continue;
      }
      final bytes = await response.stream.toBytes().timeout(
        const Duration(seconds: 25),
      );
      if (response.statusCode == 401) {
        throw const SiteError('登录已过期，请重新填写 Cookie。');
      }
      if (response.statusCode == 403) {
        throw const SiteError('站点拒绝访问，请在浏览器中确认访问状态。');
      }
      if (response.statusCode != 200) {
        throw SiteError('请求失败（HTTP ${response.statusCode}）');
      }
      return utf8.decode(bytes, allowMalformed: true);
    }
    throw const SiteError('站点重定向次数过多。');
  }

  /// Submits a form the way the site's own scripts do. [accept] lists extra
  /// status codes the site uses for a successful write.
  Future<String> _post(
    String path,
    String token,
    Map<String, String> fields, {
    Set<int> accept = const {},
  }) async {
    if (cookie.isEmpty || token.isEmpty) {
      throw const SiteError('请先登录。');
    }
    final uri = Uri.https(host, path);
    final request = http.Request('POST', uri)
      ..followRedirects = false
      ..bodyFields = {'_token': token, ...fields};
    request.headers.addAll({
      'Cookie': cookie,
      'X-CSRF-TOKEN': token,
      'X-Requested-With': 'XMLHttpRequest',
      'Accept': 'application/json, text/html, */*',
      'Accept-Language': 'zh-CN,zh;q=0.9',
      'Origin': origin.toString(),
      'Referer': origin.toString(),
    });
    final response = await client
        .send(request)
        .timeout(const Duration(seconds: 20));
    final body = utf8.decode(
      await response.stream.toBytes().timeout(const Duration(seconds: 25)),
      allowMalformed: true,
    );
    final location = response.headers['location'];
    if (response.isRedirect &&
        location != null &&
        uri.resolve(location).path == '/login') {
      throw const SiteError('当前会话已过期，请重新填写 Cookie。');
    }
    final code = response.statusCode;
    if (code == 401 || code == 419) {
      throw const SiteError('登录已过期，请刷新页面或重新填写 Cookie。');
    }
    if ((code < 200 || code >= 300) && !accept.contains(code)) {
      throw SiteError('操作失败（HTTP $code）');
    }
    return body;
  }

  /// Likes or unlikes a video. The site expects the current state in
  /// `like-status`: empty to add, `1` to remove.
  Future<void> setLiked(VideoDetail video, bool liked) =>
      _post('/like', video.token, {
        'like-foreign-id': video.item.id,
        'like-status': liked ? '' : '1',
        'like-user-id': video.userId,
        'like-is-positive': '1',
      });

  /// Removes a liked video from a list page, which has no detail at hand.
  Future<void> unlike(String videoId, String userId, String token) =>
      _post('/like', token, {
        'like-foreign-id': videoId,
        'like-status': '1',
        'like-user-id': userId,
        'like-is-positive': '1',
      });

  Future<void> setInList(
    String listId,
    String videoId,
    bool checked,
    String token,
  ) => _post('/save', token, {
    'input_id': listId,
    'video_id': videoId,
    'is_checked': '$checked',
    'user_id': '',
  });

  /// Creates a playlist that starts with [videoId]. The site answers with
  /// HTTP 500 even when the playlist was created.
  Future<void> createPlaylist(
    String videoId,
    String title,
    String description,
    String token,
  ) => _post(
    '/createPlaylist',
    token,
    {
      'create-playlist-video-id': videoId,
      'playlist-title': title,
      'playlist-description': description,
    },
    accept: {500},
  );

  Future<void> editPlaylist(
    String listId,
    String token, {
    required String title,
    required String description,
    bool delete = false,
  }) => _post(
    '/playlist/$listId',
    token,
    {
      '_method': 'PUT',
      'playlist-title': title,
      'playlist-description': description,
      if (delete) 'playlist-delete': 'on',
    },
    accept: {302},
  );

  /// Removes a video from a playlist or from `saves` (watch later).
  Future<void> removeFromList(
    String listId,
    String videoId,
    String token,
  ) async {
    final body = await _post('/deletePlayitem', token, {
      'playlist_id': listId,
      'video_id': videoId,
      'count': '1',
    });
    Object? reply;
    try {
      reply = jsonDecode(body);
    } on FormatException {
      reply = null;
    }
    if (reply is! Map || '${reply['video_id']}' != videoId) {
      throw const SiteError('站点未确认移除，请刷新后重试。');
    }
  }

  /// Subscribes or unsubscribes. `subscribe-status` carries the current
  /// state: empty to subscribe, `1` to unsubscribe.
  Future<void> setSubscribed(Subscription sub, bool subscribed, String token) =>
      _post('/subscribe', token, {
        'subscribe-user-id': sub.userId,
        'subscribe-artist-id': sub.artistId,
        'subscribe-status': subscribed ? '' : '1',
      });

  /// Home rows: container index, title, search key and value.
  List<(int, String, String, String)> get _rows {
    final av = host == 'javchu.com';
    return [
      (2, av ? '最新 AV' : '最新里番', 'genre', av ? '日本AV' : '裏番'),
      (0, '最新上市', 'sort', '最新上市'),
      (1, '最新上传', 'sort', '最新上傳'),
      (13, '他们在看', 'sort', '他們在看'),
      (3, av ? '素人业余' : '泡面番', 'genre', av ? '素人業餘' : '泡麵番'),
      (5, av ? '高清无码' : 'Motion Anime', 'genre', av ? '高清無碼' : 'Motion Anime'),
      (6, av ? 'AI 解码' : '3D 动画', 'genre', av ? 'AI解碼' : '3DCG'),
      (7, av ? '国产 AV' : '2.5D', 'genre', av ? '國產AV' : '2.5D'),
      (8, av ? '国产素人' : '2D 动画', 'genre', av ? '國產素人' : '2D動畫'),
      (
        10,
        av ? '中文字幕' : 'AI 生成',
        av ? 'tags[]' : 'genre',
        av ? '中文字幕' : 'AI生成',
      ),
      (11, av ? '本日排行' : 'MMD', av ? 'sort' : 'genre', av ? '本日排行' : 'MMD'),
      (
        12,
        av ? '本月排行' : 'Cosplay',
        av ? 'sort' : 'genre',
        av ? '本月排行' : 'Cosplay',
      ),
    ];
  }

  /// Row keys and titles for this site, in site order.
  List<(int, String)> get homeRows => [for (final r in _rows) (r.$1, r.$2)];

  Future<HomeFeed> home() async {
    final doc = html.parse(await _get('/'));
    final root = doc.getElementById('home-rows-wrapper');
    if (root == null) throw const SiteError('未能读取首页，请检查站点是否可访问。');
    final uid = RegExp(r'/user/(\d+)')
        .firstMatch(_attr(doc.getElementById('user-modal-trigger'), 'href'))
        ?.group(1);
    final profile = doc.getElementById('user-modal-dp-wrapper');
    final name = doc.getElementById('user-modal-name')?.text.trim() ?? '';
    final account = uid == null || name.isEmpty
        ? null
        : (
            id: uid,
            name: name,
            avatar: _image(origin, profile?.querySelector('img')),
          );
    final bannerRoot = doc.getElementById('home-banner-wrapper');
    final images =
        bannerRoot?.previousElementSibling?.querySelectorAll('img') ?? [];
    BannerItem? banner;
    if (images.isNotEmpty) {
      final watchLink = RegExp(r'watch\?v=(\d+)');
      final scriptId = doc
          .querySelectorAll('script')
          .map((e) => watchLink.firstMatch(e.text)?.group(1))
          .nonNulls
          .firstOrNull;
      banner = (
        title: _attr(images.first, 'alt'),
        image: _image(origin, images.length > 1 ? images[1] : images.first),
        subtitle: _text(bannerRoot, 'h4'),
        video:
            scriptId ??
            _videoId(_attr(bannerRoot?.previousElementSibling, 'href')) ??
            watchLink.firstMatch(bannerRoot?.innerHtml ?? '')?.group(1),
      );
    }
    final sections = <Section>[];
    final containers = root.children
        .where((e) => e.localName == 'div')
        .toList();
    for (final (index, title, key, value) in _rows) {
      if (index >= containers.length) continue;
      final videos = _cards(containers[index], origin);
      if (videos.isNotEmpty) {
        sections.add((
          key: index,
          title: title,
          filters: {
            key: [value],
          },
          videos: videos,
        ));
      }
    }
    return HomeFeed(account, banner, sections);
  }

  Future<List<VideoItem>> search(
    String text,
    SearchFilters filters,
    int page,
  ) => videoList('/search', page, {
    if (text.trim().isNotEmpty) 'query': text.trim(),
    ...filters,
  });

  Future<List<VideoItem>> videoList(
    String path,
    int page, [
    Map<String, dynamic> params = const {},
  ]) async => (await listPage(path, page, params)).videos;

  Future<ListPage> listPage(
    String path,
    int page, [
    Map<String, dynamic> params = const {},
  ]) async {
    final doc = html.parse(await _get(path, {'page': '$page', ...params}));
    final root = doc.querySelector(
      '.content-padding-new, .home-rows-videos-wrapper, .horizontal-row, .playlist-video-list',
    );
    if (root == null &&
        doc.querySelector(
              '#home-rows-wrapper, .content-padding, .pagination, #playlist-show-description',
            ) ==
            null) {
      throw const SiteError('无法识别列表页面，请检查站点或登录状态。');
    }
    // Some search pages contain both a banner row and a separate results grid.
    final grid = doc.querySelector('.content-padding-new') ?? root ?? doc.body;
    return (
      videos: _cards(grid, origin),
      token: _token(doc),
      description:
          (doc.getElementById('playlist-show-description') ??
                  doc.querySelector('p.playlist-description'))
              ?.text
              .trim() ??
          '',
    );
  }

  String _token(Document doc) =>
      _attr(doc.querySelector('input[name="_token"]'), 'value');

  Future<VideoDetail> video(String id) async {
    final page = Uri.https(host, '/watch', {'v': id});
    final doc = html.parse(await _get('/watch', {'v': id}));
    final title = doc.getElementById('shareBtn-title')?.text.trim() ?? '';
    if (title.isEmpty) throw const SiteError('未能读取视频详情，视频可能已移除或需要登录。');
    final player = doc.querySelector('video#player');
    final sources = <Source>[];
    void addSource(String value, String size) {
      final url = _url(page, value);
      if (url.isEmpty || sources.any((s) => s.url == url)) return;
      final label = size.isEmpty
          ? '默认'
          : (int.tryParse(size) != null ? '${size}P' : size);
      sources.add((label: label, url: url));
    }

    for (final e in player?.querySelectorAll('source[src]') ?? <Element>[]) {
      addSource(_attr(e, 'src'), _attr(e, 'size'));
    }
    addSource(_attr(player, 'src'), '');
    if (sources.isEmpty) {
      final script = doc
          .querySelectorAll('#player-div-wrapper script')
          .map((e) => e.text)
          .join('\n');
      final value = RegExp(
        r'''(?:const|let|var)\s+source\s*=\s*['"]([^'"]+)['"]''',
      ).firstMatch(script)?.group(1);
      if (value != null) addSource(value.replaceAll(r'\/', '/'), '');
    }
    int resolution(Source s) =>
        int.tryParse(RegExp(r'^\d+').stringMatch(s.label) ?? '') ?? 0;
    sources.sort((a, b) => resolution(b).compareTo(resolution(a)));
    final details = doc.querySelector('.video-details-wrapper');
    final caption = details?.querySelector('[class^="video-caption-text"]');
    final stats = RegExp(r'(?:觀看次數|观看次数)[：:]\s*(.+?次)\s*(\d{4}-\d{2}-\d{2})')
        .firstMatch(details?.text ?? '');
    final item = VideoItem(
      id,
      title,
      _url(page, _attr(player, 'poster')),
      artist: doc.getElementById('video-artist-name')?.text.trim() ?? '',
      views: stats?.group(1) ?? '',
      date: stats?.group(2) ?? '',
    );
    return VideoDetail(
      item,
      caption?.previousElementSibling?.text.trim() ?? '',
      caption?.text.trim() ?? '',
      doc
          .querySelectorAll('.single-video-tag a')
          .map(
            (e) =>
                e.text.split(' (').first.replaceFirst(RegExp('^#'), '').trim(),
          )
          .where((s) => s.isNotEmpty)
          .toList(),
      sources,
      _cards(doc.getElementById('related-tabcontent'), page),
      _cards(doc.getElementById('playlist-scroll'), page),
      _image(page, details?.querySelector('a img[style*="border-radius"]')),
      token: _token(doc),
      userId: _attr(doc.querySelector('input[name="like-user-id"]'), 'value'),
      liked: _attr(
        doc.querySelector('[name="like-status"]'),
        'value',
      ).isNotEmpty,
      lists: [
        for (final row in doc.querySelectorAll('div.playlist-checkbox-wrapper'))
          if (row.querySelector('input') case final input?
              when _attr(input, 'id').isNotEmpty)
            (
              id: _attr(input, 'id'),
              title: row.querySelector('span')?.text.trim() ?? '',
              checked: input.attributes.containsKey('checked'),
            ),
      ],
      subscription: _subscription(doc.getElementById('video-subscribe-form')),
    );
  }

  Subscription? _subscription(Element? form) {
    String? field(String name) =>
        form?.querySelector('input[name="$name"]')?.attributes['value'];
    final user = field('subscribe-user-id'),
        artist = field('subscribe-artist-id');
    final status = field('subscribe-status');
    if (user == null || artist == null || status == null) return null;
    if (user.isEmpty || artist.isEmpty) return null;
    return (userId: user, artistId: artist, subscribed: status == '1');
  }

  Future<List<Comment>> comments(String id) async {
    final body = jsonDecode(
      await _get('/loadComment', {'type': 'video', 'id': id}),
    ) as Map;
    final root = html
        .parse(body['comments'] as String? ?? '')
        .getElementById('comment-start');
    final result = <Comment>[];
    final nodes = root?.children.toList() ?? [];
    for (var i = 0; i < nodes.length; i += 4) {
      final group = Element.tag('div')..nodes.addAll(nodes.skip(i).take(4));
      final texts = group.querySelectorAll('.comment-index-text');
      if (texts.length < 2) continue;
      result.add((
        author: _text(texts.first, 'a'),
        date: _text(texts.first, 'span'),
        avatar: _image(origin, group.querySelector('img')),
        text: texts[1].text.trim(),
      ));
    }
    return result;
  }

  Future<List<PlaylistItem>> playlists(String user) async {
    final doc = html.parse(await _get('/user/$user/playlists'));
    final result = <PlaylistItem>[];
    for (final card in doc.querySelectorAll('.user-tab-item-wrapper')) {
      final url = Uri.tryParse(
        _attr(card.querySelector('a.video-link'), 'href'),
      );
      final id = url?.queryParameters['list'];
      if (id != null) {
        result.add((
          id: id,
          title: _text(card, '.title'),
          cover: _image(origin, card.querySelector('img')),
          count: _text(card, '.stat-item'),
        ));
      }
    }
    return result;
  }

  Future<List<PreviewItem>> previews(DateTime month) async {
    final code = '${month.year}${month.month.toString().padLeft(2, '0')}';
    final doc = html.parse(await _get('/previews/$code'));
    final rows = doc.querySelectorAll('.content-padding > div');
    return [
      for (var i = 0; i < rows.length; i += 2)
        if (rows[i].querySelector('.preview-info-cover') != null)
          (
            title: _text(rows[i], 'h4'),
            cover: _image(
              origin,
              rows[i].querySelector('.preview-info-cover img'),
            ),
            brand: _text(rows[i], '.preview-info-content-padding h5 a'),
            date:
                rows[i]
                    .querySelectorAll('.preview-info-content-padding h5')
                    .elementAtOrNull(1)
                    ?.text
                    .trim() ??
                '',
            description: _text(rows.elementAtOrNull(i + 1), 'h5'),
          ),
    ];
  }
}
