import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:hyperstage/api/danmu.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  for (final service in [DanmuService.misaka, DanmuService.danmuApi]) {
    test('$service 匹配、Token 路径和弹幕下载', () async {
      final misaka = service == DanmuService.misaka;
      final prefix = misaka ? '/api/v1/token/api/v2' : '/token/api/v2';
      final config = DanmuConfig('https://example.org/token', true, service);
      expect(DanmuConfig('https://example.org$prefix/', true, service).endpoint('match', {}).path, '$prefix/match');
      final api = DanmuApi(
        config,
        MockClient((req) async {
          if (req.method == 'POST') {
            expect(req.url.path, '$prefix/match');
            expect(jsonDecode(utf8.decode(req.bodyBytes))['fileName'], '星空 S02E03');
            return http.Response('{"isMatched":true,"matches":[{"episodeId":7}]}', 200);
          }
          if (req.url.path == '$prefix/taskcomment/job-1') {
            return http.Response('{"status":"completed","episodeId":42}', 200);
          }
          if (misaka && req.url.path == '$prefix/comment/7') {
            expect(req.url.queryParameters['async'], '1');
            return http.Response('{"status":"pending","taskId":"job-1"}', 200);
          }
          expect(req.url.path, misaka ? '$prefix/comment/42' : '$prefix/comment/7');
          if (!misaka) expect(req.url.queryParameters['format'], 'json');
          return http.Response('{"comments":[{"p":"1,1,255,user","m":"OK"}]}', 200);
        }),
      );
      final result = await api.match('星空', 3, 2);
      expect(decodeDanmu(await api.fetch(result!.id)).single.text, 'OK');
    });
  }
  test('保存配置与停用自动匹配', () async {
    SharedPreferences.setMockInitialValues({});
    expect((await DanmuConfig.read()).auto, false);
    await const DanmuConfig('https://example.org', true).save();
    expect((await DanmuConfig.read()).auto, true);
    await const DanmuConfig('', true).save();
    expect((await DanmuConfig.read()).auto, false);
    expect(DanmuConfig.valid('file:///tmp'), false);
  });
  test('兼容根地址、路径前缀及带参数的 API，搜索和下载不携带媒体库凭证', () async {
    const config = DanmuConfig('https://example.org/dm/api/v2/?key=abc', true);
    expect(const DanmuConfig('https://example.org', true).endpoint('comment/9', {}).path, '/api/v2/comment/9');
    final api = DanmuApi(
      config,
      MockClient((req) async {
        expect(req.url.queryParameters['key'], 'abc');
        expect(req.headers.containsKey('Authorization'), false);
        if (req.url.path == '/dm/api/v2/search/episodes') {
          expect(req.url.queryParameters['anime'], '夜 & 昼');
          return http.Response.bytes(
            utf8.encode('{"animes":[{"animeTitle":"夜 & 昼","episodes":[{"episodeId":9,"episodeTitle":"第02话"}]}]}'),
            200,
          );
        }
        expect(req.url.path, '/dm/api/v2/comment/9');
        return http.Response.bytes(
          utf8.encode('{"comments":[{"p":"2.5,1,255,uid","m":"好"},{"p":"NaN","m":"bad"}]}'),
          200,
        );
      }),
    );
    final ep = chooseEpisode(await api.search('夜 & 昼'), '夜 & 昼', 2, 1)!;
    expect(decodeDanmu(await api.fetch(ep.id)), [(ms: 2500, text: '好', color: 0xff0000ff)]);
  });
  test('同名多结果、错季或错集不自动加载', () {
    const a = (title: '星空', episode: 'EP03', id: '1');
    const b = (title: '星空 第二季', episode: '第3集', id: '2');
    expect(chooseEpisode([a, a], '星空', 3, 1), isNull);
    expect(chooseEpisode([a], '星空', 3, 2), isNull);
    expect(chooseEpisode([a], '星空', 2, 1), isNull);
    expect(chooseEpisode([a, b], '星空', 3, 2), b);
    expect(episodeNumber('S02E03'), 3);
  });
}
