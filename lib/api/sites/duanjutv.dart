part of 'site.dart';

class _DuanjuTv extends Site {
  _DuanjuTv() : super('http://duanjutv.org', ['duanjutv.org', '.duanjutv.org'], kind: 'shortdrama');

  @override
  Map<String, String> get categories {
    final year = DateTime.now().year;
    return {'': '全部', for (var i = year; i > year - 4; i--) '$i': '$i 年'};
  }

  @override
  Future<OnlineList> list(SiteClient client, {String? category, String? query, required int page}) async {
    final year = RegExp(r'^\d{4}$').hasMatch(category ?? '') ? '/year/$category' : '';
    final path = query == null ? 'f/id/32$year' : 'so/wd/${Uri.encodeComponent(query)}';
    final suffix = page > 1 ? '/page/$page' : '';
    final body = await client.readPage('/index.php/$path$suffix.html');
    final doc = html.parse(body);
    final items = <OnlineCard>[];
    final seen = <String>{};
    for (final box in doc.querySelectorAll('.fed-list-item, .fed-deta-info')) {
      final pic = box.querySelector('a.fed-list-pics');
      final id = RegExp(r'/k/(\d+)\.html').firstMatch(pic?.attributes['href'] ?? '')?[1];
      final title = _text(box.querySelector('a.fed-list-title, h1')?.text);
      if (id == null || title.isEmpty || !seen.add(id)) continue;
      items.add(
        OnlineCard({
          'id': id,
          'title': title,
          'cover': cover(pic?.attributes['data-original']),
          'remarks': _text(box.querySelector('.fed-list-remarks')?.text),
        }),
      );
    }
    if (items.isEmpty && !body.contains('fed-')) throw const FormatException('列表格式已变');
    final more = RegExp(r'/page/(\d+)[./]').allMatches(body).any((m) => int.parse(m[1]!) > page);
    return result(items, more);
  }

  @override
  Future<OnlineDetail> detail(SiteClient client, String id) async {
    if (!RegExp(r'^\d+$').hasMatch(id)) throw const FormatException('短剧编号不正确');
    final body = await client.readPage('/index.php/k/$id.html');
    final doc = html.parse(body);
    final link = RegExp('/f/($id-(\\d+)-(\\d+))\\.html');
    final names = <int, String>{};
    final lines = <int, Map<String, OnlineEpisode>>{};
    for (final a in doc.querySelectorAll('.fed-drop-btns a')) {
      final m = link.firstMatch(a.attributes['href'] ?? '');
      final name = _text(a.text);
      if (m != null && name.isNotEmpty) names[int.parse(m[2]!)] = name;
    }
    for (final a in doc.querySelectorAll('.fed-play-item a')) {
      final m = link.firstMatch(a.attributes['href'] ?? '');
      if (m == null) continue;
      final index = int.parse(m[2]!);
      final name = _text(a.text);
      (lines[index] ??= {})[m[1]!] = OnlineEpisode(m[1]!, name.isEmpty ? '第${m[3]}集' : name);
    }
    final desc = RegExp(r'简介：</span>(.*?)</div>', dotAll: true).firstMatch(body)?[1];
    return OnlineDetail(
      title: _text(doc.querySelector('h1')?.text),
      cover: cover(doc.querySelector('.fed-list-pics[data-original]')?.attributes['data-original']),
      remarks: '',
      desc: _text(html.parseFragment(desc ?? '').text),
      lines: [
        for (final index in lines.keys.toList()..sort())
          (name: names[index] ?? '线路$index', episodes: lines[index]!.values.toList()),
      ],
    );
  }
}
