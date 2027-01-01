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

import '../../api/dlna.dart';
import '../../api/models.dart' show MediaSegment;
import '../../state/playback_options.dart';
import 'glass.dart';
import 'player_menu.dart';
export 'player_menu.dart' show PlayerMenuItem;

/// 播放器外壳：画面加一套仿 SenPlayer 的控件。
/// 顶栏：关闭、转屏、倍速；信息行：硬解/编码/分辨率/帧率/码率；
/// 右侧：音轨、字幕、更多；进度条；底栏：锁定、上一集/播放/下一集、选集。
class StagePlayerView extends StatefulWidget {
  const StagePlayerView({
    super.key,
    required this.notice,
    this.explicitAudio = false,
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
    this.segments = const [],
    this.castUrl,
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
  final bool explicitAudio;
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

  /// 服务器给的片头、片尾、回顾，放到时右下角出「跳过」。
  final List<MediaSegment> segments;

  /// 投屏用的地址，要让电视也能打开；null 时不显示投屏按钮
  final String? Function()? castUrl;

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
  Timer? _hudTimer;
  double? _heldRate;
  Offset? _tapAt;
  MediaSegment? _segment;
  bool _tracksApplied = false;
  String _secondary = 'no';
  late bool _night = options.nightMode;
  DlnaRenderer? _casting;
  bool _castPaused = false;
  bool _upNextClosed = false;
  late double _subScale = options.subScale;
  late CommentStyle _danmu = (
    opacity: options.danmuOpacity,
    scale: options.danmuScale,
    speed: options.danmuSpeed,
    area: options.danmuArea,
  );
  late List<String> _block = options.danmuBlock;
  (List<Comment>, List<String>, List<Comment>)? _filtered;

  /// 去掉屏蔽词后的弹幕，弹幕列表或屏蔽词变了才重新算
  List<Comment> get _shownComments {
    final f = _filtered;
    if (f != null && identical(f.$1, _comments) && identical(f.$2, _block)) return f.$3;
    final out = filterComments(_comments, _block);
    _filtered = (_comments, _block, out);
    return out;
  }

  late double _subLift = options.subLift;
  double _subDelay = 0;
  double _audioDelay = 0;
  int _gain = 100;
  Duration? _resumedFrom;
  Timer? _resumeTimer;
  bool _durationSeen = false;
  final _dismissed = <MediaSegment>{};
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
      PlayerMenuItem.branch('弹幕样式', Icons.tune_rounded, _danmuStyle),
      PlayerMenuItem(
        _block.isEmpty ? '屏蔽词' : '屏蔽词 · ${_block.length} 个',
        false,
        _editBlock,
        detail: _block.isEmpty ? null : '已隐藏 ${_comments.length - _shownComments.length} 条',
      ),
      PlayerMenuItem('导入弹幕文件 · XML', false, () => _import(true)),
    ]);
  }

  /// 弹幕透明度、字号、速度和显示区域，每个账号记一份
  List<PlayerMenuItem> _danmuStyle() {
    void set(CommentStyle v) {
      setState(() => _danmu = v);
      options
        ..danmuOpacity = v.opacity
        ..danmuScale = v.scale
        ..danmuSpeed = v.speed
        ..danmuArea = v.area;
    }

    final d = _danmu;
    String pct(double v) => '${(v * 100).round()}%';
    return [
      PlayerMenuItem.branch(
        '透明度 · ${pct(d.opacity)}',
        Icons.opacity_rounded,
        () => [
          for (final v in const [1.0, .75, .5, .3])
            PlayerMenuItem(
              pct(v),
              (d.opacity - v).abs() < .01,
              () => set((opacity: v, scale: d.scale, speed: d.speed, area: d.area)),
              keepOpen: true,
            ),
        ],
      ),
      PlayerMenuItem.branch(
        '字号 · ${pct(d.scale)}',
        Icons.format_size_rounded,
        () => [
          for (final (label, v) in const [('小', .8), ('标准', 1.0), ('大', 1.25), ('特大', 1.5)])
            PlayerMenuItem(
              label,
              (d.scale - v).abs() < .01,
              () => set((opacity: d.opacity, scale: v, speed: d.speed, area: d.area)),
              keepOpen: true,
            ),
        ],
      ),
      PlayerMenuItem.branch(
        '速度',
        Icons.speed_rounded,
        () => [
          for (final (label, v) in const [('慢', .75), ('标准', 1.0), ('快', 1.3), ('很快', 1.6)])
            PlayerMenuItem(
              label,
              (d.speed - v).abs() < .01,
              () => set((opacity: d.opacity, scale: d.scale, speed: v, area: d.area)),
              keepOpen: true,
            ),
        ],
      ),
      PlayerMenuItem.branch(
        '显示区域',
        Icons.crop_rounded,
        () => [
          for (final (label, v) in const [('顶部 1/4', .25), ('半屏', .5), ('3/4 屏', .75), ('全屏', .95)])
            PlayerMenuItem(
              label,
              (d.area - v).abs() < .01,
              () => set((opacity: d.opacity, scale: d.scale, speed: d.speed, area: v)),
              keepOpen: true,
            ),
        ],
      ),
    ];
  }

  Future<void> _editBlock() async {
    final text = TextEditingController(text: _block.join('\n'));
    final saved = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('屏蔽词'),
        content: TextField(
          controller: text,
          autofocus: true,
          minLines: 3,
          maxLines: 8,
          decoration: const InputDecoration(hintText: '一行一个，含这些词的弹幕不显示'),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context), child: const Text('取消')),
          FilledButton(onPressed: () => Navigator.pop(context, text.text), child: const Text('保存')),
        ],
      ),
    );
    text.dispose();
    if (saved == null || !mounted) return;
    final words = <String>{
      for (final w in saved.split(RegExp(r'[\n,，]')))
        if (w.trim().isNotEmpty) w.trim(),
    }.toList();
    setState(() => _block = words);
    options.danmuBlock = words;
    _message(words.isEmpty ? '已清空屏蔽词' : '已屏蔽 ${_comments.length - _shownComments.length} 条弹幕');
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
    if (_pinching) return;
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
    if (_pinching) return;
    _levels?.adjust(-d.delta.dy / context.size!.height * 1.4);
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) return;
    _levels?.cancel();
    _levels = null;
    if (_verticalActive && mounted) _finish();
  }

  /// 双指捏合：张开切到「裁切铺满」，捏拢回「完整显示」，像 SenPlayer 一样
  final _pointers = <int, Offset>{};
  bool _pinching = false;
  double _pinchStart = 0, _pinchScale = 1;

  double get _pointerSpread {
    final v = _pointers.values.toList();
    return v.length < 2 ? 0 : (v[0] - v[1]).distance;
  }

  void _pointerDown(PointerDownEvent e) {
    _pointers[e.pointer] = e.position;
    if (_pointers.length == 2 && !_locked) {
      _pinching = true;
      _pinchStart = _pointerSpread;
      _pinchScale = 1;
      if (_dragging != null || _verticalActive || _hud != null) _finish(); // 一根手指已经开始拖了，作废
    }
  }

  void _pointerMove(PointerMoveEvent e) {
    if (!_pointers.containsKey(e.pointer)) return;
    _pointers[e.pointer] = e.position;
    if (_pinching && _pointers.length >= 2 && _pinchStart > 0) _pinchScale = _pointerSpread / _pinchStart;
  }

  void _pointerUp(PointerEvent e) {
    final wasPair = _pointers.length == 2;
    _pointers.remove(e.pointer);
    if (_pinching && wasPair) {
      final fill = _pinchScale > 1.12, fit = _pinchScale < .9;
      if (fill && _picture.mode != PictureMode.crop) {
        _setPicture((mode: PictureMode.crop, zoom: 1.0));
        _flash('裁切铺满');
      } else if (fit && _picture.mode != PictureMode.original) {
        _setPicture((mode: PictureMode.original, zoom: 1.0));
        _flash('完整显示');
      }
    }
    if (_pointers.isEmpty) _pinching = false;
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
        _watchSegment();
        if (!mounted || !widget.canSkip() || !p.state.playing || widget.color.nativePlayback.position != null) return;
        if (!widget.options.atCredits(_position, _duration)) {
          _skipped = false;
        } else if (!_skipped) {
          _skipped = true;
          widget.onFinish();
        }
      }),
    );
    _subs.add(p.stream.tracks.listen((_) => _applyTrackMemory()));
    _subs.add(
      p.stream.duration.listen((d) {
        if (_durationSeen || d <= Duration.zero || !mounted) return;
        _durationSeen = true;
        // 从中间开始放的，提示一下从哪里接着放，给个「从头播放」
        final from = _position;
        if (from > const Duration(seconds: 20) && _duration - from > const Duration(seconds: 30)) {
          setState(() => _resumedFrom = from);
          _resumeTimer = Timer(const Duration(seconds: 7), () {
            if (mounted) setState(() => _resumedFrom = null);
          });
        }
      }),
    );
    _subs.add(p.stream.buffering.listen((_) => mounted ? setState(() {}) : null));
    _subs.add(p.stream.rate.listen((_) => mounted ? setState(() {}) : null));
    if (p.state.playing) _openingInfo = false;
    _mpv('secondary-sid', 'no'); // 第二字幕只管当前这一集
    if (_night) _mpv('af', nightFilter);
    _readInfo();
    _infoTimer = Timer.periodic(const Duration(seconds: 2), (_) => _readInfo());
    _bumpHide();
  }

  static String _trackKey(String? lang, String? title) => '${lang ?? ''}|${title ?? ''}';

  /// 换集时沿用上一集选的音轨和字幕：先找语言和标题都一样的，再找语言一样的。
  void _applyTrackMemory() {
    if (_tracksApplied || widget.disc || !mounted) return;
    final tracks = p.state.tracks;
    if (tracks.audio.length <= 2 && tracks.subtitle.length <= 2) return; // 还没读到轨道（只有 auto/no）
    _tracksApplied = true;
    T? pick<T>(List<T> list, String? saved, String? Function(T) lang, String? Function(T) title) {
      if (saved == null || !saved.contains('|')) return null;
      final parts = saved.split('|');
      final l = parts[0], t = parts.sublist(1).join('|');
      return list.where((x) => (lang(x) ?? '') == l && (title(x) ?? '') == t).firstOrNull ??
          (l.isEmpty ? null : list.where((x) => (lang(x) ?? '') == l).firstOrNull);
    }

    final audio = tracks.audio.where((t) => t.id != 'auto' && t.id != 'no').toList();
    final a = pick(audio, options.track('audio'), (t) => t.language, (t) => t.title);
    if (!widget.explicitAudio && a != null && a.id != p.state.track.audio.id) p.setAudioTrack(a);
    final savedSub = options.track('subtitle');
    if (savedSub == 'off') {
      widget.subtitles.select(SubtitleTrack.no());
    } else {
      final subs = tracks.subtitle.where((t) => t.id != 'auto' && t.id != 'no').toList();
      final s = pick(subs, savedSub, (t) => t.language, (t) => t.title);
      if (s != null && s.id != p.state.track.subtitle.id) widget.subtitles.select(s);
    }
  }

  EpisodeChoice? get _nextEpisode {
    final list = widget.episodes;
    if (list == null || widget.onNext == null) return null;
    final i = list.indexWhere((e) => e.selected);
    return i >= 0 && i + 1 < list.length ? list[i + 1] : null;
  }

  /// 快放完时右下角出「下一集」卡片：最后 20 秒，或者进了一直到结尾的片尾。
  bool _upNextVisible(Duration pos, Duration total) {
    if (_upNextClosed || _locked || _nextEpisode == null || total <= const Duration(seconds: 60)) return false;
    final left = total - pos;
    if (left <= Duration.zero) return false;
    final outro = widget.segments.any(
      (x) => x.type == 'Outro' && x.end >= total - const Duration(seconds: 3) && pos >= x.start,
    );
    return left <= const Duration(seconds: 20) || outro;
  }

  void _watchSegment() {
    if (!mounted || widget.segments.isEmpty) return;
    final pos = _position;
    final now = widget.segments.where((x) => x.contains(pos) && !_dismissed.contains(x)).firstOrNull;
    if (now != _segment) setState(() => _segment = now);
    // 开了「自动跳过片头/片尾」又没手动标记时，用服务器给的片段自动跳
    if (now != null && _autoSkips(now) && widget.canSkip()) {
      _skipSegment();
      _message('已自动${now.label}');
    }
  }

  bool _autoSkips(MediaSegment seg) => switch (seg.type) {
    'Intro' => (options.enabled(true) || options.autoSkipServer) && options.mark(true) == Duration.zero,
    'Outro' => (options.enabled(false) || options.autoSkipServer) && options.mark(false) == Duration.zero,
    _ => false,
  };

  bool _serverHas(bool intro) => widget.segments.any((x) => x.type == (intro ? 'Intro' : 'Outro'));

  /// 跳过当前片段；片尾一直到结束的，直接当看完了，按播放顺序接下一集。
  void _skipSegment() {
    final seg = _segment;
    if (seg == null) return;
    _dismissed.add(seg);
    setState(() => _segment = null);
    final total = _duration;
    if (seg.type == 'Outro' && total > Duration.zero && seg.end >= total - const Duration(seconds: 3)) {
      widget.onFinish();
    } else {
      _seek(seg.end);
    }
  }

  void _flash(String text) {
    _hudTimer?.cancel();
    setState(() => _hud = text);
    _hudTimer = Timer(const Duration(milliseconds: 700), () {
      if (mounted && _heldRate == null) setState(() => _hud = null);
    });
  }

  /// 双击：左边退 10 秒，右边进 10 秒，中间暂停或继续。
  void _doubleTap() {
    final w = context.size?.width ?? 0;
    final x = _tapAt?.dx ?? w / 2;
    if (w > 0 && x < w / 3) {
      final t = _position - const Duration(seconds: 10);
      _seek(t < Duration.zero ? Duration.zero : t);
      _flash('« 10 秒');
    } else if (w > 0 && x > w * 2 / 3) {
      final t = _position + const Duration(seconds: 10);
      final total = _duration;
      _seek(total > Duration.zero && t > total ? total : t);
      _flash('10 秒 »');
    } else {
      p.playOrPause();
    }
  }

  /// 长按倍速：按住时 2 倍（已经是 2 倍以上就 3 倍），松手恢复。
  void _holdStart() {
    if (_pinching) return;
    if (_heldRate != null) return;
    final rate = p.state.rate;
    _heldRate = rate;
    final fast = rate >= 2 ? 3.0 : 2.0;
    p.setRate(fast);
    _hudTimer?.cancel();
    setState(() => _hud = '${fast.toStringAsFixed(0)}x 快进中');
    HapticFeedback.selectionClick();
  }

  void _holdEnd() {
    final rate = _heldRate;
    if (rate == null) return;
    _heldRate = null;
    p.setRate(rate);
    setState(() => _hud = null);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _hudTimer?.cancel();
    _resumeTimer?.cancel();
    if (_heldRate != null) p.setRate(_heldRate!);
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
      PlayerMenuItem(
        '自动跳过${intro ? '片头' : '片尾'}',
        options.enabled(intro),
        () {
          if (!options.enabled(intro) && options.mark(intro) == Duration.zero && !_serverHas(intro)) {
            _message('请先标记跳过位置');
            return;
          }
          options.toggle(intro);
        },
        detail: options.mark(intro) == Duration.zero && _serverHas(intro) ? '用服务器标记的片段' : null,
        keepOpen: true,
      ),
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
      PlayerMenuItem.branch('字幕与声音', Icons.tune_rounded, _tuning),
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

  /// DLNA 投屏：在局域网里找电视或盒子，把放映台的播放地址交给它，本机暂停
  Future<void> _cast() async {
    if (_casting != null) {
      _castStop();
      return;
    }
    final picked = await showGlassSheet<DlnaRenderer>(
      context,
      (_) => const Material(type: MaterialType.transparency, child: _CastPicker()),
    );
    if (picked == null || !mounted) return;
    final url = widget.castUrl?.call();
    if (url == null) return;
    final at = p.state.position;
    _message('正在投屏到 ${picked.name}…');
    try {
      await picked.play(url, widget.title);
      if (!mounted) return;
      await p.pause();
      setState(() {
        _casting = picked;
        _castPaused = false;
      });
      // 电视开始播以后才认跳转，等一会儿再跳到本机播到的位置
      if (at > const Duration(seconds: 10)) {
        for (final wait in const [3, 4, 6]) {
          await Future<void>.delayed(Duration(seconds: wait));
          if (!mounted || _casting != picked) return;
          try {
            await picked.seek(at);
            break;
          } catch (_) {}
        }
      }
    } catch (e) {
      _message('投屏失败：$e');
    }
  }

  Future<void> _castToggle() async {
    final tv = _casting;
    if (tv == null) return;
    try {
      if (_castPaused) {
        await tv.resume();
      } else {
        await tv.pause();
      }
      if (mounted) setState(() => _castPaused = !_castPaused);
    } catch (e) {
      _message('$e');
    }
  }

  Future<void> _castStop() async {
    final tv = _casting;
    if (tv == null) return;
    setState(() => _casting = null);
    await tv.stop().catchError((_) {});
    _message('已停止投屏');
  }

  /// 第二字幕用 mpv 的 secondary-sid，只能选片子里自带的字幕轨，显示在主字幕下面
  void _setSecondary(String id) {
    setState(() => _secondary = id);
    _mpv('secondary-sid', id);
  }

  String _secondaryLabel(List<SubtitleTrack> list) {
    final i = list.indexWhere((t) => t.id == _secondary);
    return i < 0 ? '开' : _trackLabel(list[i].title, list[i].language, list[i].codec, i);
  }

  Future<void> _mpv(String key, String value) async {
    final native = p.platform;
    if (native is NativePlayer) await native.setProperty(key, value).catchError((_) {});
  }

  String _secs(double v) => '${v > 0 ? '+' : ''}${v.toStringAsFixed(1)} 秒';

  /// 字幕大小、位置、字幕和声音的同步，还有音量增强。
  List<PlayerMenuItem> _tuning() {
    void scale(double v) {
      setState(() => _subScale = v);
      options.subScale = v;
    }

    void lift(double v) {
      setState(() => _subLift = v);
      options.subLift = v;
    }

    void subDelay(double v) {
      setState(() => _subDelay = double.parse(v.toStringAsFixed(1)));
      _mpv('sub-delay', '$_subDelay');
    }

    void audioDelay(double v) {
      setState(() => _audioDelay = double.parse(v.toStringAsFixed(1)));
      _mpv('audio-delay', '$_audioDelay');
    }

    return [
      PlayerMenuItem.branch(
        '字幕大小 · ${(_subScale * 100).round()}%',
        Icons.format_size_rounded,
        () => [
          for (final v in const [0.8, 1.0, 1.2, 1.4, 1.7])
            PlayerMenuItem('${(v * 100).round()}%', (_subScale - v).abs() < .01, () => scale(v), keepOpen: true),
        ],
      ),
      PlayerMenuItem.branch(
        '字幕位置',
        Icons.vertical_align_center_rounded,
        () => [
          for (final (label, v) in const [('贴底', -40.0), ('默认', 0.0), ('高一点', 40.0), ('更高', 90.0)])
            PlayerMenuItem(label, (_subLift - v).abs() < .5, () => lift(v), keepOpen: true),
        ],
      ),
      PlayerMenuItem.branch(
        '字幕同步 · ${_secs(_subDelay)}',
        Icons.subtitles_outlined,
        () => [
          PlayerMenuItem('提前 0.5 秒', false, () => subDelay(_subDelay - .5), keepOpen: true, detail: _secs(_subDelay)),
          PlayerMenuItem('推后 0.5 秒', false, () => subDelay(_subDelay + .5), keepOpen: true, detail: _secs(_subDelay)),
          PlayerMenuItem('还原', _subDelay == 0, () => subDelay(0), keepOpen: true),
        ],
      ),
      PlayerMenuItem.branch(
        '声音同步 · ${_secs(_audioDelay)}',
        Icons.graphic_eq_rounded,
        () => [
          PlayerMenuItem(
            '提前 0.1 秒',
            false,
            () => audioDelay(_audioDelay - .1),
            keepOpen: true,
            detail: _secs(_audioDelay),
          ),
          PlayerMenuItem(
            '推后 0.1 秒',
            false,
            () => audioDelay(_audioDelay + .1),
            keepOpen: true,
            detail: _secs(_audioDelay),
          ),
          PlayerMenuItem('还原', _audioDelay == 0, () => audioDelay(0), keepOpen: true),
        ],
      ),
      PlayerMenuItem.branch(
        '音量增强 · $_gain%',
        Icons.volume_up_rounded,
        () => [
          for (final v in const [100, 150, 200])
            PlayerMenuItem('$v%', _gain == v, () {
              setState(() => _gain = v);
              _mpv('volume-max', '200').then((_) => p.setVolume(v.toDouble()));
            }, keepOpen: true),
        ],
      ),
      PlayerMenuItem(
        '夜间模式',
        _night,
        () {
          setState(() => _night = !_night);
          options.nightMode = _night;
          _mpv('af', _night ? nightFilter : '');
        },
        detail: '压低爆炸声，让对白听得清',
        keepOpen: true,
      ),
    ];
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
      transitionDuration: const Duration(milliseconds: 320),
      pageBuilder: (_, _, _) => PlayerMenu(items, title: title, left: left),
      // 菜单从按钮那一角弹出来：缩放带一点回弹，同时淡入；收起时快一些
      transitionBuilder: (_, animation, _, child) {
        final t = CurvedAnimation(parent: animation, curve: Curves.easeOutBack, reverseCurve: Curves.easeInCubic);
        return FadeTransition(
          opacity: CurvedAnimation(parent: animation, curve: const Interval(0, .6)),
          child: ScaleTransition(
            scale: Tween(begin: .88, end: 1.0).animate(t),
            alignment: left ? Alignment.topLeft : Alignment.bottomRight,
            child: child,
          ),
        );
      },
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
        PlayerMenuItem(_trackLabel(list[i].title, list[i].language, list[i].codec, i), list[i].id == cur, () {
          p.setAudioTrack(list[i]);
          options.setTrack('audio', _trackKey(list[i].language, list[i].title));
        }),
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
      PlayerMenuItem('关闭字幕', cur == 'no', () {
        widget.subtitles.select(SubtitleTrack.no());
        options.setTrack('subtitle', 'off');
      }),
      if (list.length > 1)
        PlayerMenuItem.branch(
          _secondary == 'no' ? '第二字幕 · 关' : '第二字幕 · ${_secondaryLabel(list)}',
          Icons.subtitles_outlined,
          () => [
            PlayerMenuItem('关闭第二字幕', _secondary == 'no', () => _setSecondary('no')),
            for (var i = 0; i < list.length; i++)
              if (list[i].id != cur)
                PlayerMenuItem(
                  subtitleLabel(list[i], i + 1, discLanguage: widget.subtitles.languages[list[i].id]),
                  list[i].id == _secondary,
                  () => _setSecondary(list[i].id),
                ),
          ],
        ),
      for (var i = 0; i < list.length; i++)
        PlayerMenuItem(
          subtitleLabel(list[i], i + 1, discLanguage: widget.subtitles.languages[list[i].id]),
          list[i].id == cur,
          () {
            widget.subtitles.select(list[i]);
            options.setTrack('subtitle', _trackKey(list[i].language, list[i].title));
          },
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

  /// 一组播放器按钮放在一块深色毛玻璃胶囊里，像 SenPlayer 的按钮组
  Widget _pill(List<Widget> children) => Padding(
    padding: const EdgeInsets.symmetric(horizontal: 2, vertical: 2),
    child: Glass(
      tone: GlassTone.dark,
      radius: 24,
      blur: 18,
      shadow: false,
      padding: const EdgeInsets.symmetric(horizontal: 2),
      child: Row(mainAxisSize: MainAxisSize.min, children: children),
    ),
  );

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
        if (!compact && _showComments) CommentLayer(p, _shownComments, offset: widget.offset, style: _danmu),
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
                        (_shown && !_locked ? (MediaQuery.sizeOf(context).height > 400 ? 184 : 142) : 20) +
                        _subLift,
            ),
            child: SubtitleView(
              controller: widget.controller,
              configuration: SubtitleViewConfiguration(
                padding: EdgeInsets.zero,
                textScaler: TextScaler.noScaling,
                style: TextStyle(
                  fontSize: compact
                      ? 12
                      : (MediaQuery.sizeOf(context).shortestSide * .052).clamp(17.0, 28.0) * _subScale,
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
          Listener(
            onPointerDown: _pointerDown,
            onPointerMove: _pointerMove,
            onPointerUp: _pointerUp,
            onPointerCancel: _pointerUp,
            child: GestureDetector(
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
                      if (_dragging != null && !_pinching) _seek(_dragging!);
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
              onDoubleTapDown: _locked ? null : (d) => _tapAt = d.localPosition,
              onDoubleTap: _locked ? null : _doubleTap,
              onLongPressStart: _locked ? null : (_) => _holdStart(),
              onLongPressEnd: _locked ? null : (_) => _holdEnd(),
              onLongPressCancel: _locked ? null : _holdEnd,
            ),
          ),
          if (p.state.buffering) Center(child: _BufferingBadge(p)),
          if (_casting case final tv?)
            Center(
              child: _CastPanel(name: tv.name, paused: _castPaused, onToggle: _castToggle, onStop: () => _castStop()),
            ),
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
              duration: const Duration(milliseconds: 220),
              curve: Curves.easeOut,
              // 显示时控件从稍微放大一点的位置收回来，隐藏时轻轻散开，比单纯淡入淡出更有层次
              child: AnimatedScale(
                scale: _shown ? 1 : 1.03,
                duration: const Duration(milliseconds: 280),
                curve: Curves.easeOutCubic,
                child: _locked ? _lockedLayer() : _controls(playing),
              ),
            ),
          ),
          if (_resumedFrom != null && !_locked)
            Positioned(
              left: 24 + MediaQuery.paddingOf(context).left,
              bottom: MediaQuery.paddingOf(context).bottom + (_shown ? 150 : 40),
              child: _ResumeChip(
                from: _fmt(_resumedFrom!),
                onRestart: () {
                  _resumeTimer?.cancel();
                  setState(() => _resumedFrom = null);
                  _seek(Duration.zero);
                },
              ),
            ),
          StreamBuilder<Duration>(
            stream: p.stream.position,
            builder: (context, _) {
              final pos = _position, total = _duration;
              if (!_upNextVisible(pos, total)) return const SizedBox.shrink();
              final next = _nextEpisode!;
              return Positioned(
                right: 24 + MediaQuery.paddingOf(context).right,
                bottom: MediaQuery.paddingOf(context).bottom + (_shown ? 150 : 40),
                child: _UpNextCard(
                  episode: next,
                  seconds: (total - pos).inSeconds,
                  onPlay: widget.onNext!,
                  onClose: () => setState(() => _upNextClosed = true),
                ),
              );
            },
          ),
          if (_segment != null && !_locked && !(_segment!.type == 'Outro' && _upNextVisible(_position, _duration)))
            Positioned(
              right: 24 + MediaQuery.paddingOf(context).right,
              bottom: MediaQuery.paddingOf(context).bottom + (_shown ? 150 : 40),
              child: _SkipButton(label: _segment!.label, onTap: _skipSegment),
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
            child: Stack(
              alignment: Alignment.center,
              children: [
                if (max > 0 && _showComments && _comments.length > 30)
                  Positioned.fill(
                    child: IgnorePointer(child: CustomPaint(painter: _Heatmap(_comments, dur, widget.offset))),
                  ),
                if (max > 0 && widget.segments.isNotEmpty)
                  Positioned.fill(
                    child: IgnorePointer(child: CustomPaint(painter: _SegmentBands(widget.segments, dur))),
                  ),
                WaveSeek(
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
              ],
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
                  _pill([
                    _icon(Icons.close, widget.onClose, tip: '关闭'),
                    if (Platform.isIOS && available >= 370)
                      const SizedBox.square(dimension: 44, child: UiKitView(viewType: 'hyperstage/route')),
                    if (widget.castUrl != null)
                      _icon(_casting == null ? Icons.cast : Icons.cast_connected, _cast, tip: '投屏'),
                    _icon(Icons.aspect_ratio, _aspect, tip: '画面'),
                    _icon(Icons.screen_rotation, _rotate, tip: '转屏'),
                  ]),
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
                  _pill([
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
                            _message(Platform.isIOS ? '画中画未启动，请在播放后重试' : '系统画中画不可用，请检查手机的画中画权限');
                          }
                        }, tip: '系统画中画'),
                    ],
                    TextButton(
                      onPressed: _speed,
                      child: Text(
                        '${p.state.rate}×',
                        style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold),
                      ),
                    ),
                  ]),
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

                  _pill([
                    _icon(Icons.graphic_eq, _audio, tip: '音轨'),
                    _icon(Icons.subtitles_outlined, _subtitle, tip: '字幕'),
                    _icon(_showComments ? Icons.chat_bubble : Icons.chat_bubble_outline, _commentsMenu, tip: '弹幕'),
                    _icon(Icons.more_horiz, _more, tip: '更多'),
                  ]),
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

class _SkipButton extends StatelessWidget {
  const _SkipButton({required this.label, required this.onTap});
  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Material(
    color: Colors.white.withValues(alpha: 0.16),
    shape: RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(22),
      side: BorderSide(color: Colors.white.withValues(alpha: 0.35)),
    ),
    child: InkWell(
      borderRadius: BorderRadius.circular(22),
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 10),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              label,
              style: const TextStyle(color: Colors.white, fontSize: 15, fontWeight: FontWeight.w600),
            ),
            const SizedBox(width: 6),
            const Icon(Icons.skip_next_rounded, color: Colors.white, size: 20),
          ],
        ),
      ),
    ),
  );
}

