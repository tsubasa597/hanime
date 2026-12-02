import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hanime/data/catalog.dart';
import 'package:hanime/data/session.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'fixtures.dart';

http.Response ok(String body) => http.Response(
  body,
  200,
  headers: {'content-type': 'text/html; charset=utf-8'},
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test('首页映射和横竖卡、清晰度均沿用站点 HTML', () async {
    final api = Catalog(
      'hanime1.me',
      '',
      MockClient(
        (req) async => ok(switch (req.url.path) {
          '/' => homeHtml(signedIn: true),
          '/watch' => videoHtml(
            source:
                '<source size="480" src="/low.mp4">'
                '<source size="720" src="//cdn.example/clip.mp4">',
          ),
          _ => '<div class="home-rows-videos-wrapper">$simpleCard</div>',
        }),
      ),
    );
    final home = await api.home();
    expect(home.account?.id, '7');
    expect(home.banner?.video, '42');
    expect(home.sections.map((s) => s.title), ['最新里番', '最新上市', '最新上传']);
    final item = home.sections.first.videos.single;
    expect(
      (item.id, item.duration, item.artist, item.rating),
      ('42', '12:34', '作者', '96%'),
    );
    expect(item.cover, 'https://hanime1.me/poster.jpg');
    expect((await api.search('', {}, 1)).single.portrait, true);
    final detail = await api.video('42');
    expect(detail.sources, [
      (label: '720P', url: 'https://cdn.example/clip.mp4'),
      (label: '480P', url: 'https://hanime1.me/low.mp4'),
    ]);
    expect(detail.tags, ['示例']);
    expect(detail.related.single.id, '99');
  });
  test('搜索分页保留重复参数，脚本播放源保留完整查询串', () async {
    final api = Catalog(
      'hanime1.me',
      'sid=example',
      MockClient((req) async {
        expect(req.headers['Cookie'], 'sid=example');
        if (req.url.path == '/search') {
          expect(req.url.queryParametersAll['tags[]'], ['示例', '演示']);
          expect(req.url.queryParameters['query'], '查询');
          expect(req.url.queryParameters['page'], '2');
          return ok('<div class="content-padding-new">$card$card</div>');
        }
        return ok(
          '${videoHtml()}<div id="player-div-wrapper"><script>const source = '
          '"/streams/clip.m3u8?t=a%2Bb&v=2";</script></div>',
        );
      }),
    );
    expect(
      (await api.search('查询', {
        'tags[]': ['示例', '演示'],
      }, 2)).length,
      1,
    );
    expect(
      (await api.video('42')).sources.single.url,
      'https://hanime1.me/streams/clip.m3u8?t=a%2Bb&v=2',
    );
  });
  test('跨站重定向不携带会话，拒绝访问不当作空列表', () async {
    var requests = 0;
    final api = Catalog(
      'hanime1.me',
      'sid=test',
      MockClient((r) async {
        requests++;
        expect(r.url.host, 'hanime1.me');
        return http.Response(
          '',
          302,
          isRedirect: true,
          headers: {'location': 'https://another.example/'},
        );
      }),
    );
    await expectLater(api.home(), throwsA(isA<SiteError>()));
    expect(requests, 1);
    final denied = Catalog(
      'hanime1.me',
      '',
      MockClient((_) async => http.Response('', 403)),
    );
    await expectLater(denied.search('', {}, 1), throwsA(isA<SiteError>()));
  });
  test('手动登录先验证再保存，重启、换站和退出保持隔离', () async {
    SharedPreferences.setMockInitialValues({});
    FlutterSecureStorage.setMockInitialValues({});
    http.Client client() => MockClient(
      (r) async =>
          ok(homeHtml(signedIn: r.headers['Cookie'] == 'sid=a=b; lang=zh')),
    );
    final a = await LibraryState.load(client: client());
    expect(
      () => normalizeCookie('sid=value\nAuthorization: bad'),
      throwsA(isA<SiteError>()),
    );
    await a.login('Cookie: sid=a=b; lang=zh;');
    await expectLater(a.login('sid=expired'), throwsA(isA<SiteError>()));
    a.dispose();
    final b = await LibraryState.load(client: client());
    expect((await b.home).account?.name, '测试账户');
    await b.switchSite('hanime1.com');
    expect(b.api.cookie, '');
    await b.switchSite('hanime1.me');
    expect(b.api.cookie, 'sid=a=b; lang=zh');
    final prefs = await SharedPreferences.getInstance();
    expect(
      prefs.getKeys().any((k) => prefs.get(k).toString().contains('sid=a=b')),
      false,
    );
    await b.logout();
    b.dispose();
    final c = await LibraryState.load(client: client());
    expect(c.api.cookie, '');
    c.dispose();
  });

  test('观看进度和筛选组合按站点保存，换站后旧播放器不会覆盖历史', () async {
    SharedPreferences.setMockInitialValues({});
    FlutterSecureStorage.setMockInitialValues({});
    Future<LibraryState> open() =>
        LibraryState.load(client: MockClient((_) async => ok(homeHtml())));
    final first = await open();
    final site = first.api;
    const video = VideoItem('42', '示例影片', '/cover.jpg');
    await first.rememberVideo(site, video, const Duration(seconds: 22));
    await first.rememberVideo(site, video, const Duration(seconds: 37));
    await first.rememberCombination((
      query: '示例',
      filters: {
        'genre': ['2D動畫'],
      },
    ));
    await first.switchSite('hanime1.com');
    await first.rememberVideo(site, video, Duration.zero);
    expect(first.history, isEmpty);
    expect(first.combinations, isEmpty);
    await first.switchSite('hanime1.me');
    first.dispose();
    final reopened = await open();
    expect(reopened.history.single.position, const Duration(seconds: 37));
    expect(reopened.combinations.single.filters['genre'], ['2D動畫']);
    reopened.dispose();
  });

  test('观看页解析登录状态、清单与订阅，访客无写入凭据', () async {
    final api = Catalog(
      'hanime1.me',
      'sid=a',
      MockClient((_) async => ok('${videoHtml()}$memberHtml')),
    );
    final detail = await api.video('42');
    expect((detail.token, detail.userId, detail.liked), ('tok123', '7', true));
    expect(detail.signedIn, true);
    expect(detail.lists, [
      (id: 'WL', title: '稍後觀看', checked: true),
      (id: 'PL9', title: '我的清单', checked: false),
    ]);
    expect(detail.subscription, (
      userId: '7',
      artistId: '300',
      subscribed: false,
    ));
    final guest = await Catalog(
      'hanime1.me',
      '',
      MockClient((_) async => ok(videoHtml())),
    ).video('42');
    expect((guest.signedIn, guest.subscription), (false, null));
    expect(guest.lists, isEmpty);
  });

  test('写操作携带令牌并沿用原版字段，站点的特殊状态码视为成功', () async {
    final sent = <String, Map<String, String>>{};
    final api = Catalog(
      'hanime1.me',
      'sid=a',
      MockClient((r) async {
        if (r.method == 'GET') return ok('${videoHtml()}$memberHtml');
        expect(r.headers['X-CSRF-TOKEN'], 'tok123');
        expect(r.headers['Cookie'], 'sid=a');
        sent[r.url.path] = r.bodyFields;
        return switch (r.url.path) {
          '/createPlaylist' => http.Response('', 500),
          '/playlist/PL9' => http.Response(
            '',
            302,
            headers: {'location': '/user/7/playlists'},
          ),
          '/deletePlayitem' => http.Response('{"video_id":42}', 200),
          _ => http.Response('{}', 200),
        };
      }),
    );
    final detail = await api.video('42');
    await api.setLiked(detail, false);
    expect(sent['/like'], {
      '_token': 'tok123',
      'like-foreign-id': '42',
      'like-status': '1',
      'like-user-id': '7',
      'like-is-positive': '1',
    });
    await api.setInList('PL9', '42', true, detail.token);
    expect(sent['/save']?['is_checked'], 'true');
    expect(sent['/save']?['input_id'], 'PL9');
    await api.setSubscribed(detail.subscription!, true, detail.token);
    expect(sent['/subscribe']?['subscribe-status'], '');
    await api.createPlaylist('42', '新清单', '', detail.token);
    expect(sent['/createPlaylist']?['playlist-title'], '新清单');
    await api.editPlaylist(
      'PL9',
      detail.token,
      title: '改名',
      description: '',
      delete: true,
    );
    expect(sent['/playlist/PL9']?['_method'], 'PUT');
    expect(sent['/playlist/PL9']?['playlist-delete'], 'on');
    await api.removeFromList('saves', '42', detail.token);
    await expectLater(
      api.removeFromList('saves', '43', detail.token),
      throwsA(isA<SiteError>()),
    );
    final expired = Catalog(
      'hanime1.me',
      'sid=a',
      MockClient((_) async => http.Response('', 419)),
    );
    await expectLater(
      expired.setInList('PL9', '42', false, 'tok123'),
      throwsA(isA<SiteError>()),
    );
    await expectLater(
      Catalog(
        'hanime1.me',
        '',
        MockClient((_) async => ok('')),
      ).unlike('42', '7', 'tok123'),
      throwsA(isA<SiteError>()),
    );
  });

  test('列表页带出令牌和清单简介，观看记录可单条删除与清空', () async {
    SharedPreferences.setMockInitialValues({});
    FlutterSecureStorage.setMockInitialValues({});
    final api = Catalog(
      'hanime1.me',
      'sid=a',
      MockClient(
        (_) async => ok(
          '<input name="_token" value="tok9">'
          '<div id="playlist-show-description">周末补番</div>'
          '<div class="playlist-video-list">$card</div>',
        ),
      ),
    );
    final page = await api.listPage('/playlist', 1, {'list': 'PL9'});
    expect(
      (page.token, page.description, page.videos.single.id),
      ('tok9', '周末补番', '42'),
    );
    final library = await LibraryState.load(
      client: MockClient((_) async => ok(homeHtml())),
    );
    for (final id in ['1', '2', '3']) {
      await library.rememberVideo(
        library.api,
        VideoItem(id, '影片$id', ''),
        Duration.zero,
      );
    }
    await library.forgetVideo('2');
    expect(library.history.map((e) => e.video.id), ['3', '1']);
    await library.clearHistory();
    expect(library.history, isEmpty);
    library.dispose();
  });
}
