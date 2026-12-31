import 'package:flutter/services.dart';
import 'package:media_kit/media_kit.dart';

/// 系统播放器独占全屏时，用系统时间轴上报进度。
class NativePlayback {
  static const channel = MethodChannel('hyperstage/hdr');
  static NativePlayback? _owner;
  Duration? position;
  bool playing = false;
  bool _closed = false;

  void dispose() {
    _closed = true;
    if (_owner == this) channel.invokeMethod<void>('close').catchError((_) {});
  }

  Future<String?> open(Player player, int profile, String transfer, {void Function()? onNext}) async {
    if (_owner != null || _closed) return null;
    final list = player.state.playlist;
    if (list.medias.isEmpty) return '没有可播放的片源';
    final media = list.medias[list.index];
    final uri = Uri.tryParse(media.uri);
    if (uri == null || !['http', 'https'].contains(uri.scheme)) return '原生模式仅支持网络片源';
    final start = player.state.position;
    final resume = player.state.playing;
    var ended = false;
    final backend = player.platform;
    String? videoTrack;
    _owner = this;
    position = start;
    playing = resume;
    channel.setMethodCallHandler((call) async {
      if (call.method == 'progress' && !_closed) {
        final data = call.arguments as Map;
        position = Duration(milliseconds: data['ms'] as int);
        playing = data['playing'] == true;
      }
    });
    try {
      await player.pause();
      // 释放硬解实例，避免仅支持一路 4K HEVC 的设备无法分配第二个解码器。
      // 纯视频关闭唯一轨道会结束播放，因此只在音轨有效时切换。
      if (backend is NativePlayer && !_closed) {
        final audio = await backend.getProperty('aid');
        final video = await backend.getProperty('vid');
        if ((int.tryParse(audio) ?? 0) > 0 && (int.tryParse(video) ?? 0) > 0 && !_closed) {
          videoTrack = video;
          await backend.setProperty('vid', 'no');
        }
      }
      if (_closed) return null;
      final result = await channel.invokeMapMethod<String, dynamic>('play', {
        'url': media.uri,
        'ms': start.inMilliseconds,
        'profile': profile,
        'transfer': transfer,
        'agent': media.httpHeaders?['User-Agent'],
      });
      if (_closed) return null;
      if (result?['ms'] case final int ms) position = Duration(milliseconds: ms);
      ended = result?['ended'] == true;
      if (ended) {
        final end = player.state.duration;
        if (end > Duration.zero) position = end;
      }
      return result?['error'] as String?;
    } catch (_) {
      return '原生播放不可用，已返回兼容模式';
    } finally {
      channel.setMethodCallHandler(null);
      _owner = null;
      final last = position;

      if (!_closed && player.state.playlist.medias.elementAtOrNull(player.state.playlist.index)?.uri == media.uri) {
        try {
          if (videoTrack != null && backend is NativePlayer) {
            await backend.setProperty('vid', videoTrack);
          }
          if (ended && onNext != null && !_closed) {
            onNext();
          } else if (!_closed && last != null && last != start) {
            await player.seek(last);
          }
          if (!_closed && !ended && resume) await player.play();
        } catch (_) {
          if (!_closed && !ended && resume) await player.play().catchError((_) {});
        }
      }
      position = null;
    }
  }
}
