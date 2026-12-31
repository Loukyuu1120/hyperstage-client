import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:media_kit/media_kit.dart';
import 'package:media_kit_video/media_kit_video.dart';

import '../api/client.dart';
import '../api/online.dart';
import '../state/session.dart';
import 'online_detail_page.dart';

/// 直连多久没出画面就改走放映台中转，和网页端一样是 10 秒。
const directWait = Duration(seconds: 10);

/// 在线片源的播放器。放映台给了视频网站的原地址时先直连，省 NAS 带宽；
/// 10 秒没出画面或者报错，就改走放映台中转，并且这次打开 App 期间这个片源都不再试直连。
class OnlinePlayerPage extends ConsumerStatefulWidget {
  const OnlinePlayerPage({super.key, required this.show, required this.index, this.startMs = 0});
  final OnlineShow show;
  final int index;
  final int startMs;

  @override
  ConsumerState<OnlinePlayerPage> createState() => _OnlinePlayerPageState();
}

class _OnlinePlayerPageState extends ConsumerState<OnlinePlayerPage> {
  late final Player _player = Player();
  late final VideoController _video = VideoController(_player);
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
  Timer? _saveTimer;
  final _subs = <StreamSubscription<dynamic>>[];

  OnlineShow get show => widget.show;
  String get sourceId => show.source.id;

  @override
  void initState() {
    super.initState();
    SystemChrome.setEnabledSystemUIMode(SystemUiMode.immersiveSticky);
    _subs
      ..add(_player.stream.duration.listen((d) {
        if (d > Duration.zero) _markReady();
      }))
      ..add(_player.stream.width.listen((w) {
        if ((w ?? 0) > 0) _markReady();
      }))
      ..add(_player.stream.error.listen(_onError))
      ..add(_player.stream.completed.listen((done) {
        if (done && _ready && _index + 1 < show.episodes.length) _openEpisode(_index + 1, 0);
      }));
    _saveTimer = Timer.periodic(const Duration(seconds: 10), (_) => _save());
    _openEpisode(_index, widget.startMs);
  }

  void _markReady() {
    if (_ready) return;
    _ready = true;
    _directTimer?.cancel();
  }

  void _onError(String e) {
    if (_direct && !_ready) {
      _fallback('直连出错');
    } else if (mounted && !_ready) {
      setState(() => _error = '视频放不出来，可能是网站那边断了');
    }
  }

  Future<void> _openEpisode(int i, int startMs) async {
    final seq = ++_seq;
    await _save();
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
      await _start(direct ?? p.relayUrl, direct: direct != null, startMs: startMs);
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
    await _player.open(Media(
      url,
      httpHeaders: direct ? null : {'User-Agent': userAgent},
      start: Duration(milliseconds: startMs),
    ));
  }

  /// 直连不行：记下这个片源，改走放映台中转，从刚才的位置接着放。
  Future<void> _fallback(String why) async {
    final p = _play;
    if (p == null || !_direct) return;
    noDirectSources.add(sourceId);
    final pos = _player.state.position.inMilliseconds;
    if (mounted) setState(() => _notice = '$why，改由服务器中转');
    await _start(p.relayUrl, direct: false, startMs: pos);
  }

  Future<void> _save() async {
    final pos = _player.state.position.inMilliseconds;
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
    _save();
    _directTimer?.cancel();
    _saveTimer?.cancel();
    for (final s in _subs) {
      s.cancel();
    }
    _player.dispose();
    _client.onlineStop();
    SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
    super.dispose();
  }

  void _pickEpisode() {
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (c) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Wrap(spacing: 8, runSpacing: 8, children: [
            for (var i = 0; i < show.episodes.length; i++)
              (i == _index ? FilledButton.new : OutlinedButton.new)(
                onPressed: () {
                  Navigator.pop(c);
                  _openEpisode(i, 0);
                },
                child: Text(show.episodes[i].name),
              ),
          ]),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final multi = show.episodes.length > 1;
    final title = multi ? '${show.detail.title} · ${show.episodes[_index].name}' : show.detail.title;
    return Scaffold(
      backgroundColor: Colors.black,
      body: Stack(children: [
        Positioned.fill(
          child: _error != null
              ? Center(
                  child: Column(mainAxisSize: MainAxisSize.min, children: [
                    Padding(
                      padding: const EdgeInsets.all(24),
                      child: Text(_error!, textAlign: TextAlign.center, style: const TextStyle(color: Colors.white)),
                    ),
                    FilledButton.tonal(onPressed: () => _openEpisode(_index, 0), child: const Text('重试')),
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
                      if (multi && _index > 0)
                        IconButton(
                          tooltip: '上一集',
                          icon: const Icon(Icons.skip_previous, color: Colors.white),
                          onPressed: () => _openEpisode(_index - 1, 0),
                        ),
                      if (multi && _index + 1 < show.episodes.length)
                        IconButton(
                          tooltip: '下一集',
                          icon: const Icon(Icons.skip_next, color: Colors.white),
                          onPressed: () => _openEpisode(_index + 1, 0),
                        ),
                      if (multi)
                        IconButton(
                          tooltip: '选集',
                          icon: const Icon(Icons.list, color: Colors.white),
                          onPressed: _pickEpisode,
                        ),
                    ],
                  ),
                  fullscreen: const MaterialVideoControlsThemeData(),
                  child: Video(controller: _video),
                ),
        ),
        if (_notice != null)
          Positioned(
            left: 16,
            right: 16,
            bottom: 72,
            child: SafeArea(
              child: Center(
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                  decoration: BoxDecoration(color: Colors.black54, borderRadius: BorderRadius.circular(16)),
                  child: Text(_notice!, style: const TextStyle(color: Colors.white)),
                ),
              ),
            ),
          ),
      ]),
    );
  }
}
