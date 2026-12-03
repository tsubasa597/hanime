import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hanime/data/session.dart';
import 'package:hanime/main.dart';
import 'package:hanime/ui/library_pages.dart';
import 'package:hanime/ui/widgets.dart';
import 'package:material_ui/material_ui.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'fixtures.dart';

Future<LibraryState> mount(WidgetTester tester) async {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = const Size(1280, 800);
  addTearDown(tester.view.reset);
  SharedPreferences.setMockInitialValues({});
  FlutterSecureStorage.setMockInitialValues({});
  final model = await LibraryState.load(
    client: MockClient(
      (r) async => http.Response(
        switch (r.url.path) {
          '/' => homeHtml(signedIn: r.headers['Cookie'] == 'sid=test'),
          '/watch' => '${videoHtml()}$seriesHtml',
          _ => '<div class="content-padding-new">$card</div>',
        },
        200,
        headers: {'content-type': 'text/html; charset=utf-8'},
      ),
    ),
  );
  await tester.pumpWidget(ViewerApp(model));
  await tester.pumpAndSettle();
  return model;
}

void main() {
  testWidgets('原版宽窗侧栏、搜索筛选、播放分栏与窄窗回退', (tester) async {
    await mount(tester);
    expect(tester.getTopLeft(find.byType(AppBar)).dx, 280);
    expect(find.text('冲了么'), findsNothing);
    expect(find.text('本期推荐'), findsOneWidget);
    await tester.tap(find.byTooltip('搜索'));
    await tester.pumpAndSettle();
    expect(tester.getTopLeft(find.byType(TextField)).dx, lessThan(280));
    await tester.tap(find.byTooltip('高级搜索'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('类型'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('里番'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('应用筛选'));
    await tester.pumpAndSettle();
    expect(find.text('类型 · 裏番'), findsOneWidget);
    await tester.tap(find.byTooltip('高级搜索'));
    await tester.pumpAndSettle();
    expect(find.text('高级搜索组合'), findsOneWidget);
    await tester.tap(find.byTooltip('删除组合'));
    await tester.pumpAndSettle();
    expect(find.text('高级搜索组合'), findsNothing);
    await tester.tap(find.byTooltip('应用筛选'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('示例影片'));
    await tester.pumpAndSettle();
    final panel = find.text('相关影片');
    expect(tester.getTopLeft(panel).dx, greaterThan(750));
    await tester.tap(find.byTooltip('切换平板布局'));
    await tester.pumpAndSettle();
    expect(tester.getTopLeft(find.text('简介')).dx, greaterThan(750));
    expect(find.text('留言'), findsNothing);
    final shelf = find.byType(VideoShelf);
    await tester.scrollUntilVisible(
      shelf,
      200,
      scrollable: find
          .descendant(
            of: find.ancestor(
              of: find.text('系列影片'),
              matching: find.byType(ListView),
            ),
            matching: find.byType(Scrollable),
          )
          .first,
    );
    final tiles = tester.widgetList<VideoTile>(
      find.descendant(of: shelf, matching: find.byType(VideoTile)),
    );
    expect({for (final t in tiles) t.item.title: t.playing}, {
      '示例影片': true,
      '第二集': false,
    });
    expect(find.text('现正播放'), findsOneWidget);
    expect(find.text('示例系列'), findsOneWidget);
    await tester.tap(find.text('更多'));
    await tester.pumpAndSettle();
    expect(find.text('(2)'), findsOneWidget);
    expect(find.text('现正播放'), findsNWidgets(2));
    await tester.tapAt(const Offset(10, 10));
    await tester.pumpAndSettle();
    expect(find.text('(2)'), findsNothing);
    tester.view.physicalSize = const Size(390, 720);
    await tester.pumpAndSettle();
    expect(
      tester.getTopLeft(find.text('简介')).dy,
      greaterThan(tester.getCenter(find.text('此视频暂无可播放源')).dy),
    );
    await tester.tap(find.byType(BackButton));
    await tester.pumpAndSettle();
    await tester.tap(find.byType(BackButton));
    await tester.pumpAndSettle();
    expect(find.byType(DrawerButton), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('访客从侧栏输入 Cookie 后刷新账号；已登录可退出', (tester) async {
    final model = await mount(tester);
    await tester.tap(find.text('未登录'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'sid=test');
    await tester.pump();
    await tester.tap(find.text('验证并保存'));
    await tester.pumpAndSettle();
    expect(find.text('测试账户'), findsOneWidget);
    await tester.tap(find.text('喜欢的影片'));
    await tester.pumpAndSettle();
    expect(find.byType(CollectionPage), findsOneWidget);
    expect(find.text('示例影片'), findsOneWidget);
    await tester.tap(find.byType(BackButton));
    await tester.pumpAndSettle();
    await tester.tap(find.text('测试账户'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('退出登录'));
    await tester.pumpAndSettle();
    expect(model.api.cookie, isEmpty);
    expect(find.text('未登录'), findsOneWidget);
  });

  testWidgets('深色主题下缩放跨过桌面断点时保留首页与导航入口', (tester) async {
    final model = await mount(tester);
    await model.setTheme('dark');
    for (final width in [375.0, 768.0, 840.0, 1024.0, 1440.0]) {
      tester.view.physicalSize = Size(width, 800);
      await tester.pumpAndSettle();
      final bar = find.byType(AppBar);
      expect(Theme.of(tester.element(bar)).brightness, Brightness.dark);
      expect(tester.getTopLeft(bar).dx, width < 840 ? 0 : 280);
      expect(
        find.byType(DrawerButton),
        width < 840 ? findsOneWidget : findsNothing,
      );
      expect(find.text('本期推荐'), findsOneWidget);
      expect(tester.takeException(), isNull);
    }
  });
}
