import 'package:flutter_test/flutter_test.dart';
import 'package:hyperstage/state/playback_options.dart';
import 'package:hyperstage/ui/widgets/comments.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  test('屏蔽词不区分大小写，空词不起作用', () {
    final items = [
      (ms: 0, text: '前方高能', color: 0xffffffff),
      (ms: 1, text: 'AWSL', color: 0xffffffff),
      (ms: 2, text: '好看', color: 0xffffffff),
    ];
    expect(filterComments(items, const []), same(items));
    expect(filterComments(items, const [' ', '']), same(items));
    expect(filterComments(items, const ['awsl', '高能']).map((c) => c.text), ['好看']);
  });

  test('弹幕样式按账号保存', () async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    final a = PlaybackOptions(prefs, 'a');
    expect((a.danmuOpacity, a.danmuScale, a.danmuSpeed, a.danmuArea), (1.0, 1.0, 1.0, .5));
    a
      ..danmuOpacity = .5
      ..danmuScale = 1.25
      ..danmuSpeed = 1.3
      ..danmuArea = .25
      ..danmuBlock = ['剧透'];
    final again = PlaybackOptions(prefs, 'a');
    expect((again.danmuOpacity, again.danmuScale, again.danmuSpeed, again.danmuArea), (.5, 1.25, 1.3, .25));
    expect(again.danmuBlock, ['剧透']);
    expect(PlaybackOptions(prefs, 'b').danmuBlock, isEmpty);
  });
}
