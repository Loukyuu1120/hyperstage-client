import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:hyperstage/api/bluray.dart';
import 'package:hyperstage/state/subtitle_selection.dart';
import 'package:media_kit/media_kit.dart';

void main() {
  test('同格式字幕显示语言和唯一序号，只有中文代码时不猜简繁', () {
    const first = SubtitleTrack('7', 'pgs', 'und', codec: 'hdmv_pgs_subtitle');
    const second = SubtitleTrack('9', null, null, codec: 'pgssub');
    expect(subtitleLabel(first, 1, discLanguage: 'zho'), '中文 · PGS · 轨道 1');
    expect(subtitleLabel(second, 2, discLanguage: 'eng'), '英语 · PGS · 轨道 2');
    expect(subtitleLabel(first, 1), '未标语言 · PGS · 轨道 1');
    expect(subtitleLabel(second, 2), '未标语言 · PGS · 轨道 2');
    expect(
      subtitleLabel(const SubtitleTrack('5', '双语', 'zh_Hans', codec: 'pgs'), 3, discLanguage: 'chi'),
      '简体中文 · 双语 · PGS · 轨道 3',
    );
    expect(subtitleLabel(const SubtitleTrack('6', null, 'zh-TW', codec: 'pgs'), 4), '繁体中文 · PGS · 轨道 4');
  });

  test('转码字幕传递真实 PID，找不到中文时不强制烧录外语', () {
    expect(
      chineseDiscSubtitle([
        {'Id': 4608, 'Language': 'eng'},
        {'Id': 4611, 'Language': 'chi'},
      ]),
      4611,
    );
    expect(
      chineseDiscSubtitle([
        {'Id': 4608, 'Language': 'eng'},
      ]),
      isNull,
    );
  });

  test('简体中文优先，默认英文和外挂不覆盖内封中文', () {
    const en = SubtitleTrack('1', 'English', 'eng', isDefault: true);
    const traditional = SubtitleTrack('2', '繁體中文', 'chi');
    const simplified = SubtitleTrack('3', '简体', 'zh-Hans');
    final external = SubtitleTrack.uri('https://example.org/sub.srt', language: 'zh');
    expect(preferredSubtitle([en, traditional, simplified], [external]), simplified);
    expect(preferredSubtitle([en], [external]), external);
    expect(preferredSubtitle([SubtitleTrack.no(), SubtitleTrack.auto()], []), isNull);
    expect(preferredSubtitle([en, const SubtitleTrack('4', 'Deutsch', 'deu')], []), en);
    for (final lang in ['ZH', 'zh_CN', 'zh-TW', 'zho', 'chi', 'chs', 'cht', 'cmn', 'yue']) {
      expect(chineseSubtitle(lang, null), isTrue);
    }
    expect(chineseSubtitle('eng', 'Chicago'), isFalse);
  });
  test('蓝光 CLPI 按 PID 识别没有语言标签的 PGS 中文轨，跳过音频', () {
    final bytes = Uint8List(100)..setAll(0, 'HDMV0200'.codeUnits);
    ByteData.sublistView(bytes).setUint32(12, 32);
    bytes[37] = 1;
    bytes[44] = 3;
    bytes.setAll(46, [
      0x11,
      0,
      4,
      0x81,
      0,
      0,
      0,
      0x12,
      0,
      4,
      0x90,
      ...'eng'.codeUnits,
      0x12,
      1,
      4,
      0x90,
      ...'zho'.codeUnits,
    ]);
    final langs = clpiSubtitleLanguages(bytes);
    expect(langs, {4608: 'eng', 4609: 'zho'});
    const a = SubtitleTrack('1', null, null, codec: 'hdmv_pgs_subtitle');
    const b = SubtitleTrack('2', null, null, codec: 'pgssub');
    expect(preferredSubtitle([a, b], [], languages: {'2': langs[4609]!}), b);
    expect(bitmapSubtitle(a), isTrue);
    expect(bitmapSubtitle(b), isTrue);
    expect(bitmapSubtitle(const SubtitleTrack('3', null, 'zh', codec: 'ass')), isFalse);
    expect(clpiSubtitleLanguages(bytes.sublist(0, 49)), isEmpty);
  });
}
