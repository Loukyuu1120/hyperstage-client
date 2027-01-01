import 'package:flutter_test/flutter_test.dart';
import 'package:hyperstage/ui/widgets/water_tap.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  testWidgets('water feedback preserves repeated taps, releases and reduced motion', (tester) async {
    var taps = 0;
    Widget build(bool reduce) => MaterialApp(
      home: MediaQuery(
        data: MediaQueryData(disableAnimations: reduce),
        child: Center(
          child: WaterTap(
            child: GestureDetector(
              onTap: () => taps++,
              behavior: HitTestBehavior.opaque,
              child: const SizedBox.square(dimension: 48),
            ),
          ),
        ),
      ),
    );
    await tester.pumpWidget(build(false));
    final button = find.byType(WaterTap);
    final transform = find.descendant(of: button, matching: find.byType(Transform));
    double scale() => tester.widget<Transform>(transform).transform.entry(0, 0);
    final hold = await tester.startGesture(tester.getCenter(button));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 150));
    expect(scale(), lessThan(1));
    await hold.up();
    await tester.tap(button);
    await tester.tap(button);
    await tester.pumpAndSettle();
    expect(taps, 3);
    expect(scale(), closeTo(1, .001));
    await tester.pumpWidget(build(true));
    await tester.tap(button);
    expect(transform, findsNothing);
    expect(taps, 4);
  });
}
