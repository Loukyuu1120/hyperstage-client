import 'package:flutter_test/flutter_test.dart';
import 'package:hyperstage/state/stream_tuning.dart';

void main() {
  test('网络播放往前缓冲 96 MB，往回只留 24 MB', () {
    expect(streamPlayerConfiguration.bufferSize, 96 * 1024 * 1024);
    expect(int.parse(streamOptions['demuxer-max-back-bytes']!), lessThan(streamBufferBytes));
    expect(streamOptions['cache'], 'yes');
  });
}
