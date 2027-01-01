import 'package:flutter/services.dart';
import 'widgets/item_actions.dart';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../api/models.dart';
import '../state/session.dart';
import 'widgets/common.dart';
import 'widgets/glass.dart';
import 'widgets/detail_backdrop.dart';

import '../api/media_marks.dart';
import 'widgets/media_marks.dart';

/// 详情页：电影、剧集、季、单集通用。
class DetailPage extends ConsumerStatefulWidget {
  const DetailPage({super.key, required this.id});
  final String id;

  @override
  ConsumerState<DetailPage> createState() => _DetailPageState();
}

class _DetailPageState extends ConsumerState<DetailPage> {
  final _body = GlobalKey<_DetailBodyState>();
  @override
  Widget build(BuildContext context) {
    final id = widget.id;
    final item = ref.watch(itemProvider(id));
    return Scaffold(
      extendBodyBehindAppBar: true,
      appBar: detailBar(
        context,
        refresh: () => ref.invalidate(itemProvider(id)),
        title: item.value?.name,
        search: () => item.value == null
            ? context.push('/search')
            : versions(context, ref.read(clientProvider)!, item.value!, media: _body.currentState?.currentMedia),
        more: item.value == null
            ? null
            : () => itemActions(context, ref, item.value!, detail: true, media: _body.currentState?.currentMedia),
      ),
      body: AsyncBody(
        value: item,
        onRetry: () => ref.invalidate(itemProvider(id)),
        builder: (it) => _DetailBody(it, key: _body),
      ),
    );
  }
}

class _DetailBody extends ConsumerStatefulWidget {
  const _DetailBody(this.item, {super.key});
  final BaseItem item;

  @override
  ConsumerState<_DetailBody> createState() => _DetailBodyState();
}

