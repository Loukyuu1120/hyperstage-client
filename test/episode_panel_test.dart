import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:hyperstage/ui/widgets/episode_panel.dart';
import 'package:hyperstage/api/models.dart';

void main() {
  test('选集显示季集、分辨率、时长和体积', () {
    final item = BaseItem({
      'Name': '测试',
      'ParentIndexNumber': 1,
      'IndexNumber': 6,
      'RunTimeTicks': 14190000000,
      'MediaStreams': [
        {'Type': 'Video', 'Height': 1080},
      ],
      'Size': 356 * 1048576,
    });
    expect(episodeLabel(item), 'S01E06 测试');
    expect(episodeDetails(item, null), '1080P · 23:39 · 356M');
  });
  testWidgets('右侧选集定位当前集，支持切集和点空白关闭', (tester) async {
    await tester.binding.setSurfaceSize(const Size(844, 390));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    int selected = -1, closed = 0;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: EpisodePanel(
            List.generate(
              100,
              (i) => EpisodeChoice(
                '第$i集',
                i == 60,
                () => selected = i,
                const ColoredBox(color: Colors.blue),
                details: '1080P · 23:39 · 356M',
              ),
            ),
            () => closed++,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(tester.getCenter(find.text('第60集')).dx, greaterThan(500));
    await tester.tap(find.text('第61集'));
    expect(selected, 61);
    await tester.tapAt(const Offset(30, 80));
    expect(closed, 2);
  });
}
