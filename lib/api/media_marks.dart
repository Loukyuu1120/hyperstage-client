import 'models.dart';

typedef Rating = ({String source, String score});

List<Rating> parseRatings(Object? data) {
  if (data is! Map || data['Ratings'] is! List) throw const FormatException('评分格式无效');
  final result = <Rating>[];
  for (final row in (data['Ratings'] as List).whereType<Map>()) {
    final name = row['Source']?.toString().trim().toLowerCase() ?? '';
    final value = row['Score']?.toString().trim() ?? '';
    if (name.isNotEmpty && value.isNotEmpty) result.add((source: name, score: value));
  }
  return result;
}

extension ItemMarks on BaseItem {
  String? get ratingId => switch (type) {
    'Movie' || 'Series' => id,
    'Season' || 'Episode' => seriesId,
    _ => null,
  };

  String get episodeMark {
    if (type == 'Episode' && indexNumber != null) {
      return parentIndexNumber == null ? '第 $indexNumber 集' : 'S${parentIndexNumber}E$indexNumber';
    }
    if (type != 'Series') return '';
    final latest = raw['LatestEpisode'];
    final number = latest is Map ? latest['IndexNumber'] : null;
    final season = latest is Map ? latest['ParentIndexNumber'] : null;
    final ended = const {'ended', 'canceled', 'cancelled'}.contains(raw['Status']?.toString().toLowerCase());
    if (number is! int || number <= 0) return ended ? '已完结' : '';
    final code = season is int && season > 1 ? 'S${season}E$number' : '第 $number 集';
    return ended ? '$code · 已完结' : '更新至$code';
  }

  List<Map> get sources => (raw['MediaSources'] as List? ?? const []).whereType<Map>().toList();
  List<Map> get tracks {
    final top = (raw['MediaStreams'] as List? ?? const []).whereType<Map>().toList();
    return top.isNotEmpty ? top : (sources.firstOrNull?['MediaStreams'] as List? ?? const []).whereType<Map>().toList();
  }

  List<String> get marks => sourceMarks(sources.firstOrNull ?? {}, fallback: tracks);
}

List<String> sourceMarks(Map src, {List<Map> fallback = const []}) {
  final nested = (src['MediaStreams'] as List? ?? const []).whereType<Map>();
  final streams = nested.isEmpty ? fallback : nested;
  final v = streams.where((s) => s['Type'] == 'Video').firstOrNull ?? {};
  final name = (src['Name'] ?? '').toString().replaceAll('_', ' ').toUpperCase();
  final known = v['DisplayTitle'] != 'Video';
  int dim(String key) => known ? int.tryParse('${v[key]}') ?? 0 : 0;
  final w = dim('Width'), h = dim('Height');
  final resolution = switch ((w, h)) {
    (>= 7000, _) || (_, >= 4000) => '8K',
    (>= 3200, _) || (_, >= 1800) => '4K',
    (>= 2400, _) || (_, >= 1300) => '2K',
    (>= 1800, _) || (_, >= 1000) => '1080P',
    (>= 1200, _) || (_, >= 700) => '720P',
    (_, > 0) => '${h}P',
    _ => RegExp(r'\b(8K|4K|2160P?|1080P?|720P?)\b').firstMatch(name)?.group(0),
  };
  final text = [
    v['VideoRangeType'],
    if (known || v['VideoRange'] != 'SDR') v['VideoRange'],
    v['ColorTransfer'],
    v['DisplayTitle'],
    name,
  ].whereType<String>().join(' ').toUpperCase();
  final range = <String, String>{
    'Dolby Vision': r'DOVI|DOLBY\s*VISION|杜比视界|\bDV\b|DVHE|DVH1',
    'HDR10+': r'HDR\s?10\s?(?:\+|PLUS|P\b)',
    'HDR10': r'HDR\s?10',
    'HLG': r'HLG|ARIB-STD-B67',
    'HDR': r'HDR|SMPTE2084|\bPQ\b',
    'SDR': r'\bSDR\b',
  }.entries.where((e) => RegExp(e.value).hasMatch(text)).firstOrNull?.key;
  final codec = known ? (v['Codec'] ?? '').toString().toUpperCase() : '';
  final audio = streams.where((s) => s['Type'] == 'Audio');
  final a = audio.where((s) => s['IsDefault'] == true).firstOrNull ?? audio.firstOrNull;
  final atmos = RegExp(
    'ATMOS|全景声|E-?AC-?3 JOC',
    caseSensitive: false,
  ).hasMatch(audio.isEmpty ? name : audio.map((s) => "${s['Profile']} ${s['Title']} ${s['DisplayTitle']}").join(' '));
  final depth = dim('BitDepth');
  return [
    if (resolution != null)
      switch (resolution) {
        '2160' || '2160P' => '4K',
        '720' || '1080' => '${resolution}P',
        _ => resolution,
      },
    if (range != null) range else if ((w > 0 || h > 0) && (codec.isNotEmpty || v['DisplayTitle'] != null)) 'SDR',
    if (atmos) 'Dolby Atmos',
    if (codec.isNotEmpty)
      switch (codec) {
        'H265' || 'H.265' => 'HEVC',
        'H264' => 'AVC',
        _ => codec,
      }
    else if (RegExp(r'HEVC|H\.?265').hasMatch(name))
      'HEVC',
    if (depth > 0) '$depth BIT',
    if (!atmos && a?['Codec'] is String)
      switch ((a!['Codec'] as String).toUpperCase()) {
        'EAC3' => 'DD+',
        'AC3' => 'Dolby Digital',
        'TRUEHD' => 'TrueHD',
        final other => other,
      },
    if (src['Container'] is String) (src['Container'] as String).toUpperCase(),
  ].where((s) => s.isNotEmpty).toSet().toList();
}
