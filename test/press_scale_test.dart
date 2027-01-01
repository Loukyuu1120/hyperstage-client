import 'package:flutter_test/flutter_test.dart';
import 'package:hyperstage/ui/widgets/common.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  testWidgets('按下缩小，滑动或松手恢复', (tester) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Center(
          child: PressScale(
            child: ColoredBox(color: Colors.red, child: SizedBox.square(dimension: 100)),
          ),
        ),
      ),
    );
    double scale() => tester.widget<AnimatedScale>(find.byType(AnimatedScale)).scale;
    final g = await tester.startGesture(tester.getCenter(find.byType(PressScale)));
    await tester.pump();
    expect(scale(), .96);
    await g.moveBy(const Offset(0, 20));
    await tester.pump();
    expect(scale(), 1);
    await g.up();
    final g2 = await tester.startGesture(tester.getCenter(find.byType(PressScale)));
    await tester.pump();
    expect(scale(), .96);
    await g2.up();
    await tester.pump();
    expect(scale(), 1);
  });
}
