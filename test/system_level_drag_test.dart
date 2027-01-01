import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hyperstage/state/system_level_drag.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final messenger = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  const channel = SystemLevelDrag.channel;
  tearDown(() => messenger.setMockMethodCallHandler(channel, null));

  testWidgets('每次手势从系统实际音量开始，连续微调累计跨过音量档位', (tester) async {
    double level = .4;
    final updates = <double>[];
    messenger.setMockMethodCallHandler(channel, (call) async {
      expectSync(call.method, 'volume');
      if (call.arguments != null) level = ((call.arguments as double) * 10).round() / 10;
      return level;
    });
    SystemLevelDrag begin() => SystemLevelDrag(brightness: false, onValue: updates.add, onError: fail);
    final first = begin();
    first.adjust(.02);
    await tester.pump();
    first.adjust(.02);
    first.adjust(.02);
    await tester.pump();
    expect(updates.last, .5);
    level = .8;
    begin().adjust(-.1);
    await tester.pump();
    expect(updates.last, .7);
  });
  testWidgets('系统亮度保留最低值，未获授权只提示一次', (tester) async {
    final errors = <String>[];
    final brightness = <double>[];
    var denied = false;
    messenger.setMockMethodCallHandler(channel, (call) async {
      expectSync(call.method, 'brightness');
      if (call.arguments == null) return .3;
      if (denied) throw PlatformException(code: 'permission');
      return call.arguments;
    });
    SystemLevelDrag begin() => SystemLevelDrag(brightness: true, onValue: brightness.add, onError: errors.add);
    final first = begin();
    first.adjust(-1);
    await tester.pump();
    expect(brightness, [.01]);
    denied = true;
    final second = begin();
    second.adjust(.1);
    await tester.pump();
    second.adjust(.2);
    await tester.pump();
    expect(errors, ['permission']);
    expect(brightness, [.01]);
  });

  testWidgets('刚回前台时音量尚未就绪，累积手势从当前滑块值开始', (tester) async {
    var reads = 0;
    final writes = <double>[];
    messenger.setMockMethodCallHandler(channel, (call) async {
      if (call.arguments == null) {
        if (++reads <= 2) throw PlatformException(code: 'unavailable');
        return .48;
      }
      writes.add(call.arguments as double);
      return call.arguments;
    });
    final drag = SystemLevelDrag(brightness: false, onValue: (_) {}, onError: fail);
    drag.adjust(.02);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 45));
    expect(writes, isEmpty);
    drag.adjust(.05);
    await tester.pump(const Duration(milliseconds: 90));
    expect(writes.single, closeTo(.55, .001));
  });

  testWidgets('切后台或抬手后停止重试，不迟到修改系统亮度', (tester) async {
    var calls = 0;
    messenger.setMockMethodCallHandler(channel, (call) async {
      calls++;
      throw PlatformException(code: 'unavailable');
    });
    for (final cancel in [false, true]) {
      final drag = SystemLevelDrag(brightness: true, onValue: (_) => fail('误写'), onError: fail);
      drag.adjust(.1);
      await tester.pump();
      if (cancel) {
        drag.cancel();
      } else {
        drag.end();
      }
      await tester.pump(const Duration(seconds: 1));
    }
    expect(calls, 2);
  });
  testWidgets('真实静音时保留零起点，下一次从系统新值继续', (tester) async {
    num level = 0;
    final shown = <double>[];
    messenger.setMockMethodCallHandler(channel, (call) async {
      if (call.arguments != null) level = call.arguments as num;
      return level;
    });
    for (final start in [0, .55]) {
      level = start;
      SystemLevelDrag(brightness: false, onValue: shown.add, onError: fail).adjust(.05);
      await tester.pump();
    }
    expect(shown.first, .05);
    expect(shown.last, closeTo(.60, .001));
  });
}