class _DetailBodyState extends ConsumerState<_DetailBody> {
  BaseItem? currentMedia;
  String? _seasonId;
  String? _episodeId;
  void _selectEpisode(String id) => setState(() => _episodeId = id);
  bool _expanded = false;
  bool? _played;
  @override
  void didUpdateWidget(_DetailBody oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.item != widget.item) {
      _played = null;
      _favorite = null;
    }
  }

  bool? _favorite;

  BaseItem get it => widget.item;

  Future<void> _toggle({required bool played}) async {
    final c = ref.read(clientProvider)!;
    try {
      if (played) {
        final v = !(_played ?? it.played);
        await c.setPlayed(it.id, v);
        if (!mounted) return;
        setState(() => _played = v);
      } else {
        final v = !(_favorite ?? it.favorite);
        await c.setFavorite(it.id, v);
        if (!mounted) return;
        ref.invalidate(favoritesProvider);
        setState(() => _favorite = v);
      }
      ref.invalidate(homeProvider);
      ref.invalidate(itemProvider(it.id));
    } catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('$e')));
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = ref.watch(clientProvider)!;

    final scheme = Theme.of(context).colorScheme;
    final played = _played ?? it.played;
    final fav = _favorite ?? it.favorite;
    final series = it.type == 'Series';
    final movie = it.type == 'Movie';
    final ratingId = it.ratingId;
    final scores = ratingId == null || ratingId.isEmpty ? null : ref.watch(ratingsProvider(ratingId));
    final ratings = scores?.value;
    final similar = movie || series ? ref.watch(similarProvider(it.id)).value : null;
    final people = (it.raw['People'] as List? ?? const []).whereType<Map>().toList();
    final studios = (it.raw['Studios'] as List? ?? const [])
        .whereType<Map>()
        .map((s) => s['Name'])
        .whereType<String>()
        .toList();
    final seasons = series ? ref.watch(seasonsProvider(it.id)).value : null;
    final season = series
        ? (seasons?.where((s) => s.id == _seasonId).firstOrNull ?? seasons?.firstOrNull)?.id
        : it.type == 'Season'
        ? it.id
        : null;
    final seriesId = series ? it.id : it.seriesId;
    final eps = season != null && seriesId != null
        ? ref.watch(episodesProvider((seriesId: seriesId, seasonId: season))).value
        : null;
    final media =
        eps?.where((e) => e.id == _episodeId).firstOrNull ??
        eps?.where((e) => !e.played && e.positionTicks > 0).firstOrNull ??
        eps?.where((e) => !e.played).firstOrNull ??
        eps?.firstOrNull ??
        it;
    currentMedia = media.isPlayable ? media : null;
    final streams = media.tracks;
    final paths = <String>{
      for (final value in [media.raw['Path'], for (final source in media.sources) source['Path']])
        if (value is String && value.isNotEmpty && !value.contains('://')) value.split('?').first,
    };
    final added = DateTime.tryParse(media.raw['DateCreated']?.toString() ?? '')?.toLocal();
    final server = ref.watch(sessionProvider)?.serverName;
    final logo = it.imageTags['Logo'] ?? it.raw['ParentLogoImageTag'];
    final logoId = it.imageTags['Logo'] != null ? it.id : it.raw['ParentLogoItemId'] as String?;
    final meta = [
      if (it.communityRating != null &&
          !(ratings?.any((r) => r.source == 'tmdb' && r.score == it.communityRating!.toStringAsFixed(1)) ?? false))
        '★ ${it.communityRating!.toStringAsFixed(1)}',
      if (it.year != null) '${it.year}',
      if ((it.runTimeTicks ?? 0) > 0 && !series) formatTicks(it.runTimeTicks!),
      if (it.officialRating?.isNotEmpty == true) it.officialRating!,
    ];
    final resume = !(media == it ? played : media.played) && media.positionTicks > 0;
    final size = MediaQuery.sizeOf(context);
    final backdrop = c.backdropFor(it) ?? c.posterFor(it, maxWidth: 900);
    return ListView(
      physics: DetailBackdrop.physics,
      padding: EdgeInsets.only(bottom: MediaQuery.paddingOf(context).bottom + 40),
      children: [
        DetailBackdrop(
          image: NetImage(backdrop, placeholderIcon: Icons.movie_outlined),
          foreground: logo != null && logoId != null
              ? Align(
                  alignment: Alignment.bottomCenter,
                  child: Padding(
                    padding: const EdgeInsets.only(bottom: 10),
                    child: SizedBox(
                      width: size.width * .6,
                      height: 68,
                      child: NetImage(
                        c.imageUrl(logoId, type: 'Logo', tag: logo.toString(), maxWidth: 700),
                        fit: BoxFit.contain,
                        hideOnError: true,
                      ),
                    ),
                  ),
                )
              : null,
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 18),
          child: Column(
            children: [
              if (it.type == 'Episode' && it.seriesId != null)
                TextButton(
                  onPressed: () => context.push('/item/${it.seriesId}'),
                  child: Text(it.subtitle, maxLines: 1, overflow: TextOverflow.ellipsis),
                ),
              Text(
                it.name,
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: logo == null ? 26 : 19, height: 1.2, fontWeight: FontWeight.w800),
              ),
              if (meta.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.only(top: 9),
                  child: Text(
                    meta.join('   ·   '),
                    textAlign: TextAlign.center,
                    style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600),
                  ),
                ),
              if (it.genres.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.only(top: 5),
                  child: Text(
                    it.genres.join('  ·  '),
                    textAlign: TextAlign.center,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 13, color: scheme.onSurfaceVariant),
                  ),
                ),
              MediaMarks(it.marks),
              if (ratings != null && ratings.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.only(top: 12),
                  child: Wrap(
                    spacing: 13,
                    runSpacing: 7,
                    alignment: WrapAlignment.center,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      if (ratingId != it.id) const Text('整剧评分', style: TextStyle(fontSize: 12)),
                      for (final r in ratings) RatingMark(r),
                    ],
                  ),
                )
              else if (scores?.hasError == true)
                TextButton.icon(
                  onPressed: () => ref.invalidate(ratingsProvider(ratingId!)),
                  icon: const Icon(Icons.refresh, size: 16),
                  label: const Text('评分加载失败，重试'),
                )
              else if (scores?.isLoading == true)
                const Padding(
                  padding: EdgeInsets.only(top: 8),
                  child: Text('正在加载评分…', style: TextStyle(fontSize: 12)),
                )
              else if (scores != null && it.communityRating == null)
                const Padding(
                  padding: EdgeInsets.only(top: 8),
                  child: Text('暂无评分', style: TextStyle(fontSize: 12)),
                ),
              if (media.isPlayable)
                Padding(
                  padding: const EdgeInsets.only(top: 17, bottom: 4),
                  child: SizedBox(
                    width: 320,
                    height: 48,
                    child: FilledButton.icon(
                      style: FilledButton.styleFrom(backgroundColor: scheme.onSurface, foregroundColor: scheme.surface),
                      icon: const Icon(Icons.play_arrow_rounded, size: 26),
                      onPressed: () => playItem(context, media, start: resume ? media.positionTicks : 0),
                      label: Text(
                        resume
                            ? '继续播放   ${_time(media.positionTicks)}'
                            : media != it
                            ? '播放 · 第 ${media.indexNumber ?? 1} 集'
                            : '播放',
                        style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
                      ),
                    ),
                  ),
                ),
              Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  if (resume && media.isPlayable)
                    IconButton(
                      tooltip: '从头播放',
                      onPressed: () => playItem(context, media, start: 0),
                      icon: const Icon(Icons.replay_rounded),
                    ),
                  IconButton(
                    tooltip: played ? '标为没看过' : '标为已看',
                    icon: PopIcon(
                      played ? Icons.check_circle : Icons.check_circle_outline,
                      color: played ? scheme.primary : null,
                      on: played,
                    ),
                    onPressed: () {
                      if (!played) HapticFeedback.lightImpact();
                      _toggle(played: true);
                    },
                  ),
                  IconButton(
                    tooltip: fav ? '取消收藏' : '收藏',
                    icon: PopIcon(fav ? Icons.favorite : Icons.favorite_border, color: fav ? accentRed : null, on: fav),
                    onPressed: () {
                      if (!fav) HapticFeedback.lightImpact();
                      _toggle(played: false);
                    },
                  ),
                ],
              ),
              if (it.overview?.isNotEmpty == true)
                InkWell(
                  onTap: () => setState(() => _expanded = !_expanded),
                  child: Text(
                    it.overview!,
                    maxLines: _expanded ? null : 4,
                    overflow: _expanded ? null : TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 14, height: 1.6, color: scheme.onSurfaceVariant),
                  ),
                ),
            ],
          ),
        ),
        if (series) _seriesSection(),
        if (it.type == 'Season' && it.seriesId != null)
          _EpisodeList(onSelect: _selectEpisode, seriesId: it.seriesId!, seasonId: it.id),
        if (people.isNotEmpty) ...[
          const SectionTitle('演职人员'),
          SizedBox(
            height: 125 + captionHeight(context),
            child: ListView.separated(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              scrollDirection: Axis.horizontal,
              itemCount: people.length,
              separatorBuilder: (_, _) => const SizedBox(width: 12),
              itemBuilder: (_, i) {
                final p = people[i];
                final name = p['Name']?.toString() ?? '';
                final role = p['Role']?.toString() ?? '';
                return SizedBox(
                  width: 92,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      ClipRRect(
                        borderRadius: BorderRadius.circular(12),
                        child: SizedBox(
                          width: 92,
                          height: 120,
                          child: NetImage(
                            p['PrimaryImageTag'] == null
                                ? null
                                : c.imageUrl(p['Id'].toString(), tag: p['PrimaryImageTag'].toString(), maxWidth: 260),
                            placeholderIcon: Icons.person_outline_rounded,
                          ),
                        ),
                      ),
                      const SizedBox(height: 6),
                      Text(
                        name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(fontSize: 13, fontWeight: FontWeight.bold),
                      ),
                      if (role.isNotEmpty)
                        Text(
                          role,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(fontSize: 12, color: scheme.onSurfaceVariant),
                        ),
                    ],
                  ),
                );
              },
            ),
          ),
        ],
        if (similar != null) ItemRow(title: '类似作品', items: similar),
        if (studios.isNotEmpty) ...[
          const SectionTitle('工作室'),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Wrap(spacing: 8, children: [for (final name in studios) Chip(label: Text(name))]),
          ),
        ],
        if (media.sources.length > 1) ...[
          const SectionTitle('版本规格'),
          for (final source in media.sources)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(source['Name']?.toString() ?? '播放资源', maxLines: 2, overflow: TextOverflow.ellipsis),
                  MediaMarks(sourceMarks(source)),
                ],
              ),
            ),
        ],
        if (streams.isNotEmpty) ...[
          const SectionTitle('媒体信息'),
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                for (final stream in streams)
                  Padding(padding: const EdgeInsets.only(right: 12), child: _StreamCard(stream)),
              ],
            ),
          ),
        ],
        if (paths.isNotEmpty || added != null)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 0),
            child: Glass(
              radius: 18,
              padding: const EdgeInsets.all(14),
              child: SelectableText(
                [
                  ...paths,
                  [?server, if (added != null) added.toString().split('.').first].join('  '),
                ].join('\n'),
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: 13, color: scheme.onSurfaceVariant),
              ),
            ),
          ),
      ],
    );
  }

  Widget _seriesSection() {
    final seasons = ref.watch(seasonsProvider(it.id));
    return AsyncBody(
      value: seasons,
      onRetry: () => ref.invalidate(seasonsProvider(it.id)),
      builder: (list) {
        if (list.isEmpty) return const SizedBox.shrink();
        final current = list.any((s) => s.id == _seasonId) ? _seasonId! : list.first.id;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 16, 16, 0),
              child: DropdownButton<String>(
                value: current,
                underline: const SizedBox.shrink(),
                icon: const Icon(Icons.expand_more_rounded),
                style: Theme.of(context).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.bold),
                items: [for (final s in list) DropdownMenuItem(value: s.id, child: Text(s.name))],
                onChanged: (id) => setState(() => _seasonId = id),
              ),
            ),
            _EpisodeList(onSelect: _selectEpisode, key: ValueKey(current), seriesId: it.id, seasonId: current),
          ],
        );
      },
    );
  }
}

