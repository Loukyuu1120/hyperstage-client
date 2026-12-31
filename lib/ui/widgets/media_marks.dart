import 'package:material_ui/material_ui.dart';

import '../../api/media_marks.dart';

class RatingMark extends StatelessWidget {
  const RatingMark(this.rating, {super.key});
  final Rating rating;

  @override
  Widget build(BuildContext context) {
    final low = (double.tryParse(rating.score.replaceAll('%', '')) ?? 100) < 60;
    final (name, brand, color) = switch (rating.source) {
      'imdb' => ('IMDb', 'IMDb', 0xffffce38),
      'tmdb' => ('TMDB', 'TMDB', 0xff58decb),
      'trakt' => ('Trakt', 'Trakt', 0xfffa5369),
      'tomato' => ('烂番茄影评人', low ? '✳' : '🍅', low ? 0xff51cd72 : 0xffff684c),
      'popcorn' => ('烂番茄观众', '🍿', 0xffffbc54),
      'letterboxd' => ('Letterboxd', 'Letterboxd', 0xff68df98),
      'metacritic' => ('Metacritic', 'Metacritic', 0xfff4d457),
      _ => (rating.source, rating.source, 0xffb7c4d8),
    };
    final icon = rating.source == 'popcorn' || rating.source == 'tomato';
    return Tooltip(
      message: '$name 评分 ${rating.score}',
      child: Semantics(
        label: '$name 评分 ${rating.score}',
        excludeSemantics: true,
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Flexible(
              child: Container(
                padding: EdgeInsets.symmetric(horizontal: icon ? 0 : 5, vertical: 2),
                decoration: BoxDecoration(color: icon ? null : Color(color), borderRadius: BorderRadius.circular(4)),
                child: Text(
                  brand,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: icon ? Color(color) : const Color(0xff11151b),
                    fontWeight: FontWeight.w900,
                    fontSize: icon ? 16 : 11,
                    letterSpacing: -.3,
                  ),
                ),
              ),
            ),
            const SizedBox(width: 5),
            Text(rating.score, style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 14)),
          ],
        ),
      ),
    );
  }
}

class MediaMarks extends StatelessWidget {
  const MediaMarks(this.labels, {super.key, this.compact = false});
  final List<String> labels;
  final bool compact;
  @override
  Widget build(BuildContext context) {
    if (labels.isEmpty) return const SizedBox.shrink();
    final marks = [for (final label in labels.take(compact ? 4 : 8)) MediaMark(label)];
    return Padding(
      padding: const EdgeInsets.only(top: 10),
      child: compact
          ? FittedBox(
              fit: BoxFit.scaleDown,
              alignment: Alignment.centerLeft,
              child: Row(
                children: [for (final mark in marks) Padding(padding: const EdgeInsets.only(right: 6), child: mark)],
              ),
            )
          : Wrap(spacing: 6, runSpacing: 6, alignment: WrapAlignment.center, children: marks),
    );
  }
}

class MediaMark extends StatelessWidget {
  const MediaMark(this.label, {super.key});
  final String label;
  @override
  Widget build(BuildContext context) {
    final (title, sub, tint) = switch (label) {
      'HW' => ('HW', '硬解', 0xff8be5c8),
      'SW' => ('SW', '软解', 0xffffc995),
      'HDR PQ' => ('HDR', 'PQ', 0xffffd888),
      'HDR HLG' => ('HDR', 'HLG', 0xffffd888),
      '4K' || '8K' => (label, 'ULTRA HD', 0xffffd888),
      '1080P' => ('1080P', 'FULL HD', 0xffedf2fc),
      '720P' => ('720P', 'HD', 0xffedf2fc),
      'Dolby Vision' => ('DOLBY', 'VISION', 0xffccaaff),
      'Dolby Atmos' => ('DOLBY', 'ATMOS', 0xffa0daff),
      'HDR10+' || 'HDR10' || 'HDR' || 'HLG' => (label, 'HIGH RANGE', 0xffffd888),
      'SDR' => ('SDR', 'STANDARD', 0xffdde4f0),
      'HEVC' => ('HEVC', 'H.265', 0xffadeade),
      'AVC' => ('AVC', 'H.264', 0xffadeade),
      _ => (label, '', 0xffdde4f0),
    };
    return Semantics(
      label: label,
      excludeSemantics: true,
      child: Container(
        height: 30,
        constraints: const BoxConstraints(minWidth: 44, maxWidth: 104),
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 3),
        decoration: BoxDecoration(
          color: const Color(0xff191c24),
          borderRadius: BorderRadius.circular(5),
          border: Border.all(color: Color(tint).withValues(alpha: .48)),
        ),
        child: FittedBox(
          fit: BoxFit.scaleDown,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                title,
                style: TextStyle(
                  fontSize: 14,
                  height: 1,
                  fontWeight: FontWeight.w900,
                  letterSpacing: .2,
                  color: Color(tint),
                ),
              ),
              if (sub.isNotEmpty)
                Text(
                  sub,
                  style: TextStyle(
                    fontSize: 7,
                    height: 1.2,
                    fontWeight: FontWeight.w700,
                    letterSpacing: .9,
                    color: Color(tint),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}
