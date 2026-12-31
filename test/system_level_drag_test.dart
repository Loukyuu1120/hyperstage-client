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
}
