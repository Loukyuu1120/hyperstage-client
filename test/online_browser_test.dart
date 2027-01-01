import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:hyperstage/api/client.dart';
import 'package:hyperstage/api/models.dart';
import 'package:hyperstage/api/online_browser.dart';
import 'package:hyperstage/api/sites/site.dart';
import 'package:hyperstage/state/online.dart';
import 'package:hyperstage/state/session.dart';
import 'package:hyperstage/ui/me_page.dart';
import 'package:hyperstage/ui/online_page.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _Stage extends HyperStageClient {
  _Stage() : super(baseUrl: 'https://stage.example', deviceId: 'device', deviceName: 'test', token: 'secret');
  final calls = <String>[];
  final visible = {'duanjutv', 'mangadex', 'baozimh', 'subvod'};
  bool denied = false;

  @override
  Future<Map<String, dynamic>> getJson(String path, [Map<String, dynamic>? query]) async {
    calls.add(path);
    if (denied) throw ApiError('请登录', status: 401);
    if (path == '/HyperStage/Sources') {
      return {
        'Items': [
          for (final id in visible) {'Id': id, 'Kind': sites[id]!.kind, 'Adult': false},
        ],
      };
    }
    return {
      'items': [
        {'id': 'relay', 'title': '服务器'},
      ],
      'images': ['https://relay.example/image.jpg'],
      'title': '服务器',
    };
  }
}

const _manga = '11111111-2222-3333-4444-555555555555';
const _chapter = '11111111-2222-3333-4444-555555555556';

