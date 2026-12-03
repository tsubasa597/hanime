import 'package:flutter_test/flutter_test.dart';
import 'package:hanime/ui/player_overlay.dart';
import 'package:material_ui/material_ui.dart';

Future<void> show(WidgetTester tester, Widget child) => tester.pumpWidget(
  MaterialApp(
    home: Scaffold(
      backgroundColor: Colors.black,
      body: SizedBox(width: 640, height: 360, child: child),
    ),
  ),
);

void main() {
  testWidgets('侧边面板高亮当前项，点选返回序号', (tester) async {
    final picked = <int>[];
    await show(
      tester,
      Align(
        alignment: Alignment.centerRight,
        child: PlayerSidePanel(
          options: const ['关闭', '性能优先', '质量优先'],
          selected: 1,
          onSelected: picked.add,
        ),
      ),
    );
    expect(tester.getSize(find.byType(PlayerSidePanel)).width, 156);
    final colors = Theme.of(tester.element(find.text('关闭'))).colorScheme;
    Color? fill(String label) => tester
        .widget<Material>(
          find.ancestor(of: find.text(label), matching: find.byType(Material)).first,
        )
        .color;
    expect(fill('性能优先'), colors.secondaryContainer);
    expect(fill('关闭'), Colors.transparent);
    await tester.tap(find.text('质量优先'));
    expect(picked, [2]);
  });

  testWidgets('手势指示显示图标、名称、进度和数值', (tester) async {
    await show(
      tester,
      const Center(
        child: GestureIndicator((
          icon: Icons.volume_up,
          label: '音量',
          percent: 1.4,
          text: '60%',
        )),
      ),
    );
    expect(find.byIcon(Icons.volume_up), findsOneWidget);
    expect(find.text('音量'), findsOneWidget);
    expect(find.text('60%'), findsOneWidget);
    final bar = tester.widget<LinearProgressIndicator>(
      find.byType(LinearProgressIndicator),
    );
    expect(bar.value, 1.0);
  });

  testWidgets('菜单按钮在不可用时不响应点击', (tester) async {
    var taps = 0;
    await show(
      tester,
      Row(
        children: [
          PlayerChip(label: '1.0×', tooltip: '播放速度', onPressed: () => taps++),
          const PlayerChip(label: '720P', tooltip: '清晰度', onPressed: null),
        ],
      ),
    );
    await tester.tap(find.text('1.0×'));
    await tester.tap(find.text('720P'));
    expect(taps, 1);
    expect(find.byTooltip('清晰度'), findsOneWidget);
  });
}
