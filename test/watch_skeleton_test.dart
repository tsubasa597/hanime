import 'dart:async';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hanime/data/session.dart';
import 'package:hanime/ui/watch.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'fixtures.dart';

void main() {
  testWidgets('详情加载中和失败时保留播放器与简介骨架，重试后进入正文', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(390, 720);
    addTearDown(tester.view.reset);
    SharedPreferences.setMockInitialValues({});
    FlutterSecureStorage.setMockInitialValues({});
    var gate = Completer<void>();
    var fail = true;
    final model = await LibraryState.load(
      client: MockClient((r) async {
        if (r.url.path == '/watch') {
          await gate.future;
          if (fail) return http.Response('', 500);
        }
        return http.Response(
          '${videoHtml()}$seriesHtml',
          200,
          headers: {'content-type': 'text/html; charset=utf-8'},
        );
      }),
    );
    await tester.pumpWidget(MaterialApp(home: WatchPage(model, '1')));
    await tester.pump();

    // Loading: the player frame with its buttons, and the 简介 tab.
    expect(find.text('加载中...'), findsOneWidget);
    expect(find.byTooltip('返回首页'), findsOneWidget);
    expect(find.byType(BackButton), findsOneWidget);
    expect(tester.getTopLeft(find.text('简介')).dy, greaterThanOrEqualTo(250));

    gate.complete();
    await tester.pumpAndSettle();
    expect(find.text('加载中...'), findsNothing);
    expect(find.textContaining('HTTP 500'), findsOneWidget);
    expect(find.text('简介'), findsOneWidget);
    expect(find.byTooltip('返回首页'), findsOneWidget);

    fail = false;
    gate = Completer<void>()..complete();
    await tester.tap(find.text('重试'));
    await tester.pumpAndSettle();
    expect(find.text('此视频暂无可播放源'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
