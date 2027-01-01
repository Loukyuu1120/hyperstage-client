import 'dart:async';

import 'package:media_kit/media_kit.dart';

bool bitmapSubtitle(SubtitleTrack track) {
  final codec = (track.codec ?? '').toLowerCase();
  return codec.contains('pgs') ||
      const {'dvd_subtitle', 'dvdsub', 'dvb_subtitle', 'dvbsub', 'vobsub', 'xsub'}.contains(codec);
}

bool chineseSubtitle(String? language, String? title) {
  final text = '${language ?? ''} ${title ?? ''}'.toLowerCase();
  return RegExp(
    r'(^|[^a-z])(zh|zho|chi|chs|cht|cmn|yue|chinese|mandarin|cantonese)([^a-z]|$)|中文|汉语|漢語|简体|簡體|繁体|繁體|中英|英中|中字|简中|繁中|简英|繁英',
  ).hasMatch(text);
}

String subtitleLabel(SubtitleTrack track, int number, {String? discLanguage}) {
  final raw = (track.language ?? '').trim().toLowerCase().replaceAll('_', '-');
  final fallback = (discLanguage ?? '').trim().toLowerCase();
  final code = raw.isEmpty || raw == 'und' || raw == 'unknown' || raw == 'auto' ? fallback : raw;
  final title = (track.title ?? '').trim();
  final text = '$code $title'.toLowerCase();
  final language = switch (code.split('-').first) {
    'yue' => '粤语',
    'en' || 'eng' => '英语',
    'ja' || 'jpn' => '日语',
    'ko' || 'kor' => '韩语',
    'fr' || 'fra' || 'fre' => '法语',
    'de' || 'ger' || 'deu' => '德语',
    'es' || 'spa' => '西班牙语',
    'it' || 'ita' => '意大利语',
    'pt' || 'por' => '葡萄牙语',
    'ru' || 'rus' => '俄语',
    'th' || 'tha' => '泰语',
    'ar' || 'ara' => '阿拉伯语',
    _ when chineseSubtitle(code, title) => switch (text) {
      _ when RegExp(r'简体|簡體|简中|简英|chs|hans|zh-cn|zh-sg').hasMatch(text) => '简体中文',
      _ when RegExp(r'繁体|繁體|繁中|繁英|cht|hant|zh-tw|zh-hk|zh-mo').hasMatch(text) => '繁体中文',
      _ => '中文',
    },
    '' || 'und' || 'unknown' => '未标语言',
    _ => code.toUpperCase(),
  };
  final codec = (track.codec ?? '').trim().toUpperCase();
  final format = codec.contains('PGS') ? 'PGS' : codec;
  final usefulTitle =
      title.isNotEmpty &&
      !{
        code,
        language.toLowerCase(),
        codec.toLowerCase(),
        format.toLowerCase(),
        'und',
        'unknown',
        'subtitle',
        'external',
        'pgs',
        'hdmv_pgs_subtitle',
        'pgssub',
      }.contains(title.toLowerCase());
  return [
    if (language != '未标语言' || !usefulTitle) language,
    if (usefulTitle) title,
    if (format.isNotEmpty) format,
    '轨道 $number',
  ].join(' · ');
}

SubtitleTrack? preferredSubtitle(
  List<SubtitleTrack> embedded,
  List<SubtitleTrack> external, {
  Map<String, String> languages = const {},
}) {
  SubtitleTrack? best;
  var score = -1;
  for (final track in [...embedded, ...external]) {
    if (track.id == 'auto' || track.id == 'no') continue;
    final title = track.title ?? '';
    final chinese = chineseSubtitle(languages[track.id] ?? track.language, title);
    final forced = RegExp(r'forced|强制|強制|仅标识|仅特效', caseSensitive: false).hasMatch(title);
    final simplified = RegExp(
      r'简体|簡體|简中|简英|chs|hans|zh[-_]cn',
      caseSensitive: false,
    ).hasMatch('${track.language} $title');
    final rank =
        (chinese ? 100 : 0) +
        (forced ? 0 : 20) +
        (track.uri ? 0 : 8) +
        (simplified ? 4 : 0) +
        (track.isDefault == true ? 2 : 0);
    if (rank > score) {
      score = rank;
      best = track;
    }
  }
  return best;
}

class SubtitleSelection {
  SubtitleSelection(this.player);
  final Player player;
  StreamSubscription<Tracks>? _subscription;
  Timer? _timer;
  int _revision = 0;
  final languages = <String, String>{};
  bool manual = false;
  String? selected;

  void reset() {
    _revision++;
    _subscription?.cancel();
    _timer?.cancel();
    languages.clear();
    manual = false;
    selected = null;
  }

  void watch({List<SubtitleTrack> external = const [], Map<int, String> pids = const {}}) {
    reset();
    void schedule() {
      if (manual && pids.isEmpty) return;
      _timer?.cancel();
      final revision = ++_revision;
      _timer = Timer(const Duration(milliseconds: 300), () async {
        final native = player.platform;
        final tracks = player.state.tracks.subtitle;
        if (native is NativePlayer && pids.isNotEmpty) {
          try {
            final count = int.tryParse(await native.getProperty('track-list/count')) ?? 0;
            for (var i = 0; i < count && revision == _revision; i++) {
              final key = 'track-list/$i';
              try {
                if (await native.getProperty('$key/type') != 'sub') continue;
                final id = await native.getProperty('$key/id');
                final pid = int.tryParse((await native.getProperty('$key/src-id')).trim());
                if (revision == _revision && pids.containsKey(pid)) languages[id] = pids[pid]!;
              } catch (_) {
                // A single missing PID should not hide languages on later tracks.
                continue;
              }
            }
          } catch (_) {
            /* The demuxer may not expose source PIDs. */
          }
        }
        if (revision != _revision || manual) return;
        final best = preferredSubtitle(tracks, external, languages: languages);
        if (best == null || best.id == selected) return;
        try {
          await select(best, automatic: true);
        } catch (_) {
          /* The subtitle menu remains available for manual selection. */
        }
      });
    }

    _subscription = player.stream.tracks.listen((_) => schedule());
    schedule();
  }

  Future<void> select(SubtitleTrack track, {bool automatic = false}) async {
    if (!automatic) {
      manual = true;
    }
    final revision = _revision;
    final native = player.platform;
    // Text subtitles keep Flutter font fallback; image subtitles need mpv's OSD.
    if (native is NativePlayer) {
      await native.setProperty('sub-visibility', bitmapSubtitle(track) ? 'yes' : 'no');
    }
    if (revision != _revision || (automatic && manual)) return;
    selected = track.id;
    try {
      await player.setSubtitleTrack(track);
    } catch (_) {
      if (revision == _revision) selected = null;
      rethrow;
    }
  }
}

int? chineseDiscSubtitle(List<Map> tracks) {
  final choices = <SubtitleTrack>[];
  for (final t in tracks) {
    final lang = t['Language']?.toString(), title = t['Title']?.toString();
    final pid = int.tryParse('${t['Id']}');
    if (pid != null && pid >= 0 && chineseSubtitle(lang, title)) choices.add(SubtitleTrack('$pid', title, lang));
  }
  return int.tryParse(preferredSubtitle(choices, const [])?.id ?? '');
}
