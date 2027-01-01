import 'widgets/resource_cards.dart';
import 'library_page.dart';
import 'widgets/water_tap.dart';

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
  final _versions = <String, String>{};
  void _synopsis(String text) {
    showGeneralDialog<void>(
      context: context,
      barrierDismissible: true,
      barrierLabel: '关闭简介',
      barrierColor: Colors.black26,
      transitionBuilder: (_, a, _, child) => SlideTransition(
        position: Tween(
          begin: const Offset(0, -1),
          end: Offset.zero,
        ).animate(CurvedAnimation(parent: a, curve: Curves.easeOutCubic)),
        child: child,
      ),
      pageBuilder: (ctx, _, _) => SafeArea(
        child: Align(
          alignment: Alignment.topCenter,
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: ConstrainedBox(
              constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(ctx).height * .68, maxWidth: 550),
              child: Material(
                color: Colors.transparent,
                child: Glass(
                  radius: 38,
                  child: Container(
                    decoration: const BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment.topCenter,
                        end: Alignment.bottomCenter,
                        colors: [Colors.black, Color(0xe6000000), Color(0xb0000000)],
                      ),
                    ),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Flexible(
                          child: SingleChildScrollView(
                            padding: const EdgeInsets.fromLTRB(26, 30, 26, 10),
                            child: SelectableText(
                              text,
                              style: const TextStyle(fontSize: 18, height: 1.48, color: Colors.white),
                            ),
                          ),
                        ),
                        GestureDetector(
                          behavior: HitTestBehavior.opaque,
                          onTap: () => Navigator.pop(ctx),
                          onVerticalDragEnd: (e) {
                            if ((e.primaryVelocity ?? 0).abs() > 80) Navigator.pop(ctx);
                          },
                          child: SizedBox(
                            height: 36,
                            width: double.infinity,
                            child: Center(
                              child: Container(
                                width: 52,
                                height: 5,
                                decoration: BoxDecoration(
                                  color: Colors.white70,
                                  borderRadius: BorderRadius.circular(4),
                                ),
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  final _audioChoices = <(String, String?), int>{};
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
    final sources = media.sources;
    final source = sources.where((s) => s['Id']?.toString() == _versions[media.id]).firstOrNull ?? sources.firstOrNull;
    final nested = (source?['MediaStreams'] as List?)?.whereType<Map>().toList();
    final streams = nested != null && nested.isNotEmpty
        ? nested
        : source == sources.firstOrNull
        ? media.tracks
        : <Map>[];
    final sourceId = source?['Id']?.toString();
    final key = (media.id, sourceId);
    final audio = streams.where((s) => s['Type'] == 'Audio' && s['IsExternal'] != true).toList();
    final choice = _audioChoices[key];
    final selected =
        (choice == null ? null : audio.elementAtOrNull(choice)) ??
        audio.where((s) => s['Index'] != null && s['Index'] == source?['DefaultAudioStreamIndex']).firstOrNull ??
        audio.where((s) => s['IsDefault'] == true).firstOrNull;
    void play(int ticks) => playItem(
      context,
      media,
      start: ticks,
      audioOrdinal: choice,
      cover: c.posterFor(it, maxWidth: 1200) ?? c.backdropFor(it),
      sourceId: (choice != null || _versions.containsKey(media.id)) && sourceId != '' ? sourceId : null,
    );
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
      if (it.year != null) '${it.year}年',
      if ((it.raw['ProductionLocations'] as List?)?.isNotEmpty == true)
        (it.raw['ProductionLocations'] as List).first.toString(),
      if (series && eps != null && eps.isNotEmpty) '${eps.length} 集',
      if ((it.runTimeTicks ?? 0) > 0 && !series) formatTicks(it.runTimeTicks!),
      if (it.officialRating?.isNotEmpty == true) it.officialRating!,
    ];
    final resume = !(media == it ? played : media.played) && media.positionTicks > 0;
    final size = MediaQuery.sizeOf(context);
    final poster = c.posterFor(it, maxWidth: 1200);
    final wide = c.backdropFor(it);
    final portrait = size.height > size.width && poster != null && it.type != 'Episode';
    final backdrop = portrait ? poster : wide ?? poster;
    final hasLogo = logo != null && logoId != null;
    final title = Text(
      it.name,
      textAlign: TextAlign.center,
      style: const TextStyle(fontSize: 26, height: 1.2, fontWeight: FontWeight.w800),
    );
    return ListView(
      physics: DetailBackdrop.physics,
      padding: EdgeInsets.only(bottom: MediaQuery.paddingOf(context).bottom + 40),
      children: [
        DetailBackdrop(
          portrait: portrait,
          image: NetImage(backdrop, fallback: portrait && wide != null ? NetImage(wide) : null),
          foreground: hasLogo
              ? Align(
                  alignment: Alignment.bottomCenter,
                  child: Padding(
                    padding: const EdgeInsets.only(bottom: 10),
                    child: SizedBox(
                      width: size.width * .6,
                      height: portrait ? (size.height * .18).clamp(80.0, 175.0) : 68,
                      child: NetImage(
                        c.imageUrl(logoId, type: 'Logo', tag: logo.toString(), maxWidth: 700),
                        fit: BoxFit.contain,
                        hideOnError: true,
                        fallback: Center(child: title),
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
              if (!hasLogo || it.type == 'Episode') title,
              if (meta.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.only(top: 9),
                  child: Text(
                    meta.join('   ·   '),
                    textAlign: TextAlign.center,
                    style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600),
                  ),
                ),
              Padding(
                padding: const EdgeInsets.only(top: 16, bottom: 12),
                child: LayoutBuilder(
                  builder: (context, constraints) {
                    final actions = Glass(
                      radius: 26,
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          if (resume && media.isPlayable)
                            IconButton(
                              tooltip: '从头播放',
                              onPressed: () => play(0),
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
                            icon: PopIcon(
                              fav ? Icons.favorite : Icons.favorite_border,
                              color: fav ? accentRed : null,
                              on: fav,
                            ),
                            onPressed: () {
                              if (!fav) HapticFeedback.lightImpact();
                              _toggle(played: false);
                            },
                          ),
                        ],
                      ),
                    );
                    if (!media.isPlayable) return actions;
                    final button = FilledButton.icon(
                      style: FilledButton.styleFrom(
                        backgroundColor: scheme.onSurface,
                        foregroundColor: scheme.surface,
                        minimumSize: const Size(0, 50),
                        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                      ),
                      icon: const Icon(Icons.play_arrow_rounded, size: 26),
                      onPressed: () => play(resume ? media.positionTicks : 0),
                      label: Column(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            resume
                                ? '继续播放'
                                : media != it
                                ? '播放 · 第 ${media.indexNumber ?? 1} 集'
                                : '播放',
                            style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
                          ),
                          if (resume)
                            Text(
                              [
                                if (media.parentIndexNumber != null) '第 ${media.parentIndexNumber} 季',
                                if (media.indexNumber != null) '第 ${media.indexNumber} 集',
                                _time(media.positionTicks),
                              ].join(' · '),
                              style: TextStyle(fontSize: 11, color: scheme.surface.withValues(alpha: .74)),
                            ),
                        ],
                      ),
                    );
                    if (constraints.maxWidth < (resume ? 330 : 275) ||
                        MediaQuery.textScalerOf(context).scale(16) > 19) {
                      return Column(
                        children: [
                          SizedBox(width: double.infinity, child: button),
                          const SizedBox(height: 8),
                          actions,
                        ],
                      );
                    }
                    return ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 510),
                      child: Row(
                        children: [
                          Expanded(child: button),
                          const SizedBox(width: 12),
                          actions,
                        ],
                      ),
                    );
                  },
                ),
              ),
              if (it.overview?.isNotEmpty == true)
                InkWell(
                  onTap: () => _synopsis(it.overview!),
                  child: Text(
                    it.overview!,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 14, height: 1.6, color: scheme.onSurfaceVariant),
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
              MediaMarks(source == null ? it.marks : sourceMarks(source, fallback: streams)),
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
            ],
          ),
        ),
        if (series) _seriesSection(),
        if (it.type == 'Season' && it.seriesId != null)
          _EpisodeList(onSelect: _selectEpisode, seriesId: it.seriesId!, seasonId: it.id),
        if (sources.isNotEmpty)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 18, 6, 0),
            child: ResourceCards(
              sources,
              sourceId,
              (i) {
                final id = sources[i]['Id']?.toString();
                if (id != null && id.isNotEmpty) setState(() => _versions[media.id] = id);
              },
              key: ValueKey(media.id),
              server: server,
            ),
          ),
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
                final name = p['Name']?.toString().trim() ?? '';
                final id = p['Id']?.toString().trim() ?? '';
                final role = p['Role']?.toString() ?? '';
                final card = SizedBox(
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
                            id.isEmpty || p['PrimaryImageTag'] == null
                                ? null
                                : c.imageUrl(id, tag: p['PrimaryImageTag'].toString(), maxWidth: 260),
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
                if (name.isEmpty && id.isEmpty) return card;
                return WaterTap(
                  child: Semantics(
                    button: true,
                    hint: '查看作品',
                    child: GestureDetector(
                      behavior: HitTestBehavior.opaque,
                      onTap: () => Navigator.of(context).push(
                        MaterialPageRoute<void>(
                          builder: (_) => LibraryPage(
                            id: 'filter',
                            name: name.isEmpty ? '相关作品' : '$name的作品',
                            person: (id: id, name: name),
                          ),
                        ),
                      ),
                      child: card,
                    ),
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
        if (streams.isNotEmpty) ...[
          const SectionTitle('媒体信息'),
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                for (final stream in streams)
                  Padding(
                    padding: const EdgeInsets.only(right: 12),
                    child: audio.contains(stream)
                        ? Semantics(
                            button: true,
                            selected: identical(stream, selected),
                            inMutuallyExclusiveGroup: true,
                            child: GestureDetector(
                              behavior: HitTestBehavior.opaque,
                              onTap: () => setState(() => _audioChoices[key] = audio.indexOf(stream)),
                              child: _StreamCard(stream, selected: identical(stream, selected)),
                            ),
                          )
                        : _StreamCard(stream),
                  ),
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
  const _StreamCard(this.stream, {this.selected});
  final bool? selected;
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
      if (selected != null) '默认': stream['IsDefault'] == true ? '是' : '否',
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
                  if (selected != null) ...[
                    const Spacer(),
                    Icon(
                      selected! ? Icons.check_circle_rounded : Icons.radio_button_unchecked,
                      color: selected! ? Theme.of(context).colorScheme.primary : Theme.of(context).colorScheme.outline,
                      size: 21,
                    ),
                  ] else if (stream['IsDefault'] == true)
                    const Icon(Icons.check, size: 18),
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
    String date(BaseItem e) =>
        DateTime.tryParse(e.raw['PremiereDate']?.toString() ?? '')?.toIso8601String().split('T').first ?? '';
    final dated = [
      for (var i = 0; i < items.length; i++)
        if (date(items[i]).isNotEmpty) i,
    ];
    final current = items[_index];
    return Column(
      children: [
        if (dated.isNotEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
            child: Glass(
              radius: 13,
              child: ListTile(
                dense: true,
                leading: const Icon(Icons.calendar_month_outlined),
                title: const Text('播出日历'),
                trailing: Text('${date(current)}  ${_index + 1}/${items.length}  ›'),
                onTap: () async {
                  final pick = await showModalBottomSheet<int>(
                    context: context,
                    showDragHandle: true,
                    builder: (ctx) => SafeArea(
                      child: ListView(
                        shrinkWrap: true,
                        children: [
                          for (final i in dated)
                            ListTile(
                              selected: i == _index,
                              title: Text('第 ${items[i].indexNumber ?? i + 1} 集 · ${items[i].name}'),
                              subtitle: Text(date(items[i])),
                              onTap: () => Navigator.pop(ctx, i),
                            ),
                        ],
                      ),
                    ),
                  );
                  if (mounted && pick != null) {
                    _pages.animateToPage(pick, duration: const Duration(milliseconds: 300), curve: Curves.easeOut);
                  }
                },
              ),
            ),
          ),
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
                  child: AnimatedContainer(
                    duration: const Duration(milliseconds: 180),
                    padding: const EdgeInsets.all(3),
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(18),
                      border: Border.all(width: 1.5, color: i == _index ? scheme.onSurface : Colors.transparent),
                    ),
                    child: PosterCard(items[i], width: double.infinity, wide: true),
                  ),
                ),
              ),
            ),
          ),
        ),
        if (date(current).isNotEmpty || current.runTimeTicks != null)
          Text(
            [
              if (date(current).isNotEmpty) date(current),
              if (current.runTimeTicks != null) formatTicks(current.runTimeTicks!),
            ].join('  ·  '),
            style: TextStyle(fontSize: 12, color: scheme.onSurfaceVariant),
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