class _ResumeChip extends StatelessWidget {
  const _ResumeChip({required this.from, required this.onRestart});
  final String from;
  final VoidCallback onRestart;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.fromLTRB(14, 4, 4, 4),
    decoration: BoxDecoration(
      color: Colors.black.withValues(alpha: 0.55),
      borderRadius: BorderRadius.circular(22),
      border: Border.all(color: Colors.white24),
    ),
    child: Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Text('已从 $from 接着放', style: const TextStyle(color: Colors.white, fontSize: 14)),
        const SizedBox(width: 6),
        TextButton(
          onPressed: onRestart,
          style: TextButton.styleFrom(foregroundColor: const Color(0xFFB9ABFF), visualDensity: VisualDensity.compact),
          child: const Text('从头播放'),
        ),
      ],
    ),
  );
}

/// 进度条上标出片头、片尾、回顾的位置（画在滑块轨道下面一点）。
class _SegmentBands extends CustomPainter {
  _SegmentBands(this.segments, this.total);
  final List<MediaSegment> segments;
  final Duration total;

  static const _inset = 7.0; // 和滑块轨道两头留的一样

  @override
  void paint(Canvas canvas, Size size) {
    final ms = total.inMilliseconds;
    if (ms <= 0) return;
    final w = size.width - _inset * 2;
    final y = size.height / 2 + 5;
    for (final s in segments) {
      final color = switch (s.type) {
        'Intro' => const Color(0xFF9D8BFF),
        'Outro' => const Color(0xFFF0A33A),
        _ => const Color(0xFF20B29A),
      };
      final a = _inset + w * (s.start.inMilliseconds / ms).clamp(0.0, 1.0);
      final b = _inset + w * (s.end.inMilliseconds / ms).clamp(0.0, 1.0);
      if (b - a < 1) continue;
      canvas.drawRRect(
        RRect.fromLTRBR(a, y, b, y + 3, const Radius.circular(2)),
        Paint()..color = color.withValues(alpha: 0.85),
      );
    }
  }

