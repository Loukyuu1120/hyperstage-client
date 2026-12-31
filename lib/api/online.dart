import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

import 'client.dart';

/// 放映台的在线片源（短剧、视频、漫画），由片源插件去各网站取。
class OnlineSource {
  OnlineSource(this.raw);
  final Map<String, dynamic> raw;

  String get id => raw['Id'] as String? ?? '';
  String get name => raw['Name'] as String? ?? '';
  String get kind => raw['Kind'] as String? ?? '';
  bool get adult => raw['Adult'] == true;
  String get description => raw['Description'] as String? ?? '';
  bool get isComic => kind == 'comic';
  bool get isVideo => kind == 'video';
}

class OnlineCard {
  OnlineCard(this.raw);
  final Map<String, dynamic> raw;
  String get id => raw['id']?.toString() ?? '';
  String get title => raw['title'] as String? ?? '';
  String? get cover => (raw['cover'] as String?)?.isEmpty ?? true ? null : raw['cover'] as String;
  String get remarks => raw['remarks'] as String? ?? '';
}

class OnlineList {
  OnlineList(this.items, this.more, this.categories);
  final List<OnlineCard> items;
  final bool more;
  final List<({String id, String name})> categories;

  factory OnlineList.fromJson(Map<String, dynamic> j) => OnlineList(
        ((j['items'] as List?) ?? const []).whereType<Map>().map((m) => OnlineCard(m.cast())).toList(),
        j['more'] == true,
        ((j['categories'] as List?) ?? const [])
            .whereType<Map>()
            .map((c) => (id: c['id']?.toString() ?? '', name: c['name'] as String? ?? ''))
            .toList(),
      );
}

class OnlineEpisode {
  OnlineEpisode(this.id, this.name);
  final String id;
  final String name;
}

class OnlineDetail {
  OnlineDetail({required this.title, this.cover, required this.remarks, required this.desc, required this.lines});
  final String title;
  final String? cover;
  final String remarks;
  final String desc;
  final List<({String name, List<OnlineEpisode> episodes})> lines;

  factory OnlineDetail.fromJson(Map<String, dynamic> j) => OnlineDetail(
        title: j['title'] as String? ?? '',
        cover: (j['cover'] as String?)?.isEmpty ?? true ? null : j['cover'] as String,
        remarks: j['remarks'] as String? ?? '',
        desc: j['desc'] as String? ?? '',
        lines: ((j['lines'] as List?) ?? const [])
            .whereType<Map>()
            .map((l) => (
                  name: l['name'] as String? ?? '',
                  episodes: ((l['episodes'] as List?) ?? const [])
                      .whereType<Map>()
                      .map((e) => OnlineEpisode(e['id']?.toString() ?? '', e['name'] as String? ?? ''))
                      .toList(),
                ))
            .where((l) => l.episodes.isNotEmpty)
            .toList(),
      );
}

/// 开播时放映台给的地址：`Url` 经放映台中转，`Direct` 是视频网站的原地址（能直连时才有）。
class OnlinePlay {
  OnlinePlay({required this.relayUrl, this.directUrl, required this.hls});
  final String relayUrl;
  final String? directUrl;
  final bool hls;
}

extension OnlineApi on HyperStageClient {
  Future<List<OnlineSource>> onlineSources() async {
    final data = await getJson('/HyperStage/Sources');
    return ((data['Items'] as List?) ?? const []).whereType<Map>().map((m) => OnlineSource(m.cast())).toList();
  }

  Future<Map<String, dynamic>> _browse(String source, String op, {String? id, String? q, int page = 1}) =>
      getJson('/HyperStage/Sources/${Uri.encodeComponent(source)}/Browse/$op', {
        'id': ?id,
        'q': ?q,
        'page': page,
      });

  Future<OnlineList> onlineHome(String source) async => OnlineList.fromJson(await _browse(source, 'home'));

  Future<OnlineList> onlineCategory(String source, String categoryId, int page) async =>
      OnlineList.fromJson(await _browse(source, 'category', id: categoryId, page: page));

  Future<OnlineList> onlineSearch(String source, String q, int page) async =>
      OnlineList.fromJson(await _browse(source, 'search', q: q, page: page));

  Future<OnlineDetail> onlineDetail(String source, String id) async =>
      OnlineDetail.fromJson(await _browse(source, 'detail', id: id));

  Future<List<String>> onlinePages(String source, String id) async =>
      (((await _browse(source, 'pages', id: id))['images'] as List?) ?? const []).whereType<String>().toList();

  Future<OnlinePlay> onlinePlay(String source, String episodeId) async {
    final data = await postJson('/HyperStage/Sources/${Uri.encodeComponent(source)}/Play', query: {'id': episodeId});
    final direct = data['Direct'] as String?;
    return OnlinePlay(
      relayUrl: absolute(data['Url'] as String),
      directUrl: (direct != null && direct.isNotEmpty) ? direct : null,
      hls: data['Hls'] == true,
    );
  }

  /// 关掉播放器时释放同播名额。
  Future<void> onlineStop() async {
    try {
      await postJson('/HyperStage/Sources/Stop');
    } catch (_) {}
  }

  /// 封面和漫画图片的放映台中转地址。
  String onlineImage(String source, String url) =>
      Uri.parse('$baseUrl/HyperStage/Sources/${Uri.encodeComponent(source)}/Cover').replace(queryParameters: {
        'u': url,
        'api_key': ?token,
      }).toString();
}

/// 这台手机上直连不了的片源，打开 App 期间不再试直连（和网页端一样，重启后重新试）。
final Set<String> noDirectSources = {};

/// 只认 https；http 的直连地址也放行，手机上没有网页那种混合内容限制。
String? pickDirect(OnlinePlay p, String source) {
  final u = p.directUrl;
  if (u == null || noDirectSources.contains(source)) return null;
  return (u.startsWith('https://') || u.startsWith('http://')) ? u : null;
}

/// 看到哪一集：存在手机上，按服务器和账号分开。
class OnlineHistory {
  OnlineHistory(this.src, this.id, this.title, this.cover, this.ep, this.epName, this.posMs);
  final String src, id, title;
  final String? cover;
  final String ep, epName;
  final int posMs;

  Map<String, dynamic> toJson() =>
      {'src': src, 'id': id, 'title': title, 'cover': cover, 'ep': ep, 'name': epName, 'pos': posMs};

  static OnlineHistory? fromJson(Map j) {
    if (j['src'] == null || j['id'] == null || j['ep'] == null) return null;
    return OnlineHistory(j['src'] as String, j['id'] as String, j['title'] as String? ?? '', j['cover'] as String?,
        j['ep'] as String, j['name'] as String? ?? '', (j['pos'] as num?)?.toInt() ?? 0);
  }

  static String _key(String serverId, String userId) => 'online.history.$serverId.$userId';

  static Future<List<OnlineHistory>> load(String serverId, String userId) async {
    final prefs = await SharedPreferences.getInstance();
    try {
      final list = jsonDecode(prefs.getString(_key(serverId, userId)) ?? '[]') as List;
      return list.whereType<Map>().map(fromJson).whereType<OnlineHistory>().toList();
    } catch (_) {
      return [];
    }
  }

  static Future<void> remember(String serverId, String userId, OnlineHistory h) async {
    final rest = (await load(serverId, userId)).where((x) => x.src != h.src || x.id != h.id);
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_key(serverId, userId), jsonEncode([h, ...rest].take(60).map((e) => e.toJson()).toList()));
  }
}
