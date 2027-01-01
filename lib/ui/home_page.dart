import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../api/models.dart';
import '../api/media_marks.dart';
import 'widgets/media_marks.dart';
import '../state/session.dart';
import 'widgets/common.dart';
import 'widgets/glass.dart';

final _countsProvider = FutureProvider.autoDispose((ref) async {
  ref.watch(libraryChangeProvider);
  final data = await requireClient(ref).getJson('/Items/Counts');
  return {
    for (final entry in const {'电影': 'MovieCount', '节目': 'SeriesCount', '集数': 'EpisodeCount'}.entries)
      entry.key: int.tryParse(data[entry.value].toString()),
  };
});

final _latestProvider = FutureProvider.autoDispose.family<List<BaseItem>, String>(
  (ref, id) => requireClient(ref).latestWithEpisodes(id),
);

class _LatestRow extends ConsumerWidget {
  const _LatestRow(this.library);
  final ({String libraryId, String name, List<BaseItem> items}) library;
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final items = library.items;
    final needsEpisodes = items.any((i) => i.type == 'Series' && i.raw['LatestEpisode'] == null);
    final extra = needsEpisodes ? ref.watch(_latestProvider(library.libraryId)).value : null;
    final updates = {
      for (final i in extra ?? const <BaseItem>[])
        if (i.raw['LatestEpisode'] != null) i.id: i,
    };
    return ItemRow(
      title: library.name,
      items: [for (final i in items) updates[i.id] ?? i],
      onMore: () => context.push('/library/${library.libraryId}?name=${Uri.encodeComponent(library.name)}'),
    );
  }
}

class HomePage extends ConsumerWidget {
  const HomePage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final home = ref.watch(homeProvider);
    final counts = ref.watch(_countsProvider).value;
    final rec = ref.watch(recommendProvider);
    final name = ref.watch(sessionProvider)?.userName ?? '';
    return Scaffold(
      body: RefreshIndicator(
        edgeOffset: MediaQuery.paddingOf(context).top,
        onRefresh: () async {
          ref.invalidate(recommendProvider);
          ref.invalidate(_latestProvider);
          ref.invalidate(_countsProvider);
          return ref.refresh(homeProvider.future);
        },
        child: AsyncBody(
          value: home,
          onRetry: () => ref.invalidate(homeProvider),
          builder: (h) {
            final seen = <String>{};
            final slides = [
              ...h.resume,
              ...h.nextUp,
              ...h.latest.expand((l) => l.items),
              ...?rec.value?.expand((r) => r.items),
            ].where((i) => seen.add(i.id)).take(6).toList();
            return ListView(
              physics: const AlwaysScrollableScrollPhysics(),
              padding: EdgeInsets.only(bottom: navInset(context)),
              children: [
                if (slides.isNotEmpty)
                  _Spotlight(key: ValueKey(slides.first.id), slides: slides, home: h, name: name)
                else
                  const StageBar(),
                ItemRow(title: '继续观看', items: h.resume, wide: true),
                if (h.views.isNotEmpty) _Libraries(h.views),
                ItemRow(title: '下一集', items: h.nextUp, wide: true),
                ...?rec.value?.map((r) => ItemRow(title: r.name, items: r.items)),
                for (final l in h.latest) _LatestRow(l),
                if (slides.isEmpty) const EmptyPanel(Icons.video_library_outlined, '媒体库还是空的，先在控制台导入影片'),
                if (counts != null && counts.values.any((value) => value != null)) _LibraryTotals(counts),
              ],
            );
          },
        ),
      ),
    );
  }
}

