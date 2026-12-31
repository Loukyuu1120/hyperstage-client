import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:media_kit/media_kit.dart';
import 'package:media_kit_video/media_kit_video.dart';

import '../api/client.dart';
import '../api/models.dart';
import '../state/session.dart';

/// 播放页。放映台不转码，原文件直接交给 libmpv 解，HEVC、DTS、TrueHD、MKV 都能放。
class PlayerPage extends ConsumerStatefulWidget {
  const PlayerPage({super.key, required this.itemId, this.startTicks = 0});
  final String itemId;
  final int startTicks;

  @override
  ConsumerState<PlayerPage> createState() => _PlayerPageState();
}

class _PlayerPageState extends ConsumerState<PlayerPage> {
  late final Player _player = Player(configuration: const PlayerConfiguration(title: '放映台'));
  late final VideoController _video = VideoController(_player);
  late final HyperStageClient _client = ref.read(clientProvider)!;

  BaseItem? _item;
  List<MediaSource> _sources = const [];
  MediaSource? _source;
  String _playSessionId = '';
  String? _error;
  Timer? _progressTimer;
  bool _started = false;

  @override
  void initState() {
    super.initState();
    SystemChrome.setEnabledSystemUIMode(SystemUiMode.immersiveSticky);
    SystemChrome.setPreferredOrientations([DeviceOrientation.landscapeLeft, DeviceOrientation.landscapeRight]);
    // 115 直链绑定 User-Agent，播放器要和接口请求用同一个
    final native = _player.platform;
    if (native is NativePlayer) {
      native.setProperty('user-agent', userAgent);
    }
    _prepare();
  }

  Future<void> _prepare() async {
    try {
      final item = await _client.item(widget.itemId);
      final info = await _client.playbackInfo(widget.itemId);
      if (info.sources.isEmpty) throw ApiError('这个条目没有可播放的片源');
      if (!mounted) return;
      setState(() {
        _item = item;
        _sources = info.sources;
        _playSessionId = info.playSessionId;
      });
      await _open(info.sources.first, Duration(microseconds: widget.startTicks ~/ 10));
    } catch (e) {
      if (mounted) setState(() => _error = '$e');
    }
  }

  Future<void> _open(MediaSource src, Duration start) async {
    if (_started) await _reportStopped();
    setState(() => _source = src);
    final url = _client.streamUrl(widget.itemId, src, _playSessionId);
    await _player.open(Media(url, httpHeaders: _client.mediaHeaders, start: start));
    // 外挂字幕：放映台给的 DeliveryUrl
    final subs = src.externalSubtitles;
    if (subs.isNotEmpty) {
      final s = subs.first;
      await _player.setSubtitleTrack(SubtitleTrack.uri(
        _client.absolute(s['DeliveryUrl'] as String),
        title: s['DisplayTitle'] as String? ?? s['Title'] as String?,
        language: s['Language'] as String?,
      ));
    }
    _started = true;
    unawaited(_client.reportStart(_body(start)).catchError((_) {}));
    _progressTimer?.cancel();
    _progressTimer = Timer.periodic(const Duration(seconds: 10), (_) {
      _client.reportProgress(_body(_player.state.position)).catchError((_) {});
    });
  }

  Map<String, dynamic> _body(Duration position, {bool? paused}) => {
        'ItemId': widget.itemId,
        'MediaSourceId': _source?.id,
        'PlaySessionId': _playSessionId,
        'PositionTicks': position.inMicroseconds * 10,
        'IsPaused': paused ?? !_player.state.playing,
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
    if (_started) {
      _reportStopped();
      ref.invalidate(homeProvider);
      ref.invalidate(itemProvider(widget.itemId));
    }
    _player.dispose();
    SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
    SystemChrome.setPreferredOrientations(const []);
    super.dispose();
  }

  void _pickSource() {
    showModalBottomSheet<void>(
      context: context,
      builder: (c) => SafeArea(
        child: ListView(shrinkWrap: true, children: [
          for (final s in _sources)
            ListTile(
              title: Text(s.name.isEmpty ? (s.container ?? s.id) : s.name),
              trailing: s.id == _source?.id ? const Icon(Icons.check) : null,
              onTap: () {
                Navigator.pop(c);
                _open(s, _player.state.position);
              },
            ),
        ]),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final title = _item == null
        ? ''
        : _item!.type == 'Episode'
            ? '${_item!.seriesName ?? ''} ${_item!.subtitle.split(' · ').last} ${_item!.name}'
            : _item!.name;
    return Scaffold(
      backgroundColor: Colors.black,
      body: _error != null
          ? Center(
              child: Column(mainAxisSize: MainAxisSize.min, children: [
                Text(_error!, style: const TextStyle(color: Colors.white)),
                const SizedBox(height: 12),
                FilledButton.tonal(onPressed: () => Navigator.of(context).pop(), child: const Text('返回')),
              ]),
            )
          : MaterialVideoControlsTheme(
              normal: MaterialVideoControlsThemeData(
                topButtonBar: [
                  const BackButton(color: Colors.white),
                  Expanded(
                    child: Text(title,
                        maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(color: Colors.white)),
                  ),
                  if (_sources.length > 1)
                    IconButton(
                      tooltip: '换版本',
                      icon: const Icon(Icons.video_settings, color: Colors.white),
                      onPressed: _pickSource,
                    ),
                ],
              ),
              fullscreen: const MaterialVideoControlsThemeData(),
              child: Video(controller: _video),
            ),
    );
  }
}
