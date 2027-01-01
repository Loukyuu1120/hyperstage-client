/// 每秒检查一次播放时间轴。识别出视频尺寸并不代表解码器已持续出帧。
class DiscProgress {
  DiscProgress(this.resume);
  final Duration resume;
  Duration? _last;
  Duration? _advanced;
  int _idle = 0;

  Duration get restartAt => _advanced ?? resume;

  bool stalled(Duration position, {required bool playing, required bool completed}) {
    final previous = _last;
    _last = position;
    if (completed || !playing) {
      _idle = 0;
      return false;
    }
    if (previous != null && position != previous) {
      _idle = 0;
      // 拖动进度条后，缓冲失败时也要从新的位置继续。
      if (position > Duration.zero) _advanced = position;
      return false;
    }
    return ++_idle >= 25;
  }
}
