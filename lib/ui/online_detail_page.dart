import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../api/online.dart';
import '../state/session.dart';
import 'online_page.dart';
import 'online_player_page.dart';
import 'online_reader_page.dart';
import 'widgets/common.dart';

final onlineDetailProvider = FutureProvider.autoDispose.family<OnlineDetail, ({String src, String id})>(
    (ref, k) => requireClient(ref).onlineDetail(k.src, k.id));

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
    final c = ref.watch(clientProvider)!;
    final text = Theme.of(context).textTheme;

    return Scaffold(
      appBar: AppBar(),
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
            Navigator.of(context)
                .push(MaterialPageRoute<void>(
                    builder: (_) => comic
                        ? OnlineReaderPage(show: args, index: i)
                        : OnlinePlayerPage(show: args, index: i, startMs: posMs)))
                .then((_) => ref.invalidate(onlineHistoryProvider));
          }

          final label = seen != null
              ? (solo ? '接着看' : '接着看 ${seen.epName}')
              : comic
                  ? (solo ? '看图' : '从头看')
                  : (solo ? '播放' : '从头播放');

          return ListView(padding: const EdgeInsets.all(16), children: [
            Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              SizedBox(
                width: src.isVideo ? 180 : 110,
                child: AspectRatio(
                  aspectRatio: src.isVideo ? 16 / 9 : 2 / 3,
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(8),
                    child: NetImage(d.cover == null ? null : c.onlineImage(src.id, d.cover!)),
                  ),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(d.title, style: text.titleLarge),
                  const SizedBox(height: 4),
                  Text(
                    [src.name, d.remarks, if (!solo) '${eps.length} ${comic ? '话' : '集'}']
                        .where((x) => x.isNotEmpty)
                        .join(' · '),
                    style: text.bodySmall,
                  ),
                  const SizedBox(height: 12),
                  FilledButton.icon(
                    icon: Icon(comic ? Icons.menu_book : Icons.play_arrow),
                    label: Text(label),
                    onPressed: () => seenIdx >= 0 ? open(seenIdx, seen!.posMs) : open(0, 0),
                  ),
                ]),
              ),
            ]),
            if (d.desc.isNotEmpty) ...[const SizedBox(height: 16), Text(d.desc, style: text.bodyMedium)],
            if (!solo) ...[
              if (d.lines.length > 1) ...[
                const SizedBox(height: 16),
                Wrap(spacing: 8, runSpacing: 8, children: [
                  for (var i = 0; i < d.lines.length; i++)
                    ChoiceChip(
                      label: Text(d.lines[i].name),
                      selected: i == line,
                      onSelected: (_) => setState(() => _line = i),
                    ),
                ]),
              ],
              const SizedBox(height: 16),
              Wrap(spacing: 8, runSpacing: 8, children: [
                for (var i = 0; i < eps.length; i++)
                  i == seenIdx
                      ? FilledButton.tonal(onPressed: () => open(i, 0), child: Text(eps[i].name))
                      : OutlinedButton(onPressed: () => open(i, 0), child: Text(eps[i].name)),
              ]),
            ],
            const SizedBox(height: 24),
            Text('内容来自第三方网站，能不能看、清不清楚取决于对方。', style: text.bodySmall),
          ]);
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
