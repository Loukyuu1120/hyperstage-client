import 'dart:io';

import 'widgets/playback_host.dart';

import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:media_kit/media_kit.dart';
import 'package:media_kit_video/media_kit_video.dart';

import '../api/client.dart';
import '../api/models.dart';
import '../state/session.dart';
import '../state/video_color.dart';
import 'widgets/stage_player.dart';
import 'widgets/common.dart';
import 'widgets/episode_panel.dart';

/// 媒体库的播放页。放映台不转码，原文件直接交给 libmpv 解，HEVC、DTS、TrueHD、MKV 都能放。
class PlayerPage extends ConsumerStatefulWidget {
  const PlayerPage({super.key, required this.itemId, this.startTicks = 0});
  final String itemId;
  final int startTicks;

  @override
  ConsumerState<PlayerPage> createState() => _PlayerPageState();
}

class _PlayerPageState extends ConsumerState<PlayerPage> {
  late final Player _player = Player(configuration: const PlayerConfiguration(title: '放映台'));
  late final VideoColor _color;
  PlaybackHostState? _host;
  late final VideoController _video = VideoController(
    _player,
    configuration: VideoControllerConfiguration(
      enableHardwareAcceleration: !Platform.isIOS,
      hwdec: Platform.isIOS ? 'videotoolbox-copy' : null,
    ),
  );
  late final HyperStageClient _client = ref.read(clientProvider)!;
  late final ProviderContainer _container = ProviderScope.containerOf(context, listen: false);

  late String _itemId = widget.itemId;
  BaseItem? _item;
  List<BaseItem> _episodes = const [];
  List<MediaSource> _sources = const [];
  MediaSource? _source;
  String _playSessionId = '';
  String? _error;
  Timer? _progressTimer;
  bool _started = false;
  StreamSubscription<bool>? _done;

  @override
  void initState() {
    super.initState();
    _color = VideoColor(_player);
    _container.hashCode; // 现在就取，dispose 时 context 已经不能用了
    PlayerScreen.enter();
    _host = PlaybackHost.of(context);
    _host?.attach(_player);
    // 115 直链绑定 User-Agent，播放器要和接口请求用同一个
    final native = _player.platform;
    if (native is NativePlayer) native.setProperty('user-agent', userAgent);
    _done = _player.stream.completed.listen((d) {
      if (d) _step(1);
    });
    _load(widget.itemId, widget.startTicks);
  }

  int get _epIndex => _episodes.indexWhere((e) => e.id == _itemId);

  void _step(int n) {
    final i = _epIndex + n;
    if (_epIndex < 0 || i < 0 || i >= _episodes.length) return;
    final e = _episodes[i];
    _load(e.id, e.played ? 0 : e.positionTicks);
  }

  Future<void> _load(String id, int startTicks) async {
    if (_started) await _reportStopped();
    setState(() {
      _itemId = id;
      _source = null;
      _error = null;
    });
    try {
      final item = await _client.item(id);
      final info = await _client.playbackInfo(id);
      if (info.sources.isEmpty) throw ApiError('这个条目没有可播放的片源');
      if (!mounted) return;
      setState(() {
        _item = item;
        _sources = info.sources;
        _playSessionId = info.playSessionId;
      });
      if (item.type == 'Episode' && item.seriesId != null && !_episodes.any((e) => e.id == id)) {
        _client
            .episodes(item.seriesId!, seasonId: item.seasonId)
            .then((l) {
              if (mounted) setState(() => _episodes = l);
            })
            .catchError((_) {});
      }
      await _open(info.sources.first, Duration(microseconds: startTicks ~/ 10));
    } catch (e) {
      if (mounted) setState(() => _error = '$e');
    }
  }

  List<SubtitleTrack> _external(MediaSource? src) => [
    for (final s in src?.externalSubtitles ?? const <Map<String, dynamic>>[])
      SubtitleTrack.uri(
        _client.absolute(s['DeliveryUrl'] as String),
        title: s['DisplayTitle'] as String? ?? s['Title'] as String?,
        language: s['Language'] as String?,
      ),
  ];

  Future<void> _open(MediaSource src, Duration start) async {
    if (_started && src.id != _source?.id) await _reportStopped();
    setState(() => _source = src);
    final url = _client.streamUrl(_itemId, src, _playSessionId);
    await _player.open(Media(url, httpHeaders: _client.mediaHeaders, start: start));
    // 外挂字幕：放映台给的 DeliveryUrl
    final subs = _external(src);
    if (subs.isNotEmpty) {
      try {
        await _player.setSubtitleTrack(subs.first);
      } catch (_) {
        /* 字幕不可用时继续播放 */
      }
    }
    _started = true;
    unawaited(_client.reportStart(_body(start)).catchError((_) {}));
    _progressTimer?.cancel();
    _progressTimer = Timer.periodic(const Duration(seconds: 10), (_) {
      _client.reportProgress(_body(_player.state.position)).catchError((_) {});
    });
  }

