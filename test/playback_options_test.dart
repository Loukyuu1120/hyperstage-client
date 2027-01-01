import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:hyperstage/state/playback_options.dart';
import 'package:hyperstage/ui/widgets/player_menu.dart';
import 'package:hyperstage/ui/widgets/picture_panel.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  test('顺序、单个、单集循环、列表循环和随机播放', () {
    expect(PlayOrder.sequential.next(0, 3), 1);
    expect(PlayOrder.sequential.next(2, 3), isNull);
    expect(PlayOrder.once.next(1, 3), isNull);
    expect(PlayOrder.repeat.next(1, 3), 1);
    expect(PlayOrder.loop.next(2, 3), 0);
    expect(PlayOrder.random.next(0, 1), 0);
    final rng = Random(12);
    expect({for (var i = 0; i < 100; i++) PlayOrder.random.next(1, 3, rng: rng)}, {0, 2});
    for (final order in PlayOrder.values) {
      expect(order.next(0, 0), isNull);
    }
  });

  test('同季记忆跳过时长，保护续播并隔离账号和片源', () async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    const intro = Duration(seconds: 80), tail = Duration(seconds: 100);
    final options = PlaybackOptions(prefs, 'a')
      ..scope = 'library.1.1'
      ..setMark(true, intro)
      ..setMark(false, tail)
      ..toggle(true)
      ..toggle(false)
      ..order = PlayOrder.loop
      ..software = true
      ..aspect = 'cinema';
    final next = PlaybackOptions(prefs, 'a')..scope = options.scope;
    expect(next.start(Duration.zero), intro);
    expect(next.start(tail), tail);
    expect(next.start(Duration.zero, const Duration(seconds: 30)), Duration.zero);
    expect(next.atCredits(const Duration(seconds: 900), const Duration(seconds: 1000)), isTrue);
    expect(next.atCredits(const Duration(seconds: 900), const Duration(seconds: 1010)), isFalse);
    expect(next.atCredits(Duration.zero, Duration.zero), isFalse);
    next.scope = 'online.1.1';
    expect(next.start(Duration.zero), Duration.zero);
    expect(next.order, PlayOrder.loop);
    expect(next.software, isTrue);
    expect(next.aspect, 'cinema');
    expect(PlaybackOptions(prefs, 'b').order, PlayOrder.sequential);
    expect(PictureMode.values.map((e) => e.ratio).whereType<double>(), [4 / 3, 5 / 4, 16 / 9, 21 / 9, 2.39]);
  });

  testWidgets('横屏毛玻璃菜单可展开、勾选、滚动和返回', (tester) async {
    tester.view.physicalSize = const Size(640, 320);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    var on = false;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: PlayerMenu([
            PlayerMenuItem.branch(
              '片头片尾',
              Icons.movie_outlined,
              () => [
                PlayerMenuItem('自动跳过片头', on, () {
                  on = !on;
                }, keepOpen: true),
                for (var i = 0; i < 9; i++) PlayerMenuItem('项目$i', false, () {}),
              ],
            ),
          ]),
        ),
      ),
    );
    expect(find.byType(BackdropFilter), findsOneWidget);
    await tester.tap(find.text('片头片尾'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('自动跳过片头'));
    await tester.pumpAndSettle();
    expect(find.byIcon(Icons.check), findsOneWidget);
    await tester.ensureVisible(find.text('项目8'));
    await tester.pumpAndSettle();
    expect(find.text('项目8').hitTestable(), findsOneWidget);
    await tester.ensureVisible(find.text('片头片尾'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('片头片尾'));
    await tester.pumpAndSettle();
    expect(find.text('自动跳过片头'), findsNothing);
  });

  test('音轨字幕按剧记住，换一部剧互不影响', () async {
    SharedPreferences.setMockInitialValues({});
    final o = PlaybackOptions(await SharedPreferences.getInstance(), 'u');
    o.scope = 'library.s1.1';
    expect(o.track('audio'), isNull);
    o.setTrack('audio', 'jpn|日语');
    o.setTrack('subtitle', 'off');
    expect(o.track('audio'), 'jpn|日语');
    o.scope = 'library.s2.1';
    expect(o.track('audio'), isNull);
    o.scope = 'library.s1.1';
    expect(o.track('subtitle'), 'off');
  });

  test('手动选的版本按剧记住，可以清掉', () async {
    SharedPreferences.setMockInitialValues({});
    final o = PlaybackOptions(await SharedPreferences.getInstance(), 'u');
    o.scope = 'library.s1.1';
    expect(o.version, isNull);
    o.version = '4K';
    expect(o.version, '4K');
    o.scope = 'library.s2.1';
    expect(o.version, isNull);
    o.scope = 'library.s1.1';
    o.version = null;
    expect(o.version, isNull);
  });
}
