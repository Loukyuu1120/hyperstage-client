part of 'site.dart';

class _Baozi extends Site {
  _Baozi() : super('https://cn.baozimh.com', ['.baozimh.com', '.bzcdn.net', '.baozicdn.com']);

  static final _slug = RegExp(r'^[a-zA-Z0-9_-]{1,200}$');
  @override
  final categories = const {
    'all|all': '全部',
    'all|cn': '国漫',
    'all|jp': '日漫',
    'all|kr': '韩漫',
    'rexie|all': '热血',
    'xuanhuan|all': '玄幻',
    'gaoxiao|all': '搞笑',
    'kehuan|all': '科幻',
    'xuanyi|all': '悬疑',
  };

  @override
  Future<OnlineList> list(SiteClient client, {String? category, String? query, required int page}) async {
    final items = <OnlineCard>[];
    if (query != null) {
      if (page > 1) return result([], false);
      final doc = html.parse(await client.readPage('/search', {'q': query}));
      final seen = <String>{};
      for (final a in doc.querySelectorAll('a.comics-card__poster[href^="/comic/"]')) {
        final id = a.attributes['href']!.substring('/comic/'.length);
        if (!_slug.hasMatch(id) || !seen.add(id)) continue;
        items.add(
          OnlineCard({
            'id': id,
            'title': _text(a.attributes['title']),
            'cover': cover(a.querySelector('amp-img')?.attributes['src']),
          }),
        );
      }
      if (items.isEmpty && doc.querySelector('amp-img, .comics-card') == null) {
        throw const FormatException('搜索页格式已变');
      }
      return result(items, false);
    }
    final parts = (categories.containsKey(category) ? category! : categories.keys.first).split('|');
    final data = await client.json('/api/bzmhq/amp_comic_list', {
      'type': parts.first,
      'region': parts.last,
      'state': 'all',
      'filter': '*',
      'page': '$page',
      'limit': '36',
      'language': 'cn',
    });
    for (final item in (data['items'] as List).whereType<Map>()) {
      final id = item['comic_id'] as String? ?? '';
      if (!_slug.hasMatch(id)) continue;
      items.add(
        OnlineCard({
          'id': id,
          'title': _text(item['name']),
          'remarks': _text(item['author']),
          'cover': cover(item['topic_img'], base: 'https://static-tw.baozimh.com/cover/'),
        }),
      );
    }
    return result(items, items.length >= 36);
  }

  @override
  Future<OnlineDetail> detail(SiteClient client, String id) async {
    if (!_slug.hasMatch(id)) throw const FormatException('漫画编号不正确');
    final doc = html.parse(await client.readPage('/comic/$id'));
    final slots = <(int, int), OnlineEpisode>{};
    for (final a in doc.querySelectorAll('a[href*="chapter_slot="]')) {
      final q = Uri.tryParse(a.attributes['href']!)?.queryParameters;
      final section = int.tryParse(q?['section_slot'] ?? '');
      final chapter = int.tryParse(q?['chapter_slot'] ?? '');
      if (section == null || chapter == null || section < 0 || chapter < 0) continue;
      final name = _text(a.text);
      slots[(section, chapter)] ??= OnlineEpisode('$id|${section}_$chapter', name.isEmpty ? '第${chapter + 1}话' : name);
    }
    final keys = slots.keys.toList()..sort((a, b) => a.$1 == b.$1 ? a.$2.compareTo(b.$2) : a.$1.compareTo(b.$1));
    return OnlineDetail(
      title: _text(doc.querySelector('.comics-detail__title')?.text),
      cover: cover(doc.querySelector('meta[property="og:image"]')?.attributes['content']),
      remarks: _text(doc.querySelector('.comics-detail__author')?.text),
      desc: _text(doc.querySelector('.comics-detail__desc')?.text),
      lines: [(name: '默认', episodes: keys.map((k) => slots[k]!).toList())],
    );
  }

  @override
  Future<List<String>> pages(SiteClient client, String id) async {
    final parts = id.split('|');
    if (parts.length != 2 || !_slug.hasMatch(parts.first) || !RegExp(r'^\d+_\d+$').hasMatch(parts.last)) {
      throw const FormatException('章节编号不正确');
    }
    final path = '/comic/chapter/${parts.first}/${parts.last}';
    final images = <String, String>{};
    for (var n = 1; n <= 12; n++) {
      final suffix = n == 1 ? '' : '_$n';
      final body = await client.readPage('$path$suffix.html');
      final doc = html.parse(body);
      final count = images.length;
      for (final img in doc.querySelectorAll('amp-img[id^="chapter-img-"]')) {
        final url = cover(img.attributes['data-src'] ?? img.attributes['src']);
        if (url != null) images[Uri.parse(url).path] ??= url;
      }
      if (images.length == count) throw const FormatException('没有找到本页图片');
      if (!body.contains('/${parts.last}_${n + 1}.html')) break;
    }
    return images.values.toList();
  }
}
