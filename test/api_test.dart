import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:hyperstage/api/client.dart';
import 'package:hyperstage/api/models.dart';
import 'package:hyperstage/api/online.dart';

/// 一个最小的假放映台，回放映台实际返回的字段形状。
Future<HttpServer> fakeStage(List<HttpRequest> seen) async {
  final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
  server.listen((req) async {
    seen.add(req);
    final body = await utf8.decoder.bind(req).join();
    Object? out;
    var status = 200;
    final p = req.uri.path;
    final authed = req.headers.value('X-Emby-Token') == 'tok123';
    if (p == '/System/Info/Public') {
      out = {'Id': 'srv1', 'ServerName': '家里的放映台', 'Version': '4.8.0'};
    } else if (p == '/Users/AuthenticateByName') {
      final j = jsonDecode(body) as Map;
      if (j['Username'] == 'kyuu' && j['Pw'] == 'pw') {
        out = {
          'User': {'Id': 'u1', 'Name': 'kyuu', 'Policy': {'IsAdministrator': true}},
          'AccessToken': 'tok123',
          'ServerId': 'srv1',
        };
      } else {
        status = 401;
        out = '用户名或密码错误';
      }
    } else if (!authed) {
      status = 401;
    } else if (p == '/HyperStage/Home') {
      out = {
        'Views': [{'Id': 'lib1', 'Name': '电影', 'Type': 'CollectionFolder', 'CollectionType': 'movies'}],
        'Resume': [
          {'Id': 'm1', 'Name': '沙丘', 'Type': 'Movie', 'UserData': {'PlaybackPositionTicks': 600000000, 'PlayedPercentage': 12.5}}
        ],
        'NextUp': [],
        'Latest': [
          {'LibraryId': 'lib1', 'Name': '电影', 'Items': [{'Id': 'm2', 'Name': '星际穿越', 'Type': 'Movie', 'ProductionYear': 2014}]},
          {'LibraryId': 'lib2', 'Name': '空库', 'Items': []},
        ],
      };
    } else if (p == '/Users/u1/Items') {
      out = {
        'Items': [{'Id': 'm2', 'Name': '星际穿越', 'Type': 'Movie'}],
        'TotalRecordCount': 1,
        'echo': req.uri.queryParameters,
      };
    } else if (p == '/Items/m1/PlaybackInfo') {
      out = {
        'PlaySessionId': 'ps1',
        'MediaSources': [
          {
            'Id': 'src1',
            'Name': '4K',
            'Container': 'mkv',
            'MediaStreams': [
              {'Type': 'Subtitle', 'DeliveryMethod': 'External', 'DeliveryUrl': '/Videos/m1/src1/Subtitles/2/Stream.srt'},
              {'Type': 'Audio'},
            ],
          }
        ],
      };
    } else if (p == '/HyperStage/Sources') {
      out = {'Enabled': true, 'Items': [{'Id': 'duanjutv', 'Name': '短剧TV', 'Kind': 'shortdrama', 'Adult': false, 'Description': ''}]};
    } else if (p == '/HyperStage/Sources/duanjutv/Browse/detail') {
      out = {
        'title': '闪婚',
        'cover': 'https://img.example/c.jpg',
        'remarks': '全 80 集',
        'desc': '',
        'lines': [
          {'name': '线路一', 'episodes': [{'id': 'e1', 'name': '第1集'}, {'id': 'e2', 'name': '第2集'}]},
          {'name': '空线路', 'episodes': []},
        ],
      };
    } else if (p == '/HyperStage/Sources/duanjutv/Play') {
      out = {
        'Url': '/HyperStage/Sources/Media/sid1/f.m3u8',
        'Direct': req.uri.queryParameters['id'] == 'e1' ? 'https://cdn.example/e1.m3u8' : null,
        'Hls': true,
      };
    } else if (p == '/Sessions/Playing/Progress') {
      status = 204;
    } else {
      status = 404;
    }
    req.response.statusCode = status;
    if (out != null) {
      req.response.headers.contentType = out is String ? ContentType.text : ContentType.json;
      req.response.write(out is String ? out : jsonEncode(out));
    }
    await req.response.close();
  });
  return server;
}

