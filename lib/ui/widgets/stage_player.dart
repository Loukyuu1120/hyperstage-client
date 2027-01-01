import 'wave_seek.dart';
import 'common.dart' show NetImage;
import 'water_tap.dart';
import 'player_notice.dart';
import '../../state/subtitle_selection.dart';

import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart' show compute;
import 'package:file_picker/file_picker.dart';

import '../../state/system_level_drag.dart';

import 'comments.dart';
import 'picture_panel.dart';
import 'playback_stats.dart';
import 'media_marks.dart';
import '../../state/video_color.dart';
import 'playback_host.dart';
import 'episode_panel.dart';
import 'danmu_settings.dart';
import '../../api/danmu.dart';

import 'package:http/http.dart' as http;

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:media_kit/media_kit.dart';
import 'package:media_kit_video/media_kit_video.dart';

import '../../state/playback_options.dart';
import 'player_menu.dart';
export 'player_menu.dart' show PlayerMenuItem;

/// 播放器外壳：画面加一套仿 SenPlayer 的控件。
/// 顶栏：关闭、转屏、倍速；信息行：硬解/编码/分辨率/帧率/码率；
/// 右侧：音轨、字幕、更多；进度条；底栏：锁定、上一集/播放/下一集、选集。
class StagePlayerView extends StatefulWidget {
  const StagePlayerView({
    super.key,
    required this.notice,
    this.cover,
    this.logo,
    this.resources,
    required this.player,
    required this.subtitles,
    required this.options,
    required this.onFinish,
    required this.canSkip,
    required this.controller,
    required this.color,
    required this.title,
    required this.onClose,
    this.sourceMarksHint = const [],
    this.routeMark,
    this.disc = false,
    this.discDiagnostics,
    this.offset = Duration.zero,
    this.fullDuration,
    this.seekDisc,
    this.discAudio,
    this.discSubtitles = const [],
    this.burnedSubtitle = false,
    this.onPrev,
    this.searchName,
    this.episodeNumber,
    this.seasonNumber,
    this.onNext,
    this.episodes,
    this.moreItems,
    this.moreTitle = '版本',
    this.overlay,
    this.external = const [],
  });

  final List<String> sourceMarksHint;
  final String? routeMark;
  final bool disc;
  final String? Function()? discDiagnostics;
  final Duration offset;
  final Duration? fullDuration;
  final ValueChanged<Duration>? seekDisc;
  final List<PlayerMenuItem>? discAudio;
  final List<PlayerMenuItem> discSubtitles;
  final bool burnedSubtitle;
  final String? cover, logo;
  final VoidCallback? resources;
  final PlayerNotice notice;
  final Player player;
  final SubtitleSelection subtitles;
  final PlaybackOptions options;
  final VoidCallback onFinish;
  final bool Function() canSkip;
  final VideoController controller;
  final VideoColor color;
  final String title;
  final String? searchName;
  final int? episodeNumber, seasonNumber;
  final VoidCallback onClose;
  final VoidCallback? onPrev;
  final VoidCallback? onNext;

  /// 选集列表；为空时不显示选集按钮。
  final List<EpisodeChoice>? episodes;

  /// 「更多」里的选项，比如换版本。
  final List<PlayerMenuItem>? moreItems;
  final String moreTitle;

  /// 盖在画面上的提示（加载失败、改走中转之类）。
  final Widget? overlay;
  final List<SubtitleTrack> external;

  @override
  State<StagePlayerView> createState() => _StagePlayerViewState();
}

class _StagePlayerViewState extends State<StagePlayerView> with WidgetsBindingObserver {
  bool _shown = true;
  bool _openingInfo = true;
  Timer? _openingTimer;
  bool _choosing = false;
  bool _locked = false;
  bool _landscape = true;
  Timer? _hide;
  Duration? _dragging;
  PlaybackStats _info = (marks: const [], details: '', speed: '');
  bool _capturing = false;
  String _pipeline = '';
  bool _reading = false;
  Timer? _infoTimer;
  final _subs = <StreamSubscription<dynamic>>[];

  Player get p => widget.player;
  Duration get _position => widget.offset + p.state.position;
  Duration get _duration => widget.fullDuration ?? p.state.duration;
  void _seek(Duration target) {
    if (widget.seekDisc != null) {
      widget.seekDisc!(target);
    } else {
      p.seek(target);
    }
  }

  List<Comment> _comments = [];
  bool _showComments = false;
  SystemLevelDrag? _levels;
  bool _verticalActive = false;
  String? _hud;
  int _origin = 0;
  double _distance = 0;
  bool _askingBrightness = false;

  http.Client? _request;
  int _generation = 0;
  String _status = '';
  String get _name => (widget.searchName ?? widget.title).trim();

  int _cancel() {
    _request?.close();
    _request = null;
    return ++_generation;
  }

  Future<void> _configure({bool search = false}) async {
    _cancel();
    final config = await editDanmu(context);
    if (!mounted || config == null) return;
    _status = '';
    if (config.url.isEmpty) return;
    if (search || config.auto) await _lookup(manual: search);
  }

