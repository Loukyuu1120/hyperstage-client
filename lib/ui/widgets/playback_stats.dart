import 'package:material_ui/material_ui.dart';

import '../../api/media_marks.dart';
import '../../state/video_color.dart';
import 'media_marks.dart';

Duration jumpPlayback(Duration position, Duration total, int seconds) {
  final next = position + Duration(seconds: seconds);
  if (next.isNegative) return Duration.zero;
  return next > total ? total : next;
}

String playbackRate(double value, {bool bytes = false}) {
  final unit = bytes ? 'B/s' : 'bps';
  if (value >= 1e6) return '${(value / 1e6).toStringAsFixed(1)} M$unit';
  if (value >= 1000) return '${(value / 1000).round()} k$unit';
  return '${value.round()} $unit';
}

typedef PlaybackStats = ({List<String> marks, String details, String speed});

PlaybackStats playbackStats(
  Map<String, String> props,
  Signal signal, {
  List<String> hints = const [],
  String? episode,
  String? route,
}) {
  int number(String key) => int.tryParse(props[key] ?? '') ?? 0;
  double decimal(String key) => double.tryParse(props[key] ?? '') ?? 0;
  final w = number('video-params/w'), h = number('video-params/h');
  final codec =
      [
        props['current-tracks/video/codec'],
        props['video-codec-name'],
        props['video-format'],
      ].whereType<String>().where((s) => s.isNotEmpty).firstOrNull ??
      '';
  final hw = props['hwdec-current'] ?? '';
  final audio = props['current-tracks/audio/codec'] ?? '';
  final audioName = [props['current-tracks/audio/title'], props['audio-codec']].whereType<String>().join(' ');
  final fps = decimal('container-fps'), bitrate = decimal('video-bitrate'), speed = decimal('cache-speed');
  final detected = sourceMarks({
    'MediaStreams': [
      if (w > 0 || h > 0 || codec.isNotEmpty)
        {'Type': 'Video', 'Width': w, 'Height': h, 'Codec': codec, 'VideoRange': signal.label},
      if (audio.isNotEmpty || audioName.isNotEmpty) {'Type': 'Audio', 'Codec': audio, 'Title': audioName},
    ],
  });
  // 优先呈现正在解码的轨道。服务端的片源标记只能作为缺失信息的补充。
  final marks = <String>{
    if (hw.isNotEmpty) hw != 'no' ? 'HW' : 'SW',
    if (episode != null && episode.isNotEmpty) episode,
    if (w > 0 || h > 0)
      ...detected.where((v) => RegExp(r'^\d+[KP]$').hasMatch(v))
    else
      ...hints.where((v) => RegExp(r'^\d+[KP]$').hasMatch(v)),
    if (signal.dv)
      'Dolby Vision'
    else if (signal.hdr && hints.contains('HDR10+') && signal.transfer == 'pq')
      'HDR10+'
    else if (signal.hdr && hints.contains('HDR10') && signal.transfer == 'pq')
      'HDR10'
    else if (signal.label.isNotEmpty)
      signal.label
    else
      ...hints.where((v) => ['Dolby Vision', 'HDR10+', 'HDR10', 'HLG', 'SDR', 'HDR'].contains(v)),
    ...detected.where((v) => !RegExp(r'^\d+[KP]$').hasMatch(v) && !['SDR', 'HDR', 'HLG', 'Dolby Vision'].contains(v)),
    if (audio.isEmpty && audioName.trim().isEmpty)
      ...hints.where((v) => ['Dolby Atmos', 'DD+', 'Dolby Digital', 'TrueHD', 'DTS', 'AAC'].contains(v)),
    if (codec.isEmpty) ...hints.where((v) => ['HEVC', 'AVC', 'AV1', 'VP9'].contains(v)),
    ?route,
  };
  return (
    marks: marks.toList(),
    details: [
      if (signal.profile > 0) 'DV P${signal.profile}',
      if (w > 0 && h > 0) '$w×$h',
      if (fps > 0) '${fps.toStringAsFixed(fps == fps.round() ? 0 : 2)} FPS',
      if (bitrate > 0) playbackRate(bitrate),
      if (signal.primaries.isNotEmpty) signal.primaries.toUpperCase(),
      if (props['audio-params/channel-count'] case final String channels when channels.isNotEmpty) '$channels 声道',
    ].join('   ·   '),
    speed: speed > 0 ? playbackRate(speed, bytes: true) : '',
  );
}

class PlaybackBadgeBar extends StatelessWidget {
  const PlaybackBadgeBar(this.stats, {super.key, required this.onTap});
  final PlaybackStats stats;
  final VoidCallback onTap;
  @override
  Widget build(BuildContext context) {
    return Semantics(
      label: '播放信息',
      button: true,
      child: GestureDetector(
        onTap: onTap,
        behavior: HitTestBehavior.opaque,
        child: SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Row(
            children: [
              for (final mark in stats.marks) Padding(padding: const EdgeInsets.only(right: 5), child: MediaMark(mark)),
              if (stats.marks.isEmpty) const Icon(Icons.info_outline, color: Colors.white70, size: 19),
              if (stats.details.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.only(left: 4),
                  child: Text(
                    stats.details,
                    style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: Colors.white),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

String pipelineDetails(Map<String, String> props) {
  final hw = props['hwdec-current'];
  final seconds = double.tryParse(props['demuxer-cache-duration'] ?? '');
  final drops = int.tryParse(props['frame-drop-count'] ?? '');
  final decoderDrops = int.tryParse(props['decoder-frame-drop-count'] ?? '');
  final output = int.tryParse(props['audio-out-params/channel-count'] ?? '');
  return [
    if (hw != null && hw.isNotEmpty) '解码 ${hw == 'no' ? '软件' : hw}',
    if (seconds != null && seconds.isFinite && seconds >= 0) '缓存 ${seconds.toStringAsFixed(1)} 秒',
    if (drops != null) '渲染丢帧 $drops',
    if (decoderDrops != null) '解码丢帧 $decoderDrops',
    if (output != null && output > 0) '输出 $output 声道',
  ].join(' · ');
}
