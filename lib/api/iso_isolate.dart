import 'dart:async';
import 'dart:isolate';

import 'iso_stream.dart';

/// 原盘直读的共同接口：播放页只用到这几样
abstract class DiscReader {
  Future<Uri> open();
  void close();
  String get diagnostics;
  Map<int, String> get subtitleLanguages;
}

/// 打开原盘失败时带回原来的错误类型，方便诊断里写清楚
class DiscOpenError implements Exception {
  const DiscOpenError(this.type, this.message, {this.timeout = false});
  final String type;
  final String message;
  final bool timeout;
  @override
  String toString() => message;
}

/// 把原盘直读放到单独的线程（isolate）里跑。
///
/// 直读要把 115 的数据一块块转给播放器，码率高时每秒要搬十几 MB。原来它和界面挤在同一个线程，
/// 弹幕、毛玻璃、动画一忙，喂给播放器的数据就跟着断断续续，看起来一卡一卡。
/// 放到单独的线程后，界面再忙也不会拖慢读盘。
class IsolatedIsoStream implements DiscReader {
  IsolatedIsoStream(this.entry);
  final Uri entry;

  Isolate? _isolate;
  SendPort? _control;
  final _inbox = ReceivePort();
  StreamSubscription<Object?>? _sub;
  bool _closed = false;
  String _diagnostics = '正在解析原盘';
  Map<int, String> _subs = const {};

  @override
  String get diagnostics => _diagnostics;

  @override
  Map<int, String> get subtitleLanguages => _subs;

  @override
  Future<Uri> open() async {
    final opened = Completer<Uri>();
    _sub = _inbox.listen((message) {
      if (message is SendPort) {
        _control = message;
        if (_closed) message.send('close');
        return;
      }
      if (message is! Map) return;
      if (message['diag'] case final String d) _diagnostics = d;
      if (message['url'] case final String url) {
        _subs = (message['subs'] as Map).cast<int, String>();
        if (!opened.isCompleted) opened.complete(Uri.parse(url));
      }
      if (message['error'] case final String error) {
        if (!opened.isCompleted) {
          opened.completeError(
            DiscOpenError(message['type'] as String, error, timeout: message['type'] == 'TimeoutException'),
          );
        }
      }
    });
    _isolate = await Isolate.spawn(_discMain, [_inbox.sendPort, entry.toString()], debugName: 'iso-stream');
    if (_closed) {
      _shutdown();
      throw StateError('播放已关闭');
    }
    try {
      return await opened.future;
    } catch (_) {
      close();
      rethrow;
    }
  }

  @override
  void close() {
    if (_closed) return;
    _closed = true;
    _control?.send('close');
    // 正常情况下子线程收到 close 会自己退出；半秒后还在就强制结束
    Timer(const Duration(milliseconds: 500), _shutdown);
  }

  void _shutdown() {
    _isolate?.kill(priority: Isolate.immediate);
    _isolate = null;
    _sub?.cancel();
    _inbox.close();
  }
}

Future<void> _discMain(List<Object?> args) async {
  final reply = args[0] as SendPort;
  final stream = IsoStream(Uri.parse(args[1] as String));
  final control = ReceivePort();
  Timer? report;
  control.listen((message) {
    if (message == 'close') {
      report?.cancel();
      stream.close();
      control.close();
      Isolate.exit();
    }
  });
  reply.send(control.sendPort);
  try {
    final uri = await stream.open();
    reply.send({'url': uri.toString(), 'subs': stream.subtitleLanguages, 'diag': stream.diagnostics});
    report = Timer.periodic(const Duration(seconds: 1), (_) => reply.send({'diag': stream.diagnostics}));
  } catch (error) {
    reply.send({'error': '$error', 'type': '${error.runtimeType}', 'diag': stream.diagnostics});
  }
}
