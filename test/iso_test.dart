import 'dart:async';

import 'package:media_kit/media_kit.dart';

import 'dart:convert';

import 'package:hyperstage/state/disc_audio.dart';
import 'package:hyperstage/state/disc_progress.dart';

import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:hyperstage/api/bluray.dart';
import 'package:hyperstage/api/client.dart';
import 'package:hyperstage/api/iso_isolate.dart';
import 'package:hyperstage/api/iso_stream.dart';
import 'package:hyperstage/api/models.dart';

// 用真实扇区布局构造小型 UDF，正片分布在两个不相邻的物理区间。
Uint8List fixture() {
  final bytes = Uint8List(1024 * sector);
  final b = ByteData.sublistView(bytes);
  void u16(int block, int pos, int n) => b.setUint16(block * sector + pos, n, Endian.little);
  void u32(int block, int pos, int n) => b.setUint32(block * sector + pos, n, Endian.little);
  void text(int block, int pos, String s) => bytes.setAll(block * sector + pos, s.codeUnits);
  u16(256, 0, 2);
  u32(256, 16, 3 * sector);
  u32(256, 20, 257);
  u16(257, 0, 5);
  u32(257, 188, 320);
  u16(258, 0, 6);
  u32(258, 212, sector);
  u32(258, 268, 2);
  bytes[258 * sector + 440] = 1;
  bytes[258 * sector + 441] = 6;
  bytes[258 * sector + 446] = 2;
  bytes[258 * sector + 447] = 64;
  text(258, 451, '*UDF Metadata Partition');
  u32(258, 486, 1);
  u16(258, 256, 1);
  void file(int block, int length, int loc) {
    u16(block, 0, 261);
    u32(block, 56, length);
    u32(block, 172, 8);
    u32(block, 176, length);
    u32(block, 180, loc);
  }

  file(321, 16 * sector, 80);
  u16(400, 0, 256);
  u32(400, 404, 1);
  u16(400, 408, 1);
  void folder(int index, String name) {
    file(400 + index, 64, index + 6);
    final p = 406 + index;
    u16(p, 0, 257);
    bytes[p * sector + 19] = name.length + 1;
    u32(p, 24, index + 1);
    u16(p, 28, 1);
    bytes[p * sector + 38] = 8;
    text(p, 39, name);
  }

  folder(1, 'BDMV');
  folder(2, 'STREAM');
  folder(3, '00001.m2ts');
  file(404, 3840, 300);
  u16(404, 34, 1);
  u32(404, 172, 32);
  u32(404, 176, 1920);
  u32(404, 192, 1920);
  u32(404, 196, 500);
  for (final p in [620, 820]) {
    for (int i = 0; i < 10; i++) {
      bytes[p * sector + i * 192 + 4] = 0x47;
    }
  }
  bytes[620 * sector + 1919] = 55;
  bytes[820 * sector] = 66;
  return bytes;
}