  Map<String, dynamic> _body(Duration position, {bool? paused}) => {
    'ItemId': _itemId,
    'MediaSourceId': _source?.id,
    'PlaySessionId': _playSessionId,
    'PositionTicks': (_color.nativePlayback.position ?? position).inMicroseconds * 10,
    'IsPaused':
        paused ?? !(_color.nativePlayback.position == null ? _player.state.playing : _color.nativePlayback.playing),
    'CanSeek': true,
    'PlayMethod': (_source?.transcodingUrl?.isNotEmpty ?? false) ? 'Transcode' : 'DirectPlay',
  };

  Future<void> _reportStopped() async {
    _progressTimer?.cancel();
    try {
      await _client.reportStopped(_body(_player.state.position, paused: true));
    } catch (_) {}
  }

  @override
  void dispose() {
    // 先停播放器、恢复屏幕方向，别的清理放后面，哪一步出错都不影响这两件事
    final pos = _player.state.position;
    _progressTimer?.cancel();
    _done?.cancel();
    _player.pause();
    _host?.detach(_player);
    PlayerScreen.leave();
    if (_started) {
      _client.reportStopped({..._body(pos, paused: true)}).catchError((_) {});
    }
    _color.dispose();
    _player.dispose();
    // 不能在 dispose 里用 ref，改用提前拿到的容器刷新首页和详情的进度
    _container.invalidate(homeProvider);
    _container.invalidate(historyProvider);
    _container.invalidate(episodesProvider);
    _container.invalidate(itemProvider(widget.itemId));
    _container.invalidate(itemProvider(_itemId));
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
    final it = _item;
    final title = it == null
        ? ''
        : it.type == 'Episode'
        ? '${it.seriesName ?? ''}  ${it.subtitle.split(' · ').last}  ${it.name}'
        : it.name;
    final i = _epIndex;
    return Scaffold(
      backgroundColor: Colors.black,
      body: _error != null && it == null
          ? _ErrorView(message: _error!, onBack: _close)
          : StagePlayerView(
              key: ValueKey((_itemId, it?.id, _source?.id)),
              searchName: it?.id == _itemId && _source != null ? it?.displayName : "",
              episodeNumber: it?.type == "Episode" ? it?.indexNumber : null,
              seasonNumber: it?.parentIndexNumber,
              external: _external(_source),
              player: _player,
              controller: _video,
              color: _color,
              title: title,
              onClose: _close,
              onPrev: i > 0 ? () => _step(-1) : null,
              onNext: i >= 0 && i + 1 < _episodes.length ? () => _step(1) : null,
              episodes: _episodes.isEmpty
                  ? null
                  : [
                      for (final e in _episodes)
                        EpisodeChoice(
                          episodeLabel(e),
                          e.id == _itemId,
                          () => _load(e.id, e.played ? 0 : e.positionTicks),
                          NetImage(
                            e.primaryTag != null
                                ? _client.imageUrl(e.id, tag: e.primaryTag, maxWidth: 320)
                                : _client.backdropFor(e, maxWidth: 320) ?? _client.posterFor(e, maxWidth: 320),
                          ),
                          details: episodeDetails(e, e.id == _itemId ? _source : null),
                        ),
                    ],
              moreTitle: '版本',
              moreItems: [
                for (final s in _sources)
                  PlayerMenuItem(
                    s.name.isEmpty ? (s.container ?? s.id) : s.name,
                    s.id == _source?.id,
                    () => _open(s, _player.state.position),
                  ),
              ],
              overlay: _error == null ? null : _ErrorBanner(_error!),
            ),
    );
  }
}

class _ErrorView extends StatelessWidget {
  const _ErrorView({required this.message, required this.onBack});
  final String message;
  final VoidCallback onBack;

  @override
  Widget build(BuildContext context) => Center(
    child: Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Padding(
          padding: const EdgeInsets.all(24),
          child: Text(
            message,
            textAlign: TextAlign.center,
            style: const TextStyle(color: Colors.white),
          ),
        ),
        FilledButton.tonal(onPressed: onBack, child: const Text('返回')),
      ],
    ),
  );
}

class _ErrorBanner extends StatelessWidget {
  const _ErrorBanner(this.message);
  final String message;

  @override
  Widget build(BuildContext context) => Center(
    child: Container(
      margin: const EdgeInsets.all(32),
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
      decoration: BoxDecoration(color: Colors.black54, borderRadius: BorderRadius.circular(12)),
      child: Text(
        message,
        textAlign: TextAlign.center,
        style: const TextStyle(color: Colors.white),
      ),
    ),
  );
}