String _time(int ticks) {
  final duration = Duration(microseconds: ticks ~/ 10);
  String n(int v) => v.toString().padLeft(2, '0');
  return [duration.inHours, duration.inMinutes % 60, duration.inSeconds % 60].map(n).join(':');
}

class _StreamCard extends StatelessWidget {
  const _StreamCard(this.stream);
  final Map stream;
  @override
  Widget build(BuildContext context) {
    final (title, icon) = switch (stream['Type']) {
      'Video' => ('视频', Icons.videocam_outlined),
      'Audio' => ('音频', Icons.headphones_rounded),
      'Subtitle' => ('字幕', Icons.subtitles_outlined),
      _ => ('媒体轨道', Icons.layers_outlined),
    };
    final fields = {
      '标题': stream['DisplayTitle'] ?? stream['Title'],
      '编码': stream['Codec'],
      '语言': stream['Language'],
      if (stream['Width'] != null && stream['Height'] != null) '分辨率': '${stream['Width']} × ${stream['Height']}',
      '动态范围': stream['VideoRange'],
      '帧率': stream['AverageFrameRate'] ?? stream['RealFrameRate'],
      if (stream['BitRate'] is num) '码率': '${(stream['BitRate'] / 1000).round()} kbps',
      '声道': stream['ChannelLayout'] ?? stream['Channels'],
      if (stream['SampleRate'] != null) '采样率': '${stream['SampleRate']} Hz',
      '位深': stream['BitDepth'],
      '像素格式': stream['PixelFormat'],
      if (stream['IsExternal'] == true) '外挂': '是',
    };
    return SizedBox(
      width: 235,
      child: Panel(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            children: [
              Row(
                children: [
                  Icon(icon, size: 21),
                  const SizedBox(width: 8),
                  Text(title, style: const TextStyle(fontWeight: FontWeight.bold)),
                  if (stream['IsDefault'] == true)
                    const Padding(padding: EdgeInsets.only(left: 6), child: Icon(Icons.check, size: 18)),
                ],
              ),
              for (final e in fields.entries)
                if (e.value != null && e.value != '')
                  Padding(
                    padding: const EdgeInsets.only(top: 7),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        SizedBox(width: 68, child: Text(e.key, style: const TextStyle(fontSize: 13))),
                        Expanded(
                          child: Text(
                            e.value.toString(),
                            style: TextStyle(color: Theme.of(context).colorScheme.onSurfaceVariant, fontSize: 13),
                          ),
                        ),
                      ],
                    ),
                  ),
            ],
          ),
        ),
      ),
    );
  }
}

