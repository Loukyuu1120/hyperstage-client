import 'widgets/resource_cards.dart';
import '../state/subtitle_selection.dart';

import 'dart:io';

import '../state/stream_tuning.dart';
import 'widgets/playback_host.dart';

import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:media_kit/media_kit.dart';
import 'package:media_kit_video/media_kit_video.dart';

import '../api/client.dart';
import '../api/iso_isolate.dart';
import '../api/models.dart';
import '../api/media_marks.dart';
import '../state/session.dart';
import '../state/online.dart' show preferencesProvider;
import '../state/playback_options.dart';
import '../state/disc_audio.dart';
import '../state/disc_progress.dart';
import '../state/video_color.dart';
import 'widgets/player_notice.dart';
import 'widgets/stage_player.dart';
import 'widgets/common.dart';
import 'widgets/episode_panel.dart';

/// 媒体库的播放页。放映台不转码，原文件直接交给 libmpv 解，HEVC、DTS、TrueHD、MKV 都能放。
class PlayerPage extends ConsumerStatefulWidget {
  const PlayerPage({
    super.key,
    required this.itemId,
    this.startTicks = 0,
    this.sourceId,
    this.audioOrdinal,
    this.cover,
  });
  final String? cover;
  final int? audioOrdinal;
  final String itemId;
  final String? sourceId;
  final int startTicks;

  @override
  ConsumerState<PlayerPage> createState() => _PlayerPageState();
}

