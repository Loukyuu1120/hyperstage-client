import 'dart:async';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:media_kit/media_kit.dart';
import 'package:media_kit_video/media_kit_video.dart';

/// 播放页的一项额外菜单（换版本、选集之类）。
class PlayerMenuItem {
  PlayerMenuItem(this.label, this.selected, this.onTap);
  final String label;
  final bool selected;
  final VoidCallback onTap;
}

/// 播放器外壳：画面加一套仿 SenPlayer 的控件。
/// 顶栏：关闭、转屏、倍速；信息行：硬解/编码/分辨率/帧率/码率；
/// 右侧：音轨、字幕、更多；进度条；底栏：锁定、上一集/播放/下一集、选集。
class StagePlayerView extends StatefulWidget {
  const StagePlayerView({
    super.key,
    required this.player,
    required this.controller,
    required this.title,
    required this.onClose,
    this.onPrev,
    this.onNext,
    this.episodes,
    this.moreItems,
    this.moreTitle = '版本',
    this.overlay,
  });

  final Player player;
  final VideoController controller;
  final String title;
  final VoidCallback onClose;
  final VoidCallback? onPrev;
  final VoidCallback? onNext;

  /// 选集列表；为空时不显示选集按钮。
  final List<PlayerMenuItem>? episodes;

  /// 「更多」里的选项，比如换版本。
  final List<PlayerMenuItem>? moreItems;
  final String moreTitle;

  /// 盖在画面上的提示（加载失败、改走中转之类）。
  final Widget? overlay;

  @override
  State<StagePlayerView> createState() => _StagePlayerViewState();
}

class _StagePlayerViewState extends State<StagePlayerView> {
  bool _shown = true;
  bool _locked = false;
  bool _landscape = true;
  Timer? _hide;
  Duration? _dragging;
  String _info = '';
  Timer? _infoTimer;
  final _subs = <StreamSubscription<dynamic>>[];

  Player get p => widget.player;

  @override
  void initState() {
    super.initState();
    _subs.add(p.stream.playing.listen((_) => mounted ? setState(() {}) : null));
    _subs.add(p.stream.buffering.listen((_) => mounted ? setState(() {}) : null));
    _subs.add(p.stream.rate.listen((_) => mounted ? setState(() {}) : null));
    _infoTimer = Timer.periodic(const Duration(seconds: 2), (_) => _readInfo());
    _bumpHide();
  }

  @override
  void dispose() {
    _hide?.cancel();
    _infoTimer?.cancel();
    for (final s in _subs) {
      s.cancel();
    }
    super.dispose();
  }

  /// 从 mpv 读当前的解码信息，显示成 HW HEVC 1080P 24FPS 2054kbps。
  Future<void> _readInfo() async {
    final native = p.platform;
    if (native is! NativePlayer || !mounted) return;
    Future<String> prop(String k) => native.getProperty(k).catchError((_) => '');
    final r = await Future.wait([
      prop('hwdec-current'),
      prop('video-codec-name'),
      prop('video-params/h'),
      prop('container-fps'),
      prop('video-bitrate'),
    ]);
    if (!mounted) return;
    final hw = r[0].isNotEmpty && r[0] != 'no' ? 'HW' : 'SW';
    final codec = r[1].toUpperCase().replaceAll('H264', 'H.264');
    final h = int.tryParse(r[2]) ?? 0;
    final fps = double.tryParse(r[3]);
    final kbps = (double.tryParse(r[4]) ?? 0) / 1000;
    final parts = [
      if (codec.isNotEmpty) hw,
      if (codec.isNotEmpty) codec,
      if (h > 0) '${h}P',
      if (fps != null && fps > 0) '${fps.round()}FPS',
      if (kbps > 0) '${kbps.round()}kbps',
    ];
    final s = parts.join('  ');
    if (s != _info) setState(() => _info = s);
  }

  void _bumpHide() {
    _hide?.cancel();
    _hide = Timer(const Duration(seconds: 4), () {
      if (mounted && p.state.playing && _dragging == null) setState(() => _shown = false);
    });
  }

  void _toggle() {
    setState(() => _shown = !_shown);
    if (_shown) _bumpHide();
  }

  void _rotate() {
    _landscape = !_landscape;
    SystemChrome.setPreferredOrientations(_landscape
        ? const [DeviceOrientation.landscapeLeft, DeviceOrientation.landscapeRight]
        : const [DeviceOrientation.portraitUp]);
    setState(() {});
  }