class _EpisodeList extends ConsumerWidget {
  final ValueChanged<String> onSelect;
  const _EpisodeList({super.key, required this.onSelect, required this.seriesId, required this.seasonId});
  final String seriesId, seasonId;
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final provider = episodesProvider((seriesId: seriesId, seasonId: seasonId));
    return AsyncBody(
      value: ref.watch(provider),
      onRetry: () => ref.invalidate(provider),
      builder: (items) {
        if (items.isEmpty) return const EmptyPanel(Icons.video_library_outlined, '这一季还没有剧集');
        return _EpisodeStrip(onSelect: onSelect, key: ValueKey((seasonId, items.length)), items: items);
      },
    );
  }
}

class _EpisodeStrip extends ConsumerStatefulWidget {
  final ValueChanged<String> onSelect;
  const _EpisodeStrip({super.key, required this.onSelect, required this.items});
  final List<BaseItem> items;
  @override
  ConsumerState<_EpisodeStrip> createState() => _EpisodeStripState();
}

class _EpisodeStripState extends ConsumerState<_EpisodeStrip> {
  late int _index;
  late final ScrollController _numbers;
  late final PageController _pages;

  @override
  void initState() {
    super.initState();
    final items = widget.items;
    final resume = items.indexWhere((e) => !e.played && e.positionTicks > 0);
    _index = resume >= 0 ? resume : items.indexWhere((e) => !e.played).clamp(0, items.length - 1);
    _pages = PageController(initialPage: _index, viewportFraction: .6);
    _numbers = ScrollController(initialScrollOffset: (_index - 3).clamp(0, items.length) * 40.0);
  }

