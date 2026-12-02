import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hanime/data/catalog.dart';
import 'package:hanime/data/session.dart';
import 'package:hanime/main.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'fixtures.dart';

Future<LibraryState> open() {
  SharedPreferences.setMockInitialValues({});
  FlutterSecureStorage.setMockInitialValues({});
  return LibraryState.load(
    client: MockClient(
      (_) async => http.Response(
        homeHtml(),
        200,
        headers: {'content-type': 'text/html; charset=utf-8'},
      ),
    ),
  );
}

Source source(String label) =>
    (label: label, url: 'https://cdn.example/$label');

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('默认清晰度优先精确匹配，其次取更低的一档', () async {
    final library = await open();
    final sources = [source('1080P'), source('720P'), source('480P')];
    expect(library.qualityIndex(sources), 0);
    await library.setQuality('720P');
    expect(library.qualityIndex(sources), 1);
    await library.setQuality('360P');
    expect(library.qualityIndex(sources), 2);
    await library.setQuality('1080P');
    expect(library.qualityIndex([source('720P'), source('480P')]), 0);
    expect(library.qualityIndex([source('默认')]), 0);
    library.dispose();
  });

  test('首页分类按保存的顺序排列并隐藏，未排序的保持站点顺序', () async {
    final library = await open();
    Section row(int key) => (key: key, title: '$key', filters: {}, videos: []);
    final site = [row(2), row(0), row(1), row(13)];
    expect(library.arrange(site).map((s) => s.key), [2, 0, 1, 13]);
    await library.setCategories([13, 1], {0});
    expect(library.arrange(site).map((s) => s.key), [13, 1, 2]);
    expect(library.api.homeRows.first, (2, '最新里番'));
    library.dispose();
  });

  test('mpv 参数合并开关与自定义行，代理格式不合法时拒绝保存', () async {
    final library = await open();
    expect(library.mpvProperties, {
      'deband': 'yes',
      'interpolation': 'no',
      'framedrop': 'vo',
      'cache-secs': '60',
    });
    await library.setInterpolation(true);
    await library.setMpvCustom('--deband=no\n\nvolume-max = 150\n# 注释');
    await library.setProxy('127.0.0.1:7890');
    expect(library.mpvProperties, {
      'deband': 'no',
      'interpolation': 'yes',
      'video-sync': 'display-resample',
      'framedrop': 'vo',
      'cache-secs': '60',
      'http-proxy': 'http://127.0.0.1:7890',
      'volume-max': '150',
    });
    await expectLater(
      library.setProxy('example.com'),
      throwsA(isA<SiteError>()),
    );
    expect(library.proxy, '127.0.0.1:7890');
    await library.setProxy('');
    expect(library.mpvProperties.containsKey('http-proxy'), false);
    expect(parseProxy('[::1]:1080'), (host: '::1', port: 1080));
    expect(parseProxy('host:70000'), null);
    library.dispose();
  });

  test('自动播放与续播默认开启，可分别关闭', () async {
    final library = await open();
    expect((library.autoPlay, library.resumePlayback), (true, true));
    await library.setAutoPlay(false);
    await library.setResumePlayback(false);
    expect((library.autoPlay, library.resumePlayback), (false, false));
    library.dispose();
  });

  test('网格列数和卡片数保存后读取，滑动灵敏度沿用原版曲线', () async {
    final library = await open();
    expect(library.searchColumns, [2, 3, 4, 5]);
    await library.setSearchColumns([1, 2, 3, 6]);
    await library.setCardCounts([1.2, 2.5, 3.5, 6.1]);
    expect(library.searchColumns, [1, 2, 3, 6]);
    expect(library.cardCounts, [1.2, 2.5, 3.5, 6.1]);
    expect(library.slideDivisor, 5);
    await library.setSlideSensitivity(9);
    expect(library.slideDivisor, 40);
    library.dispose();
  });

  testWidgets('设置页可调整首页分类并即时作用于首页', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(1280, 900);
    addTearDown(tester.view.reset);
    final library = await open();
    await tester.pumpWidget(ViewerApp(library));
    await tester.pumpAndSettle();
    expect(find.text('最新上市'), findsOneWidget);
    await tester.tap(find.text('设置'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('首页分类'));
    await tester.pumpAndSettle();
    await tester.tap(
      find.descendant(
        of: find.widgetWithText(CheckboxListTile, '最新上市'),
        matching: find.byType(Checkbox),
      ),
    );
    await tester.tap(find.text('保存'));
    await tester.pumpAndSettle();
    expect(find.text('已隐藏 1 个分类'), findsOneWidget);
    for (final group in ['首页与列表', '播放', 'mpv 高级设置', '网络']) {
      await tester.scrollUntilVisible(find.text(group), 200);
      expect(find.text(group), findsOneWidget);
    }
    await tester.tap(find.byType(BackButton));
    await tester.pumpAndSettle();
    expect(find.text('最新上市'), findsNothing);
    expect(find.text('最新里番'), findsOneWidget);
  });
}
