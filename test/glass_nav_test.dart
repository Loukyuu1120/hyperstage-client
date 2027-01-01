import 'package:flutter_test/flutter_test.dart';
import 'package:hyperstage/ui/widgets/glass.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  testWidgets('glass selection stretches, reverses and follows drag to the edge', (tester) async {
    int current = 0;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          bottomNavigationBar: StatefulBuilder(
            builder: (_, update) => GlassNavBar(
              items: List.generate(5, (i) => GlassNavItem(Icons.star_outline, Icons.star, 'Tab$i')),
              index: current,
              onTap: (i) => update(() => current = i),
            ),
          ),
        ),
      ),
    );
    final lens = find.descendant(of: find.byType(GlassNavBar), matching: find.byType(PositionedDirectional));
    double width() => tester.widget<PositionedDirectional>(lens).width!;
    final rest = width();
    await tester.tap(find.text('Tab4'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 130));
    expect(width(), greaterThan(rest));
    await tester.tap(find.text('Tab1'));
    await tester.pumpAndSettle();
    expect(current, 1);
    expect(width(), closeTo(rest, .01));
    expect(tester.widget<PositionedDirectional>(lens).start, closeTo(rest + 5, .01));
    await tester.drag(find.text('Tab1'), const Offset(600, 0));
    await tester.pumpAndSettle();
    expect(current, 4);
    expect(tester.widget<PositionedDirectional>(lens).start, closeTo(4 * rest + 5, .01));
  });
}