class _PlayerPageState extends ConsumerState<PlayerPage> {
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
      enableHardwareAcceleration: true,
      hwdec: _options.software ? 'no' : (Platform.isIOS ? 'videotoolbox-copy' : 'auto'),
    ),
  );
  late final HyperStageClient _client = ref.read(clientProvider)!;
  late final ProviderContainer _container = ProviderScope.containerOf(context, listen: false);

  late String _itemId = widget.itemId;
  BaseItem? _item;
  List<MediaSegment> _segments = const [];
  List<BaseItem> _episodes = const [];
  List<MediaSource> _sources = const [];
  MediaSource? _source;
  String _playSessionId = '';
  String? _error;
  Timer? _progressTimer;

  /// 预载的下一集：提前要好条目和播放信息，服务器收到播放信息就会先去解析网盘直链，换集时能快不少。
  ({String id, DateTime at, Future<(BaseItem, ({String playSessionId, List<MediaSource> sources}))> data})? _preload;
  bool _started = false;
  StreamSubscription<bool>? _done;
  StreamSubscription<int?>? _videoReady;
  StreamSubscription<Tracks>? _audioReady;
  Timer? _audioTimeout;

  void _selectInitialAudio(int ordinal, int request) {
    void apply(Tracks tracks) {
      if (!mounted || request != _request || _audioReady == null) return;
      final track = tracks.audio.where((t) => t.id != 'auto' && t.id != 'no').elementAtOrNull(ordinal);
      if (track == null) return;
      _audioReady?.cancel();
      _audioReady = null;
      _audioTimeout?.cancel();
      unawaited(
        _player.setAudioTrack(track).catchError((_) {
          if (mounted && request == _request) _playerNotice.show('音轨切换失败，请在播放页重新选择');
        }),
      );
    }

    _audioTimeout = Timer(const Duration(seconds: 10), () {
      if (!mounted || request != _request) return;
      _audioReady?.cancel();
      _audioReady = null;
      _playerNotice.show('未找到所选音轨，已保留播放器当前音轨');
    });
    _audioReady = _player.stream.tracks.listen(apply);
    apply(_player.state.tracks);
  }

  DiscReader? _disc;
  String? _discReport;
  String? _discDiagnostics() => _disc?.diagnostics ?? _discReport;
  void _recordDisc(String reason) {
    if (_disc != null) _discReport = '${_disc!.diagnostics}\n切换原因 · $reason';
  }

  Map<String, dynamic>? _iso;
  int? _audioId;
  int? _burned;
  bool _discSubsOff = false;
  List<Map> get _discSubs => (_iso?['Subtitles'] as List? ?? const []).whereType<Map>().toList();

  bool _keepHevc = true;
  Timer? _audioCheck;
  final _soundMonitor = DiscAudioMonitor();
  final _discOptions = <String, String>{};
  String? _previousChannels;
  final _triedAudio = <int>{};
  bool _triedCore = false;

  Future<void> _prepareDirectTracks(int request) async {
    final native = _player.platform;
    if (native is! NativePlayer || !mounted || request != _request || _disc == null) return;
    try {
      final video = discMainVideo(_player.state.tracks.video);
      if (video != null) {
        final current = await native.getProperty('vid');
        if (!mounted || request != _request) return;
        if (current != video.id) await _player.setVideoTrack(video);
      }
      if (!Platform.isIOS || !mounted || request != _request) return;
      final selected = await native.getProperty('aid');
      if (!mounted || request != _request) return;
      final core = discCoreAudio(_player.state.tracks.audio, selected);
      if (core != null) await _player.setAudioTrack(core);
    } catch (_) {
      // 轨道尚未就绪时，保留自动选择并由后续音频输出检查处理。
    }
  }

  Future<void> _discSound(int request, MediaSource src) async {
    final native = _player.platform;
    if (native is! NativePlayer || !mounted || request != _request) return;
    if (!_player.state.playing || _player.state.buffering || _player.state.completed) {
      _audioReady?.cancel();
      _audioReady = null;
      _audioTimeout?.cancel();
      _soundMonitor.reset();
      _audioCheck = Timer(const Duration(seconds: 2), () => _discSound(request, src));
      return;
    }
    const keys = ['current-ao', 'audio-out-params/channel-count', 'audio-out-params/samplerate', 'audio-pts', 'aid'];
    final values = await Future.wait([for (final key in keys) native.getProperty(key).catchError((_) => '')]);
    if (!mounted || request != _request) return;
    if (!_soundMonitor.needsRecovery(Map.fromIterables(keys, values), _position)) {
      _audioCheck = Timer(const Duration(seconds: 3), () => _discSound(request, src));
      return;
    }
    _soundMonitor.reset();
    final from = _position;
    if (_disc != null) {
      final core = discCoreAudio(_player.state.tracks.audio, values.last, recovery: true);
      if (!_triedCore && core != null) {
        _triedCore = true;
        try {
          await _player.setAudioTrack(core);
          if (!mounted || request != _request) return;
          _audioCheck = Timer(const Duration(seconds: 4), () => _discSound(request, src));
          return;
        } catch (_) {
          if (!mounted || request != _request) return;
        }
      }
      _recordDisc('音频输出中断');
      await _open(src, from, relay: true, keepHevc: true);
      return;
    }
    if (_audioId != null) _triedAudio.add(_audioId!);
    final next = discAudioIds(_audio).where((id) => !_triedAudio.contains(id)).firstOrNull;
    if (next != null && _triedAudio.length < 3) {
      await _open(src, from, relay: true, audio: next, automatic: true);
    } else if (mounted) {
      _playerNotice.show('未检测到声音，请尝试切换音轨');
    }
  }

  Future<void> _setDiscAudio(bool disc) async {
    final native = _player.platform;
    if (native is! NativePlayer) return;
    // 100 Mbps video alone consumes the default 32 MiB in under three seconds.
    const options = {
      'demuxer-max-bytes': '100663296',
      'demuxer-max-back-bytes': '8388608',
      'cache': 'yes',
      'cache-on-disk': 'no',
      'cache-pause': 'yes',
      'cache-pause-wait': '3',
      'audio-buffer': '0.6',
    };
    for (final entry in options.entries) {
      try {
        if (disc) {
          final before = await native.getProperty(entry.key);
          if (before.isEmpty) continue;
          _discOptions.putIfAbsent(entry.key, () => before);
          await native.setProperty(entry.key, entry.value);
        } else {
          final restore = _discOptions.remove(entry.key);
          if (restore != null) await native.setProperty(entry.key, restore);
        }
      } catch (_) {
        /* Some backends do not expose these options. */
      }
    }
    if (disc) {
      _previousChannels ??= await native.getProperty('audio-channels');
      await native.setProperty('audio-channels', 'stereo');
      await native.setProperty('aid', 'auto');
    } else if (_previousChannels != null) {
      await native.setProperty('audio-channels', _previousChannels!.isEmpty ? 'auto' : _previousChannels!);
      _previousChannels = null;
    }
  }

  int _request = 0;
  Duration _offset = Duration.zero;
  Duration _pendingStart = Duration.zero;
  Timer? _watchdog;
  bool _opening = false;
  String? _notice;

  Duration get _position => _opening ? _pendingStart : _offset + _player.state.position;
  Duration get _discDuration {
    final seconds = (_iso?['Duration'] as num?)?.toDouble() ?? 0;
    return seconds > 0
        ? Duration(milliseconds: (seconds * 1000).round())
        : Duration(microseconds: (_item?.runTimeTicks ?? 0) ~/ 10);
  }

  List<Map> get _audio => (_iso?['Audio'] as List? ?? const []).whereType<Map>().toList();

  void _resetDisc() {
    _soundMonitor.reset();
    _audioCheck?.cancel();
    _watchdog?.cancel();
    _videoReady?.cancel();
    _disc?.close();
    _disc = null;
    _iso = null;
    _keepHevc = true;
    _triedCore = false;
    _offset = Duration.zero;
    _audioId = null;
    _notice = null;
    _opening = false;
  }

  /// 放映台没装转码模块时，转换这条路走不通，重试就回到 App 直读
  bool _relayMissing = false;

  void _retryDisc() {
    final src = _source;
    if (src != null) _open(src, _position, relay: !_relayMissing, keepHevc: _keepHevc);
  }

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
    tuneForStreaming(_player);
    _done = _player.stream.completed.listen((d) {
      if (!d || !mounted || _opening || _source == null) return;
      if (_source!.isIso && _discDuration > Duration.zero && _position + const Duration(seconds: 8) < _discDuration) {
        if (_disc != null) {
          _recordDisc('正片提前中断');
          _retryDisc();
        } else {
          setState(() => _error = '原盘视频提前中断');
        }
        return;
      }
      // 网断了或网盘直链过期时，mpv 也会报「放完了」。离结尾还远就当中断，从原位置重新打开
      final total = _player.state.duration;
      final at = _position;
      if (total > Duration.zero && at + const Duration(seconds: 8) < total && _reconnects < 3) {
        _reconnects++;
        _lastReconnect = DateTime.now();
        final reopening = _open(_source!, at, automatic: true);
        // _open 开头会清掉提示，所以在它之后再设
        setState(() => _notice = '播放中断了，正在从 ${_clock(at)} 接着放…');
        reopening.whenComplete(() {
          if (mounted && _notice?.startsWith('播放中断了') == true) setState(() => _notice = null);
        });
        return;
      }
      _finish();
    });
    _load(widget.itemId, widget.startTicks);
  }

  /// 中途断流后自动重连的次数；正常播放两分钟后清零，换集也清零
  int _reconnects = 0;
  DateTime? _lastReconnect;

  static String _clock(Duration d) {
    final h = d.inHours, m = d.inMinutes % 60, sec = d.inSeconds % 60;
    String two(int v) => '$v'.padLeft(2, '0');
    return h > 0 ? '$h:${two(m)}:${two(sec)}' : '${two(m)}:${two(sec)}';
  }

  int get _epIndex => _episodes.indexWhere((e) => e.id == _itemId);

  /// 离结束不到 90 秒，按播放顺序预载下一集（随机、单集循环不预载）。
  void _maybePreload() {
    if (_preload != null || _opening || _options.order != PlayOrder.sequential) return;
    final i = _epIndex;
    if (i < 0 || i + 1 >= _episodes.length) return;
    final total = _player.state.duration;
    if (total <= Duration.zero || total - _player.state.position > const Duration(seconds: 90)) return;
    final id = _episodes[i + 1].id;
    Future<(BaseItem, ({String playSessionId, List<MediaSource> sources}))> data() async =>
        (await _client.item(id), await _client.playbackInfo(id));
    _preload = (id: id, at: DateTime.now(), data: data());
    _preload!.data.ignore();
  }

  void _finish() {
    if (_opening || _source == null) return;
    final i = _epIndex;
    final next = _options.order.next(i < 0 ? 0 : i, i < 0 ? 1 : _episodes.length);
    if (next == null) {
      if (!_player.state.completed) {
        _player.pause();
        _player.seek(_player.state.duration);
      }
      return;
    }
    if (i < 0 || next == i) {
      _open(_source!, _options.start(Duration.zero, _discDuration), relay: _iso != null);
    } else {
      final episode = _episodes[next];
      _load(episode.id, _options.order == PlayOrder.sequential && !episode.played ? episode.positionTicks : 0);
    }
  }

  void _step(int n) {
    final i = _epIndex + n;
    if (_epIndex < 0 || i < 0 || i >= _episodes.length) return;
    final e = _episodes[i];
    _load(e.id, e.played ? 0 : e.positionTicks);
  }

  Future<void> _load(String id, int startTicks) async {
    final request = ++_request;
    _reconnects = 0;
    _relayMissing = false;
    final stopped = _started ? _reportStopped() : null;
    _opening = true;
    if (_player.state.playing) _player.pause();
    if (stopped != null) await stopped;
    if (!mounted || request != _request) return;
    _started = false;
    _resetDisc();
    setState(() {
      _itemId = id;
      _source = null;
      _error = null;
    });
    try {
      final pre = _preload;
      _preload = null;
      final (item, info) = pre != null && pre.id == id && DateTime.now().difference(pre.at) < const Duration(minutes: 5)
          ? await pre.data.catchError((_) async => (await _client.item(id), await _client.playbackInfo(id)))
          : (await _client.item(id), await _client.playbackInfo(id));
      if (info.sources.isEmpty) throw ApiError('这个条目没有可播放的片源');
      if (!mounted || request != _request) return;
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
      _segments = const [];
      _client.mediaSegments(id).then((l) {
        if (mounted && request == _request && _itemId == id) setState(() => _segments = l);
      });
      _options.scope = 'library.${item.seriesId ?? id}.${item.seasonId ?? item.parentIndexNumber ?? 0}';
      final remembered = _options.version;
      final selected = id == widget.itemId && widget.sourceId != null
          ? info.sources.where((source) => source.id == widget.sourceId).firstOrNull
          : (remembered == null ? null : info.sources.where((s) => s.name == remembered).firstOrNull) ??
                info.sources.first;
      if (selected == null) throw ApiError('所选版本已不可用');
      await _open(selected, _options.start(Duration(microseconds: startTicks ~/ 10), _discDuration));
    } catch (e) {
      if (mounted && request == _request) setState(() => _error = '$e');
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

  Future<void> _open(
    MediaSource src,
    Duration start, {
    bool relay = false,
    int? audio,
    int? subtitle,
    bool? keepHevc,
    bool automatic = false,
  }) async {
    final request = ++_request;
    bool current() => mounted && request == _request;
    final same = src.id == _source?.id;
    final previousSubtitle = same ? _burned : null;
    _discSubsOff = subtitle != null ? subtitle < 0 : same && (_discSubsOff || _subtitles.selected == 'no');
    _burned = null;
    _subtitles.reset();
    if (!same || !relay) _discReport = null;
    if (!automatic) _triedAudio.clear();
    final keep = keepHevc ?? (same && relay ? _keepHevc : true);
    final saved = same && relay && keep == _keepHevc ? _iso : null;
    final selected = audio ?? (same ? _audioId : null);
    final ordinal = _itemId == widget.itemId && src.id == (widget.sourceId ?? _sources.firstOrNull?.id)
        ? widget.audioOrdinal
        : null;
    if (_started && !same) await _reportStopped();
    if (!current()) return;
    if (!same) _started = false;
    _progressTimer?.cancel();
    _resetDisc();
    setState(() {
      _source = src;
      _error = null;
      _opening = true;
      _pendingStart = start;
      _notice = src.isIso ? '正在读取原盘目录…' : null;
    });
    try {
      _color.setIosDisc(Platform.isIOS && src.isIso);
      var url = _client.streamUrl(_itemId, src, _playSessionId);
      if (!src.isIso && _previousChannels != null) {
        await _setDiscAudio(false);
        if (!current()) return;
      }
      if (src.isIso) {
        await _player.stop();
        if (!current()) return;
        await _setDiscAudio(true);
        if (!current()) return;
        if (!relay) {
          final disc = _disc = IsolatedIsoStream(Uri.parse(url));
          try {
            url = (await disc.open().timeout(const Duration(seconds: 30))).toString();
          } catch (error) {
            if (current()) {
              final timeout = error is TimeoutException || (error is DiscOpenError && error.timeout);
              final type = error is DiscOpenError ? error.type : '${error.runtimeType}';
              _recordDisc(timeout ? '读取原盘目录超时' : '直读探测失败（$type）');
            }
            disc.close();
            if (!current()) return;
            _disc = null;
          }
        }
        if (!current()) return;
        if (_disc == null) {
          setState(() => _notice = keep ? '正在通过放映台读取原盘正片，保留原视频…' : '正在通过放映台转换原盘视频…');
          _keepHevc = keep;
          Map<String, dynamic> info;
          try {
            info = saved ?? await _client.isoInfo(_itemId, src.id, keepHevc: keep);
          } on ApiError catch (error) {
            if (!current()) return;
            if (keep || error.status != null) rethrow;
            _keepHevc = true;
            info = await _client.isoInfo(_itemId, src.id, keepHevc: true);
            if (!mounted || !current()) return;
            _playerNotice.show('已保留原视频，仅转换音频');
          }
          if (!current()) return;
          _iso = info;
          final ids = discAudioIds(_audio);
          final preferred = ordinal == null || ordinal < 0
              ? null
              : int.tryParse('${_audio.elementAtOrNull(ordinal)?['Id']}');
          _audioId = ids.contains(selected)
              ? selected
              : ids.contains(preferred)
              ? preferred
              : ids.firstOrNull;
          _offset = start;
          if (!_discSubsOff && info['Hardware'] == 'vaapi') {
            final candidate = subtitle ?? previousSubtitle ?? chineseDiscSubtitle(_discSubs);
            if (candidate != null && _discSubs.any((s) => '${s['Id']}' == '$candidate')) _burned = candidate;
          }
          url = _client.isoUrl(
            _itemId,
            src.id,
            _playSessionId,
            start,
            audioId: _audioId,
            subtitleId: _burned,
            keepHevc: _keepHevc,
          );
        }
        setState(() => _notice = _disc != null ? '正在直读 115 原盘正片…' : '正在等待放映台输出视频…');
        _videoReady = _player.stream.width.listen((width) {
          if (current() && (width ?? 0) > 0) {
            _videoReady?.cancel();
            if (_disc != null) unawaited(_prepareDirectTracks(request));
            _audioCheck = Timer(const Duration(seconds: 5), () => _discSound(request, src));
            _watchdog?.cancel();
            if (_disc != null) {
              final progress = DiscProgress(start);
              _watchdog = Timer.periodic(const Duration(seconds: 1), (timer) {
                if (!current() || _disc == null) {
                  timer.cancel();
                  return;
                }
                final state = _player.state;
                if (progress.stalled(state.position, playing: state.playing, completed: state.completed)) {
                  timer.cancel();
                  _recordDisc('播放进度停滞 25 秒');
                  unawaited(_open(src, progress.restartAt, relay: true, keepHevc: true));
                }
              });
            }
            setState(() {
              _notice = null;
              _error = null;
              _opening = false;
            });
          }
        });
        _watchdog = Timer(Duration(seconds: _disc == null ? 95 : 25), () {
          if (!current() || !_opening) return;
          if (_disc != null) {
            _recordDisc('25 秒内未识别视频');
            _open(src, start, relay: true);
          } else {
            setState(() {
              _error = '放映台未输出原盘视频，请检查 ffmpeg 和原盘播放权限';
              _notice = null;
            });
          }
        });
      }
      await _player.open(
        Media(url, httpHeaders: _disc == null ? _client.mediaHeaders : null, start: _iso == null ? start : null),
      );
      if (!current()) return;
      if (_iso == null && ordinal != null && ordinal >= 0) _selectInitialAudio(ordinal, request);
      if (!src.isIso) _opening = false;
    } catch (e) {
      if (!current()) return;
      _watchdog?.cancel();
      if (_disc != null) {
        _recordDisc('播放器打开失败');
        await _open(src, start, relay: true);
        return;
      }
      final message = e is ApiError ? e.message : '打开视频失败，请检查片源或重试';
      _relayMissing = src.isIso && message.contains('转码模块');
      setState(() {
        _notice = null;
        _error = _relayMissing
            ? '原盘直读这次没成功，App 改让放映台转换，但放映台上还没装转码模块。点「重试原盘播放」会再用 App 直读一次；'
                  '也可以在放映台网页「放映台 → 播放优化」里装好转码模块，当作直读失败时的备用。'
            : message;
      });
      return;
    }
    if (!current()) return;
    if (_burned == null && !_discSubsOff) {
      _subtitles.watch(external: _external(src), pids: _disc?.subtitleLanguages ?? const {});
    }
    _started = true;
    unawaited(_client.reportStart(_body(start)).catchError((_) {}));
    _progressTimer?.cancel();
    _progressTimer = Timer.periodic(const Duration(seconds: 10), (_) {
      _maybePreload();
      final last = _lastReconnect;
      if (last != null && DateTime.now().difference(last) > const Duration(minutes: 2) && _player.state.playing) {
        _reconnects = 0;
        _lastReconnect = null;
      }
      _client.reportProgress(_body(_position)).catchError((_) {});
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
    'PlayMethod': _iso != null
        ? (_iso!['Hardware'] == 'copy' ? 'DirectStream' : 'Transcode')
        : (_source?.transcodingUrl?.isNotEmpty ?? false)
        ? 'Transcode'
        : 'DirectPlay',
  };

  Future<void> _reportStopped() async {
    _progressTimer?.cancel();
    try {
      await _client.reportStopped(_body(_position, paused: true));
    } catch (_) {}
  }

  @override
  void dispose() {
    _playerNotice.dispose();
    // 先停播放器、恢复屏幕方向，别的清理放后面，哪一步出错都不影响这两件事
    final stopped = _body(_position, paused: true);
    _progressTimer?.cancel();
    ++_request;
    _resetDisc();
    _done?.cancel();
    _player.pause();
    _host?.detach(_player);
    PlayerScreen.leave();
    if (_started) {
      _client.reportStopped(stopped).catchError((_) {});
    }
    _color.dispose();
    _subtitles.reset();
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
              notice: _playerNotice,
              key: ValueKey((_itemId, it?.id, _source?.id)),
              searchName: it?.id == _itemId && _source != null ? it?.displayName : "",
              episodeNumber: it?.type == "Episode" ? it?.indexNumber : null,
              seasonNumber: it?.parentIndexNumber,
              external: _external(_source),
              player: _player,
              controller: _video,
              options: _options,
              subtitles: _subtitles,
              onFinish: _finish,
              segments: _segments,
              castUrl: _source == null || _source!.isIso
                  ? null
                  : () => _client.streamUrl(_itemId, _source!, _playSessionId),
              canSkip: () => mounted && _started && !_opening && _source != null,
              color: _color,
              disc: _source?.isIso == true,
              discDiagnostics: _source?.isIso == true ? _discDiagnostics : null,
              routeMark: _disc != null
                  ? 'ISO 直读'
                  : _iso != null
                  ? (_iso?['Hardware'] == 'copy' ? 'ISO · AAC' : 'ISO · H.264')
                  : _source?.transcodingUrl?.isNotEmpty == true
                  ? '转码'
                  : null,
              sourceMarksHint: _source != null && _iso == null && _source!.transcodingUrl?.isNotEmpty != true
                  ? sourceMarks(_source!.raw)
                  : const [],
              offset: _offset,
              fullDuration: _iso == null ? null : _discDuration,
              seekDisc: _iso == null ? null : (time) => _open(_source!, time, relay: true),
              burnedSubtitle: _burned != null,
              discSubtitles: [
                if (_burned != null)
                  PlayerMenuItem('关闭原盘字幕', false, () => _open(_source!, _position, relay: true, subtitle: -1)),
                for (final (index, sub) in _discSubs.indexed)
                  if (int.tryParse('${sub['Id']}') case final int id)
                    PlayerMenuItem(
                      'NAS 转码 · ${subtitleLabel(SubtitleTrack('$id', sub['Title']?.toString(), sub['Language']?.toString(), codec: 'pgs'), index + 1)}',
                      _burned == id,
                      () => _open(_source!, _position, relay: true, keepHevc: false, subtitle: id),
                    ),
              ],
              discAudio: _iso == null
                  ? null
                  : [
                      for (final track in _audio)
                        if (int.tryParse("${track['Id']}") case final int id)
                          PlayerMenuItem(
                            track['Title']?.toString() ?? '音轨 $id',
                            id == _audioId,
                            () => _open(_source!, _position, relay: true, audio: id),
                          ),
                    ],
              title: title,
              explicitAudio:
                  widget.audioOrdinal != null &&
                  _itemId == widget.itemId &&
                  _source?.id == (widget.sourceId ?? _sources.firstOrNull?.id),
              cover: widget.cover,
              logo: it?.imageTags['Logo'] == null
                  ? null
                  : _client.imageUrl(it!.id, type: 'Logo', tag: it.imageTags['Logo'].toString(), maxWidth: 440),
              resources: _sources.isEmpty
                  ? null
                  : () async {
                      final list = _sources;
                      final pick = await resourcePanel(
                        context,
                        [for (final s in list) s.raw],
                        _source?.id,
                        ref.read(sessionProvider)?.serverName,
                      );
                      if (mounted && pick != null && identical(list, _sources) && list[pick].id != _source?.id) {
                        await _open(list[pick], _position);
                      }
                    },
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
              moreTitle: _source?.isIso == true ? '原盘播放与版本' : '版本',
              moreItems: [
                if (_source?.isIso == true) ...[
                  PlayerMenuItem('原盘直读', _disc != null, () => _open(_source!, _position)),
                  PlayerMenuItem(
                    '修复无声 · 原视频 + AAC 双声道',
                    _iso != null && _keepHevc,
                    () => _open(_source!, _position, relay: true, keepHevc: true),
                  ),
                  PlayerMenuItem(
                    '修复偏色和无声 · HEVC 转 H.264 + AAC',
                    _iso != null && !_keepHevc,
                    () => _open(_source!, _position, relay: true, keepHevc: false),
                  ),
                ],
                for (final s in _sources)
                  PlayerMenuItem(s.name.isEmpty ? (s.container ?? s.id) : s.name, s.id == _source?.id, () {
                    // 记住手动选的版本，这部剧下一集默认也用它
                    if (s.name.isNotEmpty) _options.version = s.name;
                    _open(s, _position);
                  }),
              ],
              overlay: _error != null
                  ? _ErrorBanner(_error!, retry: _source?.isIso == true ? _retryDisc : null)
                  : _notice == null
                  ? null
                  : IgnorePointer(child: _ErrorBanner(_notice!)),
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
  const _ErrorBanner(this.message, {this.retry});
  final VoidCallback? retry;
  final String message;

  @override
  Widget build(BuildContext context) => Center(
    child: Container(
      margin: const EdgeInsets.all(32),
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
      decoration: BoxDecoration(color: Colors.black54, borderRadius: BorderRadius.circular(12)),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            message,
            textAlign: TextAlign.center,
            style: const TextStyle(color: Colors.white),
          ),
          if (retry != null) TextButton(onPressed: retry, child: const Text('重试原盘播放')),
        ],
      ),
    ),
  );
}
