import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../api/models.dart';
import '../state/session.dart';
import 'widgets/common.dart';

const _ratingNames = {
  'imdb': 'IMDb',
  'tmdb': 'TMDB',
  'trakt': 'Trakt',
  'tomato': '烂番茄',
  'popcorn': '爆米花',
  'letterboxd': 'Letterboxd',
  'metacritic': 'Metacritic',
};

/// 详情页：电影、剧集、季、单集通用。
class DetailPage extends ConsumerWidget {
  const DetailPage({super.key, required this.id});
  final String id;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final item = ref.watch(itemProvider(id));
    return Scaffold(
      body: AsyncBody(
        value: item,
        onRetry: () => ref.invalidate(itemProvider(id)),
        builder: (it) => _DetailBody(it),
      ),
    );
  }
}

class _DetailBody extends ConsumerStatefulWidget {
  const _DetailBody(this.item);
  final BaseItem item;

  @override
  ConsumerState<_DetailBody> createState() => _DetailBodyState();
}

class _DetailBodyState extends ConsumerState<_DetailBody> {
  String? _seasonId;
  bool? _played;
  bool? _favorite;

  BaseItem get it => widget.item;

  Future<void> _toggle({required bool played}) async {
    final c = ref.read(clientProvider)!;
    try {
      if (played) {
        final v = !(_played ?? it.played);
        await c.setPlayed(it.id, v);
        setState(() => _played = v);
      } else {
        final v = !(_favorite ?? it.favorite);
        await c.setFavorite(it.id, v);
        setState(() => _favorite = v);
      }
      ref.invalidate(homeProvider);
    } catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('$e')));
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = ref.watch(clientProvider)!;
    final text = Theme.of(context).textTheme;
    final played = _played ?? it.played;
    final fav = _favorite ?? it.favorite;
    final ratings = (it.type == 'Movie' || it.type == 'Series') ? ref.watch(ratingsProvider(it.id)).value : null;
    final meta = [
      if (it.year != null) '${it.year}',
      if (it.officialRating != null) it.officialRating!,
      if (it.runTimeTicks != null && it.type != 'Series') formatTicks(it.runTimeTicks!),
      if (it.communityRating != null) '★ ${it.communityRating!.toStringAsFixed(1)}',
    ].join(' · ');
    final resume = it.positionTicks > 0 && !played;

    return CustomScrollView(slivers: [
      SliverAppBar(
        expandedHeight: 240,
        pinned: true,
        flexibleSpace: FlexibleSpaceBar(
          background: Stack(fit: StackFit.expand, children: [
            NetImage(c.backdropFor(it) ?? c.posterFor(it, maxWidth: 800)),
            const DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: [Colors.black26, Colors.transparent, Colors.black54],
                ),
              ),
            ),
          ]),
        ),
      ),
      SliverPadding(
        padding: const EdgeInsets.all(16),
        sliver: SliverList.list(children: [
          if (it.type == 'Episode' && it.seriesName != null)
            InkWell(
              onTap: () => context.push('/item/${it.seriesId}'),
              child: Text('${it.seriesName} · ${it.subtitle.split(' · ').last}', style: text.titleSmall),
            ),
          Text(it.name, style: text.headlineSmall),
          if (meta.isNotEmpty) Padding(padding: const EdgeInsets.only(top: 4), child: Text(meta, style: text.bodyMedium)),
          if (ratings != null && ratings.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Wrap(spacing: 8, runSpacing: 4, children: [
                for (final r in ratings) Chip(label: Text('${_ratingNames[r.source] ?? r.source} ${r.score}')),
              ]),
            ),
          const SizedBox(height: 16),
          Row(children: [
            if (it.isPlayable)
              Expanded(
                child: FilledButton.icon(
                  icon: const Icon(Icons.play_arrow),
                  label: Text(resume ? '继续播放' : '播放'),
                  onPressed: () => context.push('/play/${it.id}?start=${resume ? it.positionTicks : 0}'),
                ),
              ),
            if (it.isPlayable) const SizedBox(width: 8),
            IconButton.filledTonal(
              tooltip: played ? '标为没看过' : '标为已看',
              icon: Icon(played ? Icons.check_circle : Icons.check_circle_outline),
              onPressed: () => _toggle(played: true),
            ),
            IconButton.filledTonal(
              tooltip: fav ? '取消收藏' : '收藏',
              icon: Icon(fav ? Icons.favorite : Icons.favorite_border),
              onPressed: () => _toggle(played: false),
            ),
          ]),
          if (it.overview != null && it.overview!.isNotEmpty) ...[
            const SizedBox(height: 16),
            Text(it.overview!, style: text.bodyMedium),
          ],
          if (it.genres.isNotEmpty) ...[
            const SizedBox(height: 12),
            Text(it.genres.join(' / '), style: text.bodySmall),
          ],
          if (it.type == 'Series') _seriesSection(),
          if (it.type == 'Season' && it.seriesId != null) _EpisodeList(seriesId: it.seriesId!, seasonId: it.id),
        ]),
      ),
      if (it.type == 'Movie' || it.type == 'Series')
        SliverToBoxAdapter(
          child: ItemRow(title: '相似推荐', items: ref.watch(similarProvider(it.id)).value ?? const []),
        ),
      const SliverToBoxAdapter(child: SizedBox(height: 32)),
    ]);
  }

  Widget _seriesSection() {
    final seasons = ref.watch(seasonsProvider(it.id));
    return seasons.when(
      loading: () => const Padding(padding: EdgeInsets.all(24), child: Center(child: CircularProgressIndicator())),
      error: (e, _) => Padding(padding: const EdgeInsets.all(16), child: Text('$e')),
      data: (list) {
        if (list.isEmpty) return const SizedBox.shrink();
        final current = _seasonId ?? list.first.id;
        return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          const SizedBox(height: 16),
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(children: [
              for (final s in list)
                Padding(
                  padding: const EdgeInsets.only(right: 8),
                  child: ChoiceChip(
                    label: Text(s.name),
                    selected: s.id == current,
                    onSelected: (_) => setState(() => _seasonId = s.id),
                  ),
                ),
            ]),
          ),
          _EpisodeList(seriesId: it.id, seasonId: current),
        ]);
      },
    );
  }
}

