import '../state/subtitle_selection.dart';

import 'dart:io';

import '../state/stream_tuning.dart';
import 'widgets/playback_host.dart';

import 'dart:async';

import '../api/danmu.dart';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:media_kit/media_kit.dart';
import 'package:media_kit_video/media_kit_video.dart';

import '../api/client.dart';
import '../api/online.dart';
import '../state/session.dart';
import '../state/online.dart' show preferencesProvider;
import '../state/playback_options.dart';
import '../state/video_color.dart';
import 'online_detail_page.dart';
import 'widgets/player_notice.dart';
import 'widgets/stage_player.dart';
import 'widgets/online_image.dart';
import 'widgets/episode_panel.dart';

/// 直连多久没出画面就改走放映台中转，和网页端一样是 10 秒。
const directWait = Duration(seconds: 10);

/// 在线片源的播放器。放映台给了视频网站的原地址时先直连，省 NAS 带宽；
/// 10 秒没出画面或者报错，就改走放映台中转，这次打开 App 期间这个片源都不再试直连。
class OnlinePlayerPage extends ConsumerStatefulWidget {
  const OnlinePlayerPage({super.key, required this.show, required this.index, this.startMs = 0});
  final OnlineShow show;
  final int index;
  final int startMs;

  @override
  ConsumerState<OnlinePlayerPage> createState() => _OnlinePlayerPageState();
}

class _OnlinePlayerPageState extends ConsumerState<OnlinePlayerPage> {
  final _playerNotice = PlayerNotice();
  late final Player _player = Player(configuration: streamPlayerConfiguration);
  late final _subtitles = SubtitleSelection(_player);
  late final VideoColor _color;
  PlaybackHostState? _host;
  late final _options = PlaybackOptions(
    ref.read(preferencesProvider),
    '${ref.read(sessionProvider)!.serverId}.${ref.read(sessionProvider)!.userId}',
  );
  late final VideoController _video = VideoController(
    _player,
    configuration: VideoControllerConfiguration(
      enableHardwareAcceleration: !Platform.isIOS,
      hwdec: _options.software ? 'no' : (Platform.isIOS ? 'videotoolbox-copy' : 'auto'),
    ),
  );
  late final HyperStageClient _client = ref.read(clientProvider)!;
  late final session = ref.read(sessionProvider)!;
  late int _index = widget.index;

  OnlinePlay? _play;
  bool _direct = false;
  bool _ready = false;
  int _seq = 0;
  String? _error;
  String? _notice;
  Timer? _directTimer;
  Timer? _noticeTimer;
  Timer? _saveTimer;
  final _subs = <StreamSubscription<dynamic>>[];

  OnlineShow get show => widget.show;
  String get sourceId => show.source.id;

  @override
  void initState() {
    super.initState();
    _options.scope = 'online.$sourceId.${show.id}';
    _color = VideoColor(_player);
    tuneForStreaming(_player);
    PlayerScreen.enter();
    _host = PlaybackHost.of(context);
    _host?.attach(_player);
    _subs
      ..add(
        _player.stream.duration.listen((d) {
          if (d > Duration.zero) _markReady();
        }),
      )
      ..add(
        _player.stream.width.listen((w) {
          if ((w ?? 0) > 0) _markReady();
        }),
      )
      ..add(_player.stream.error.listen(_onError))
      ..add(
        _player.stream.completed.listen((done) {
          if (!done || !mounted || !_ready) return;
          // 网站断流或地址过期时 mpv 也报「放完了」，离结尾还远就重连，不跳下一集
          final total = _player.state.duration;
          final pos = _color.nativePlayback.position ?? _player.state.position;
          if (total > Duration.zero && pos + const Duration(seconds: 8) < total && _reconnects < 3) {
            _reconnect(pos);
          } else {
            _finish();
          }
        }),
      );
    _saveTimer = Timer.periodic(const Duration(seconds: 10), (_) => _save());
    _openEpisode(_index, widget.startMs);
  }

  void _markReady() {
    if (_ready) return;
    _ready = true;
    _directTimer?.cancel();
    if (mounted && _error != null) setState(() => _error = null);
  }

  void _onError(String e) {
    if (_direct && !_ready) {
      _fallback('直连出错');
    } else if (mounted && !_ready) {
      setState(() => _error = '视频放不出来，可能是网站那边断了或者地址过期了，点重试会重新取地址');
    }
  }

  void _finish() {
    if (!_ready) return;
    final next = _options.order.next(_index, show.episodes.length);
    if (next != null) {
      _openEpisode(next, 0);
    } else if (!_player.state.completed) {
      _player.pause();
      _player.seek(_player.state.duration);
    }
  }

  int _reconnects = 0;

  Future<void> _reconnect(Duration pos) async {
    _reconnects++;
    if (_direct) {
      await _fallback('直连中断了');
      return;
    }
    final seq = _seq;
    final m = pos.inMinutes, sec = pos.inSeconds % 60;
    setState(() => _notice = '播放中断了，正在从 $m:${'$sec'.padLeft(2, '0')} 接着放…');
    try {
      // 中转地址也可能过期，重新向放映台要一次
      final p = await _client.onlinePlay(sourceId, show.episodes[_index].id);
      if (seq != _seq || !mounted) return;
      _play = p;
      await _start(p.relayUrl, direct: false, startMs: pos.inMilliseconds);
    } catch (e) {
      if (seq == _seq && mounted) setState(() => _error = '$e');
    } finally {
      if (seq == _seq && mounted && _notice?.startsWith('播放中断了') == true) setState(() => _notice = null);
    }
  }

