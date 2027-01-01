import 'package:flutter_test/flutter_test.dart';
import 'package:hyperstage/ui/widgets/common.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  double opacity(WidgetTester t) => t.widget<Opacity>(find.byType(Opacity)).opacity;

  testWidgets('按顺序错开淡入，最后完全显示', (tester) async {
    await tester.pumpWidget(const MaterialApp(home: EntryFade(index: 3, child: Text('A'))));
    await tester.pump();
    expect(opacity(tester), 0);
    await tester.pump(EntryFade.stagger * 3 + const Duration(milliseconds: 1));
    await tester.pumpAndSettle();
    expect(opacity(tester), 1);
  });

  testWidgets('系统减少动态效果时直接显示', (tester) async {
    await tester.pumpWidget(
      const MediaQuery(
        data: MediaQueryData(disableAnimations: true),
        child: MaterialApp(home: EntryFade(index: 5, child: Text('A'))),
      ),
    );
    await tester.pump();
    await tester.pump();
    expect(opacity(tester), 1);
  });
}
