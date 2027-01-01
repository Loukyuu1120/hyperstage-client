import 'package:media_kit/media_kit.dart';

/// ISO 原盘音轨编号是光盘 PID，与播放器内部的轨道序号不同。
List<int> discAudioIds(List<Map> tracks) {
  final byId = <int, int>{};
  for (final track in tracks) {
    final id = int.tryParse('${track['Id']}');
    if (id == null || id < 0) continue;
    final lang = track['Language']?.toString().toLowerCase();
    final codec = track['Codec']?.toString().toLowerCase();
    final chinese = const {'chi', 'zho', 'zh', 'chs', 'cht', 'cmn'}.contains(lang);
    final core = const {'ac3', 'eac3', 'aac', 'mp2', 'mp3'}.contains(codec);
    byId[id] = (chinese ? 0 : 2) + (core ? 0 : 1);
  }
  return [
    for (int rank = 0; rank < 4; rank++)
      for (final e in byId.entries)
        if (e.value == rank) e.key,
  ];
}

bool discHasAudioOutput(Map<String, String> props) {
  final channels = int.tryParse(props['audio-out-params/channel-count'] ?? '') ?? 0;
  final rate = int.tryParse(props['audio-out-params/samplerate'] ?? '') ?? 0;
  final ao = props['current-ao'] ?? '';
  if (ao == 'null' || props['aid'] == 'no') return false;
  return channels > 0 || rate > 0 || (ao.isNotEmpty && (double.tryParse(props['audio-pts'] ?? '')?.isFinite ?? false));
}

// 蓝光双层视频优先保留高分辨率主画面。不依据轨道编号猜测增强层。
VideoTrack? discMainVideo(List<VideoTrack> tracks) {
  final videos = tracks
      .where((v) => v.image != true && v.albumart != true && (v.w ?? 0) > 0 && (v.h ?? 0) > 0)
      .toList();
  if (videos.length < 2) return null;
  int pixels(VideoTrack v) => v.w! * v.h!;
  videos.sort((a, b) => pixels(b).compareTo(pixels(a)));
  return pixels(videos[0]) > pixels(videos[1]) ? videos.first : null;
}

AudioTrack? discCoreAudio(List<AudioTrack> tracks, String selected, {bool recovery = false}) {
  final current = tracks.where((a) => a.id == selected).firstOrNull;
  bool core(AudioTrack a) => const {'ac3', 'eac3', 'aac', 'mp2', 'mp3'}.contains(a.codec?.toLowerCase());
  if (!recovery &&
      (current == null || !const {'truehd', 'dts', 'dts_hd', 'mlp'}.contains(current.codec?.toLowerCase()))) {
    return null;
  }
  final alternatives = tracks.where(
    (a) => a.id != selected && core(a) && !RegExp('commentary|解说|评论', caseSensitive: false).hasMatch(a.title ?? ''),
  );
  final same = alternatives
      .where((a) => a.language == current?.language && a.language != null && a.language != 'und' && a.language != '')
      .firstOrNull;
  return same ?? (recovery ? alternatives.firstOrNull : null);
}

/// Output metadata can remain valid when audio timestamps stop advancing.
class DiscAudioMonitor {
  double? _pts;
  Duration? _position;
  String? _track;
  int _failures = 0;

  void reset() {
    _pts = null;
    _position = null;
    _track = null;
    _failures = 0;
  }

  bool needsRecovery(Map<String, String> props, Duration position) {
    final id = props['aid'];
    final elapsed = position - (_position ?? position);
    if (id != _track || elapsed.isNegative || elapsed > const Duration(seconds: 9)) reset();
    final pts = double.tryParse(props['audio-pts'] ?? '');
    final current = pts != null && pts.isFinite ? pts : null;
    final frozen =
        _pts != null && elapsed >= const Duration(seconds: 1) && (current == null || (current - _pts!).abs() < 0.05);
    _position = position;
    _track = id;
    _pts = current ?? _pts;
    if (id == 'no' || (discHasAudioOutput(props) && !frozen)) {
      _failures = 0;
      return false;
    }
    return ++_failures >= 2;
  }
}
