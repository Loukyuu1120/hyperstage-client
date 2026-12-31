import 'dart:io';

import 'package:media_kit/media_kit.dart';

import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

/// 播放导航栈独立于浏览页面，调整窗口时不重新创建播放器。
class PlaybackHost extends StatefulWidget {
  const PlaybackHost({super.key, required this.child});
  final Widget child;
  static PlaybackHostState? of(BuildContext context) => context.findAncestorStateOfType<PlaybackHostState>();
  @override
  PlaybackHostState createState() => PlaybackHostState();
}

class PlaybackHostState extends State<PlaybackHost> with WidgetsBindingObserver {
  static const channel = MethodChannel('hyperstage/pip');
  Player? _player;
  StreamSubscription<bool>? _playing;
  Future<void> _sync(String method, [bool? value]) async {
    try {
      await channel.invokeMethod<bool>(method, value);
    } on PlatformException catch (_) {
    } on MissingPluginException catch (_) {}
  }

  void attach(Player player) {
    if (!Platform.isIOS) return;
    if (identical(player, _player)) return;
    _playing?.cancel();
    _player = player;
    _sync('attach');
    _sync('playing', player.state.playing);
    _playing = player.stream.playing.listen((value) => _sync('playing', value));
  }

  void detach(Player player) {
    if (!identical(_player, player)) return;
    _playing?.cancel();
    _player = null;
    _sync('detach');
  }

  Widget? _page;
  var _nav = GlobalKey<NavigatorState>();
  Completer<void>? _done;
  bool mini = false, system = false;
  Offset? _position;
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    channel.setMethodCallHandler((call) async {
      if (!mounted || _page == null) return;
      if (call.method == 'play') {
        if (call.arguments == true) {
          await _player?.play();
        } else {
          await _player?.pause();
        }
      }
      if (call.method == 'restore' && mini) expand();
      if (mounted && call.method == 'changed') setState(() => system = call.arguments == true);
    });
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    channel.setMethodCallHandler(null);
    _done?.complete();
    super.dispose();
  }

  Future<void> open(Widget page) async {
    if (_page != null) {
      close();
      await WidgetsBinding.instance.endOfFrame;
      if (!mounted || _page != null) return;
    }
    final completed = Completer<void>();
    setState(() {
      _nav = GlobalKey<NavigatorState>();
      _page = page;
      _done = completed;
    });
    await completed.future;
  }

  void close() {
    if (_page == null) return;
    final done = _done;
    setState(() {
      _page = null;
      _done = null;
      mini = false;
      system = false;
    });
    WidgetsBinding.instance.addPostFrameCallback((_) {
      done?.complete();
    });
  }

  void minimize() {
    setState(() => mini = true);
    PlayerScreen.leave();
  }

  void expand() {
    setState(() => mini = false);
    PlayerScreen.enter();
  }

  Future<bool> enterSystem(bool portrait) async {
    final nav = _nav;
    try {
      // Android captures our layout. AVKit uses its own layer and reports
      // activation through 'changed', even when Flutter frames are suspended.
      if (Platform.isAndroid) {
        setState(() => system = true);
        await WidgetsBinding.instance.endOfFrame;
      }
      if (!mounted || _page == null || nav != _nav) return false;
      if (await channel.invokeMethod<bool>('enter', portrait) == true) return true;
    } on PlatformException catch (_) {
    } on MissingPluginException catch (_) {}
    if (mounted && nav == _nav) setState(() => system = false);
    return false;
  }

  @override
  Future<bool> didPopRoute() async {
    if (_page == null || mini) return false;
    if (await _nav.currentState?.maybePop() != true && mounted) close();
    return true;
  }

  @override
  Widget build(BuildContext context) {
    final mq = MediaQuery.of(context);
    final size = mq.size;
    final safe = mq.padding;
    final width = mini ? math.min(288.0, math.min(size.width * .58, size.height * .68)) : size.width;
    final height = mini ? width * 9 / 16 : size.height;
    final right = math.max(safe.left + 8, size.width - width - safe.right - 10);
    final bottom = math.max(safe.top + 8, size.height - height - safe.bottom - mq.viewInsets.bottom - 10);
    final pos = _position ?? Offset(right, bottom - 80);
    final origin = mini ? Offset(pos.dx.clamp(safe.left + 8, right), pos.dy.clamp(safe.top + 8, bottom)) : Offset.zero;
    return Stack(
      fit: StackFit.expand,
      children: [
        Offstage(offstage: _page != null && !mini, child: widget.child),
        if (_page != null)
          Positioned(
            left: origin.dx,
            top: origin.dy,
            width: width,
            height: height,
            child: GestureDetector(
              onPanStart: mini ? (_) => _position = origin : null,
              onPanUpdate: mini
                  ? (d) => setState(() {
                      final next = (_position ?? origin) + d.delta;
                      _position = Offset(next.dx.clamp(safe.left + 8, right), next.dy.clamp(safe.top + 8, bottom));
                    })
                  : null,
              onPanEnd: mini
                  ? (_) => setState(
                      () => _position = Offset(
                        (_position ?? origin).dx + width / 2 < size.width / 2 ? safe.left + 8 : right,
                        (_position ?? origin).dy,
                      ),
                    )
                  : null,
              child: Container(
                clipBehavior: Clip.antiAlias,
                decoration: BoxDecoration(
                  color: Colors.black,
                  borderRadius: BorderRadius.circular(mini ? 15 : 0),
                  boxShadow: mini ? const [BoxShadow(color: Colors.black38, blurRadius: 16)] : null,
                ),
                child: MediaQuery(
                  data: mini
                      ? mq.copyWith(
                          size: Size(width, height),
                          padding: EdgeInsets.zero,
                          viewInsets: EdgeInsets.zero,
                          viewPadding: EdgeInsets.zero,
                        )
                      : mq,
                  child: PlaybackMode(
                    mini: mini,
                    system: system,
                    child: ScaffoldMessenger(
                      child: Navigator(
                        key: _nav,
                        onGenerateRoute: (_) =>
                            MaterialPageRoute<void>(builder: (_) => _page ?? const SizedBox.shrink()),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
      ],
    );
  }
}

class PlaybackMode extends InheritedWidget {
  const PlaybackMode({super.key, required this.mini, required this.system, required super.child});
  final bool mini, system;
  static PlaybackMode? of(BuildContext c) => c.dependOnInheritedWidgetOfExactType<PlaybackMode>();
  @override
  bool updateShouldNotify(PlaybackMode old) => mini != old.mini || system != old.system;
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
