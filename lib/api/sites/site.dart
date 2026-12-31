import 'dart:async';
import 'dart:convert';

import 'package:html/parser.dart' as html;
import 'package:http/http.dart' as http;

import '../client.dart';
import '../online.dart';

part 'duanjutv.dart';
part 'mangadex.dart';
part 'baozimh.dart';
part 'subvod.dart';

/// 只有这里明确支持且服务器已开放的片源才有本地解析器。
final sites = <String, Site>{
  'duanjutv': _DuanjuTv(),
  'subvod': _SubVod(),
  'mangadex': _MangaDex(),
  'baozimh': _Baozi(),
};

abstract class Site {
  Site(this.origin, this.imageHosts, {this.kind = 'comic', String? api}) : api = Uri.parse(api ?? origin);
  final String origin;
  final Uri api;
  final String kind;
  // 以点开头的条目只匹配子域名。
  final List<String> imageHosts;

  bool allowsImage(Uri u) =>
      (u.scheme == 'https' || (u.scheme == 'http' && origin.startsWith('http:'))) &&
      !u.hasPort &&
      u.userInfo.isEmpty &&
      u.host.isNotEmpty &&
      imageHosts.any((h) => h.startsWith('.') ? u.host.endsWith(h) && u.host.length > h.length : u.host == h);

  String? cover(String? value, {String? base}) {
    if (value == null || value.trim().isEmpty) return null;
    final u = Uri.tryParse(value.trim());
    if (u == null) return null;
    final url = Uri.parse(base ?? origin).resolveUri(u);
    return allowsImage(url) ? url.toString() : null;
  }

  Map<String, String> get categories => const {};

  Future<OnlineList> list(SiteClient client, {String? category, String? query, required int page});
  Future<OnlineDetail> detail(SiteClient client, String id);
  Future<List<String>> pages(SiteClient client, String id) => throw UnsupportedError('没有漫画章节');

  OnlineList result(List<OnlineCard> items, bool more, {Map<String, String>? tabs}) => OnlineList(
    items.take(120).toList(),
    more,
    (tabs ?? categories).entries.map((e) => (id: e.key, name: e.value)).toList(),
  );
}

/// 网页、API、图片共用相同的出站限制。单独创建请求，绝不复制放映台的鉴权头。
class SiteClient extends http.BaseClient {
  SiteClient(this.site, {this.images = false, http.Client? transport}) : _transport = transport ?? http.Client();
  final Site site;
  final bool images;
  final http.Client _transport;
  static const _wait = Duration(seconds: 8);

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) async {
    final u = request.url;
    if (images ? !site.allowsImage(u) : u.userInfo.isNotEmpty || u.origin != site.api.origin) {
      throw const FormatException('不支持的片源地址');
    }
    final abort = Completer<void>();
    final req = http.AbortableRequest('GET', u, abortTrigger: abort.future)
      ..followRedirects = false
      ..headers.addAll({'User-Agent': userAgent, 'Referer': '${site.origin}/'});
    final r = await _transport
        .send(req)
        .timeout(
          _wait,
          onTimeout: () {
            abort.complete();
            throw TimeoutException('片源连接超时');
          },
        );
    if (r.statusCode != 200) {
      await r.stream.listen(null).cancel();
      throw http.ClientException('片源返回 ${r.statusCode}');
    }
    final limit = (images ? 12 : 4) << 20;
    var size = 0;
    final bytes = (images ? r.stream.timeout(_wait) : r.stream).map((chunk) {
      size += chunk.length;
      if (size > limit) throw const FormatException('片源响应过大');
      return chunk;
    });
    return http.StreamedResponse(bytes, 200, headers: r.headers, contentLength: r.contentLength);
  }

  Future<String> readPage(String path, [Map<String, dynamic>? params]) async {
    final uri = site.api.resolve(path).replace(queryParameters: params);
    return utf8.decode((await get(uri)).bodyBytes);
  }

  Future<Map<String, dynamic>> json(String path, [Map<String, dynamic>? params]) async =>
      jsonDecode(await readPage(path, params)) as Map<String, dynamic>;

  @override
  void close() => _transport.close();
}

String _text(String? s) => (s ?? '').trim().replaceAll(RegExp(r'\s+'), ' ');
