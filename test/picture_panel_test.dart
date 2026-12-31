import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:hyperstage/ui/widgets/picture_panel.dart';

void main() {
  testWidgets('窄屏画面面板实时缩放、切换比例并重置', (tester) async {
    var current = defaultPicture;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Center(child: SizedBox(width: 288, child: PicturePanel(current, (next) => current = next))),
        ),
      ),
    );
    await tester.tap(find.text('裁切铺满'));
    await tester.pumpAndSettle();
    expect(current.mode.fit, BoxFit.cover);
    await tester.tap(find.byType(Slider));
    await tester.pumpAndSettle();
    expect(current.zoom, closeTo(1.5, .02));
    await tester.tap(find.text('拉伸铺满'));
    await tester.pumpAndSettle();
    expect(current.mode.fit, BoxFit.fill);
    expect(current.zoom, 1);
    await tester.tap(find.text('重置'));
    await tester.pumpAndSettle();
    expect(current, defaultPicture);
  });
}
