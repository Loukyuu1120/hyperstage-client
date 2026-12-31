import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hyperstage/state/native_playback.dart';
import 'package:media_kit/media_kit.dart';

class TestPlayer extends Fake implements Player {
  @override
  PlatformPlayer? platform;
  @override
  PlayerState state = PlayerState(
    playlist: Playlist([
      Media('https://example.org/video.mp4', httpHeaders: {'User-Agent': 'Stage', 'X-Emby-Token': 'private'}),
    ]),
    playing: true,
    position: const Duration(seconds: 15),
    duration: const Duration(minutes: 1),
  );
  @override
  Future<void> pause() async => state = state.copyWith(playing: false);
  @override
  Future<void> play() async => state = state.copyWith(playing: true);
  @override
  Future<void> seek(Duration duration) async => state = state.copyWith(position: duration);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final messenger = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  const channel = NativePlayback.channel;
  tearDown(() => messenger.setMockMethodCallHandler(channel, null));

  test('交接 P5 片源、进度与 UA，返回后恢复播放', () async {
    final player = TestPlayer();
    final session = NativePlayback();
    messenger.setMockMethodCallHandler(channel, (call) async {
      expect(player.state.playing, isFalse);
      expect(call.arguments, {
        'url': 'https://example.org/video.mp4',
        'ms': 15000,
        'profile': 5,
        'transfer': 'pq',
        'agent': 'Stage',
      });
      await messenger.handlePlatformMessage(
        channel.name,
        channel.codec.encodeMethodCall(const MethodCall('progress', {'ms': 27000, 'playing': true})),
        (_) {},
      );
      expect(session.position, const Duration(seconds: 27));
      return {'ms': 30000};
    });
    expect(await session.open(player, 5, 'pq'), isNull);
    expect(player.state.position, const Duration(seconds: 30));
    expect(player.state.playing, isTrue);
    expect(session.position, isNull);
  });

  test('设备拒绝 P5 时保留原始暂停位置', () async {
    final player = TestPlayer();
    await player.pause();
    messenger.setMockMethodCallHandler(channel, (_) async => {'error': '不支持 P5'});
    expect(await NativePlayback().open(player, 5, 'pq'), '不支持 P5');
    expect(player.state.position, const Duration(seconds: 15));
    expect(player.state.playing, isFalse);
  });

  test('原生通道异常释放会话锁并恢复兼容播放', () async {
    final player = TestPlayer();
    messenger.setMockMethodCallHandler(channel, (_) async => throw PlatformException(code: 'failure'));
    final session = NativePlayback();
    expect(await session.open(player, 0, 'hlg'), isNotNull);
    expect(player.state.playing, isTrue);
    messenger.setMockMethodCallHandler(channel, (_) async => {'ms': 18000});
    expect(await session.open(player, 0, 'hlg'), isNull);
    expect(player.state.position.inSeconds, 18);
  });
  test('原生播放结束只触发一次下一集，不重播片尾', () async {
    final player = TestPlayer();
    var next = 0;
    messenger.setMockMethodCallHandler(channel, (call) async {
      expect(call.arguments['credits'], 10000);
      return {'ms': 50000, 'ended': true};
    });
    await NativePlayback().open(player, 5, 'pq', credits: const Duration(seconds: 10), onNext: () => next++);
    expect(next, 1);
    expect(player.state.playing, isFalse);
  });
  testWidgets('定时暂停可取消，重新设置后只在新截止时间暂停', (tester) async {
    final player = TestPlayer();
    final session = NativePlayback();
    session.setSleep(player, const Duration(minutes: 15));
    session.setSleep(player, null);
    await tester.pump(const Duration(minutes: 16));
    expect(player.state.playing, isTrue);
    session.setSleep(player, const Duration(minutes: 30));
    await tester.pump(const Duration(minutes: 30));
    expect(player.state.playing, isFalse);
    expect(session.sleepUntil, isNull);
    session.dispose();
  });
}
