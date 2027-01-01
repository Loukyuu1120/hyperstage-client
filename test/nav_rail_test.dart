import 'package:flutter_test/flutter_test.dart';
import 'package:hyperstage/ui/widgets/glass.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  for (final (width, rail) in const [(390.0, false), (820.0, true)]) {
    testWidgets('宽 $width 时${rail ? '用侧栏' : '用底栏'}', (tester) async {
      tester.view.physicalSize = Size(width, 900);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      late bool got;
      late double inset;
      await tester.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (c) {
              got = useNavRail(c);
              inset = navInset(c);
              return const SizedBox();
            },
          ),
        ),
      );
      expect(got, rail);
      expect(inset, rail ? 24 : GlassNavBar.height + 24);
    });
  }

  testWidgets('点侧栏的项目会回调', (tester) async {
    var tapped = -1;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: GlassNavRail(
            items: const [
              GlassNavItem(Icons.home_outlined, Icons.home_rounded, '首页'),
              GlassNavItem(Icons.person_outline_rounded, Icons.person_rounded, '我的'),
            ],
            index: 0,
            onTap: (i) => tapped = i,
          ),
        ),
      ),
    );
    await tester.tap(find.text('我的'));
    expect(tapped, 1);
  });
}