  @override
  bool shouldRepaint(_SegmentBands old) => old.segments != segments || old.total != total;
}

class _UpNextCard extends StatelessWidget {
  const _UpNextCard({required this.episode, required this.seconds, required this.onPlay, required this.onClose});
  final EpisodeChoice episode;
  final int seconds;
  final VoidCallback onPlay;
  final VoidCallback onClose;

  @override
  Widget build(BuildContext context) => ClipRRect(
    borderRadius: BorderRadius.circular(16),
    child: Container(
      width: 300,
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: const Color(0xE61A1A20),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: Colors.white12),
      ),
      child: Row(
        children: [
          SizedBox(
            width: 104,
            child: AspectRatio(
              aspectRatio: 16 / 9,
              child: ClipRRect(borderRadius: BorderRadius.circular(10), child: episode.image),
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text('下一集 · $seconds 秒', style: const TextStyle(color: Colors.white60, fontSize: 12)),
                const SizedBox(height: 2),
                Text(
                  episode.label,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(color: Colors.white, fontSize: 14, fontWeight: FontWeight.w600),
                ),
                const SizedBox(height: 6),
                Row(
                  children: [
                    FilledButton(
                      onPressed: onPlay,
                      style: FilledButton.styleFrom(
                        backgroundColor: Colors.white,
                        foregroundColor: Colors.black,
                        visualDensity: VisualDensity.compact,
                        padding: const EdgeInsets.symmetric(horizontal: 12),
                      ),
                      child: const Text('立即播放'),
                    ),
                    const Spacer(),
                    IconButton(
                      onPressed: onClose,
                      visualDensity: VisualDensity.compact,
                      icon: const Icon(Icons.close, color: Colors.white60, size: 18),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    ),
  );
}

/// 弹幕热度：进度条上方一条起伏的曲线，弹幕越密的地方越高。
class _Heatmap extends CustomPainter {
  _Heatmap(this.comments, this.total, this.offset);
  final List<Comment> comments;
  final Duration total;
  final Duration offset;
  static const _bins = 90, _inset = 7.0, _height = 14.0;

  late final List<double> _levels = () {
    final ms = total.inMilliseconds;
    final counts = List<int>.filled(_bins, 0);
    for (final c in comments) {
      final t = c.ms + offset.inMilliseconds;
      if (t < 0 || t >= ms) continue;
      counts[(t * _bins ~/ ms).clamp(0, _bins - 1)]++;
    }
    // 相邻几格平均一下，曲线不会太碎
    final smooth = [
      for (var i = 0; i < _bins; i++)
        (counts[(i - 1).clamp(0, _bins - 1)] + counts[i] * 2 + counts[(i + 1).clamp(0, _bins - 1)]) / 4,
    ];
    final top = smooth.fold<double>(0, (a, b) => b > a ? b : a);
    return top <= 0 ? List<double>.filled(_bins, 0) : [for (final v in smooth) v / top];
  }();

  @override
  void paint(Canvas canvas, Size size) {
    if (total.inMilliseconds <= 0) return;
    final w = size.width - _inset * 2;
    final base = size.height / 2 - 3;
    final path = Path()..moveTo(_inset, base);
    for (var i = 0; i < _bins; i++) {
      path.lineTo(_inset + w * (i + .5) / _bins, base - _levels[i] * _height);
    }
    path
      ..lineTo(_inset + w, base)
      ..close();
    canvas.drawPath(path, Paint()..color = Colors.white.withValues(alpha: 0.22));
  }

  @override
  bool shouldRepaint(_Heatmap old) => old.comments != comments || old.total != total;
}

/// 夜间模式的声音滤镜：动态压缩，响的压下去，轻的抬上来
const nightFilter = 'lavfi=[dynaudnorm=f=250:g=21:p=0.85:m=12]';

/// 缓冲时转圈下面显示网速和缓冲进度，像 SenPlayer 一样让人知道是不是网不好
class _BufferingBadge extends StatefulWidget {
  const _BufferingBadge(this.player);
  final Player player;

  @override
  State<_BufferingBadge> createState() => _BufferingBadgeState();
}

class _BufferingBadgeState extends State<_BufferingBadge> {
  Timer? _timer;
  String _speed = '';
  int? _percent;

  @override
  void initState() {
    super.initState();
    _read();
    _timer = Timer.periodic(const Duration(milliseconds: 700), (_) => _read());
  }

  Future<void> _read() async {
    final native = widget.player.platform;
    if (native is! NativePlayer) return;
    final values = await Future.wait([
      native.getProperty('cache-speed').catchError((_) => ''),
      native.getProperty('cache-buffering-state').catchError((_) => ''),
    ]);
    if (!mounted) return;
    final speed = double.tryParse(values[0]) ?? 0;
    setState(() {
      _speed = speed > 0 ? playbackRate(speed, bytes: true) : '';
      _percent = int.tryParse(values[1]);
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final parts = [if (_percent != null && _percent! > 0) '$_percent%', if (_speed.isNotEmpty) _speed];
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        const CircularProgressIndicator(color: Colors.white70),
        if (parts.isNotEmpty) ...[
          const SizedBox(height: 12),
          DecoratedBox(
            decoration: BoxDecoration(color: Colors.black54, borderRadius: BorderRadius.circular(12)),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
              child: Text(
                '缓冲中 · ${parts.join(' · ')}',
                style: const TextStyle(color: Colors.white, fontSize: 13, fontFeatures: [FontFeature.tabularFigures()]),
              ),
            ),
          ),
        ],
      ],
    );
  }
}

/// 投屏时盖在画面上的面板
class _CastPanel extends StatelessWidget {
  const _CastPanel({required this.name, required this.paused, required this.onToggle, required this.onStop});
  final String name;
  final bool paused;
  final VoidCallback onToggle;
  final VoidCallback onStop;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.fromLTRB(20, 16, 20, 12),
    decoration: BoxDecoration(
      color: const Color(0xE61A1A20),
      borderRadius: BorderRadius.circular(18),
      border: Border.all(color: Colors.white12),
    ),
    child: Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        const Icon(Icons.cast_connected, color: Colors.white, size: 34),
        const SizedBox(height: 8),
        Text(
          '正在投屏到 $name',
          style: const TextStyle(color: Colors.white, fontSize: 15, fontWeight: FontWeight.w600),
        ),
        const SizedBox(height: 8),
        Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextButton.icon(
              onPressed: onToggle,
              style: TextButton.styleFrom(foregroundColor: Colors.white),
              icon: Icon(paused ? Icons.play_arrow_rounded : Icons.pause_rounded),
              label: Text(paused ? '继续' : '暂停'),
            ),
            TextButton.icon(
              onPressed: onStop,
              style: TextButton.styleFrom(foregroundColor: Colors.white70),
              icon: const Icon(Icons.stop_rounded),
              label: const Text('停止投屏'),
            ),
          ],
        ),
      ],
    ),
  );
}