class _LibraryTotals extends StatelessWidget {
  const _LibraryTotals(this.counts);
  final Map<String, int?> counts;

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    final gradient = LinearGradient(
      colors: dark
          ? const [Color(0xffff839b), Color(0xffc3a3ff), Color(0xff7abaff)]
          : const [Color(0xffcc335b), Color(0xff8149bd), Color(0xff216bc9)],
    );
    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 440),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 24, 20, 14),
          child: Row(
            children: [
              for (final entry in counts.entries)
                Expanded(
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 5),
                    child: Glass(
                      radius: 18,
                      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 10),
                      child: Column(
                        children: [
                          SizedBox(
                            height: 29,
                            child: FittedBox(
                              fit: BoxFit.scaleDown,
                              child: ShaderMask(
                                blendMode: BlendMode.srcIn,
                                shaderCallback: (bounds) => gradient.createShader(bounds),
                                child: Text(
                                  entry.value?.toString().replaceAllMapped(
                                        RegExp(r'(\d)(?=(?:\d{3})+$)'),
                                        (m) => '${m[1]},',
                                      ) ??
                                      '—',
                                  style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 21),
                                ),
                              ),
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            entry.key,
                            style: TextStyle(
                              fontSize: 13,
                              fontWeight: FontWeight.w600,
                              color: Theme.of(context).colorScheme.onSurfaceVariant,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class _Spotlight extends ConsumerStatefulWidget {
  const _Spotlight({super.key, required this.slides, required this.home, required this.name});
  final List<BaseItem> slides;
  final HomeData home;
  final String name;
  @override
  ConsumerState<_Spotlight> createState() => _SpotlightState();
}

class _SpotlightState extends ConsumerState<_Spotlight> {
  int _index = 0;
  final _pager = PageController();
  Timer? _auto;

  @override
  void initState() {
    super.initState();
    _restartAuto();
  }

  @override
  void dispose() {
    _auto?.cancel();
    _pager.dispose();
    super.dispose();
  }

  /// 每 7 秒自动翻到下一张；手动翻过以后重新计时
  void _restartAuto() {
    _auto?.cancel();
    if (widget.slides.length < 2) return;
    _auto = Timer.periodic(const Duration(seconds: 7), (_) {
      // 不在首页（切到别的标签、进了详情）时不翻
      if (!mounted ||
          !_pager.hasClients ||
          MediaQuery.disableAnimationsOf(context) ||
          !TickerMode.valuesOf(context).enabled)
        return;
      if (_pager.position.isScrollingNotifier.value) return;
      _pager.animateToPage(
        (_index + 1) % widget.slides.length,
        duration: const Duration(milliseconds: 750),
        curve: Curves.easeInOutCubic,
      );
    });
  }

  /// 当前翻页位置离第 i 张有多远：0 是正对着，±1 是整张翻出去
  double _delta(int i) {
    if (!_pager.hasClients || !_pager.position.haveDimensions) return (_index - i).toDouble();
    return (_pager.page ?? _index.toDouble()) - i;
  }

  /// 背景图比翻页慢一拍（视差），文字跟着淡出并往反方向挪一点
  Widget _parallax(int i, double shift, Widget child) => AnimatedBuilder(
    animation: _pager,
    child: child,
    builder: (_, c) => Transform.translate(offset: Offset(_delta(i) * shift, 0), child: c),
  );

  Widget _fadeText(int i, Widget child) => AnimatedBuilder(
    animation: _pager,
    child: child,
    builder: (_, c) {
      final d = _delta(i);
      return Opacity(
        opacity: (1 - d.abs() * 1.4).clamp(0.0, 1.0),
        child: Transform.translate(offset: Offset(-d * 48, 0), child: c),
      );
    },
  );

  @override
  Widget build(BuildContext context) {
    final h = widget.home;
    final size = MediaQuery.sizeOf(context);
    final top = MediaQuery.paddingOf(context).top;
    final scale = MediaQuery.textScalerOf(context).scale(16) / 16;
    final height = (size.height * .69).clamp(470.0, 680.0) + top + ((scale - 1) * 195).clamp(0.0, 450.0);
    final c = ref.watch(clientProvider)!;
    final hour = DateTime.now().hour;
    final greeting = hour < 6
        ? '夜深了'
        : hour < 12
        ? '早上好'
        : hour < 18
        ? '下午好'
        : '晚上好';
    final bg = Theme.of(context).scaffoldBackgroundColor;
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: SystemUiOverlayStyle.light,
      child: SizedBox(
        height: height,
        child: Stack(
          fit: StackFit.expand,
          children: [
            PageView.builder(
              controller: _pager,
              itemCount: widget.slides.length,
              onPageChanged: (i) {
                setState(() => _index = i);
                _restartAuto();
              },
              itemBuilder: (_, i) {
                final it = widget.slides[i];
                final url = c.backdropFor(it, maxWidth: 1280) ?? c.posterFor(it, maxWidth: 900);
                final resume = h.resume.contains(it);
                final type = switch (it.type) {
                  'Movie' => '电影',
                  'Series' || 'Episode' => '剧集',
                  _ => '视频',
                };
                final label = resume
                    ? '继续观看'
                    : h.nextUp.contains(it)
                    ? '下一集'
                    : '推荐观看';
                final meta = [
                  if (it.type == 'Episode') it.caption,
                  if (it.year != null) '${it.year}',
                  if ((it.runTimeTicks ?? 0) > 0) formatTicks(it.runTimeTicks!),
                  ...it.genres.take(2),
                ];
                return Stack(
                  fit: StackFit.expand,
                  children: [
                    _parallax(i, size.width * .4, NetImage(url)),
                    DecoratedBox(
                      decoration: BoxDecoration(
                        gradient: LinearGradient(
                          begin: Alignment.topCenter,
                          end: Alignment.bottomCenter,
                          colors: [
                            Colors.black.withValues(alpha: .65),
                            Colors.black26,
                            Colors.black.withValues(alpha: .72),
                            const Color(0xED111018),
                            bg,
                          ],
                          stops: const [0, .33, .72, .92, 1],
                        ),
                      ),
                    ),
                    Positioned(
                      left: 18,
                      right: 18,
                      bottom: 62,
                      child: _fadeText(
                        i,
                        Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              '$type  ·  $label',
                              style: const TextStyle(
                                color: Colors.white,
                                fontWeight: FontWeight.w600,
                                fontSize: 13,
                                letterSpacing: 1,
                              ),
                            ),
                            const SizedBox(height: 10),
                            Text(
                              it.displayName,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                color: Colors.white,
                                fontSize: 30,
                                height: 1.16,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                            if (meta.isNotEmpty)
                              Padding(
                                padding: const EdgeInsets.only(top: 10),
                                child: Text(
                                  meta.join('  ·  '),
                                  style: const TextStyle(color: Colors.white70, fontSize: 14),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ),
                            MediaMarks(it.marks, compact: true),
                            const SizedBox(height: 18),
                            Row(
                              children: [
                                if (it.isPlayable) ...[
                                  _Action(
                                    icon: Icons.play_arrow_rounded,
                                    label: '播放',
                                    primary: true,
                                    onTap: () => playItem(context, it),
                                  ),
                                  const SizedBox(width: 10),
                                ],
                                _Action(
                                  icon: it.isPlayable ? Icons.info_outline_rounded : Icons.format_list_bulleted_rounded,
                                  label: it.isPlayable ? '详细信息' : '查看详情',
                                  primary: !it.isPlayable,
                                  onTap: () => openItem(context, it),
                                ),
                              ],
                            ),
                            if (it.progress > 0 && it.progress < 1)
                              Padding(
                                padding: const EdgeInsets.only(top: 14),
                                child: Row(
                                  children: [
                                    Expanded(
                                      child: ClipRRect(
                                        borderRadius: BorderRadius.circular(3),
                                        child: LinearProgressIndicator(
                                          value: it.progress,
                                          minHeight: 3,
                                          color: StageAccent.of(context),
                                          backgroundColor: Colors.white24,
                                        ),
                                      ),
                                    ),
                                    const SizedBox(width: 10),
                                    Text(
                                      '已看 ${(it.progress * 100).round()}%',
                                      style: const TextStyle(color: Colors.white70, fontSize: 12),
                                    ),
                                  ],
                                ),
                              ),
                          ],
                        ),
                      ),
                    ),
                  ],
                );
              },
            ),
            Positioned(
              top: 0,
              left: 0,
              right: 0,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const StageBar(overlay: true),
                  SizedBox(
                    height: 40,
                    child: ListView.separated(
                      scrollDirection: Axis.horizontal,
                      padding: const EdgeInsets.symmetric(horizontal: 18),
                      separatorBuilder: (_, _) => const SizedBox(width: 22),
                      itemCount: h.views.length + 1,
                      itemBuilder: (_, i) {
                        if (i == 0) {
                          return const Center(
                            child: Text(
                              '首页',
                              style: TextStyle(fontSize: 15, color: Colors.white, fontWeight: FontWeight.w800),
                            ),
                          );
                        }
                        final view = h.views[i - 1];
                        return GestureDetector(
                          behavior: HitTestBehavior.opaque,
                          onTap: () => openItem(context, view),
                          child: Center(
                            child: Text(
                              view.name,
                              style: const TextStyle(
                                color: Colors.white,
                                fontSize: 14,
                                shadows: [Shadow(color: Colors.black54, blurRadius: 6)],
                              ),
                            ),
                          ),
                        );
                      },
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
                    child: DecoratedBox(
                      decoration: BoxDecoration(color: Colors.black38, borderRadius: BorderRadius.circular(12)),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
                        child: Text(
                          '$greeting，${widget.name}   ·   ${h.views.length} 个媒体库   ·   ${h.resume.length} 部没看完',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(color: Colors.white, fontSize: 12),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
            if (widget.slides.length > 1)
              Positioned(
                left: 18,
                bottom: 38,
                child: Row(
                  children: [
                    for (int i = 0; i < widget.slides.length; i++)
                      AnimatedContainer(
                        duration: const Duration(milliseconds: 200),
                        width: i == _index ? 25 : 9,
                        height: 4,
                        margin: const EdgeInsets.only(right: 5),
                        decoration: BoxDecoration(
                          color: i == _index ? Colors.white : Colors.white38,
                          borderRadius: BorderRadius.circular(3),
                        ),
                      ),
                  ],
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _Action extends StatelessWidget {
  const _Action({required this.icon, required this.label, required this.primary, required this.onTap});
  final IconData icon;
  final String label;
  final bool primary;
  final VoidCallback onTap;
  @override
  Widget build(BuildContext context) => Flexible(
    child: FilledButton.icon(
      style: FilledButton.styleFrom(
        backgroundColor: primary ? Colors.white : Colors.white.withValues(alpha: .17),
        foregroundColor: primary ? Colors.black : Colors.white,
        minimumSize: const Size(112, 46),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      ),
      onPressed: onTap,
      icon: Icon(icon, size: 21),
      label: Text(label, style: const TextStyle(fontWeight: FontWeight.w700)),
    ),
  );
}

class _Libraries extends ConsumerWidget {
  const _Libraries(this.views);
  final List<BaseItem> views;
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = ref.watch(clientProvider)!;
    final width = (MediaQuery.sizeOf(context).width * .47).clamp(150.0, 270.0);
    return Column(
      children: [
        SectionTitle('我的媒体', onMore: () => context.push('/views')),
        SizedBox(
          height: width * 9 / 16,
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 16),
            itemCount: views.length,
            separatorBuilder: (_, _) => const SizedBox(width: 12),
            itemBuilder: (_, i) {
              final v = views[i];
              return InkWell(
                onTap: () => openItem(context, v),
                child: SizedBox(
                  width: width,
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(12),
                    child: Stack(
                      fit: StackFit.expand,
                      children: [
                        NetImage(c.posterFor(v, maxWidth: 640), placeholderIcon: Icons.video_library_rounded),
                        const DecoratedBox(
                          decoration: BoxDecoration(
                            gradient: LinearGradient(
                              begin: Alignment.topCenter,
                              end: Alignment.bottomCenter,
                              colors: [Colors.transparent, Colors.black87],
                            ),
                          ),
                        ),
                        Positioned(
                          left: 12,
                          bottom: 10,
                          right: 12,
                          child: Text(
                            v.name,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700, color: Colors.white),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              );
            },
          ),
        ),
      ],
    );
  }
}
