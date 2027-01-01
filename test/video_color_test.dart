import 'package:flutter_test/flutter_test.dart';
import 'package:hyperstage/state/video_color.dart';

Signal source(String transfer, {String matrix = '', int profile = 0}) =>
    (transfer: transfer, matrix: matrix, primaries: 'bt.2020', profile: profile);

void main() {
  test('iOS PQ 原盘固定 SDR 目标，原生杜比与 SDR 不强制峰值', () {
    final options = mappingOptions(source('pq'), ToneCurve.balanced, iosDisc: true);
    expect(options['target-peak'], '100');
    expect(options['hdr-compute-peak'], 'no');
    expect(mappingOptions(source('pq', profile: 5), ToneCurve.balanced, iosDisc: true)['target-peak'], isNull);
    expect(mappingOptions(source('bt.1886'), ToneCurve.balanced, iosDisc: true), isEmpty);
    expect(mappingOptions(source('pq'), ToneCurve.system, iosDisc: true), isEmpty);
  });

  test('仅依据解码信号映射，不单凭广色域或 DV 标签强制转换', () {
    for (final s in [source(''), source('bt.1886'), source('bt.1886', profile: 8)]) {
      expect(mappingOptions(s, ToneCurve.balanced), isEmpty);
    }
    expect(source('hlg').label, 'HDR HLG');
    expect(source('pq').label, 'HDR PQ');
    expect(source('pq', profile: 5).compatibleBase, isFalse);
    for (final profile in [7, 8]) {
      expect(source('pq', profile: profile).compatibleBase, isTrue);
    }
    expect(source('', matrix: 'dolbyvision').label, 'Dolby Vision');
    expect(source('pq', profile: 8).label, 'Dolby Vision P8');
  });

  test('HDR 曲线切换和默认设置', () {
    for (final s in [source('pq'), source('hlg'), source('', matrix: 'dolbyvision')]) {
      for (final curve in ToneCurve.values) {
        final options = mappingOptions(s, curve);
        if (curve == ToneCurve.system) {
          expect(options, isEmpty);
        } else {
          expect(options['tone-mapping'], curve.option);
          expect(options['target-prim'], 'bt.709');
          expect(options['hdr-compute-peak'], 'auto');
        }
      }
    }
  });

  test('拒绝不支持的参数，切回 SDR 时还原播放器原值', () async {
    final values = {'tone-mapping': 'auto', 'dither': 'no', 'target-trc': 'gamma2.2'};
    final saved = Map.of(values);
    final writer = MappingWriter((key) async => values[key] ?? '', (key, value) async {
      if (key != 'dither') values[key] = value;
    });
    expect(await writer.apply(mappingOptions(source('pq'), ToneCurve.detail)), isFalse);
    expect(values['tone-mapping'], 'hable');
    expect(values['dither'], 'no');
    await writer.apply(mappingOptions(source('hlg'), ToneCurve.vivid));
    expect(values['tone-mapping'], 'mobius');
    expect(await writer.apply({}), isTrue);
    expect(values, saved);
  });
}
