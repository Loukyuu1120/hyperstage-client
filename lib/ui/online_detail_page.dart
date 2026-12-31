import 'widgets/playback_host.dart';

import 'dart:ui' show ImageFilter;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../api/online.dart';
import '../state/online.dart';
import 'online_page.dart';
import 'online_player_page.dart';
import 'online_reader_page.dart';
import 'widgets/common.dart';
import 'widgets/online_image.dart';

final onlineDetailProvider = FutureProvider.autoDispose.family<OnlineDetail, ({String src, String id})>(
  (ref, k) => ref.watch(onlineBrowserProvider).detail(k.src, k.id),
);

class OnlineDetailPage extends ConsumerStatefulWidget {
  const OnlineDetailPage({super.key, required this.sourceId, required this.id});
  final String sourceId;
  final String id;

  @override
  ConsumerState<OnlineDetailPage> createState() => _OnlineDetailPageState();
}

class _OnlineDetailPageState extends ConsumerState<OnlineDetailPage> {
  int? _line;

  @override
  Widget build(BuildContext context) {
    final key = (src: widget.sourceId, id: widget.id);
    final detail = ref.watch(onlineDetailProvider(key));
    final sources = ref.watch(onlineSourcesProvider).value ?? const [];
    final src = sources.where((s) => s.id == widget.sourceId).firstOrNull;
    final history = ref.watch(onlineHistoryProvider).value ?? const [];
    final seen = history.where((h) => h.src == widget.sourceId && h.id == widget.id).firstOrNull;
    final text = Theme.of(context).textTheme;

    return Scaffold(
      extendBodyBehindAppBar: true,
      appBar: AppBar(backgroundColor: Colors.transparent),
      body: AsyncBody(
        value: detail,
        onRetry: () => ref.invalidate(onlineDetailProvider(key)),
        builder: (d) {
          if (src == null) return const Center(child: CircularProgressIndicator());
          final comic = src.isComic;
          final solo = src.isVideo || (comic && d.lines.length == 1 && d.lines.first.episodes.length == 1);
          final seenLine = seen == null ? -1 : d.lines.indexWhere((l) => l.episodes.any((e) => e.id == seen.ep));
          final line = _line ?? (seenLine < 0 ? 0 : seenLine);
          final eps = d.lines[line].episodes;
          final seenIdx = seen == null ? -1 : eps.indexWhere((e) => e.id == seen.ep);

          void open(int i, int posMs) {
            final args = OnlineShow(source: src, id: widget.id, detail: d, line: line);
            final host = PlaybackHost.of(context);
            if (!comic && host != null) {
              host.open(OnlinePlayerPage(show: args, index: i, startMs: posMs)).then((_) {
                if (mounted) ref.invalidate(onlineHistoryProvider);
              });
              return;
            }
            Navigator.of(context)
                .push(
                  MaterialPageRoute<void>(
                    builder: (_) => comic
                        ? OnlineReaderPage(show: args, index: i)
                        : OnlinePlayerPage(show: args, index: i, startMs: posMs),
                  ),
                )
                .then((_) => ref.invalidate(onlineHistoryProvider));
          }

          final label = seen != null
              ? (solo ? '接着看' : '接着看 ${seen.epName}')
              : comic
              ? (solo ? '看图' : '从头看')
              : (solo ? '播放' : '从头播放');

          final meta = [src.name, if (d.remarks.isNotEmpty) d.remarks, if (!solo) '${eps.length} ${comic ? '话' : '集'}'];
          final more = (ref.watch(onlineMoreProvider(src.id)).value ?? const [])
              .where((x) => x.id != widget.id)
              .take(12)
              .toList();
          return CustomScrollView(
            slivers: [
              // 顶部：封面模糊铺底，前面放清楚的封面
              SliverToBoxAdapter(
                child: Stack(
                  children: [
                    Positioned.fill(
                      child: ImageFiltered(
                        imageFilter: ImageFilter.blur(sigmaX: 30, sigmaY: 30),
                        child: Opacity(opacity: 0.5, child: OnlineImage(src.id, d.cover, fallbackTitle: '')),
                      ),
                    ),
                    Positioned.fill(
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          gradient: LinearGradient(
                            begin: Alignment.topCenter,
                            end: Alignment.bottomCenter,
                            colors: [Colors.transparent, Theme.of(context).scaffoldBackgroundColor],
                          ),
                        ),
                      ),
                    ),
                    SafeArea(
                      bottom: false,
                      child: Padding(
                        padding: const EdgeInsets.fromLTRB(16, 56, 16, 8),
                        child: src.isVideo
                            ? AspectRatio(
                                aspectRatio: 16 / 9,
                                child: ClipRRect(
                                  borderRadius: BorderRadius.circular(16),
                                  child: Stack(
                                    fit: StackFit.expand,
                                    children: [
                                      OnlineImage(src.id, d.cover, fallbackTitle: d.title),
                                      Center(
                                        child: Material(
                                          color: Colors.black45,
                                          shape: const CircleBorder(),
                                          child: IconButton(
                                            iconSize: 44,
                                            color: Colors.white,
                                            icon: const Icon(Icons.play_arrow_rounded),
                                            onPressed: () => seenIdx >= 0 ? open(seenIdx, seen!.posMs) : open(0, 0),
                                          ),
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              )
                            : Row(
                                crossAxisAlignment: CrossAxisAlignment.end,
                                children: [
                                  SizedBox(
                                    width: 130,
                                    child: AspectRatio(
                                      aspectRatio: 2 / 3,
                                      child: ClipRRect(
                                        borderRadius: BorderRadius.circular(12),
                                        child: OnlineImage(src.id, d.cover, fallbackTitle: d.title),
                                      ),
                                    ),
                                  ),
                                  const SizedBox(width: 16),
                                  Expanded(
                                    child: Text(d.title, style: text.titleLarge?.copyWith(fontWeight: FontWeight.w700)),
                                  ),
                                ],
                              ),
                      ),
                    ),
                  ],
                ),
              ),
              SliverPadding(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
                sliver: SliverList.list(
                  children: [
                    if (src.isVideo) Text(d.title, style: text.titleLarge?.copyWith(fontWeight: FontWeight.w700)),
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 6,
                      runSpacing: 6,
                      children: [
                        for (final m in meta)
                          Container(
                            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                            decoration: BoxDecoration(
                              color: Theme.of(context).colorScheme.surfaceContainerHigh,
                              borderRadius: BorderRadius.circular(8),
                            ),
                            child: Text(m, style: text.bodySmall),
                          ),
                      ],
                    ),
                    const SizedBox(height: 16),
                    SizedBox(
                      height: 48,
                      child: FilledButton.icon(
                        icon: Icon(comic ? Icons.menu_book_rounded : Icons.play_arrow_rounded),
                        label: Text(label, style: const TextStyle(fontSize: 16)),
                        onPressed: () => seenIdx >= 0 ? open(seenIdx, seen!.posMs) : open(0, 0),
                      ),
                    ),
                    if (d.desc.isNotEmpty) ...[const SizedBox(height: 16), _Expandable(d.desc)],
                    if (!solo) ...[
                      const SizedBox(height: 20),
                      Text(comic ? '选话' : '选集', style: text.titleMedium?.copyWith(fontWeight: FontWeight.w600)),
                      if (d.lines.length > 1) ...[
                        const SizedBox(height: 10),
                        Wrap(
                          spacing: 8,
                          runSpacing: 8,
                          children: [
                            for (var i = 0; i < d.lines.length; i++)
                              ChoiceChip(
                                label: Text(d.lines[i].name),
                                selected: i == line,
                                onSelected: (_) => setState(() => _line = i),
                              ),
                          ],
                        ),
                      ],
                      const SizedBox(height: 10),
                      GridView.count(
                        shrinkWrap: true,
                        physics: const NeverScrollableScrollPhysics(),
                        crossAxisCount: 4,
                        mainAxisSpacing: 8,
                        crossAxisSpacing: 8,
                        childAspectRatio: 2.2,
                        children: [
                          for (var i = 0; i < eps.length; i++)
                            Material(
                              color: i == seenIdx
                                  ? Theme.of(context).colorScheme.primary.withValues(alpha: 0.25)
                                  : Theme.of(context).colorScheme.surfaceContainerHigh,
                              borderRadius: BorderRadius.circular(10),
                              child: InkWell(
                                borderRadius: BorderRadius.circular(10),
                                onTap: () => open(i, 0),
                                child: Center(
                                  child: Text(
                                    eps[i].name,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: text.bodySmall,
                                  ),
                                ),
                              ),
                            ),
                        ],
                      ),
                    ],
                    if (more.isNotEmpty) ...[
                      const SizedBox(height: 24),
                      Text('更多来自 ${src.name}', style: text.titleMedium?.copyWith(fontWeight: FontWeight.w600)),
                      const SizedBox(height: 10),
                    ],
                  ],
                ),
              ),
              if (more.isNotEmpty)
                SliverPadding(
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  sliver: SliverGrid.builder(
                    gridDelegate: posterGrid(context, MediaQuery.sizeOf(context).width - 32, wide: src.isVideo),
                    itemCount: more.length,
                    itemBuilder: (_, i) => GestureDetector(
                      onTap: () =>
                          context.push('/online/${Uri.encodeComponent(src.id)}/${Uri.encodeComponent(more[i].id)}'),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          AspectRatio(
                            aspectRatio: src.isVideo ? 16 / 9 : 2 / 3,
                            child: ClipRRect(
                              borderRadius: BorderRadius.circular(12),
                              child: OnlineImage(src.id, more[i].cover, fallbackTitle: more[i].title),
                            ),
                          ),
                          const SizedBox(height: 6),
                          Text(
                            more[i].title,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: text.bodyMedium?.copyWith(height: 1.3, fontWeight: FontWeight.w600),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              SliverToBoxAdapter(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(16, 24, 16, 32),
                  child: Text(
                    '内容来自第三方网站，能不能看、清不清楚取决于对方。',
                    style: text.bodySmall?.copyWith(color: Theme.of(context).colorScheme.onSurfaceVariant),
                  ),
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}

/// 打开播放器或阅读器时带过去的东西。
class OnlineShow {
  OnlineShow({required this.source, required this.id, required this.detail, required this.line});
  final OnlineSource source;
  final String id;
  final OnlineDetail detail;
  final int line;
  List<OnlineEpisode> get episodes => detail.lines[line].episodes;
}

/// 详情页下面的「更多」：用这个片源首页的列表。
final onlineMoreProvider = FutureProvider.autoDispose.family<List<OnlineCard>, String>(
  (ref, src) async => (await ref.watch(onlineBrowserProvider).list(src)).items,
);

class _Expandable extends StatefulWidget {
  const _Expandable(this.text);
  final String text;
  @override
  State<_Expandable> createState() => _ExpandableState();
}

class _ExpandableState extends State<_Expandable> {
  bool _open = false;
  @override
  Widget build(BuildContext context) => GestureDetector(
    onTap: () => setState(() => _open = !_open),
    child: Text(
      widget.text,
      maxLines: _open ? null : 4,
      overflow: _open ? null : TextOverflow.ellipsis,
      style: Theme.of(context).textTheme.bodyMedium
          ?.copyWith(height: 1.5, color: Theme.of(context).colorScheme.onSurfaceVariant),
    ),
  );
}