  Future<void> _lookup({bool manual = false, bool retry = false}) async {
    final version = _cancel();
    final config = await DanmuConfig.read();
    if (!mounted || version != _generation) return;
    if (config.url.isEmpty) {
      if (manual || retry) await _configure(search: true);
      return;
    }
    if (!manual && !retry && !config.auto) return;
    final query = manual ? await searchTitle(context, _name) : _name;
    if (!mounted || version != _generation || query == null || query.isEmpty) return;
    _status = '正在搜索…';
    if (manual || retry) _message('正在搜索弹幕…');
    final client = _request = http.Client();
    try {
      final api = DanmuApi(config, client);
      if (!manual && config.service != DanmuService.standard) {
        MatchEpisode? selected;
        try {
          selected = await api.match(query, widget.episodeNumber, widget.seasonNumber);
        } on http.ClientException catch (e) {
          if (!['HTTP 404', 'HTTP 405'].contains(e.message)) rethrow;
        } on FormatException {
          // 部分旧服务只支持分集搜索。
        }
        if (!mounted || version != _generation) return;
        if (selected != null) {
          await _loadEpisode(config, selected);
          return;
        }
      }
      final results = await api.search(query);
      if (!mounted || version != _generation) return;
      final match = chooseEpisode(results, query, widget.episodeNumber, widget.seasonNumber);
      if (!manual && match != null) {
        await _loadEpisode(config, match);
        return;
      }
      _status = results.isEmpty ? '没有搜索结果' : '请选择作品和集数';
      if (results.isEmpty) {
        if (manual || retry) _message('未找到弹幕，请尝试其他片名');
        return;
      }
      if (!manual && !retry) return;
      widget.notice.hide();
      final groups = <String, List<MatchEpisode>>{};
      for (final r in results) {
        (groups[r.title] ??= []).add(r);
      }
      void episodes(List<MatchEpisode> list) {
        if (!mounted || version != _generation) return;
        if (list.length == 1) {
          _loadEpisode(config, list.first);
          return;
        }
        _sheet('选择集数 · ${list.first.title}', [
          for (final r in list)
            PlayerMenuItem(r.episode.isEmpty ? 'ID ${r.id}' : r.episode, r == match, () {
              if (mounted && version == _generation) _loadEpisode(config, r);
            }),
        ]);
      }

      await _sheet('选择作品 · $query', [
        for (final g in groups.entries)
          PlayerMenuItem(
            '${g.key} · ${g.value.length == 1 ? g.value.first.episode : "${g.value.length} 集"}',
            false,
            () => episodes(g.value),
          ),
      ]);
    } catch (_) {
      if (!mounted || version != _generation) return;
      _status = '搜索失败，请检查 API';
      if (manual || retry) _message(_status);
    } finally {
      client.close();
    }
  }

  Future<void> _loadEpisode(DanmuConfig config, MatchEpisode ep) async {
    final version = _cancel();
    final client = _request = http.Client();
    _status = '正在加载…';
    try {
      final body = await DanmuApi(config, client).fetch(ep.id);
      if (!mounted || version != _generation) return;
      final list = await compute(decodeDanmu, body);
      if (!mounted || version != _generation) return;
      if (list.isEmpty) {
        _status = '该集暂无弹幕';
        _message(_status);
        return;
      }
      setState(() {
        _comments = list;
        _showComments = true;
        _status = '${ep.title} ${ep.episode}';
      });
      _message('已加载 ${list.length} 条弹幕 · $_status');
    } catch (_) {
      if (!mounted || version != _generation) return;
      _status = '加载失败，请检查 API';
      _message(_status);
    } finally {
      client.close();
    }
  }

  void _commentsMenu() {
    _sheet(_status.isEmpty ? '弹幕' : '弹幕 · $_status', [
      PlayerMenuItem('自动匹配当前影片', false, () => _lookup(retry: true)),
      PlayerMenuItem('手动搜索并选集', false, () => _lookup(manual: true)),
      PlayerMenuItem('弹幕 API 设置', false, () => _configure()),
      if (_comments.isNotEmpty)
        PlayerMenuItem(
          _showComments ? '关闭弹幕' : '开启弹幕（${_comments.length} 条）',
          _showComments,
          () => setState(() => _showComments = !_showComments),
        ),
      PlayerMenuItem('导入弹幕文件 · XML', false, () => _import(true)),
    ]);
  }

  void _message(String text) {
    if (mounted && (PlaybackHost.of(context)?.mini == true || PlaybackHost.of(context)?.system == true)) return;
    if (!mounted) return;
    widget.notice.show(text);
  }

  Future<void> _import(bool comments) async {
    try {
      final files = await FilePicker.pickFiles();
      if (!mounted || files.isEmpty) return;
      final file = files.first;
      final path = file.path!;
      if (comments) {
        _cancel();
        _status = "";
        final source = File(path);
        if (await source.length() > 16 * 1024 * 1024) {
          _message('请选择 16 MB 以内的弹幕文件');
          return;
        }
        final result = await compute(parseComments, await source.readAsString());
        if (!mounted) return;
        if (result.isEmpty) {
          _message('未找到有效弹幕');
          return;
        }
        setState(() {
          _comments = result;
          _showComments = true;
        });
        _message('已加载 ${result.length} 条弹幕');
      } else {
        if (!RegExp(r'\.(srt|ass|ssa|vtt)$', caseSensitive: false).hasMatch(file.name)) {
          _message('请选择 SRT、ASS、SSA 或 VTT 字幕');
          return;
        }
        await widget.subtitles.select(SubtitleTrack.uri(Uri.file(path).toString(), title: file.name));
      }
    } catch (_) {
      _message(comments ? '无法读取弹幕，请选择 UTF-8 的 B 站 XML 文件' : '字幕加载失败');
    }
  }

  void _horizontal(DragUpdateDetails d) {
    final total = _duration.inMilliseconds;
    if (total <= 0) return;
    _distance += d.delta.dx;
    final delta = (_distance / context.size!.width * total.clamp(0, 120000)).round();
    final target = (_origin + delta).clamp(0, total);
    setState(() {
      _dragging = Duration(milliseconds: target);
      _hud = '${_fmt(_dragging!)}   ${target >= _origin ? "+" : ""}${((target - _origin) / 1000).round()} 秒';
    });
  }

  void _startVertical(DragStartDetails d) {
    _hide?.cancel();
    _verticalActive = true;
    final brightness = d.localPosition.dx < context.size!.width / 2;
    final label = brightness ? '系统亮度' : '媒体音量';
    _levels?.cancel();
    _levels = SystemLevelDrag(
      brightness: brightness,
      onValue: (v) {
        if (mounted && _verticalActive) setState(() => _hud = '$label   ${(v * 100).round()}%');
      },
      onError: (code) {
        if (!mounted) return;
        if (Platform.isAndroid && brightness && code == 'permission') {
          _brightnessPermission();
        }
      },
    );
  }

