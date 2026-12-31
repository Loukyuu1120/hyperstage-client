import 'dart:convert';

import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

typedef Comment = ({int ms, String text, int color});
typedef MatchEpisode = ({String title, String episode, String id});

enum DanmuService {
  standard('弹弹play v2', 'https://example.com/api/v2'),
  misaka('Misaka 御坂弹幕', 'http://host:7768/api/v1/TOKEN'),
  danmuApi('Danmu API', 'http://host:9321/TOKEN');

  const DanmuService(this.label, this.example);
  final String label, example;
}

class DanmuConfig {
  const DanmuConfig(this.url, this.auto, [this.service = DanmuService.standard]);
  final DanmuService service;
  final String url;
  final bool auto;
  static Future<DanmuConfig> read() async {
    final prefs = await SharedPreferences.getInstance();
    return DanmuConfig(
      prefs.getString('danmu.url') ?? '',
      prefs.getBool('danmu.auto') ?? false,
      DanmuService.values.where((s) => s.name == prefs.getString('danmu.service')).firstOrNull ?? DanmuService.standard,
    );
  }

  Future<void> save() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('danmu.url', url);
    await prefs.setString('danmu.service', service.name);
    await prefs.setBool('danmu.auto', auto && url.isNotEmpty);
  }

  static bool valid(String value) {
    final u = Uri.tryParse(value);
    return u != null &&
        ['http', 'https'].contains(u.scheme) &&
        u.host.isNotEmpty &&
        u.userInfo.isEmpty &&
        !u.hasFragment;
  }

  Uri endpoint(String path, Map<String, String> query) {
    final u = Uri.parse(url);
    var prefix = u.path.replaceFirst(RegExp(r'/+$'), '');
    if (service == DanmuService.danmuApi) prefix = prefix.replaceFirst(RegExp(r'/danmaku$'), '');
    if (service == DanmuService.misaka && !prefix.contains('/api/v1/') && RegExp(r'^/[^/]+$').hasMatch(prefix)) {
      prefix = '/api/v1$prefix';
    }
    if (!prefix.endsWith('/api/v2')) prefix += '/api/v2';
    return u.replace(path: '$prefix/$path', queryParameters: {...u.queryParameters, ...query});
  }
}

int? episodeNumber(String name) {
  final m = RegExp(r'^\s*(?:S\d+E|EP?|第|#)?\s*0*(\d+)(?!\d|\.\d)', caseSensitive: false).firstMatch(name);
  return m == null ? null : int.tryParse(m[1]!);
}

MatchEpisode? chooseEpisode(List<MatchEpisode> results, String title, int? number, int? season) {
  String clean(String s) => s.toLowerCase().replaceAll(RegExp(r'\s+'), '');
  final key = clean(title);
  final choices = results.where((r) {
    final name = clean(r.title);
    if (season != null && !(season == 1 && name == key)) {
      if (![
        '$key第$season季',
        if (season > 0 && season <= 10) '$key第${"一二三四五六七八九十"[season - 1]}季',
        '${key}s$season',
        '${key}s${season.toString().padLeft(2, "0")}',
        '${key}season$season',
      ].contains(name)) {
        return false;
      }
    } else if (name != key) {
      return false;
    }
    return number == null || episodeNumber(r.episode) == number;
  }).toList();
  return choices.length == 1 ? choices.single : null;
}

List<Comment> decodeDanmu(String body) {
  final data = jsonDecode(body) as Map;
  if (data['success'] == false || data['comments'] is! List) throw const FormatException();
  final result = <Comment>[];
  for (final row in data['comments'] as List) {
    if (row is! Map || row['p'] is! String || row['m'] is! String) continue;
    final fields = (row['p'] as String).split(',');
    final t = double.tryParse(fields.first);
    final text = (row['m'] as String).trim();
    if (t == null || !t.isFinite || t < 0 || t > 864000 || text.isEmpty) continue;
    final color = fields.length > 2 ? int.tryParse(fields[2]) : null;
    result.add((ms: (t * 1000).round(), text: text, color: 0xff000000 | (color ?? 0xffffff)));
  }
  return result..sort((a, b) => a.ms.compareTo(b.ms));
}

