part of 'site.dart';

class _SubVod extends Site {
  _SubVod()
    : super('https://www.sub807.com', [
        'www.sub807.com',
        '.983690.com',
        '.cdnimg983690.com',
        '.assetflownode.com',
      ], kind: 'shortdrama');

  String _unpack(String body) {
    if (body.contains('__xsg_hv_gate')) throw const FormatException('站点要求验证');
    final start = body.indexOf('xsg-base64-v2');
    if (start < 0) return body;
    final block = RegExp(r'''["']([A-Za-z0-9+/=]{100,})["']''').firstMatch(body.substring(start));
    if (block == null) throw const FormatException('站点页面格式已变');
    return utf8.decode(base64.decode(block[1]!));
  }

  String _segment(String id) {
    final value = Uri.decodeComponent(id);
    if (value.isEmpty || value == '.' || value == '..' || value.contains(RegExp(r'[/\\?#]'))) {
      throw const FormatException('片源编号不正确');
    }
    return Uri.encodeComponent(value);
  }

  @override
  Future<OnlineList> list(SiteClient client, {String? category, String? query, required int page}) async {
    final path = query != null
        ? '/search'
        : (category == null || category.isEmpty)
        ? '/'
        : '/type/${_segment(category)}';
    final body = await client.readPage(path, {'q': ?query, if (page > 1) 'page': '$page'});
    final doc = html.parse(_unpack(body));
    if (doc.querySelector('a[href]') == null) throw const FormatException('片源页面格式已变');
    final tabs = {'': '首页'};
    for (final a in doc.querySelectorAll('a[href*="type/"]')) {
      final id = RegExp(r'type/([^/?#]+)').firstMatch(a.attributes['href']!)?[1];
      final name = _text(a.text);
      if (id != null && name.isNotEmpty && name.runes.length <= 10) tabs.putIfAbsent(id, () => name);
    }
    final first = query == null ? doc.querySelector('.module-video-list') : null;
    const selector = 'a.module-poster-item[href*="/detail/"]';
    final region = first != null && first.querySelector(selector) != null ? first : doc.documentElement!;
    final cards = <String, OnlineCard>{};
    for (final a in region.querySelectorAll(selector)) {
      final id = RegExp(r'/detail/([^/?#]+)')
          .firstMatch(a.attributes['href']!)?[1]
          ?.replaceFirst(RegExp(r'\.html$'), '');
      final img = a.querySelector('img');
      final title = [
        a.querySelector('.module-poster-item-title')?.text,
        a.querySelector('h3')?.text,
        a.attributes['title'],
        img?.attributes['alt'],
      ].map(_text).where((s) => s.isNotEmpty).firstOrNull;
      if (id == null || title == null) continue;
      final pic = [
        'data-xsg-c',
        'data-original',
        'data-src',
        'src',
      ].map((k) => img?.attributes[k]).whereType<String>().where((s) => s.isNotEmpty).firstOrNull;
      cards[id] = OnlineCard({'id': id, 'title': title, 'cover': cover(pic)});
    }
    final more = doc.querySelectorAll('#page a').any((a) {
      final n = Uri.tryParse(a.attributes['href'] ?? '')?.queryParameters['page'];
      return (int.tryParse(n ?? '') ?? 0) > page;
    });
    return result(cards.values.toList(), more, tabs: tabs);
  }

  @override
  Future<OnlineDetail> detail(SiteClient client, String id) async {
    final doc = html.parse(_unpack(await client.readPage('/detail/${_segment(id)}.html')));
    final episodes = <int, OnlineEpisode>{};
    for (final a in doc.querySelectorAll('a[href*="/watch/"]')) {
      final match = RegExp(r'/watch/([^/?#]+)/1/(\d+)').firstMatch(a.attributes['href']!);
      if (match == null) continue;
      final n = int.parse(match[2]!);
      final text = _text(a.text);
      episodes[n] ??= OnlineEpisode('${match[1]}/1/$n', text.contains(RegExp(r'\d')) ? text : '第$n集');
    }
    String meta(String selector) => _text(doc.querySelector(selector)?.attributes['content']);
    final title = _text(doc.querySelector('h1')?.text);
    return OnlineDetail(
      title: title.isEmpty ? meta('meta[property="og:title"]') : title,
      cover: cover(meta('meta[property="og:image"]')),
      desc: meta('meta[name="description"]'),
      remarks: '',
      lines: [
        (name: '默认', episodes: [for (final n in episodes.keys.toList()..sort()) episodes[n]!]),
      ],
    );
  }
}
