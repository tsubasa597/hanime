import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hanime/player/mpv_log.dart';
import 'package:hanime/ui/settings.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  test('只保留最近的日志并带时间', () {
    final log = MpvLog(capacity: 2);
    final at = DateTime(2026, 12, 3, 9, 8, 7, 654);
    log.add('warn', 'vo/gpu', 'a\n', at: at);
    log.add('error', 'cplayer', 'b', at: at);
    log.add('warn', 'ffmpeg', 'c', at: at);
    expect(log.lines, [
      '09:08:07.654 error [cplayer] b',
      '09:08:07.654 warn [ffmpeg] c',
    ]);
    log.clear();
    expect(log.lines, isEmpty);
  });

  testWidgets('日志页可复制全部和清空', (tester) async {
    String? copied;
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      (call) async {
        if (call.method == 'Clipboard.setData') {
          copied = (call.arguments as Map)['text'] as String;
        }
        return null;
      },
    );
    final log = MpvLog()
      ..add('warn', 'vo/gpu', '甲')
      ..add('error', 'cplayer', '乙');
    await tester.pumpWidget(MaterialApp(home: MpvLogPage(log)));
    expect(find.textContaining('[vo/gpu] 甲'), findsOneWidget);

    await tester.tap(find.byTooltip('复制全部'));
    await tester.pump();
    expect(copied, log.lines.join('\n'));

    await tester.tap(find.byTooltip('清空'));
    await tester.pump();
    expect(find.text('暂无日志。播放视频后再来查看。'), findsOneWidget);
  });
}
