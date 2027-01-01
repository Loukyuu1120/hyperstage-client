import 'package:media_kit/media_kit.dart';

/// 网络播放的缓冲设置。media_kit 默认只缓冲 32 MB，4K 原盘码率高时只够两三秒，容易卡。
/// 这里往前多缓冲，往回只留一点，起播时少探测一会儿。
const streamBufferBytes = 96 * 1024 * 1024;

const PlayerConfiguration streamPlayerConfiguration = PlayerConfiguration(title: '放映台', bufferSize: streamBufferBytes);

const streamOptions = <String, String>{
  'cache': 'yes',
  'demuxer-max-back-bytes': '${24 * 1024 * 1024}',
  'demuxer-readahead-secs': '120',
  'network-timeout': '30',
  'demuxer-lavf-analyzeduration': '1.5',
};

Future<void> tuneForStreaming(Player player) async {
  final native = player.platform;
  if (native is! NativePlayer) return;
  for (final e in streamOptions.entries) {
    await native.setProperty(e.key, e.value).catchError((_) {});
  }
}
