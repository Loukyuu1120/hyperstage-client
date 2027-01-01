import 'package:flutter_test/flutter_test.dart';
import 'package:hyperstage/ui/widgets/player_notice.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  testWidgets('player notices pass taps through, replace and expire', (tester) async {
    final notice = PlayerNotice();
    addTearDown(notice.dispose);
    var taps = 0;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Stack(
            children: [
              Positioned.fill(
                child: GestureDetector(behavior: HitTestBehavior.opaque, onTap: () => taps++),
              ),
              PlayerNoticeView(notice),
            ],
          ),
        ),
      ),
    );
    notice.show('画中画未启动');
    await tester.pumpAndSettle();
    final center = tester.getCenter(find.text('画中画未启动'));
    expect(center.dy, lessThan(300));
    await tester.tapAt(center);
    expect(taps, 1);
    await tester.pump(const Duration(seconds: 1));
    notice.show('截图已保存');
    await tester.pumpAndSettle();
    expect(find.text('画中画未启动'), findsNothing);
    await tester.pump(const Duration(seconds: 1));
    expect(find.text('截图已保存'), findsOneWidget);
    await tester.pump(const Duration(seconds: 1));
    await tester.pumpAndSettle();
    expect(find.text('截图已保存'), findsNothing);
  });
}
