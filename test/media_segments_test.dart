import 'package:shared_preferences/shared_preferences.dart';
import 'package:hyperstage/state/playback_options.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hyperstage/api/models.dart';

void main() {
  test('读服务器给的片段，时长为零的不要', () {
    final l = MediaSegment.listOf({
      'Items': [
        {'Type': 'Intro', 'StartTicks': 0, 'EndTicks': 900000000},
        {'Type': 'Outro', 'StartTicks': 13000000000, 'EndTicks': 14000000000},
        {'Type': 'Recap', 'StartTicks': 50, 'EndTicks': 50},
      ],
      'TotalRecordCount': 3,
    });
    expect(l.length, 2);
    expect(l.first.label, '跳过片头');
    expect(l.first.end, const Duration(seconds: 90));
    expect(l.last.label, '跳过片尾');
  });

  test('片段最后一秒不再显示跳过', () {
    const s = MediaSegment('Intro', Duration(seconds: 10), Duration(seconds: 90));
    expect(s.contains(const Duration(seconds: 9)), isFalse);
    expect(s.contains(const Duration(seconds: 10)), isTrue);
    expect(s.contains(const Duration(seconds: 89, milliseconds: 500)), isFalse);
  });

  test('没有这个接口或者格式不对时当没有', () {
    expect(MediaSegment.listOf(null), isEmpty);
    expect(MediaSegment.listOf({'Items': 'x'}), isEmpty);
  });

  test('全局自动跳过按账号保存，默认关', () async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    final a = PlaybackOptions(prefs, 'a');
    expect(a.autoSkipServer, isFalse);
    a.autoSkipServer = true;
    expect(PlaybackOptions(prefs, 'a').autoSkipServer, isTrue);
    expect(PlaybackOptions(prefs, 'b').autoSkipServer, isFalse);
  });

  test('夜间模式按账号保存，默认关', () async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    final a = PlaybackOptions(prefs, 'a')..nightMode = true;
    expect(a.nightMode, isTrue);
    expect(PlaybackOptions(prefs, 'b').nightMode, isFalse);
  });
}
