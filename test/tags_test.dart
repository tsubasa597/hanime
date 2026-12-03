import 'package:flutter_test/flutter_test.dart';
import 'package:hanime/ui/widgets.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  testWidgets('标签超过两行时折叠，箭头展开全部，再点收起', (tester) async {
    final tags = [for (var i = 0; i < 30; i++) '标签$i'];
    final tapped = <String>[];
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SizedBox(
            width: 360,
            child: CollapsibleTags(tags, onTap: tapped.add),
          ),
        ),
      ),
    );
    final folded = tester.getSize(find.byType(CollapsibleTags)).height;
    expect(find.text('标签0').hitTestable(), findsOneWidget);
    expect(find.byTooltip('展开').hitTestable(), findsOneWidget);
    // Chips folded away are neither painted nor hit-testable.
    expect(find.text('标签29').hitTestable(), findsNothing);

    await tester.tap(find.byTooltip('展开'));
    await tester.pumpAndSettle();
    expect(
      tester.getSize(find.byType(CollapsibleTags)).height,
      greaterThan(folded),
    );
    await tester.tap(find.text('标签29'));
    expect(tapped, ['标签29']);

    await tester.tap(find.byTooltip('收起'));
    await tester.pumpAndSettle();
    expect(tester.getSize(find.byType(CollapsibleTags)).height, folded);
  });

  testWidgets('标签不超过两行时不显示箭头', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: CollapsibleTags(const ['甲', '乙'], onTap: (_) {}),
        ),
      ),
    );
    expect(find.byIcon(Icons.keyboard_arrow_down).hitTestable(), findsNothing);
    expect(find.text('甲').hitTestable(), findsOneWidget);
  });
}
