import 'package:flutter/services.dart';

/// 一次手势只读取一次起点，避免系统音量按档取整导致小幅滑动失效。
class SystemLevelDrag {
  SystemLevelDrag({required this.brightness, required this.onValue, required this.onError}) {
    _start();
  }
  static const channel = MethodChannel('hyperstage/levels');
  final bool brightness;
  final void Function(double) onValue;
  final void Function(String) onError;
  String get _method => brightness ? 'brightness' : 'volume';
  double? _target;
  double _delta = 0;
  bool _busy = false;
  bool _failed = false;
  bool _pending = false;

  Future<void> _start() async {
    try {
      _target = await channel.invokeMethod<double>(_method);
      if (_target == null) throw StateError('unavailable');
      if (_delta != 0) adjust(0);
    } catch (e) {
      _fail(e);
    }
  }

  void adjust(double delta) {
    if (_failed) return;
    _delta += delta;
    if (_target == null) return;
    _target = (_target! + _delta).clamp(brightness ? 0.01 : 0.0, 1.0);
    _delta = 0;
    _pending = true;
    if (!_busy) _flush();
  }

  Future<void> _flush() async {
    _busy = true;
    try {
      while (_pending && !_failed) {
        _pending = false;
        final actual = await channel.invokeMethod<double>(_method, _target);
        if (actual == null) throw StateError('unavailable');
        if (!_pending && !_failed) onValue(actual);
      }
    } catch (e) {
      _fail(e);
    } finally {
      _busy = false;
    }
  }

  void cancel() => _failed = true;

  void _fail(Object error) {
    if (_failed) return;
    _failed = true;
    onError(error is PlatformException ? error.code : 'unavailable');
  }
}
