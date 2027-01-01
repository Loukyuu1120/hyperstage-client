import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:media_kit/media_kit.dart';

import 'native_playback.dart';

enum ToneCurve {
  balanced('均衡', 'bt.2390'),
  vivid('保色', 'mobius'),
  detail('明暗细节', 'hable'),
  system('默认', 'auto');

  const ToneCurve(this.label, this.option);
  final String label, option;
}

typedef Signal = ({String transfer, String matrix, String primaries, int profile});

extension SignalInfo on Signal {
  bool get compatibleBase => profile == 7 || profile == 8;
  bool get dv => profile > 0 || matrix == 'dolbyvision';
  bool get hdr =>
      matrix == 'dolbyvision' ||
      transfer == 'pq' ||
      transfer == 'hlg' ||
      transfer == 'smpte2084' ||
      matrix == 'bt.2100-pq' ||
      matrix == 'bt.2100-hlg';
  String get label {
    if (dv) return profile > 0 ? 'Dolby Vision P$profile' : 'Dolby Vision';
    if (hdr) return transfer == 'hlg' || matrix == 'bt.2100-hlg' ? 'HDR HLG' : 'HDR PQ';
    return transfer.isEmpty || transfer == 'auto' ? '' : 'SDR';
  }
}

Map<String, String> mappingOptions(Signal signal, ToneCurve curve, {bool iosDisc = false}) {
  // DV 8 也可能带 SDR 基础层。以解码后的实际信号决定是否映射。
  if (!signal.hdr || curve == ToneCurve.system) return const {};
  final fixedPeak = iosDisc && !signal.dv && const {'pq', 'smpte2084'}.contains(signal.transfer);
  return {
    'target-prim': 'bt.709',
    'target-trc': 'srgb',
    'tone-mapping': curve.option,
    // Flutter's 8-bit BGRA surface is SDR. Avoid a per-frame GPU peak scan on UHD discs.
    if (fixedPeak) 'target-peak': '100',
    'hdr-compute-peak': fixedPeak ? 'no' : 'auto',
    'dither-depth': '8',
    'dither': 'ordered',
  };
}

// 保存播放器原有选项，切回 SDR 或默认模式时按原值还原。
class MappingWriter {
  MappingWriter(this.read, this.write);
  final Future<String> Function(String) read;
  final Future<void> Function(String, String) write;
  final _original = <String, String>{};

  Future<bool> apply(Map<String, String> options) async {
    var complete = true;
    for (final key in {..._original.keys, ...options.keys}) {
      try {
        final before = await read(key);
        if (before.isEmpty) {
          complete = false;
          continue;
        }
        final target = options[key] ?? _original[key]!;
        if (before != target) {
          _original.putIfAbsent(key, () => before);
          await write(key, target);
          // media_kit 不返回 mpv_set_property_string 的错误码。
          if (await read(key) != target) {
            complete = false;
            await write(key, _original[key]!);
            continue;
          }
        }
        if (!options.containsKey(key)) _original.remove(key);
      } catch (_) {
        complete = false;
      }
    }
    return complete;
  }
}

class VideoColor extends ChangeNotifier {
  VideoColor(Player player) {
    final native = player.platform;
    if (native is! NativePlayer) return;
    _native = native;
    _writer = MappingWriter(native.getProperty, native.setProperty);
    _sub = player.stream.videoParams.listen((params) => inspect(params, native));
    inspect(player.state.videoParams, native);
  }

  final nativePlayback = NativePlayback();
  StreamSubscription<VideoParams>? _sub;
  MappingWriter? _writer;
  NativePlayer? _native;
  static const _filter = '@hyperstage_base:format=dolbyvision=no';
  bool baseOnly = false;
  bool filterError = false;
  bool changing = false;

  // 限定当前文件，不改写已有滤镜，也不对没有兼容基础层的 P5 剥离元数据。
  Future<void> toggleBase() async {
    final native = _native;
    if (native == null || changing || !signal.compatibleBase) return;
    changing = true;
    filterError = false;
    notifyListeners();
    try {
      final filters = await native.getProperty('options/vf');
      if (_closed || !signal.compatibleBase) return;
      if (filters.isNotEmpty && !filters.startsWith('@hyperstage_base:')) {
        filterError = true;
        return;
      }
      final enable = filters.isEmpty;
      await native.setProperty('file-local-options/vf', enable ? _filter : '');
      final applied = await native.getProperty('options/vf');
      baseOnly = applied.startsWith('@hyperstage_base:');
      filterError = baseOnly != enable;
    } catch (_) {
      filterError = true;
    } finally {
      changing = false;
      if (!_closed) notifyListeners();
    }
  }

  int _revision = 0;
  bool _closed = false;
  Future<void> _pending = Future.value();
  Signal signal = (transfer: '', matrix: '', primaries: '', profile: 0);
  ToneCurve curve = ToneCurve.balanced;
  bool limited = false;
  bool _iosDisc = false;
  void setIosDisc(bool enabled) {
    if (enabled == _iosDisc) return;
    _iosDisc = enabled;
    _sync();
  }

  Future<void> inspect(VideoParams params, NativePlayer native) async {
    final revision = ++_revision;
    final profile = params.w == null
        ? ''
        : await native.getProperty('current-tracks/video/dolby-vision-profile').catchError((_) => '');
    if (_closed || revision != _revision) return;
    final next = (
      transfer: params.gamma ?? '',
      matrix: params.colormatrix ?? '',
      primaries: params.primaries ?? '',
      profile: int.tryParse(profile) ?? 0,
    );
    if (!next.compatibleBase) {
      baseOnly = false;
      filterError = false;
    }
    if (next == signal) return;
    signal = next;
    _sync();
  }

  void select(ToneCurve next) {
    if (next == curve) return;
    curve = next;
    _sync();
  }

  void _sync() {
    limited = false;
    notifyListeners();
    _pending = _pending.then((_) async {
      if (_closed) return;
      final options = mappingOptions(signal, curve, iosDisc: _iosDisc);
      final success = await _writer?.apply(options);
      if (!_closed && success == false) {
        limited = true;
        notifyListeners();
      }
    });
  }

  @override
  void dispose() {
    _closed = true;
    nativePlayback.dispose();
    _sub?.cancel();
    super.dispose();
  }
}
