import 'dart:async';

import 'package:http/http.dart' as http;

import 'client.dart';
import 'online.dart';
import 'sites/site.dart';

/// 每次登录单独维护可见片源。直连只处理浏览，开播仍由放映台授权。
class OnlineBrowser {
  OnlineBrowser(this.stage, {required this.direct, this.transport});

  final HyperStageClient stage;
  final bool direct;
  final http.Client Function()? transport;
  final _allowed = <String, Site>{};
  final _retryAfter = <String, DateTime>{};
  final _active = <SiteClient>{};
  final _age = Stopwatch();
  Future<List<OnlineSource>>? _loading;
  bool _disposed = false;

  Future<List<OnlineSource>> sources() => _loading ??= _load().whenComplete(() => _loading = null);

  Future<List<OnlineSource>> _load() async {
    _allowed.clear();
    _age.stop();
    final list = await stage.onlineSources();
    if (direct && !_disposed) {
      for (final source in list) {
        final site = sites[source.id];
        if (site != null && site.kind == source.kind && source.raw['Adult'] == false) {
          _allowed[source.id] = site;
        }
      }
      _age
        ..reset()
        ..start();
    }
    return list;
  }

  bool get _fresh => _age.isRunning && _age.elapsed < const Duration(minutes: 1);

  bool get needsRefresh => direct && !_fresh && !_disposed;

  Site? imageSite(String source, String url) {
    final site = _allowed[source];
    final u = Uri.tryParse(url);
    return _fresh && u != null && site != null && site.allowsImage(u) ? site : null;
  }

  Future<T> _browse<T>(String source, Future<T> Function(Site, SiteClient) fetch, Future<T> Function() relay) async {
    if (!direct || !sites.containsKey(source)) return relay();
    // 清单过期时先重新确认权限。鉴权失败不能按站点故障处理。
    if (needsRefresh) await sources();
    if (_disposed) throw StateError('已退出片源浏览');
    final site = _allowed[source];
    if (site == null || (_retryAfter[source]?.isAfter(DateTime.now()) ?? false)) return relay();
    final client = SiteClient(site, transport: transport?.call());
    _active.add(client);
    try {
      return await fetch(site, client).timeout(const Duration(seconds: 15));
    } catch (_) {
      if (_disposed) rethrow;
      _retryAfter[source] = DateTime.now().add(const Duration(minutes: 1));
    } finally {
      _active.remove(client);
      client.close();
    }
    return relay();
  }

  Future<OnlineList> list(String source, {String? category, String? query, int page = 1}) {
    final word = query == null ? null : String.fromCharCodes(query.trim().runes.take(60));
    if (word == '') throw ApiError('输入剧名再搜');
    if (page < 1) page = 1;
    return _browse(
      source,
      (site, client) async {
        final result = await site.list(client, category: category, query: word, page: page);
        if (word == null && page == 1 && result.items.isEmpty) throw const FormatException('片源列表为空');
        return result;
      },
      () {
        if (word != null) return stage.onlineSearch(source, word, page);
        if (category != null) return stage.onlineCategory(source, category, page);
        return stage.onlineHome(source);
      },
    );
  }

  Future<OnlineDetail> detail(String source, String id) => _browse(source, (site, client) async {
    final d = await site.detail(client, id);
    if (d.title.isEmpty || d.lines.isEmpty || d.lines.any((l) => l.episodes.isEmpty)) {
      throw const FormatException('片源详情不完整');
    }
    return d;
  }, () => stage.onlineDetail(source, id));

  Future<List<String>> pages(String source, String id) => _browse(source, (site, client) async {
    final images = await site.pages(client, id);
    if (images.isEmpty || images.any((s) => !site.allowsImage(Uri.parse(s)))) {
      throw const FormatException('图片列表不完整');
    }
    return images.take(600).toList();
  }, () => stage.onlinePages(source, id));

  void dispose() {
    _disposed = true;
    _allowed.clear();
    for (final client in _active) {
      client.close();
    }
  }
}