  Future<void> _sheet(String title, List<PlayerMenuItem> items) async {
    _hide?.cancel();
    await showModalBottomSheet<void>(
      context: context,
      backgroundColor: const Color(0xEE1A1A20),
      isScrollControlled: true,
      constraints: const BoxConstraints(maxWidth: 560),
      builder: (c) => SafeArea(
        child: ConstrainedBox(
          constraints: BoxConstraints(maxHeight: MediaQuery.of(c).size.height * 0.8),
          child: ListView(shrinkWrap: true, padding: const EdgeInsets.symmetric(vertical: 8), children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 8, 20, 8),
              child: Text(title, style: const TextStyle(color: Colors.white, fontSize: 16, fontWeight: FontWeight.w600)),
            ),
            for (final it in items)
              ListTile(
                title: Text(it.label, style: TextStyle(color: it.selected ? const Color(0xFF9D8BFF) : Colors.white)),
                trailing: it.selected ? const Icon(Icons.check, color: Color(0xFF9D8BFF)) : null,
                onTap: () {
                  Navigator.pop(c);
                  it.onTap();
                },
              ),
          ]),
        ),
      ),
    );
    _bumpHide();
  }

  String _trackLabel(String? title, String? lang, String? codec, int i) {
    final s = [title, lang, codec?.toUpperCase()].whereType<String>().where((x) => x.isNotEmpty).join(' · ');
    return s.isEmpty ? '轨道 ${i + 1}' : s;
  }

  void _audio() {
    final list = p.state.tracks.audio.where((t) => t.id != 'auto' && t.id != 'no').toList();
    final cur = p.state.track.audio.id;
    _sheet('音轨', [
      for (var i = 0; i < list.length; i++)
        PlayerMenuItem(_trackLabel(list[i].title, list[i].language, list[i].codec, i), list[i].id == cur,
            () => p.setAudioTrack(list[i])),
    ]);
  }

  void _subtitle() {
    final list = p.state.tracks.subtitle.where((t) => t.id != 'auto' && t.id != 'no').toList();
    final cur = p.state.track.subtitle.id;
    _sheet('字幕', [
      PlayerMenuItem('关闭字幕', cur == 'no', () => p.setSubtitleTrack(SubtitleTrack.no())),
      for (var i = 0; i < list.length; i++)
        PlayerMenuItem(_trackLabel(list[i].title, list[i].language, list[i].codec, i), list[i].id == cur,
            () => p.setSubtitleTrack(list[i])),
    ]);
  }

  void _speed() {
    const rates = [0.5, 0.75, 1.0, 1.25, 1.5, 2.0, 3.0];
    _sheet('倍速', [
      for (final r in rates) PlayerMenuItem('${r}x', (p.state.rate - r).abs() < 0.01, () => p.setRate(r)),
    ]);
  }

  static String _fmt(Duration d) {
    final h = d.inHours, m = d.inMinutes % 60, s = d.inSeconds % 60;
    String two(int n) => n.toString().padLeft(2, '0');
    return h > 0 ? '$h:${two(m)}:${two(s)}' : '${two(m)}:${two(s)}';
  }

  Widget _icon(IconData icon, VoidCallback? onTap, {String? tip, double size = 26}) => IconButton(
        tooltip: tip,
        onPressed: onTap == null
            ? null
            : () {
                onTap();
                _bumpHide();
              },
        icon: Icon(icon, size: size),
        color: Colors.white,
        disabledColor: Colors.white24,
      );

  @override
  Widget build(BuildContext context) {
    final playing = p.state.playing;
    return Stack(fit: StackFit.expand, children: [
      Video(
        controller: widget.controller,
        controls: NoVideoControls,
        subtitleViewConfiguration: const SubtitleViewConfiguration(
          style: TextStyle(
            fontSize: 22,
            color: Colors.white,
            shadows: [Shadow(blurRadius: 4, color: Colors.black)],
          ),
        ),
      ),
      // 点一下显示或隐藏控件，双击暂停
      GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: _toggle,
        onDoubleTap: _locked ? null : () => p.playOrPause(),
      ),
      if (p.state.buffering)
        const Center(child: CircularProgressIndicator(color: Colors.white70)),
      ?widget.overlay,
      IgnorePointer(
        ignoring: !_shown,
        child: AnimatedOpacity(
          opacity: _shown ? 1 : 0,
          duration: const Duration(milliseconds: 200),
          child: _locked ? _lockedLayer() : _controls(playing),
        ),
      ),
    ]);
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

  Widget _controls(bool playing) {
    return DecoratedBox(
      decoration: const BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [Color(0x99000000), Color(0x00000000), Color(0x00000000), Color(0xB3000000)],
          stops: [0, 0.25, 0.55, 1],
        ),
      ),
      child: SafeArea(
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 8),
          child: Column(children: [
            // 顶栏
            Row(children: [
              _icon(Icons.close, widget.onClose, tip: '关闭'),
              _icon(Icons.screen_rotation, _rotate, tip: '转屏'),
              Expanded(
                child: Text(widget.title,
                    textAlign: TextAlign.center,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(color: Colors.white, fontSize: 15)),
              ),
              _icon(Icons.speed, _speed, tip: '倍速'),
            ]),
            const Spacer(),
            // 信息行和右侧按钮
            Row(children: [
              const SizedBox(width: 8),
              Expanded(
                child: Text(_info,
                    maxLines: 1, style: const TextStyle(color: Colors.white70, fontSize: 13, letterSpacing: .5)),
              ),
              _icon(Icons.graphic_eq, _audio, tip: '音轨'),
              _icon(Icons.subtitles_outlined, _subtitle, tip: '字幕'),
              if (widget.moreItems != null && widget.moreItems!.length > 1)
                _icon(Icons.more_horiz, () => _sheet(widget.moreTitle, widget.moreItems!), tip: '更多'),
            ]),
            // 进度条
            StreamBuilder<Duration>(
              stream: p.stream.position,
              builder: (_, _) {
                final dur = p.state.duration;
                final pos = _dragging ?? p.state.position;
                final max = dur.inMilliseconds.toDouble();
                return Row(children: [
                  SizedBox(
                    width: 64,
                    child: Text(_fmt(pos), textAlign: TextAlign.center, style: const TextStyle(color: Colors.white, fontSize: 13)),
                  ),
                  Expanded(
                    child: SliderTheme(
                      data: SliderTheme.of(context).copyWith(
                        trackHeight: 3,
                        activeTrackColor: Colors.white,
                        inactiveTrackColor: Colors.white24,
                        thumbColor: Colors.white,
                        overlayShape: SliderComponentShape.noOverlay,
                        thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 7),
                      ),
                      child: Slider(
                        value: max <= 0 ? 0 : pos.inMilliseconds.clamp(0, max).toDouble(),
                        max: max <= 0 ? 1 : max,
                        onChangeStart: (_) => _hide?.cancel(),
                        onChanged: max <= 0 ? null : (v) => setState(() => _dragging = Duration(milliseconds: v.round())),
                        onChangeEnd: (v) {
                          p.seek(Duration(milliseconds: v.round()));
                          setState(() => _dragging = null);
                          _bumpHide();
                        },
                      ),
                    ),
                  ),
                  SizedBox(
                    width: 64,
                    child: Text(_fmt(dur), textAlign: TextAlign.center, style: const TextStyle(color: Colors.white, fontSize: 13)),
                  ),
                ]);
              },
            ),
            // 底栏
            Row(children: [
              _icon(Icons.lock_open, () => setState(() => _locked = true), tip: '锁定'),
              const Spacer(),
              _icon(Icons.skip_previous, widget.onPrev, tip: '上一集', size: 34),
              const SizedBox(width: 12),
              _icon(playing ? Icons.pause : Icons.play_arrow, () => p.playOrPause(), tip: playing ? '暂停' : '播放', size: 42),
              const SizedBox(width: 12),
              _icon(Icons.skip_next, widget.onNext, tip: '下一集', size: 34),
              const Spacer(),
              if (widget.episodes != null && widget.episodes!.length > 1)
                _icon(Icons.format_list_bulleted, () => _sheet('选集', widget.episodes!), tip: '选集')
              else
                const SizedBox(width: 48),
            ]),
          ]),
        ),
      ),
    );
  }
}

/// 进出播放页时的屏幕设置：进来横屏全屏，退出恢复竖屏。
class PlayerScreen {
  static void enter() {
    SystemChrome.setEnabledSystemUIMode(SystemUiMode.immersiveSticky);
    SystemChrome.setPreferredOrientations(const [DeviceOrientation.landscapeLeft, DeviceOrientation.landscapeRight]);
  }

  static void leave() {
    SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
    SystemChrome.setPreferredOrientations(const [DeviceOrientation.portraitUp]);
  }
}