class DanmuApi {
  DanmuApi(this.config, this.client);
  final DanmuConfig config;
  final http.Client client;
  Future<String> _get(String path, Map<String, String> query) async {
    final request = http.Request('GET', config.endpoint(path, query))..followRedirects = false;
    request.headers['Accept'] = 'application/json';
    return _send(request);
  }

  Future<String> _send(http.Request request) async {
    final response = await client
        .send(request)
        .timeout(Duration(seconds: config.service == DanmuService.standard ? 12 : 45));
    if (response.statusCode != 200) {
      await response.stream.listen(null).cancel();
      throw http.ClientException('HTTP ${response.statusCode}');
    }
    var bytes = 0;
    return response.stream
        .map((chunk) {
          bytes += chunk.length;
          if (bytes > 16 * 1024 * 1024) throw const FormatException();
          return chunk;
        })
        .transform(utf8.decoder)
        .join()
        .timeout(const Duration(seconds: 20));
  }

  Future<MatchEpisode?> match(String title, int? number, int? season) async {
    if (config.service == DanmuService.standard) return null;
    String pad(int n) => n.toString().padLeft(2, '0');
    final name = number == null ? title : '$title S${pad(season ?? 1)}E${pad(number)}';
    final request = http.Request('POST', config.endpoint('match', {}))
      ..followRedirects = false
      ..headers.addAll({'Content-Type': 'application/json; charset=utf-8', 'Accept': 'application/json'})
      ..bodyBytes = utf8.encode(jsonEncode({'fileName': name, 'matchMode': 'fileNameOnly'}));
    final data = jsonDecode(await _send(request));
    if (data is! Map || data['success'] == false || data['isMatched'] != true) return null;
    final matches = data['matches'];
    if (matches is! List || matches.length != 1 || matches.first is! Map) return null;
    final item = matches.first as Map;
    final id = item['episodeId']?.toString() ?? '';
    if (!RegExp(r'^-?\d+$').hasMatch(id)) return null;
    return (title: item['animeTitle']?.toString() ?? title, episode: item['episodeTitle']?.toString() ?? '', id: id);
  }

  Future<List<MatchEpisode>> search(String title) async {
    final data = jsonDecode(await _get('search/episodes', {'anime': title})) as Map;
    if (data['success'] == false) throw const FormatException();
    final result = <MatchEpisode>[];
    for (final anime in data['animes'] as List) {
      for (final ep in anime['episodes'] ?? []) {
        final id = ep['episodeId']?.toString() ?? '';
        if (RegExp(r'^-?\d+$').hasMatch(id)) {
          final provider = anime['parallelProvider']?.toString() ?? '';
          final index = ep['episodeIndex'];
          var label = ep['episodeTitle']?.toString() ?? '';
          if (index is int && episodeNumber(label) == null) label = '第$index集 $label';
          if (provider.isNotEmpty) label = '$label · $provider';
          result.add((title: anime['animeTitle'] as String, episode: label, id: id));
        }
      }
    }
    return result;
  }

  Future<String> fetch(String id) async {
    final misaka = config.service == DanmuService.misaka;
    final body = await _get('comment/$id', {
      'withRelated': 'true',
      if (config.service == DanmuService.danmuApi) 'format': 'json',
      if (misaka) 'async': '1',
    });
    if (!misaka) return body;
    final initial = jsonDecode(body) as Map;
    if (initial['status'] == 'failed') throw const FormatException();
    if (initial['status'] != 'pending') return body;
    final task = initial['taskId'];
    if (task is! String || !RegExp(r'^[\w-]+$').hasMatch(task)) throw const FormatException();
    for (var i = 0; i < 30; i++) {
      await Future<void>.delayed(const Duration(seconds: 2));
      final reply = await _get('taskcomment/$task', {});
      final state = jsonDecode(reply) as Map;
      if (state['status'] == 'failed') throw const FormatException();
      if (state['status'] == 'completed') {
        if (state['comments'] is List && (state['comments'] as List).isNotEmpty) return reply;
        final resolved = state['episodeId']?.toString() ?? id;
        if (!RegExp(r'^-?\d+$').hasMatch(resolved)) throw const FormatException();
        return _get('comment/$resolved', {'withRelated': 'true'});
      }
    }
    throw http.ClientException('弹幕任务超时');
  }
}