void main() {
  group('normalizeBaseUrl', () {
    test('只填 IP 时补 http 和默认端口 8098', () {
      expect(HyperStageClient.normalizeBaseUrl('192.168.1.10'), 'http://192.168.1.10:8098');
    });
    test('保留用户写的端口和 https，去掉末尾斜杠和 /web', () {
      expect(HyperStageClient.normalizeBaseUrl('https://stage.example.com/web/'), 'https://stage.example.com');
      expect(HyperStageClient.normalizeBaseUrl('nas.local:9000/emby/'), 'http://nas.local:9000/emby');
    });
  });

  group('和假放映台对接', () {
    late HttpServer server;
    final seen = <HttpRequest>[];
    late HyperStageClient c;

    setUp(() async {
      seen.clear();
      server = await fakeStage(seen);
      c = HyperStageClient(baseUrl: 'http://127.0.0.1:${server.port}', deviceId: 'dev1', deviceName: 'Test');
    });
    tearDown(() => server.close(force: true));

    test('登录拿到令牌和服务器名，之后请求都带上', () async {
      final s = await c.login('kyuu', 'pw');
      expect(s.token, 'tok123');
      expect(s.userId, 'u1');
      expect(s.serverName, '家里的放映台');
      expect(s.isAdmin, isTrue);
      final login = seen.firstWhere((r) => r.uri.path == '/Users/AuthenticateByName');
      final auth = login.headers.value('Authorization')!;
      expect(auth, startsWith('MediaBrowser '));
      expect(auth, contains('DeviceId="dev1"'));
      expect(login.headers.value('User-Agent'), userAgent);

      final home = await c.home();
      expect(home.resume.single.name, '沙丘');
      expect(home.resume.single.positionTicks, 600000000);
      expect(home.latest.length, 1, reason: '空的库不显示');
      expect(seen.last.headers.value('X-Emby-Token'), 'tok123');
    });

    test('密码错时报服务器给的原因', () async {
      expect(() => c.login('kyuu', 'bad'),
          throwsA(isA<ApiError>().having((e) => e.message, 'message', '用户名或密码错误')));
    });

    test('媒体库分页参数', () async {
      await c.login('kyuu', 'pw');
      final page = await c.items(parentId: 'lib1', includeTypes: 'Movie', start: 60, filters: 'IsUnplayed');
      expect(page.total, 1);
      final q = seen.last.uri.queryParameters;
      expect(q['ParentId'], 'lib1');
      expect(q['StartIndex'], '60');
      expect(q['Filters'], 'IsUnplayed');
      expect(q['Recursive'], 'true');
      await c.items(person: (id: 'actor1', name: '林青'));
      expect(seen.last.uri.queryParameters['PersonIds'], 'actor1');
      expect(seen.last.uri.queryParameters.containsKey('Person'), isFalse);
      await c.items(person: (id: '', name: '林青'));
      expect(seen.last.uri.queryParameters['Person'], '林青');
      expect(seen.last.uri.queryParameters.containsKey('PersonIds'), isFalse);
    });

    test('播放地址走 /Videos/{id}/stream 直链，外挂字幕补成完整地址', () async {
      await c.login('kyuu', 'pw');
      final info = await c.playbackInfo('m1');
      expect(info.playSessionId, 'ps1');
      final src = info.sources.single;
      final url = Uri.parse(c.streamUrl('m1', src, info.playSessionId));
      expect(url.path, '/Videos/m1/stream');
      expect(url.queryParameters['Static'], 'true');
      expect(url.queryParameters['MediaSourceId'], 'src1');
      expect(url.queryParameters['api_key'], 'tok123');
      final sub = c.absolute(src.externalSubtitles.single['DeliveryUrl'] as String);
      expect(sub, 'http://127.0.0.1:${server.port}/Videos/m1/src1/Subtitles/2/Stream.srt?api_key=tok123');
    });

    test('需要转码的用户走 TranscodingUrl', () {
      c.token = 'tok123';
      final src = MediaSource({'Id': 's', 'TranscodingUrl': '/Videos/m1/master.m3u8?x=1'});
      expect(c.streamUrl('m1', src, 'ps'), 'http://127.0.0.1:${server.port}/Videos/m1/master.m3u8?x=1&api_key=tok123');
    });
  });

  group('在线片源', () {
    late HttpServer server;
    final seen = <HttpRequest>[];
    late HyperStageClient c;

    setUp(() async {
      seen.clear();
      noDirectSources.clear();
      server = await fakeStage(seen);
      c = HyperStageClient(baseUrl: 'http://127.0.0.1:${server.port}', deviceId: 'dev1', deviceName: 'Test');
      await c.login('kyuu', 'pw');
    });
    tearDown(() => server.close(force: true));

    test('列出片源、读选集，空线路不要', () async {
      final list = await c.onlineSources();
      expect(list.single.id, 'duanjutv');
      final d = await c.onlineDetail('duanjutv', 'x');
      expect(d.lines.length, 1);
      expect(d.lines.single.episodes.map((e) => e.id), ['e1', 'e2']);
    });

    test('有直连地址时先直连，直连失败过的片源改走中转', () async {
      final p = await c.onlinePlay('duanjutv', 'e1');
      expect(p.hls, isTrue);
      expect(pickDirect(p, 'duanjutv'), 'https://cdn.example/e1.m3u8');
      expect(p.relayUrl, startsWith('http://127.0.0.1:${server.port}/HyperStage/Sources/Media/sid1/f.m3u8'));
      noDirectSources.add('duanjutv');
      expect(pickDirect(p, 'duanjutv'), isNull);
    });

    test('服务器不给直连（有同播上限的账号）时只走中转', () async {
      final p = await c.onlinePlay('duanjutv', 'e2');
      expect(p.directUrl, isNull);
      expect(pickDirect(p, 'duanjutv'), isNull);
    });

    test('封面经放映台中转', () {
      final u = Uri.parse(c.onlineImage('duanjutv', 'https://img.example/c.jpg'));
      expect(u.path, '/HyperStage/Sources/duanjutv/Cover');
      expect(u.queryParameters['u'], 'https://img.example/c.jpg');
      expect(u.queryParameters['api_key'], 'tok123');
    });
  });

  test('单集卡片说明', () {
    final e = BaseItem({'Type': 'Episode', 'SeriesName': '漫长的季节', 'ParentIndexNumber': 1, 'IndexNumber': 3});
    expect(e.subtitle, '漫长的季节 · S1E3');
  });
}