void main() {
  late _Stage stage;
  late OnlineBrowser browser;
  late http.Response Function(Uri) respond;
  late List<http.Request> seen;

  setUp(() {
    stage = _Stage();
    seen = [];
    respond = (_) => http.Response('error', 403);
    browser = OnlineBrowser(
      stage,
      direct: true,
      transport: () => MockClient((req) async {
        seen.add(req);
        return respond(req.url);
      }),
    );
  });
  tearDown(() => browser.dispose());

  test('未开启、未授权、未知片源均不直连，撤权后不再直连图片', () async {
    const cover = 'http://duanjutv.org/a.jpg';
    final off = OnlineBrowser(stage, direct: false);
    await off.sources();
    expect((await off.list('duanjutv')).items.single.id, 'relay');
    expect(off.imageSite('duanjutv', cover), isNull);
    await browser.sources();
    expect(browser.imageSite('duanjutv', cover), isNotNull);
    stage.visible.remove('duanjutv');
    await browser.sources();
    expect(browser.imageSite('duanjutv', cover), isNull);
    await browser.list('duanjutv');
    await browser.list('other');
    expect(seen, isEmpty);
    expect(stage.calls.last, endsWith('/other/Browse/home'));
  });

  test('片源清单鉴权失败时既不访问站点也不重试浏览', () async {
    stage.denied = true;
    await expectLater(browser.detail('duanjutv', '9'), throwsA(isA<ApiError>()));
    expect(stage.calls, ['/HyperStage/Sources']);
    expect(seen, isEmpty);
  });

  test('短剧 TV 首页、筛选、搜索和多线路选集都走本机，保留服务端集号', () async {
    respond = (u) => http.Response(
      u.path.endsWith('/9.html') && u.path.contains('/k/')
          ? '''<h1>试播</h1><div class="fed-drop-btns"><a href="/f/9-2-1.html">备用</a></div>
           <div class="fed-play-item"><a href="/f/9-2-1.html">第一集</a><a href="/f/7-1-2.html">其他剧</a>
           <a href="/f/9-1-1.html">首集</a><a href="/f/9-1-1.html">首集</a></div>'''
          : '''<li class="fed-list-item"><a class="fed-list-pics" href="/k/9.html" data-original="/9.jpg"></a>
           <a class="fed-list-title">甲 &amp; 乙</a></li><a href="/page/3.html">末页</a>''',
      200,
      headers: {'content-type': 'text/plain; charset=utf-8'},
    );
    final l = await browser.list('duanjutv');
    expect(l.categories.length, 5);
    expect(l.items.single.title, '甲 & 乙');
    expect(l.items.single.cover, 'http://duanjutv.org/9.jpg');
    expect(l.more, isTrue);
    expect((await browser.list('duanjutv', category: '2025', page: 3)).more, isFalse);
    expect(seen.last.url.path, '/index.php/f/id/32/year/2025/page/3.html');
    await browser.list('duanjutv', query: ' 甲/乙 ? ');
    expect(seen.last.url.pathSegments.last, '甲/乙 ?.html');
    final d = await browser.detail('duanjutv', '9');
    expect(d.lines.map((line) => line.name), ['线路1', '备用']);
    expect(d.lines.first.episodes.single.id, '9-1-1');
    expect(stage.calls, ['/HyperStage/Sources']);
    expect(seen.length, 4);
    for (final req in seen) {
      expect(req.headers['Authorization'], isNull);
      expect(req.headers['X-Emby-Token'], isNull);
      expect(req.url.toString(), isNot(contains('secret')));
      expect(req.followRedirects, isFalse);
    }
  });

  test('SUB 影视读取分类、选集并在页面无法解析时改走服务器', () async {
    const page = '''<a href="/type/tv">短剧</a>
        <div class="module-video-list"><a class="module-poster-item" title="测试" href="/detail/show.html">
        <img data-xsg-c="https://img.cdnimg983690.com/1.jpg"></a></div>''';
    respond = (u) => http.Response(
      u.path == '/'
          ? '<script id="xsg-base64-v2">"${base64.encode(utf8.encode(page))}"</script>'
          : '<h1>测试</h1><a href="/watch/show/1/2">第2集</a><a href="/watch/show/1/1">播放</a>',
      200,
      headers: {'content-type': 'text/plain; charset=utf-8'},
    );
    final l = await browser.list('subvod');
    expect(l.items.single.id, 'show');
    expect(l.categories.last.id, 'tv');
    final d = await browser.detail('subvod', 'show');
    expect(d.lines.single.episodes.first.id, 'show/1/1');
    respond = (_) => http.Response('<script></script>', 200);
    expect((await browser.list('subvod', query: '测试')).items.single.id, 'relay');
    expect(stage.calls.last, endsWith('/subvod/Browse/search'));
  });

  test('MangaDex 中文、全年龄过滤，保留汉化组，去掉外链和重复章节', () async {
    final item = {
      'id': _manga,
      'attributes': {
        'contentRating': 'safe',
        'title': {'en': 'Book'},
        'altTitles': [
          {'zh': '书'},
        ],
      },
      'relationships': [
        {
          'type': 'cover_art',
          'attributes': {'fileName': 'x.jpg'},
        },
      ],
    };
    final ch = {
      'id': _chapter,
      'attributes': {'chapter': '1', 'pages': 3},
      'relationships': [
        {
          'type': 'scanlation_group',
          'attributes': {'name': '测试组'},
        },
      ],
    };
    respond = (u) => http.Response(
      jsonEncode(switch (u.path) {
        '/manga' => {
          'data': [
            item,
            {
              'id': _chapter,
              'attributes': {
                'contentRating': 'suggestive',
                'title': {'zh': '过滤'},
              },
            },
          ],
          'total': 70,
        },
        '/manga/$_manga' => {'data': item},
        '/manga/$_manga/feed' => {
          'data': [
            ch,
            ch,
            {
              'id': _manga,
              'attributes': {'chapter': '2', 'pages': 3, 'externalUrl': 'https://example.org'},
            },
          ],
          'total': 3,
        },
        _ => {
          'baseUrl': 'https://node.mangadex.network',
          'chapter': {
            'hash': 'h',
            'dataSaver': ['1.jpg'],
          },
        },
      }),
      200,
      headers: {'content-type': 'text/plain; charset=utf-8'},
    );
    final l = await browser.list('mangadex', query: '中文 & EN', page: 2);
    expect(l.items.single.title, '书');
    expect(l.more, isTrue);
    final u = seen.single.url;
    expect(u.queryParametersAll['availableTranslatedLanguage[]'], ['zh', 'zh-hk']);
    expect(u.queryParameters['offset'], '30');
    expect(u.queryParameters['title'], '中文 & EN');
    expect(u.queryParameters['contentRating[]'], 'safe');
    final d = await browser.detail('mangadex', _manga);
    expect(d.lines.single.episodes.single.name, '第1话（测试组）');
    expect(await browser.pages('mangadex', _chapter), ['https://node.mangadex.network/data-saver/h/1.jpg']);
    expect(stage.calls, ['/HyperStage/Sources']);
  });

  test('包子漫画按卷、话排序，合并分页并按图片路径去重', () async {
    respond = (u) => http.Response(
      switch (u.path) {
        '/api/bzmhq/amp_comic_list' => '{"items":[{"comic_id":"abc","name":"书","topic_img":"a.jpg"}]}',
        '/search' => '<a class="comics-card__poster" title="书" href="/comic/abc"></a>',
        '/comic/abc' =>
          '''<h1 class="comics-detail__title">书</h1>
      <a href="/s?section_slot=0&amp;chapter_slot=2">第三话</a><a href="/s?section_slot=0&amp;chapter_slot=1">第二话</a>''',
        '/comic/chapter/abc/0_1.html' =>
          '<amp-img id="chapter-img-1" src="https://s.bzcdn.net/1.jpg"></amp-img><a href="/0_1_2.html"></a>',
        _ => '<amp-img id="chapter-img-1" src="https://t.bzcdn.net/1.jpg"></amp-img><amp-img id="chapter-img-2" data-src="https://t.bzcdn.net/2.jpg"></amp-img>',
      },
      200,
      headers: {'content-type': 'text/plain; charset=utf-8'},
    );
    expect((await browser.list('baozimh')).items.single.cover, 'https://static-tw.baozimh.com/cover/a.jpg');
    expect((await browser.list('baozimh', query: '书')).items.single.id, 'abc');
    expect((await browser.detail('baozimh', 'abc')).lines.single.episodes.first.id, 'abc|0_1');
    expect(await browser.pages('baozimh', 'abc|0_1'), ['https://s.bzcdn.net/1.jpg', 'https://t.bzcdn.net/2.jpg']);
    expect(stage.calls, ['/HyperStage/Sources']);
  });

  test('拒绝访问后同一片源短暂回退，其他片源仍独立尝试', () async {
    await browser.list('baozimh');
    await browser.list('baozimh', category: 'all|cn', page: 2);
    expect(stage.calls.last, endsWith('/baozimh/Browse/category'));
    expect(seen.length, 1);
    await browser.detail('duanjutv', '9');
    expect(seen.length, 2);
    expect(stage.calls.last, endsWith('/duanjutv/Browse/detail'));
  });

  test('图片仅访问片源自己的域名，不跟随跳转，也不转发鉴权头', () async {
    await browser.sources();
    for (final url in [
      'http://uploads.mangadex.org/i',
      'https://user@uploads.mangadex.org/i',
      'https://uploads.mangadex.org.evil.example/i',
      'https://127.0.0.1/i',
      'https://n.mangadex.network:9999/i',
    ]) {
      expect(browser.imageSite('mangadex', url), isNull);
    }
    final url = Uri.parse('https://uploads.mangadex.org/i');
    final site = browser.imageSite('mangadex', url.toString())!;
    final client = SiteClient(
      site,
      images: true,
      transport: MockClient((req) async {
        seen.add(req);
        return http.Response('', 302, headers: {'location': 'http://localhost'});
      }),
    );
    addTearDown(client.close);
    await expectLater(client.get(url, headers: stage.mediaHeaders), throwsA(isA<http.ClientException>()));
    expect(seen.single.followRedirects, isFalse);
    expect(seen.single.headers['X-Emby-Token'], isNull);
    expect(seen.single.headers['referer'], 'https://mangadex.org/');
  });

  testWidgets('切换我的页面里的直连开关后，已打开的在线页立即重载', (tester) async {
    tester.view.physicalSize = const Size(800, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    final session = ServerSession(
      baseUrl: stage.baseUrl,
      serverId: 's',
      serverName: 'Stage',
      userId: 'a',
      userName: 'a',
      token: 'secret',
      isAdmin: false,
    );
    stage.visible.retainAll({'duanjutv'});
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          sessionProvider.overrideWith(() => SessionNotifier(session)),
          preferencesProvider.overrideWithValue(prefs),
          nsfwProvider.overrideWith((ref) async => false),
          clientProvider.overrideWithValue(stage),
          onlineBrowserProvider.overrideWith((ref) {
            final b = OnlineBrowser(
              stage,
              direct: ref.watch(directBrowsingProvider),
              transport: () => MockClient((req) async {
                seen.add(req);
                return http.Response(
                  '<li class="fed-list-item"><a class="fed-list-pics" href="/k/1.html"></a>'
                  '<a class="fed-list-title">Direct</a></li>',
                  200,
                );
              }),
            );
            ref.onDispose(b.dispose);
            return b;
          }),
        ],
        child: const MaterialApp(
          home: Row(
            children: [
              Expanded(child: MePage()),
              Expanded(child: OnlinePage()),
            ],
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Direct'), findsWidgets);
    expect(seen.length, 1);
    await tester.tap(find.text('在线片源优先直连'));
    await tester.pumpAndSettle();
    expect(find.text('服务器'), findsWidgets);
    expect(find.text('Direct'), findsNothing);
    expect(seen.length, 1);
    await tester.tap(find.text('在线片源优先直连'));
    await tester.pumpAndSettle();
    expect(find.text('Direct'), findsWidgets);
    expect(seen.length, 2);
  });

  test('开关默认开启，在本机按服务器和账号记忆', () async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    ProviderContainer account(String server, String user) {
      final s = ServerSession(
        baseUrl: 'https://stage.example',
        serverId: server,
        serverName: 'Stage',
        userId: user,
        userName: user,
        token: 'secret',
        isAdmin: false,
      );
      final c = ProviderContainer(
        overrides: [
          sessionProvider.overrideWith(() => SessionNotifier(s)),
          preferencesProvider.overrideWithValue(prefs),
          deviceIdProvider.overrideWithValue('device'),
        ],
      );
      addTearDown(c.dispose);
      return c;
    }

    final c = account('s', 'a');
    expect(c.read(onlineBrowserProvider).direct, isTrue);
    await c.read(directBrowsingProvider.notifier).setEnabled(false);
    expect(c.read(onlineBrowserProvider).direct, isFalse);
    expect(account('s', 'a').read(directBrowsingProvider), isFalse);
    expect(account('s', 'b').read(directBrowsingProvider), isTrue);
    expect(account('t', 'a').read(directBrowsingProvider), isTrue);
  });
}
