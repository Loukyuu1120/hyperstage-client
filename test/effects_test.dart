import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:hyperstage/ui/widgets/resource_cards.dart';
import 'package:hyperstage/ui/widgets/wave_seek.dart';

void main() {
  testWidgets('资源侧栏筛选后保留原始索引', (tester) async {
    int? choice;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (ctx) => TextButton(
              onPressed: () async {
                choice = await resourcePanel(
                  ctx,
                  [
                    {'Name': 'A 1080P SDR', 'Id': 'a'},
                    {'Name': 'B 4K HDR', 'Id': 'b', 'Size': 10485760, 'Bitrate': 2300000},
                  ],
                  'a',
                  '测试服',
                );
              },
              child: const Text('资源'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('资源'));
    await tester.pumpAndSettle();
    expect(find.textContaining('2.30 Mbps'), findsOneWidget);
    await tester.tap(find.widgetWithText(FilterChip, '4K'));
    await tester.pumpAndSettle();
    expect(find.text('A 1080P SDR'), findsNothing);
    await tester.tap(find.text('B 4K HDR'));
    await tester.pumpAndSettle();
    expect(choice, 1);
  });
  testWidgets('暂停后进度波纹停止刷新', (tester) async {
    Widget build(bool playing) => MaterialApp(
      home: WaveSeek(playing: playing, progress: .5, child: const SizedBox.expand()),
    );
    await tester.pumpWidget(build(true));
    await tester.pump(const Duration(milliseconds: 110));
    expect(tester.binding.hasScheduledFrame, isTrue);
    await tester.pumpWidget(build(false));
    await tester.pumpAndSettle();
    expect(tester.binding.hasScheduledFrame, isFalse);
  });
}
