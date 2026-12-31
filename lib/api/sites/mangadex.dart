part of 'site.dart';

class _MangaDex extends Site {
  _MangaDex()
    : super('https://mangadex.org', ['uploads.mangadex.org', '.mangadex.network'], api: 'https://api.mangadex.org');

  static final _uuid = RegExp(r'^[0-9a-f]{8}-(?:[0-9a-f]{4}-){3}[0-9a-f]{12}$', caseSensitive: false);
  static const _languages = ['zh', 'zh-hk'];
  @override
  final categories = const {'followedCount': '热门', 'latestUploadedChapter': '最近更新', 'rating': '高分', 'createdAt': '新收录'};

  String _local(Map? main, [List? alternatives]) {
    for (final lang in [..._languages, 'en', 'ja-ro']) {
      for (final entry in [main, ...?alternatives].whereType<Map>()) {
        final s = _text(entry[lang] as String?);
        if (s.isNotEmpty) return s;
      }
    }
    return _text(main?.values.whereType<String>().firstOrNull);
  }

  String? _relation(Map item, String type, String field) {
    final links = (item['relationships'] as List? ?? const []).whereType<Map>();
    return links.where((r) => r['type'] == type).firstOrNull?['attributes']?[field] as String?;
  }

  OnlineCard? _card(Map data) {
    final a = data['attributes'] as Map?;
    final id = data['id'] as String? ?? '';
    if (a == null || a['contentRating'] != 'safe' || !_uuid.hasMatch(id)) return null;
    final title = _local(a['title'], a['altTitles']);
    if (title.isEmpty) return null;
    final file = _relation(data, 'cover_art', 'fileName');
    final last = a['lastChapter'] as String? ?? '';
    return OnlineCard({
      'id': id,
      'title': title,
      'cover': file == null ? null : cover('https://uploads.mangadex.org/covers/$id/$file.512.jpg'),
      'remarks': a['status'] == 'completed' ? (last.isEmpty ? '完结' : '完结 · 共 $last 话') : '连载中',
    });
  }

  @override
  Future<OnlineList> list(SiteClient client, {String? category, String? query, required int page}) async {
    const limit = 30;
    final offset = (page - 1) * limit;
    if (offset + limit > 10000) return result([], false);
    final order = query != null
        ? 'relevance'
        : categories.containsKey(category)
        ? category
        : categories.keys.first;
    final data = await client.json('/manga', {
      'limit': '$limit',
      'offset': '$offset',
      'contentRating[]': 'safe',
      'includes[]': 'cover_art',
      'availableTranslatedLanguage[]': _languages,
      'order[$order]': 'desc',
      'title': ?query,
    });
    final items = (data['data'] as List).whereType<Map>().map(_card).whereType<OnlineCard>().toList();
    return result(items, offset + limit < (data['total'] as int));
  }

  @override
  Future<OnlineDetail> detail(SiteClient client, String id) async {
    if (!_uuid.hasMatch(id)) throw const FormatException('漫画编号不正确');
    final data = (await client.json('/manga/$id', {'includes[]': 'cover_art'}))['data'] as Map;
    final card = _card(data);
    if (card == null || card.id != id) throw const FormatException('没有这部全年龄漫画');
    final episodes = <OnlineEpisode>[];
    final seen = <String>{};
    for (var offset = 0; offset < 2000; offset += 500) {
      final feed = await client.json('/manga/$id/feed', {
        'limit': '500',
        'offset': '$offset',
        'translatedLanguage[]': _languages,
        'contentRating[]': 'safe',
        'includes[]': 'scanlation_group',
        'order[volume]': 'asc',
        'order[chapter]': 'asc',
      });
      for (final ch in (feed['data'] as List).whereType<Map>()) {
        final attrs = ch['attributes'] as Map;
        final chapter = ch['id'] as String? ?? '';
        if (!_uuid.hasMatch(chapter) || (attrs['pages'] ?? 0) <= 0 || attrs['externalUrl'] != null) continue;
        final no = attrs['chapter'] as String? ?? '';
        if (!seen.add(no.isEmpty ? chapter : no)) continue;
        final title = _text(attrs['title']);
        final group = _text(_relation(ch, 'scanlation_group', 'name'));
        var name = no.isEmpty ? '单话' : '第$no话';
        if (title.isNotEmpty) name += ' $title';
        if (group.isNotEmpty) name += '（$group）';
        episodes.add(OnlineEpisode(chapter, name));
      }
      if (offset + 500 >= (feed['total'] as int)) break;
    }
    return OnlineDetail(
      title: card.title,
      cover: card.cover,
      remarks: card.remarks,
      desc: _local(data['attributes']['description']),
      lines: [(name: '中文', episodes: episodes)],
    );
  }

  @override
  Future<List<String>> pages(SiteClient client, String id) async {
    if (!_uuid.hasMatch(id)) throw const FormatException('章节编号不正确');
    final data = await client.json('/at-home/server/$id');
    final base = data['baseUrl'] as String;
    final chapter = data['chapter'] as Map;
    final hash = chapter['hash'] as String;
    return [for (final file in (chapter['dataSaver'] as List).whereType<String>()) '$base/data-saver/$hash/$file'];
  }
}