void main() {
  test('原盘播放中音频时钟持续停滞才恢复，暂停及跳转不误判', () {
    final monitor = DiscAudioMonitor();
    bool check(int pos, String pts) => monitor.needsRecovery({
      'aid': '2',
      'audio-out-params/channel-count': '2',
      'audio-pts': pts,
    }, Duration(seconds: pos));
    expect(check(10, '10.2'), isFalse);
    expect(check(13, '13.2'), isFalse);
    expect(check(16, '13.2'), isFalse);
    expect(check(19, '13.2'), isTrue);
    monitor.reset();
    expect(check(25, '25'), isFalse);
    expect(check(28, '25'), isFalse);
    expect(check(300, '25'), isFalse);
    expect(check(303, '303'), isFalse);
    expect(check(306, ''), isFalse);
    expect(check(309, ''), isTrue);
  });

  test('蜘蛛侠原盘：跳过 273 分钟菜单，选中 145 分钟正片，不扫描更短花絮', () async {
    final lengths = {'00020': 400000000, '00800': 87200000000};
    final result = await selectBlurayTitle([
      (ticks: 273 * 60 * 45000, ids: ['00020']),
      (ticks: 145 * 60 * 45000, ids: ['00800']),
      (ticks: 300 * 45000, ids: ['extra']),
    ], (id) async => lengths[id]!);
    expect(result, ['00800']);
  });

  test('时长相近时优先完整大文件；全部是低码率菜单时拒绝直读', () async {
    expect(
      await selectBlurayTitle([
        (ticks: 60 * 45000, ids: ['a', 'b']),
        (ticks: 59 * 45000, ids: ['main']),
      ], (id) async => id == 'main' ? 50000000 : 10000000),
      ['main'],
    );
    expect(
      await selectBlurayTitle([
        (ticks: 450000, ids: ['menu']),
      ], (_) async => 1000),
      isEmpty,
    );
  });

  test('已识别视频但时间轴卡死时保留续播点，暂停和正常播放不降级', () {
    const resume = Duration(seconds: 99);
    final progress = DiscProgress(resume);
    bool tick(int seconds, {bool playing = true}) =>
        progress.stalled(Duration(seconds: seconds), playing: playing, completed: false);
    for (int i = 0; i < 24; i++) {
      expect(tick(0), isFalse);
    }
    expect(tick(0), isTrue);
    expect(progress.restartAt, resume);
    for (int i = 1; i < 50; i++) {
      expect(tick(i), isFalse);
    }
    for (int i = 0; i < 40; i++) {
      expect(tick(49, playing: false), isFalse);
    }
    expect(tick(459), isFalse);
    for (int i = 0; i < 24; i++) {
      expect(tick(459), isFalse);
    }
    expect(tick(459), isTrue);
    expect(progress.restartAt, const Duration(seconds: 459));
  });

  test('ISO 识别和兼容 URL 保留版本、会话和秒级进度', () {
    final c = HyperStageClient(baseUrl: 'http://localhost:8098', deviceId: 'device', deviceName: 'test', token: 'a+b');
    expect(MediaSource({'Container': 'ISO'}).isIso, isTrue);
    expect(MediaSource({'VideoType': 'Iso'}).isIso, isTrue);
    expect(MediaSource({'Path': 'a.ISO?x=1'}).isIso, isTrue);
    expect(MediaSource({'Container': 'mkv'}).isIso, isFalse);
    final url = Uri.parse(c.isoUrl('item', 'version', 's', const Duration(milliseconds: 12345), audioId: 0));
    expect(url.path, '/HyperStage/Iso/item/stream.mp4');
    expect(url.queryParameters.containsKey('SubId'), isFalse);
    expect(
      Uri.parse(c.isoUrl('item', 'version', 's', Duration.zero, subtitleId: 4611, keepHevc: false))
          .queryParameters['SubId'],
      '4611',
    );
    expect(url.queryParameters, containsPair('Start', '12.345'));
    expect(url.queryParameters, containsPair('AudioId', '0'));
    expect(url.queryParameters, containsPair('api_key', 'a+b'));
    expect(url.queryParameters, containsPair('MediaSourceId', 'version'));
    expect(url.queryParameters, containsPair('PlaySessionId', 's'));
  });
  test('115 跳转后按 Range 读取 UDF 元数据分区，跨片段拖动和尾部探测', () async {
    final data = fixture();
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() => server.close(force: true));
    final requests = <HttpRequest>[];
    server.listen((req) async {
      requests.add(req);
      if (req.uri.path == '/entry') {
        await req.response.redirect(Uri.parse('/cdn'));
        return;
      }
      final pair = req.headers.value('range')!.substring(6).split('-').map(int.parse).toList();
      req.response.statusCode = 206;
      req.response.headers.set('content-range', 'bytes ${pair.first}-${pair.last}/${data.length}');
      req.response.add(data.sublist(pair.first, pair.last + 1));
      await req.response.close();
    });
    final stream = IsoStream(Uri.parse('http://127.0.0.1:${server.port}/entry?api_key=test'));
    addTearDown(stream.close);
    final uri = await stream.open();
    final client = HttpClient();
    addTearDown(() => client.close(force: true));
    final head = await (await client.headUrl(uri)).close();
    expect(head.contentLength, 3840);
    await head.drain<void>();
    Future<List<int>> range(String value, int status) async {
      final req = await client.getUrl(uri);
      req.headers.set('range', value);
      final r = await req.close();
      expect(r.statusCode, status);
      return r.fold<List<int>>([], (a, b) => a..addAll(b));
    }

    final metadataRequests = requests.length;
    expect(await range('bytes=0-959', 206), data.sublist(620 * sector, 620 * sector + 960));
    expect(requests.length, metadataRequests);
    expect(await range('bytes=1919-1920', 206), [55, 66]);
    expect((await range('bytes=-10', 206)).length, 10);
    await range('bytes=4000-', 416);
    expect(requests.where((e) => e.uri.path == '/entry').length, 1);
    for (final r in requests) {
      expect(r.headers.value('User-Agent'), userAgent);
      expect(r.headers.value('X-Emby-Token'), isNull);
      if (r.uri.path == '/cdn') expect(r.uri.query, isEmpty);
    }
  });
  test('原盘直读放在单独线程里也能读出正片、拖动和报错', () async {
    final data = fixture();
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() => server.close(force: true));
    server.listen((req) async {
      final pair = req.headers.value('range')!.substring(6).split('-').map(int.parse).toList();
      req.response.statusCode = 206;
      req.response.headers.set('content-range', 'bytes ${pair.first}-${pair.last}/${data.length}');
      req.response.add(data.sublist(pair.first, pair.last + 1));
      await req.response.close();
    });
    final stream = IsolatedIsoStream(Uri.parse('http://127.0.0.1:${server.port}/film'));
    addTearDown(stream.close);
    final uri = await stream.open().timeout(const Duration(seconds: 20));
    expect(uri.host, '127.0.0.1');
    final client = HttpClient();
    addTearDown(() => client.close(force: true));
    final whole = await (await client.getUrl(uri)).close();
    expect(whole.contentLength, 3840);
    expect(
      (await whole.fold<List<int>>([], (a, b) => a..addAll(b))).take(960),
      data.sublist(620 * sector, 620 * sector + 960),
    );
    final req = await client.getUrl(uri);
    req.headers.set('range', 'bytes=1919-1920');
    final slice = await req.close();
    expect(await slice.fold<List<int>>([], (a, b) => a..addAll(b)), [55, 66]);
    await Future<void>.delayed(const Duration(milliseconds: 1200));
    expect(stream.diagnostics, contains('原盘解析'));

    final bad = IsolatedIsoStream(Uri.parse('http://127.0.0.1:1/none'));
    await expectLater(bad.open(), throwsA(isA<DiscOpenError>()));
  });
  test('115 短暂 503 和过期直链 403 后从原偏移刷新，短响应不丢字节', () async {
    final data = fixture();
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() => server.close(force: true));
    int redirects = 0, attempts = 0;
    server.listen((req) async {
      if (req.uri.path == '/entry') {
        await req.response.redirect(Uri.parse('/cdn${++redirects}'));
        return;
      }
      final pair = req.headers.value('range')!.substring(6).split('-').map(int.parse).toList();
      final start = pair.first;
      if (start >= 820 * sector && ++attempts <= 2) {
        req.response.statusCode = attempts == 1 ? 503 : 403;
        await req.response.close();
        return;
      }
      final end = start >= 820 * sector ? (start + 511).clamp(start, pair.last) : pair.last;
      req.response.statusCode = 206;
      req.response.headers.set('content-range', 'bytes $start-$end/${data.length}');
      req.response.add(data.sublist(start, end + 1));
      await req.response.close();
    });
    final stream = IsoStream(Uri.parse('http://127.0.0.1:${server.port}/entry'));
    addTearDown(stream.close);
    final uri = await stream.open();
    final client = HttpClient();
    addTearDown(() => client.close(force: true));
    final res = await (await client.getUrl(uri)).close();
    final bytes = await res.fold<List<int>>([], (a, b) => a..addAll(b));
    expect(bytes, [
      ...data.sublist(620 * sector, 620 * sector + 1920),
      ...data.sublist(820 * sector, 820 * sector + 1920),
    ]);
    expect(redirects, 2);
    expect(attempts, 6);
    expect(stream.diagnostics, contains('重试 1 次 · 刷新直链 1 次'));
    expect(stream.diagnostics, isNot(contains('http')));
  });

  for (final reject in [false, true]) {
    test('大原盘预读：${reject ? "并发被拒时少开一路补齐" : "后段先到仍按顺序输出"}', () async {
      const length = 18 * 1024 * 1024;
      const base = 620 * sector;
      final data = Uint8List(base + length)..setAll(0, fixture());
      final b = ByteData.sublistView(data);
      for (final pos in [56, 176]) {
        b.setUint32(404 * sector + pos, length, Endian.little);
      }
      b.setUint32(404 * sector + 172, 16, Endian.little);
      for (int i = base + 1920; i < data.length; i++) {
        data[i] = (i * 31 + i ~/ 8192) % 251;
      }
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      addTearDown(() => server.close(force: true));
      final overlap = Completer<void>();
      var requests = 0;
      server.listen((req) async {
        final range = req.headers.value('range')!.substring(6).split('-').map(int.parse).toList();
        final a = range.first, end = range.last + 1;
        final index = end - a > IsoStream.blockSize ? ++requests : 0;
        final res = req.response;
        if (index == 2 && reject) {
          res.statusCode = 416;
          await res.close();
          overlap.complete();
          return;
        }
        res.statusCode = 206;
        res.headers.set('Content-Range', 'bytes $a-${end - 1}/${data.length}');
        if (index == 1) {
          res.add(Uint8List.sublistView(data, a, a + 1024 * 1024));
          await res.flush();
          await overlap.future.timeout(const Duration(seconds: 5));
          res.add(Uint8List.sublistView(data, a + 1024 * 1024, end));
        } else {
          res.add(Uint8List.sublistView(data, a, end));
        }
        await res.close();
        if (index == 2) overlap.complete();
      });
      final stream = IsoStream(Uri.parse('http://127.0.0.1:${server.port}/film'));
      addTearDown(stream.close);
      final client = HttpClient();
      addTearDown(() => client.close(force: true));
      final uri = await stream.open();
      final response = await (await client.getUrl(uri)).close();
      var at = base;
      await for (final bytes in response) {
        for (final byte in bytes) {
          if (byte != data[at++]) fail('错位 $at');
        }
      }
      expect(at, data.length);
      expect(overlap.isCompleted, isTrue);
      // 默认三路并行；有一路被拒后少开一路
      expect(stream.diagnostics, contains(reject ? '双路预读' : '3路预读'));
      final before = requests;
      final seek = await client.getUrl(uri);
      const skip = 9 * 1024 * 1024 + 37;
      seek.headers.set('Range', 'bytes=$skip-${skip + 4095}');
      final slice = await seek.close();
      expect(slice.statusCode, 206);
      expect(
        await slice.fold<List<int>>([], (out, chunk) => out..addAll(chunk)),
        data.sublist(base + skip, base + skip + 4096),
      );
      expect(requests, before);
    });
  }
  test('忽略 Range 的直链不下载整个镜像', () async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() => server.close(force: true));
    server.listen((r) => r.response.close());
    final s = IsoStream(Uri.parse('http://127.0.0.1:${server.port}/'));
    await expectLater(s.open(), throwsFormatException);
  });
  test('原盘音轨优先中文兼容编码，保留 PID 0 并去重', () {
    expect(
      discAudioIds([
        {'Id': 0, 'Language': 'eng', 'Codec': 'ac3'},
        {'Id': '4353', 'Language': 'zho', 'Codec': 'truehd'},
        {'Id': 4354, 'Language': 'chi', 'Codec': 'ac3'},
        {'Id': 4354, 'Language': 'chi', 'Codec': 'ac3'},
        {'Id': 'invalid'},
      ]),
      [4354, 4353, 0],
    );
  });

  test('有画面不能代替音频输出，未选音轨或空输出需要回退', () {
    expect(discHasAudioOutput({'video-params/w': '3840', 'aid': '1'}), isFalse);
    expect(discHasAudioOutput({'aid': 'no', 'audio-out-params/samplerate': '48000'}), isFalse);
    expect(discHasAudioOutput({'current-ao': 'null', 'audio-pts': '15.1'}), isFalse);
    expect(discHasAudioOutput({'current-ao': 'audiounit', 'audio-out-params/channel-count': '2'}), isTrue);
    expect(discHasAudioOutput({'current-ao': 'opensles', 'audio-pts': '13.2'}), isTrue);
  });

  test('ISO 探测与实际播放使用同一 HEVC 选项，换音轨保留进度', () async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() => server.close(force: true));
    final requests = <Uri>[];
    server.listen((r) async {
      requests.add(r.uri);
      r.response.headers.contentType = ContentType.json;
      r.response.write(
        jsonEncode({
          'Ffmpeg': true,
          'VideoCodec': 'hevc',
          'Hardware': r.uri.queryParameters['Hevc'] == '1' ? 'copy' : 'vaapi',
        }),
      );
      await r.response.close();
    });
    final c = HyperStageClient(
      baseUrl: 'http://127.0.0.1:${server.port}',
      deviceId: 'device',
      deviceName: 'test',
      token: 'token',
    );
    for (final keep in [false, true]) {
      final info = await c.isoInfo('item', 'src', keepHevc: keep);
      expect(info['Hardware'], keep ? 'copy' : 'vaapi');
      final uri = Uri.parse(
        c.isoUrl('item', 'src', 'session', const Duration(seconds: 42), audioId: 4353, keepHevc: keep),
      );
      expect(uri.queryParameters['Hevc'], keep ? '1' : '0');
      expect(requests.last.queryParameters['Hevc'], uri.queryParameters['Hevc']);
      expect(uri.queryParameters['AudioId'], '4353');
      expect(uri.queryParameters['Start'], '42.000');
    }
  });
  test('双层蓝光优先主视频，不误选封面、异语或评论音轨', () {
    const tracks = [
      VideoTrack('1', null, null, w: 1920, h: 1080),
      VideoTrack('2', null, null, w: 3840, h: 2160),
      VideoTrack('3', null, null, w: 5000, h: 5000, image: true),
    ];
    expect(discMainVideo(tracks)?.id, '2');
    expect(discMainVideo([tracks.first, tracks.first]), isNull);
    const audio = [
      AudioTrack('1', null, 'eng', codec: 'truehd'),
      AudioTrack('2', null, 'jpn', codec: 'ac3'),
      AudioTrack('3', 'Director commentary', 'eng', codec: 'aac'),
      AudioTrack('4', null, 'eng', codec: 'ac3'),
    ];
    expect(discCoreAudio(audio, '1')?.id, '4');
    expect(discCoreAudio(audio.take(3).toList(), '1'), isNull);
    expect(discCoreAudio(audio, '4'), isNull);
    expect(discCoreAudio(audio, 'no', recovery: true)?.id, '2');
  });
}
