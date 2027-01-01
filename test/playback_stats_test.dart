import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:hyperstage/ui/widgets/playback_stats.dart';

void main() {
  const signal = (transfer: 'pq', matrix: 'dolbyvision', primaries: 'bt.2020', profile: 5);
  const props = {
    'hwdec-current': 'videotoolbox-copy',
    'video-codec-name': 'hevc',
    'video-params/w': '3840',
    'video-params/h': '1600',
    'container-fps': '23.976',
    'video-bitrate': '50200000',
    'cache-speed': '2700000',
    'current-tracks/audio/codec': 'eac3',
    'current-tracks/audio/title': 'English Atmos',
  };
  test('实测轨道优先于片源信息，区分码率和读取速度', () {
    final info = playbackStats(props, signal, hints: ['SDR', '1080P', 'AVC'], episode: 'S1E1');
    expect(info.marks, ['HW', 'S1E1', '4K', 'Dolby Vision', 'Dolby Atmos', 'HEVC']);
    expect(info.details, contains('DV P5'));
    expect(info.details, contains('23.98 FPS'));
    expect(info.details, contains('50.2 Mbps'));
    expect(info.speed, '2.7 MB/s');
  });
  test('缺少旧版编码字段时仍显示实际硬解和缓存丢帧，未知解码器不猜软解', () {
    final data = {
      'current-tracks/video/codec': 'hevc',
      'hwdec-current': 'videotoolbox-copy',
      'demuxer-cache-duration': '4.35',
      'frame-drop-count': '9',
      'audio-out-params/channel-count': '2',
    };
    expect(playbackStats(data, signal).marks, containsAll(['HW', 'HEVC']));
    expect(pipelineDetails(data), contains('渲染丢帧 9'));
    expect(pipelineDetails(data), contains('输出 2 声道'));
    data.remove('hwdec-current');
    expect(playbackStats(data, signal).marks, isNot(contains('SW')));
  });
  test('未知信号不猜测 SDR，跳转限制在片长以内', () {
    expect(playbackStats({}, (transfer: '', matrix: '', primaries: '', profile: 0)).marks, isEmpty);
    const d = Duration(seconds: 90);
    expect(jumpPlayback(const Duration(seconds: 3), d, -10), Duration.zero);
    expect(jumpPlayback(const Duration(seconds: 85), d, 10), d);
  });
  testWidgets('徽标窄屏可横滑，点击显示信息', (tester) async {
    var tapped = false;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SizedBox(
            width: 160,
            height: 40,
            child: PlaybackBadgeBar(playbackStats(props, signal), onTap: () => tapped = true),
          ),
        ),
      ),
    );
    expect(find.text('4K'), findsOneWidget);
    await tester.tap(find.text('4K'));
    expect(tapped, isTrue);
    await tester.drag(find.byType(SingleChildScrollView), const Offset(-450, 0));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });
}