/// 找投屏设备的面板：一打开就开始找，找到一台列一台
class _CastPicker extends StatefulWidget {
  const _CastPicker();

  @override
  State<_CastPicker> createState() => _CastPickerState();
}

class _CastPickerState extends State<_CastPicker> {
  final _found = <DlnaRenderer>[];
  bool _searching = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    _search();
  }

  Future<void> _search() async {
    setState(() {
      _searching = true;
      _error = null;
      _found.clear();
    });
    try {
      await discoverRenderers(onFound: (r) => mounted ? setState(() => _found.add(r)) : null);
    } catch (e) {
      _error = '$e';
    }
    if (mounted) setState(() => _searching = false);
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.only(bottom: 12),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 0, 12, 4),
              child: Row(
                children: [
                  const Expanded(
                    child: Text('投屏到', style: TextStyle(fontSize: 20, fontWeight: FontWeight.w800)),
                  ),
                  if (_searching)
                    const SizedBox.square(dimension: 18, child: CircularProgressIndicator(strokeWidth: 2))
                  else
                    IconButton(tooltip: '重新搜索', onPressed: _search, icon: const Icon(Icons.refresh_rounded)),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
              child: Text(
                '手机和电视要连在同一个网络里，电视也要能访问放映台的地址。',
                style: TextStyle(color: scheme.onSurfaceVariant, fontSize: 13),
              ),
            ),
            for (final r in _found)
              ListTile(
                leading: const Icon(Icons.tv_rounded),
                title: Text(r.name),
                subtitle: r.model.isEmpty ? null : Text(r.model),
                onTap: () => Navigator.pop(context, r),
              ),
            if (!_searching && _found.isEmpty)
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 12, 20, 12),
                child: Text(
                  _error == null ? '没找到能投屏的设备。电视要打开 DLNA 或「无线投屏」功能。' : '搜索失败：$_error',
                  style: TextStyle(color: scheme.onSurfaceVariant),
                ),
              ),
          ],
        ),
      ),
    );
  }
}