  Future<void> _openEpisode(int i, int startMs) async {
    final seq = ++_seq;
    _reconnects = 0;
    final saved = _save();
    if (_ready && _player.state.playing) _player.pause();
    _ready = false;
    _directTimer?.cancel();
    await saved;
    if (!mounted || seq != _seq) return;
    setState(() {
      _index = i;
      _error = null;
      _notice = null;
      _ready = false;
      _play = null;
    });
    try {
      final p = await _client.onlinePlay(sourceId, show.episodes[i].id);
      if (seq != _seq || !mounted) return;
      _play = p;
      final direct = pickDirect(p, sourceId);
      await _start(
        direct ?? p.relayUrl,
        direct: direct != null,
        startMs: _options.start(Duration(milliseconds: startMs)).inMilliseconds,
      );
    } catch (e) {
      if (seq == _seq && mounted) setState(() => _error = '$e');
    }
  }

  Future<void> _start(String url, {required bool direct, required int startMs}) async {
    _direct = direct;
    _ready = false;
    _directTimer?.cancel();
    if (direct) {
      _directTimer = Timer(directWait, () {
        if (!_ready) _fallback('直连 ${directWait.inSeconds} 秒没出画面');
      });
    }
    // 直连时就是普通的视频网站请求；中转地址走放映台，带上我们的 UA
    final seq = _seq;
    _subtitles.reset();
    await _player.open(
      Media(
        url,
        httpHeaders: direct ? null : {'User-Agent': userAgent},
        start: Duration(milliseconds: startMs),
      ),
    );
    if (mounted && seq == _seq && direct == _direct) _subtitles.watch();
  }

  /// 直连不行：记下这个片源，改走放映台中转，从刚才的位置接着放。
  Future<void> _fallback(String why) async {
    final p = _play;
    if (p == null || !_direct || !mounted) return;
    noDirectSources.add(sourceId);
    final pos = (_color.nativePlayback.position ?? _player.state.position).inMilliseconds;
    setState(() => _notice = '$why，改由服务器中转');
    _noticeTimer?.cancel();
    _noticeTimer = Timer(const Duration(seconds: 4), () {
      if (mounted) setState(() => _notice = null);
    });
    await _start(p.relayUrl, direct: false, startMs: pos);
  }

  Future<void> _save() async {
    final pos = (_color.nativePlayback.position ?? _player.state.position).inMilliseconds;
    if (!_ready || show.episodes.isEmpty) return;
    final ep = show.episodes[_index];
    await OnlineHistory.remember(
      session.serverId,
      session.userId,
      OnlineHistory(sourceId, show.id, show.detail.title, show.detail.cover, ep.id, ep.name, pos),
    );
  }

  @override
  void dispose() {
    _playerNotice.dispose();
    // 先停播放器、恢复屏幕方向
    _directTimer?.cancel();
    _saveTimer?.cancel();
    _noticeTimer?.cancel();
    for (final s in _subs) {
      s.cancel();
    }
    _save();
    _player.pause();
    _host?.detach(_player);
    PlayerScreen.leave();
    _color.dispose();
    _subtitles.reset();
    _player.dispose();
    _client.onlineStop();
    super.dispose();
  }

  void _close() {
    if (PlaybackMode.of(context) != null) {
      PlaybackHost.of(context)!.close();
    } else {
      Navigator.of(context).maybePop();
    }
  }

  @override
  Widget build(BuildContext context) {
    final host = PlaybackHost.of(context);
    ref.listen(sessionProvider, (before, after) {
      if (after == null || before?.userId != after.userId || before?.baseUrl != after.baseUrl) {
        host?.close();
      }
    });
    final multi = show.episodes.length > 1;
    final title = multi ? '${show.detail.title}  ${show.episodes[_index].name}' : show.detail.title;
    return Scaffold(
      backgroundColor: Colors.black,
      body: StagePlayerView(
        notice: _playerNotice,
        key: ValueKey(_index),
        searchName: show.detail.title,
        episodeNumber: multi ? episodeNumber(show.episodes[_index].name) : null,
        player: _player,
        controller: _video,
        options: _options,
        subtitles: _subtitles,
        onFinish: _finish,
        canSkip: () => mounted && _ready,
        color: _color,
        title: title,
        onClose: _close,
        onPrev: multi && _index > 0 ? () => _openEpisode(_index - 1, 0) : null,
        onNext: multi && _index + 1 < show.episodes.length ? () => _openEpisode(_index + 1, 0) : null,
        episodes: multi
            ? [
                for (var i = 0; i < show.episodes.length; i++)
                  EpisodeChoice(
                    show.episodes[i].name,
                    i == _index,
                    () => _openEpisode(i, 0),
                    OnlineImage(sourceId, show.detail.cover),
                    details: show.detail.title,
                  ),
              ]
            : null,
        overlay: _error != null
            ? Center(
                child: Container(
                  margin: const EdgeInsets.all(32),
                  padding: const EdgeInsets.all(16),
                  decoration: BoxDecoration(color: Colors.black87, borderRadius: BorderRadius.circular(14)),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        _error!,
                        textAlign: TextAlign.center,
                        style: const TextStyle(color: Colors.white),
                      ),
                      const SizedBox(height: 12),
                      FilledButton.tonal(onPressed: () => _openEpisode(_index, 0), child: const Text('重试')),
                    ],
                  ),
                ),
              )
            : _notice != null
            ? Align(
                alignment: const Alignment(0, 0.55),
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                  decoration: BoxDecoration(color: Colors.black54, borderRadius: BorderRadius.circular(18)),
                  child: Text(_notice!, style: const TextStyle(color: Colors.white)),
                ),
              )
            : null,
      ),
    );
  }
}