  Future<void> _brightnessPermission() async {
    if (_askingBrightness) return;
    _askingBrightness = true;
    try {
      final open = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('允许调节系统亮度？'),
          content: const Text('左侧滑动会改变整台设备的屏幕亮度，退出播放后仍然生效。请在系统设置中允许放映台修改系统设置，返回后再滑动。'),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('取消')),
            TextButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('去设置')),
          ],
        ),
      );
      if (open == true && mounted) await SystemLevelDrag.channel.invokeMethod<void>('settings');
    } catch (_) {
      if (mounted) _message('请在系统设置中为放映台开启「修改系统设置」权限');
    } finally {
      _askingBrightness = false;
    }
  }

  void _vertical(DragUpdateDetails d) {
    _levels?.adjust(-d.delta.dy / context.size!.height * 1.4);
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) return;
    _levels?.cancel();
    _levels = null;
    if (_verticalActive && mounted) _finish();
  }

  void _finish() {
    if (_verticalActive) _levels?.end();
    _verticalActive = false;
    setState(() {
      _hud = null;
      _dragging = null;
    });
    _bumpHide();
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    if (_name.isNotEmpty) _lookup();

    _subs.add(
      p.stream.playing.listen((playing) {
        if (mounted) {
          setState(() {});
          if (playing) {
            if (_openingInfo && _openingTimer == null && widget.cover != null && !_locked) {
              setState(() => _shown = false);
            }
            _bumpHide();
            _openingTimer ??= Timer(const Duration(milliseconds: 3200), () {
              if (mounted) setState(() => _openingInfo = false);
            });
          }
        }
      }),
    );
    _subs.add(
      p.stream.position.listen((_) {
        if (!mounted || !widget.canSkip() || !p.state.playing || widget.color.nativePlayback.position != null) return;
        if (!widget.options.atCredits(_position, _duration)) {
          _skipped = false;
        } else if (!_skipped) {
          _skipped = true;
          widget.onFinish();
        }
      }),
    );
    _subs.add(p.stream.buffering.listen((_) => mounted ? setState(() {}) : null));
    _subs.add(p.stream.rate.listen((_) => mounted ? setState(() {}) : null));
    if (p.state.playing) _openingInfo = false;
    _readInfo();
    _infoTimer = Timer.periodic(const Duration(seconds: 2), (_) => _readInfo());
    _bumpHide();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _hide?.cancel();
    _openingTimer?.cancel();
    _infoTimer?.cancel();
    _levels?.cancel();
    for (final s in _subs) {
      s.cancel();
    }
    _cancel();
    super.dispose();
  }

  Future<void> _readInfo() async {
    final native = p.platform;
    if (native is! NativePlayer || !mounted || (!_shown && !_openingInfo) || _locked || _reading) return;
    _reading = true;
    try {
      const keys = [
        'hwdec-current',
        'video-codec-name',
        'current-tracks/video/codec',
        'video-format',
        'demuxer-cache-duration',
        'frame-drop-count',
        'decoder-frame-drop-count',
        'audio-out-params/channel-count',
        'video-params/w',
        'video-params/h',
        'container-fps',
        'video-bitrate',
        'cache-speed',
        'current-tracks/audio/codec',
        'current-tracks/audio/title',
        'audio-codec',
        'audio-params/channel-count',
      ];
      final values = await Future.wait([for (final key in keys) native.getProperty(key).catchError((_) => '')]);
      if (!mounted) return;
      final episode = widget.episodeNumber;
      final info = playbackStats(
        Map.fromIterables(keys, values),
        widget.color.signal,
        hints: widget.sourceMarksHint,
        route: widget.routeMark,
        episode: episode == null
            ? null
            : widget.seasonNumber == null
            ? 'E$episode'
            : 'S${widget.seasonNumber}E$episode',
      );
      setState(() {
        _info = info;
        _pipeline = pipelineDetails(Map.fromIterables(keys, values));
      });
    } finally {
      _reading = false;
    }
  }

  Future<void> _capture() async {
    if (_capturing) return;
    _capturing = true;
    _hide?.cancel();
    try {
      final time = _fmt(_position).replaceAll(':', '-');
      final bytes = await p.screenshot(format: 'image/png');
      if (!mounted) return;
      if (bytes == null || bytes.isEmpty) {
        _message('当前视频无法截帧');
        return;
      }
      final file = await FilePicker.saveFile(
        fileName: 'HyperStage-$time.png',
        bytes: bytes,
        mimeType: 'image/png',
        dialogTitle: '保存视频截图',
      );
      if (mounted && file != null) _message('截图已保存');
    } catch (_) {
      if (mounted) _message('截帧或保存失败，请在视频出画后重试');
    } finally {
      _capturing = false;
      if (mounted) _bumpHide();
    }
  }

  void _sleep() {
    final session = widget.color.nativePlayback;
    final until = session.sleepUntil;
    void choose(int? minutes) {
      session.setSleep(p, minutes == null ? null : Duration(minutes: minutes));
      setState(() {});
      _message(minutes == null ? '已取消定时暂停' : '$minutes 分钟后暂停');
    }

    _sheet(until == null ? '定时暂停' : '定时暂停 · ${_clock(until)}', [
      if (until != null) PlayerMenuItem('取消定时', false, () => choose(null)),
      for (final m in [15, 30, 45, 60, 90]) PlayerMenuItem('$m 分钟', false, () => choose(m)),
    ]);
  }

  String _clock(DateTime time) => '${time.hour.toString().padLeft(2, "0")}:${time.minute.toString().padLeft(2, "0")}';

  void _jump(int seconds) {
    if (_duration <= Duration.zero) return;
    _seek(jumpPlayback(_position, _duration, seconds));
  }

  Future<void> _showStats() async {
    _hide?.cancel();
    await showModalBottomSheet<void>(
      context: context,
      backgroundColor: const Color(0xf21a1a20),
      builder: (c) => SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                widget.title,
                textAlign: TextAlign.center,
                style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold, color: Colors.white),
              ),
              MediaMarks(_info.marks),
              const SizedBox(height: 14),
              Text(
                _info.details.isEmpty ? '等待视频参数…' : _info.details,
                textAlign: TextAlign.center,
                style: const TextStyle(color: Colors.white),
              ),
              if (_pipeline.isNotEmpty)
                Text(
                  _pipeline,
                  textAlign: TextAlign.center,
                  style: const TextStyle(color: Colors.white70),
                ),
              if (widget.disc && widget.color.signal.hdr)
                Text(
                  widget.color.limited ? '色彩映射部分选项未生效' : 'HDR 片源 · SDR 纹理输出 · ${widget.color.curve.label}',
                  style: const TextStyle(color: Colors.white70),
                ),
              if (widget.discDiagnostics?.call() case final String report)
                Text(
                  report,
                  textAlign: TextAlign.center,
                  style: const TextStyle(color: Colors.white70),
                ),
              if (_info.speed.isNotEmpty) Text('读取速度  ${_info.speed}', style: const TextStyle(color: Colors.white70)),
              if (widget.color.signal.hdr)
                const Text(
                  '徽标表示片源信号，实际输出取决于播放模式和设备',
                  textAlign: TextAlign.center,
                  style: TextStyle(fontSize: 12, color: Colors.white60),
                ),
            ],
          ),
        ),
      ),
    );
    if (mounted) _bumpHide();
  }

  bool _skipped = false;
  PlaybackOptions get options => widget.options;

  Future<void> _decode(bool software) async {
    final native = p.platform;
    if (native is! NativePlayer) {
      _message('当前播放器无法切换解码器');
      return;
    }
    try {
      final value = software ? 'no' : (Platform.isIOS ? 'videotoolbox-copy' : 'auto');
      await native.setProperty('hwdec', value);
      if (!mounted) return;
      final actual = await native.getProperty('hwdec');
      if (!mounted) return;
      if (software != (actual == 'no')) {
        _message('解码器切换失败');
        return;
      }
      options.software = software;
      _message(software ? '已切换软解码' : '优先硬解码，不支持时自动回退');
      _readInfo();
    } catch (_) {
      if (mounted) _message('解码器切换失败');
    }
  }

  List<PlayerMenuItem> _markers() => [
    for (final intro in [true, false])
      PlayerMenuItem(
        '标记当前进度为${intro ? '片头' : '片尾'}',
        false,
        () {
          final pos = _position, length = _duration;
          if (pos <= Duration.zero || pos >= length) {
            _message('请在播放中标记有效位置');
            return;
          }
          final value = intro ? pos : length - pos;
          if (value + options.mark(!intro) >= length) {
            _message('片头与片尾不能重叠');
            return;
          }
          options.setMark(intro, value);
        },
        detail: '已标记时长 · ${_fmt(options.mark(intro))}',
        keepOpen: true,
      ),
    for (final intro in [true, false])
      PlayerMenuItem('自动跳过${intro ? '片头' : '片尾'}', options.enabled(intro), () {
        if (!options.enabled(intro) && options.mark(intro) == Duration.zero) {
          _message('请先标记跳过位置');
          return;
        }
        options.toggle(intro);
      }, keepOpen: true),
    PlayerMenuItem('清除标记', false, () {
      for (final intro in [true, false]) {
        options.setMark(intro, Duration.zero);
        if (options.enabled(intro)) options.toggle(intro);
      }
    }, keepOpen: true),
  ];

  void _more() {
    final until = widget.color.nativePlayback.sleepUntil;
    _sheet(null, [
      if (widget.resources != null) PlayerMenuItem('播放资源', false, widget.resources),
      PlayerMenuItem.branch(
        options.software ? '软解码' : '硬解码',
        Icons.memory,
        () => [
          PlayerMenuItem('硬解码 (HW/GPU)', !options.software, () => _decode(false)),
          PlayerMenuItem('软解码 (SW/CPU)', options.software, () => _decode(true)),
        ],
      ),
      PlayerMenuItem.branch(
        options.order.label,
        Icons.queue_music,
        () => [
          for (final order in PlayOrder.values)
            PlayerMenuItem(order.label, options.order == order, () => options.order = order),
        ],
      ),
      PlayerMenuItem.branch('片头片尾', Icons.movie_outlined, _markers),
      PlayerMenuItem.branch(
        '更多',
        Icons.more_horiz,
        () => [
          PlayerMenuItem('画面比例', false, _aspect),
          PlayerMenuItem('画面与色彩', false, _adjustPicture),
          PlayerMenuItem('播放信息', false, _showStats),
          PlayerMenuItem('保存原画截图', false, _capture),
          PlayerMenuItem(until == null ? '定时暂停' : '定时暂停 · ${_clock(until)}', until != null, _sleep),
          PlayerMenuItem('后退 10 秒', false, () => _jump(-10)),
          PlayerMenuItem('快进 10 秒', false, () => _jump(10)),
          if (widget.moreItems != null && widget.moreItems!.length > 1)
            PlayerMenuItem.branch(widget.moreTitle, Icons.layers_outlined, () => widget.moreItems!),
        ],
      ),
    ]);
  }

  void _bumpHide() {
    _hide?.cancel();
    _hide = Timer(const Duration(seconds: 4), () {
      if (mounted && p.state.playing && _dragging == null) setState(() => _shown = false);
    });
  }

  void _toggle() {
    setState(() {
      _openingInfo = false;
      _shown = !_shown;
    });
    if (_shown) {
      _readInfo();
      _bumpHide();
    }
  }

  void _rotate() {
    _landscape = !_landscape;
    SystemChrome.setPreferredOrientations(
      _landscape
          ? const [DeviceOrientation.landscapeLeft, DeviceOrientation.landscapeRight]
          : const [DeviceOrientation.portraitUp],
    );
    setState(() {});
  }

  Future<void> _sheet(String? title, List<PlayerMenuItem> items, {bool left = false}) async {
    _hide?.cancel();
    final action = await showGeneralDialog<VoidCallback>(
      context: context,
      useRootNavigator: false,
      barrierDismissible: true,
      barrierLabel: '关闭菜单',
      barrierColor: Colors.transparent,
      transitionDuration: const Duration(milliseconds: 150),
      pageBuilder: (_, _, _) => PlayerMenu(items, title: title, left: left),
    );
    if (!mounted) return;
    _bumpHide();
    action?.call();
  }

  String _trackLabel(String? title, String? lang, String? codec, int i) {
    final s = [title, lang, codec?.toUpperCase()].whereType<String>().where((x) => x.isNotEmpty).join(' · ');
    return s.isEmpty ? '轨道 ${i + 1}' : s;
  }

  void _audio() {
    if (widget.discAudio?.isNotEmpty == true) {
      _sheet('原盘音轨', widget.discAudio!);
      return;
    }
    final list = p.state.tracks.audio.where((t) => t.id != 'auto' && t.id != 'no').toList();
    final cur = p.state.track.audio.id;
    _sheet('音轨', [
      PlayerMenuItem('自动选择', cur == 'auto', () => p.setAudioTrack(AudioTrack.auto())),
      for (var i = 0; i < list.length; i++)
        PlayerMenuItem(
          _trackLabel(list[i].title, list[i].language, list[i].codec, i),
          list[i].id == cur,
          () => p.setAudioTrack(list[i]),
        ),
    ]);
  }

  void _subtitle() {
    if (widget.burnedSubtitle) {
      _sheet('原盘字幕 · NAS 转码', widget.discSubtitles);
      return;
    }
    final list = p.state.tracks.subtitle.where((t) => t.id != 'auto' && t.id != 'no').toList();
    final cur = widget.subtitles.selected ?? p.state.track.subtitle.id;
    _sheet('字幕', [
      ...widget.discSubtitles,
      PlayerMenuItem('载入本地字幕 · SRT / ASS / VTT', false, () => _import(false)),
      for (final (index, sub) in widget.external.indexed)
        PlayerMenuItem(
          '外挂 · ${subtitleLabel(sub, index + 1)}',
          cur == sub.id,
          () => widget.subtitles.select(sub).catchError((_) {
            _message('外挂字幕加载失败');
          }),
        ),
      PlayerMenuItem('关闭字幕', cur == 'no', () => widget.subtitles.select(SubtitleTrack.no())),
      for (var i = 0; i < list.length; i++)
        PlayerMenuItem(
          subtitleLabel(list[i], i + 1, discLanguage: widget.subtitles.languages[list[i].id]),
          list[i].id == cur,
          () => widget.subtitles.select(list[i]),
        ),
    ]);
  }

  late PictureSettings _picture = (
    mode: PictureMode.values.asNameMap()[options.aspect] ?? PictureMode.original,
    zoom: 1.0,
  );
  void _setPicture(PictureSettings value) {
    if (!mounted) return;
    if (value.mode != _picture.mode) options.aspect = value.mode.name;
    setState(() => _picture = value);
  }

  void _aspect() => _sheet(null, [
    for (final mode in PictureMode.values)
      PlayerMenuItem(
        switch (mode) {
          PictureMode.original => '适应屏幕',
          PictureMode.crop => '裁剪全屏',
          PictureMode.stretch => '拉伸全屏',
          _ => mode.label,
        },
        mode == _picture.mode,
        () => _setPicture((mode: mode, zoom: 1.0)),
      ),
    PlayerMenuItem('缩放与色彩', false, _adjustPicture, icon: Icons.tune),
  ], left: true);

  Future<void> _adjustPicture() async {
    _hide?.cancel();
    setState(() => _shown = false);
    final native = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      barrierColor: Colors.transparent,
      backgroundColor: const Color(0xED17171E),
      constraints: const BoxConstraints(maxWidth: 480),
      builder: (_) => PicturePanel(
        _picture,
        (value) {
          _setPicture(value);
        },
        color: widget.color,
        allowNative: !widget.disc,
      ),
    );
    if (native == true && mounted) {
      final signal = widget.color.signal;
      final error = await widget.color.nativePlayback.open(
        p,
        signal.profile,
        signal.transfer,
        onNext: widget.onFinish,
        credits: options.enabled(false) ? options.mark(false) : Duration.zero,
      );
      if (mounted && error != null) _message(error);
    }
  }

  void _speed() {
    const rates = [0.5, 0.75, 1.0, 1.25, 1.5, 2.0, 3.0];
    _sheet('倍速', [for (final r in rates) PlayerMenuItem('${r}x', (p.state.rate - r).abs() < 0.01, () => p.setRate(r))]);
  }

  static String _fmt(Duration d) {
    final h = d.inHours, m = d.inMinutes % 60, s = d.inSeconds % 60;
    String two(int n) => n.toString().padLeft(2, '0');
    return h > 0 ? '$h:${two(m)}:${two(s)}' : '${two(m)}:${two(s)}';
  }

  Widget _icon(IconData icon, VoidCallback? onTap, {String? tip, double size = 26}) => WaterTap(
    enabled: onTap != null,
    child: IconButton(
      style: IconButton.styleFrom(overlayColor: Colors.transparent),
      tooltip: tip,
      onPressed: onTap == null
          ? null
          : () {
              _bumpHide();
              onTap();
            },
      constraints: const BoxConstraints(minWidth: 42, minHeight: 44),
      padding: const EdgeInsets.all(5),
      icon: Icon(icon, size: size),
      color: Colors.white,
      disabledColor: Colors.white24,
    ),
  );

  @override
  Widget build(BuildContext context) {
    final playing = p.state.playing;
    final mode = PlaybackMode.of(context);
    final mini = mode?.mini ?? false;
    final system = mode?.system ?? false;
    final host = PlaybackHost.of(context);
    final compact = mini || system || MediaQuery.sizeOf(context).height < 215;
    return Stack(
      fit: StackFit.expand,
      children: [
        ClipRect(
          child: Transform.scale(
            scale: compact ? 1 : _picture.zoom,
            child: Video(
              controller: widget.controller,
              controls: NoVideoControls,
              aspectRatio: compact ? null : _picture.mode.ratio,
              fit: compact || _picture.mode.ratio != null ? BoxFit.contain : _picture.mode.fit,
              filterQuality: FilterQuality.medium,
              pauseUponEnteringBackgroundMode: !Platform.isIOS || mode == null,
              subtitleViewConfiguration: const SubtitleViewConfiguration(visible: false),
            ),
          ),
        ),
        if (!compact && _shown && !_locked)
          const IgnorePointer(
            child: DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: [Color(0xAA000000), Colors.transparent, Colors.transparent, Color(0xDC000000)],
                  stops: [0, .25, .48, 1],
                ),
              ),
            ),
          ),
        if (!compact && _showComments) CommentLayer(p, _comments, offset: widget.offset),
        IgnorePointer(
          child: AnimatedPadding(
            duration: const Duration(milliseconds: 180),
            padding: EdgeInsets.fromLTRB(
              compact ? 4 : 16,
              0,
              compact ? 4 : 16,
              compact
                  ? 5
                  : MediaQuery.paddingOf(context).bottom +
                        (_shown && !_locked ? (MediaQuery.sizeOf(context).height > 400 ? 184 : 142) : 20),
            ),
            child: SubtitleView(
              controller: widget.controller,
              configuration: SubtitleViewConfiguration(
                padding: EdgeInsets.zero,
                textScaler: TextScaler.noScaling,
                style: TextStyle(
                  fontSize: compact ? 12 : (MediaQuery.sizeOf(context).shortestSide * .052).clamp(17.0, 28.0),
                  height: 1.25,
                  fontWeight: FontWeight.w600,
                  color: Colors.white,
                  shadows: const [
                    Shadow(blurRadius: 3, color: Colors.black),
                    Shadow(offset: Offset(0, 1), blurRadius: 2, color: Colors.black),
                  ],
                ),
              ),
            ),
          ),
        ),
        if (compact) ...[
          if (p.state.buffering)
            const Center(child: SizedBox.square(dimension: 20, child: CircularProgressIndicator(strokeWidth: 2))),
          if (mini && host != null)
            GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: _toggle,
              onDoubleTap: () {
                _landscape = true;
                host.expand();
              },
              child: AnimatedOpacity(
                opacity: _shown || !playing ? 1 : 0,
                duration: const Duration(milliseconds: 150),
                child: IgnorePointer(
                  ignoring: !_shown && playing,
                  child: ColoredBox(
                    color: Colors.black38,
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                      children: [
                        _icon(Icons.fullscreen, () {
                          _landscape = true;
                          host.expand();
                        }, tip: '恢复全屏'),
                        _icon(
                          playing ? Icons.pause : Icons.play_arrow,
                          p.playOrPause,
                          tip: playing ? '暂停' : '播放',
                          size: 32,
                        ),
                        _icon(Icons.close, widget.onClose, tip: '关闭'),
                      ],
                    ),
                  ),
                ),
              ),
            ),
        ] else ...[
          GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: _toggle,
            onHorizontalDragStart: _locked
                ? null
                : (_) {
                    _hide?.cancel();
                    _origin = _position.inMilliseconds;
                    _distance = 0;
                  },
            onHorizontalDragUpdate: _locked ? null : _horizontal,
            onHorizontalDragEnd: _locked
                ? null
                : (_) {
                    if (_dragging != null) _seek(_dragging!);
                    _finish();
                  },
            onHorizontalDragCancel: _locked
                ? null
                : () {
                    if (_dragging != null) _finish();
                  },
            onVerticalDragStart: _locked ? null : _startVertical,
            onVerticalDragUpdate: _locked ? null : _vertical,
            onVerticalDragEnd: _locked ? null : (_) => _finish(),
            onVerticalDragCancel: _locked
                ? null
                : () {
                    if (_verticalActive) {
                      _levels?.cancel();
                      _finish();
                    }
                  },
            onDoubleTap: _locked ? null : () => p.playOrPause(),
          ),
          if (p.state.buffering) const Center(child: CircularProgressIndicator(color: Colors.white70)),
          ?widget.overlay,
          if (_hud != null)
            IgnorePointer(
              child: Center(
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 22, vertical: 12),
                  decoration: BoxDecoration(color: Colors.black87, borderRadius: BorderRadius.circular(16)),
                  child: Text(
                    _hud!,
                    style: const TextStyle(color: Colors.white, fontSize: 18, fontWeight: FontWeight.w600),
                  ),
                ),
              ),
            ),
          IgnorePointer(
            ignoring: !_shown,
            child: AnimatedOpacity(
              opacity: _shown ? 1 : 0,
              duration: const Duration(milliseconds: 200),
              child: _locked ? _lockedLayer() : _controls(playing),
            ),
          ),
          if (_choosing && widget.episodes != null)
            EpisodePanel(widget.episodes!, () => setState(() => _choosing = false)),
          if (widget.cover != null && !MediaQuery.disableAnimationsOf(context))
            IgnorePointer(
              key: const ValueKey("openingCover"),
              child: TweenAnimationBuilder<double>(
                tween: Tween(begin: 0, end: 1),
                duration: const Duration(milliseconds: 820),
                builder: (_, t, child) {
                  if (t >= 1) return const SizedBox.shrink();
                  return LayoutBuilder(
                    builder: (_, box) {
                      final q = Curves.easeInOutCubic.transform((t / .59).clamp(0.0, 1.0));
                      final scale = 1 - Curves.easeInCubic.transform(((t - .59) / .41).clamp(0.0, 1.0));
                      final d = box.biggest.shortestSide;
                      return Center(
                        child: ClipRRect(
                          borderRadius: BorderRadius.circular(d * q),
                          child: SizedBox(
                            width: (box.maxWidth * (1 - q) + d * q) * scale,
                            height: (box.maxHeight * (1 - q) + d * q) * scale,
                            child: NetImage(widget.cover, hideOnError: true),
                          ),
                        ),
                      );
                    },
                  );
                },
              ),
            ),
          if (_openingInfo && !_shown && !_locked && playing && _info.marks.isNotEmpty)
            SafeArea(
              child: Align(
                alignment: Alignment.topLeft,
                child: Padding(
                  padding: const EdgeInsets.all(12),
                  child: DecoratedBox(
                    decoration: BoxDecoration(color: Colors.black54, borderRadius: BorderRadius.circular(20)),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
                      child: PlaybackBadgeBar(_info, onTap: _showStats),
                    ),
                  ),
                ),
              ),
            ),
          PlayerNoticeView(widget.notice),
        ],
      ],
    );
  }

  Widget _lockedLayer() => SafeArea(
    child: Align(
      alignment: Alignment.centerLeft,
      child: Padding(
        padding: const EdgeInsets.only(left: 16),
        child: _icon(Icons.lock, () => setState(() => _locked = false), tip: '解锁'),
      ),
    ),
  );

  Widget _timeline(bool playing) => StreamBuilder<Duration>(
    stream: p.stream.position,
    builder: (_, _) {
      final dur = _duration;
      final pos = _dragging ?? _position;
      final max = dur.inMilliseconds.toDouble();
      return Row(
        children: [
          SizedBox(
            width: 64,
            child: Text(
              _fmt(pos),
              textAlign: TextAlign.center,
              style: const TextStyle(color: Colors.white, fontSize: 13),
            ),
          ),
          Expanded(
            child: WaveSeek(
              playing: playing && _shown,
              progress: max <= 0 ? 0 : (pos.inMilliseconds / max).clamp(0.0, 1.0),
              child: SliderTheme(
                data: SliderTheme.of(context).copyWith(
                  trackHeight: 3,
                  activeTrackColor: Colors.transparent,
                  secondaryActiveTrackColor: Colors.white54,
                  inactiveTrackColor: Colors.white24,
                  thumbColor: Colors.white,
                  overlayShape: SliderComponentShape.noOverlay,
                  thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 7),
                ),
                child: Slider(
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 20),
                  value: max <= 0 ? 0 : pos.inMilliseconds.clamp(0, max).toDouble(),
                  max: max <= 0 ? 1 : max,
                  secondaryTrackValue: max <= 0
                      ? null
                      : (p.state.buffer + widget.offset).inMilliseconds.clamp(0, max).toDouble(),
                  onChangeStart: (_) => _hide?.cancel(),
                  onChanged: max <= 0 ? null : (v) => setState(() => _dragging = Duration(milliseconds: v.round())),
                  onChangeEnd: (v) {
                    _seek(Duration(milliseconds: v.round()));
                    setState(() => _dragging = null);
                    _bumpHide();
                  },
                ),
              ),
            ),
          ),
          SizedBox(
            width: 64,
            child: Text(
              _fmt(dur),
              textAlign: TextAlign.center,
              style: const TextStyle(color: Colors.white, fontSize: 13),
            ),
          ),
        ],
      );
    },
  );
  Widget _controls(bool playing) {
    final size = MediaQuery.sizeOf(context);
    final safe = MediaQuery.paddingOf(context);
    final available = size.width - safe.horizontal - 16;
    final wide = available >= 550;
    final statusRow = size.height - safe.vertical >= 290;
    final roomy = available >= 364;
    final stacked = !wide && size.height - safe.vertical >= 285;
    final until = widget.color.nativePlayback.sleepUntil;
    final stats = PlaybackBadgeBar(_info, onTap: _showStats);
    final cinema = available >= 630 && size.height - safe.vertical >= 300 && size.width > size.height;
    if (cinema) {
      Widget round(Widget child) => Container(
        margin: const EdgeInsets.symmetric(horizontal: 3),
        decoration: const BoxDecoration(shape: BoxShape.circle, color: Color(0x6429292d)),
        child: child,
      );
      void rate(double step) {
        final next = (p.state.rate + step).clamp(.5, 3.0);
        p.setRate(next).then((_) {
          if (mounted) setState(() {});
        });
      }

      return SafeArea(
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
          child: Column(
            children: [
              Row(
                children: [
                  round(_icon(Icons.arrow_back_rounded, widget.onClose, tip: '关闭')),
                  Expanded(
                    child: widget.logo == null
                        ? Text(
                            widget.title,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w600),
                          )
                        : Align(
                            alignment: Alignment.centerLeft,
                            child: SizedBox(
                              width: 140,
                              height: 42,
                              child: NetImage(widget.logo, fit: BoxFit.contain, hideOnError: true),
                            ),
                          ),
                  ),
                  if (Platform.isIOS)
                    const SizedBox.square(dimension: 44, child: UiKitView(viewType: 'hyperstage/route')),
                  if (PlaybackMode.of(context) != null) ...[
                    if (Platform.isIOS || Platform.isAndroid)
                      round(
                        _icon(Icons.picture_in_picture_alt, () async {
                          final ok = await PlaybackHost.of(context)!
                              .enterSystem((p.state.height ?? 0) > (p.state.width ?? 0));
                          if (!ok && mounted) _message('画中画暂未启动');
                        }, tip: '系统画中画'),
                      ),
                    round(_icon(Icons.close_fullscreen, () => PlaybackHost.of(context)!.minimize(), tip: '应用内小窗')),
                  ],
                  round(_icon(Icons.aspect_ratio, _aspect, tip: '画面')),
                  round(_icon(Icons.screen_rotation, _rotate, tip: '转屏')),
                  if (widget.resources != null) round(_icon(Icons.layers_outlined, widget.resources, tip: '播放资源')),
                  round(_icon(Icons.more_horiz, _more, tip: '更多')),
                ],
              ),
              Row(
                children: [
                  Expanded(child: SizedBox(height: 30, child: stats)),
                  Text(
                    '${_clock(DateTime.now())}   ${_info.speed}',
                    style: const TextStyle(color: Colors.white, fontSize: 11),
                  ),
                ],
              ),
              Expanded(
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        round(_icon(Icons.photo_camera_outlined, _capture, tip: '保存原画截图')),
                        const SizedBox(height: 6),
                        round(_icon(Icons.lock_open, () => setState(() => _locked = true), tip: '锁定')),
                      ],
                    ),
                    Row(
                      children: [
                        round(_icon(Icons.fast_rewind_rounded, () => _jump(-10), tip: '后退 10 秒', size: 32)),
                        const SizedBox(width: 28),
                        round(
                          Padding(
                            padding: const EdgeInsets.all(8),
                            child: _icon(
                              playing ? Icons.pause_rounded : Icons.play_arrow_rounded,
                              () => p.playOrPause(),
                              tip: playing ? '暂停' : '播放',
                              size: 46,
                            ),
                          ),
                        ),
                        const SizedBox(width: 28),
                        round(_icon(Icons.fast_forward_rounded, () => _jump(10), tip: '快进 10 秒', size: 32)),
                      ],
                    ),
                    FittedBox(
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          round(_icon(Icons.remove, () => rate(-.25), tip: '降低倍速')),
                          GestureDetector(
                            onTap: _speed,
                            child: Padding(
                              padding: const EdgeInsets.all(6),
                              child: Text(
                                '${p.state.rate}×',
                                style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold),
                              ),
                            ),
                          ),
                          round(_icon(Icons.add, () => rate(.25), tip: '提高倍速')),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
              Row(
                children: [
                  _icon(Icons.skip_previous, widget.onPrev, tip: '上一集'),
                  _icon(Icons.skip_next, widget.onNext, tip: '下一集'),
                  Expanded(
                    child: Text(
                      widget.title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold),
                    ),
                  ),
                  _icon(Icons.chat_bubble_outline, _commentsMenu, tip: '弹幕'),
                  if ((widget.episodes?.length ?? 0) > 1)
                    _icon(
                      Icons.format_list_bulleted,
                      () => setState(() {
                        _shown = false;
                        _choosing = true;
                      }),
                      tip: '选集',
                    ),
                ],
              ),
              Row(
                children: [
                  Expanded(child: _timeline(playing)),
                  round(_icon(Icons.music_note, _audio, tip: '音轨')),
                  round(_icon(Icons.subtitles_outlined, _subtitle, tip: '字幕')),
                ],
              ),
            ],
          ),
        ),
      );
    }
    return SizedBox.expand(
      child: SafeArea(
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 8),
          child: Column(
            children: [
              if (statusRow)
                Padding(
                  padding: const EdgeInsets.fromLTRB(10, 4, 10, 0),
                  child: Row(
                    children: [
                      Text(
                        _clock(DateTime.now()),
                        style: const TextStyle(color: Colors.white, fontSize: 12, fontWeight: FontWeight.w600),
                      ),
                      if (wide && _info.speed.isNotEmpty)
                        Padding(
                          padding: const EdgeInsets.only(left: 8),
                          child: Text(_info.speed, style: const TextStyle(color: Colors.white70, fontSize: 12)),
                        ),
                      Expanded(
                        child: Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 10),
                          child: Text(
                            widget.title,
                            textAlign: TextAlign.center,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(color: Colors.white, fontSize: 14, fontWeight: FontWeight.w600),
                          ),
                        ),
                      ),
                      if (until != null)
                        Text('${_clock(until)} 暂停', style: const TextStyle(color: Colors.white, fontSize: 12))
                      else
                        const SizedBox(width: 38),
                    ],
                  ),
                ),
              Row(
                children: [
                  _icon(Icons.close, widget.onClose, tip: '关闭'),
                  if (Platform.isIOS && available >= 370)
                    const SizedBox.square(dimension: 44, child: UiKitView(viewType: 'hyperstage/route')),
                  _icon(Icons.aspect_ratio, _aspect, tip: '画面'),
                  _icon(Icons.screen_rotation, _rotate, tip: '转屏'),
                  if (statusRow)
                    const Spacer()
                  else
                    Expanded(
                      child: Text(
                        widget.title,
                        maxLines: 1,
                        textAlign: TextAlign.center,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(color: Colors.white, fontSize: 14),
                      ),
                    ),
                  if (wide) ...[
                    _icon(Icons.photo_camera_outlined, _capture, tip: '保存原画截图', size: 23),
                    _icon(
                      until == null ? Icons.timer_outlined : Icons.timer,
                      _sleep,
                      tip: until == null ? '定时暂停' : '${_clock(until)} 暂停',
                      size: 23,
                    ),
                  ],
                  if (PlaybackMode.of(context) != null) ...[
                    _icon(Icons.close_fullscreen, () {
                      widget.notice.hide();
                      PlaybackHost.of(context)!.minimize();
                    }, tip: '应用内小窗'),
                    if (Platform.isAndroid || Platform.isIOS)
                      _icon(Icons.picture_in_picture_alt, () async {
                        final portrait = (p.state.height ?? 0) > (p.state.width ?? 0);
                        final ok = await PlaybackHost.of(context)!.enterSystem(portrait);
                        if (!ok && mounted) {
                          _message(Platform.isIOS ? '画中画未启动，请在播放后重试' : '请检查画中画权限');
                        }
                      }, tip: '系统画中画'),
                  ],
                  WaterTap(
                    child: TextButton(
                      style: TextButton.styleFrom(overlayColor: Colors.transparent),
                      onPressed: _speed,
                      child: Text(
                        '${p.state.rate}×',
                        style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold),
                      ),
                    ),
                  ),
                ],
              ),
              const Spacer(),
              if (stacked)
                SizedBox(
                  height: 36,
                  child: Align(alignment: Alignment.centerLeft, child: stats),
                ),
              Row(
                children: [
                  if (!stacked)
                    Expanded(child: stats)
                  else ...[
                    if (available >= 344) _icon(Icons.photo_camera_outlined, _capture, tip: '保存原画截图', size: 23),
                    if (available >= 300)
                      _icon(until == null ? Icons.timer_outlined : Icons.timer, _sleep, tip: '定时暂停', size: 23),
                    const Spacer(),
                  ],

                  _icon(Icons.graphic_eq, _audio, tip: '音轨'),
                  _icon(Icons.subtitles_outlined, _subtitle, tip: '字幕'),
                  _icon(_showComments ? Icons.chat_bubble : Icons.chat_bubble_outline, _commentsMenu, tip: '弹幕'),
                  _icon(Icons.more_horiz, _more, tip: '更多'),
                ],
              ),
              _timeline(playing),
              // 底栏
              Row(
                children: [
                  _icon(Icons.lock_open, () => setState(() => _locked = true), tip: '锁定'),
                  const Spacer(),
                  if (roomy) _icon(Icons.replay_10_rounded, () => _jump(-10), tip: '后退 10 秒'),
                  _icon(Icons.skip_previous, widget.onPrev, tip: '上一集', size: 34),
                  const SizedBox(width: 4),
                  _icon(
                    playing ? Icons.pause : Icons.play_arrow,
                    () => p.playOrPause(),
                    tip: playing ? '暂停' : '播放',
                    size: 42,
                  ),
                  const SizedBox(width: 4),
                  _icon(Icons.skip_next, widget.onNext, tip: '下一集', size: 34),
                  if (roomy) _icon(Icons.forward_10_rounded, () => _jump(10), tip: '快进 10 秒'),
                  const Spacer(),
                  if (widget.episodes != null && widget.episodes!.length > 1)
                    _icon(
                      Icons.format_list_bulleted,
                      () => setState(() {
                        _shown = false;
                        _choosing = true;
                      }),
                      tip: '选集',
                    )
                  else
                    const SizedBox(width: 48),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}