  @override
  void dispose() {
    _numbers.dispose();
    _pages.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final items = widget.items;
    final scheme = Theme.of(context).colorScheme;
    final width = MediaQuery.sizeOf(context).width;
    return Column(
      children: [
        SizedBox(
          height: 44,
          child: ListView.builder(
            scrollDirection: Axis.horizontal,
            controller: _numbers,
            padding: const EdgeInsets.symmetric(horizontal: 12),
            itemExtent: 40,
            itemCount: items.length,
            itemBuilder: (_, i) {
              final e = items[i];
              return Center(
                child: Material(
                  color: i == _index ? scheme.onSurface : scheme.surfaceContainer,
                  shape: const CircleBorder(),
                  child: InkWell(
                    customBorder: const CircleBorder(),
                    onLongPress: () => itemActions(context, ref, e, detail: true, closeDeleted: false),
                    onTap: () =>
                        _pages.animateToPage(i, duration: const Duration(milliseconds: 260), curve: Curves.easeOut),
                    child: SizedBox.square(
                      dimension: 31,
                      child: Center(
                        child: FittedBox(
                          child: Text(
                            '${e.indexNumber ?? i + 1}',
                            style: TextStyle(
                              fontWeight: FontWeight.w600,
                              color: i == _index ? scheme.surface : scheme.onSurface,
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              );
            },
          ),
        ),
        SizedBox(
          height: width * .6 * 9 / 16 + captionHeight(context) + 10,
          child: PageView.builder(
            controller: _pages,
            itemCount: items.length,
            onPageChanged: (i) {
              setState(() => _index = i);
              widget.onSelect(items[i].id);
              final target = i * 40.0 + 32 - _numbers.position.viewportDimension / 2;
              _numbers.animateTo(
                target.clamp(0.0, _numbers.position.maxScrollExtent),
                duration: const Duration(milliseconds: 180),
                curve: Curves.easeOut,
              );
            },
            itemBuilder: (_, i) => Padding(
              padding: const EdgeInsets.fromLTRB(5, 6, 5, 0),
              child: AnimatedOpacity(
                duration: const Duration(milliseconds: 180),
                opacity: i == _index ? 1 : .65,
                // 旁边的集数稍微缩小，翻到哪一集那一集就放大回来
                child: AnimatedScale(
                  scale: i == _index ? 1 : .93,
                  duration: const Duration(milliseconds: 320),
                  curve: Curves.easeOutBack,
                  child: PosterCard(items[i], width: double.infinity, wide: true),
                ),
              ),
            ),
          ),
        ),
        MediaMarks(items[_index].marks),
        if (items[_index].overview?.isNotEmpty == true)
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 18),
            child: Text(
              items[_index].overview!,
              maxLines: 3,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(fontSize: 13, color: scheme.onSurfaceVariant),
            ),
          ),
      ],
    );
  }
}