class _EpisodeList extends ConsumerWidget {
  const _EpisodeList({required this.seriesId, required this.seasonId});
  final String seriesId;
  final String seasonId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = ref.watch(clientProvider)!;
    final eps = ref.watch(episodesProvider((seriesId: seriesId, seasonId: seasonId)));
    final text = Theme.of(context).textTheme;
    return eps.when(
      loading: () => const Padding(padding: EdgeInsets.all(24), child: Center(child: CircularProgressIndicator())),
      error: (e, _) => Padding(padding: const EdgeInsets.all(16), child: Text('$e')),
      data: (list) => Column(children: [
        for (final e in list)
          InkWell(
            onTap: () => context.push('/item/${e.id}'),
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 8),
              child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                SizedBox(
                  width: 140,
                  child: AspectRatio(
                    aspectRatio: 16 / 9,
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(6),
                      child: Stack(fit: StackFit.expand, children: [
                        NetImage(c.posterFor(e, maxWidth: 320)),
                        if ((e.playedPercentage ?? 0) > 0 && !e.played)
                          Positioned(
                            left: 0,
                            right: 0,
                            bottom: 0,
                            child: LinearProgressIndicator(value: e.playedPercentage! / 100, minHeight: 3),
                          ),
                        if (e.played)
                          const Positioned(top: 4, right: 4, child: Icon(Icons.check_circle, size: 18, color: Colors.white)),
                      ]),
                    ),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text('${e.indexNumber ?? ''}. ${e.name}', maxLines: 2, overflow: TextOverflow.ellipsis, style: text.titleSmall),
                    if (e.runTimeTicks != null) Text(formatTicks(e.runTimeTicks!), style: text.bodySmall),
                    if (e.overview != null)
                      Text(e.overview!, maxLines: 2, overflow: TextOverflow.ellipsis, style: text.bodySmall),
                  ]),
                ),
              ]),
            ),
          ),
      ]),
    );
  }
}
