import 'dart:ui' show ImageFilter;

import 'package:material_ui/material_ui.dart';

import '../../api/models.dart';

class EpisodeChoice {
  const EpisodeChoice(this.label, this.selected, this.onTap, this.image, {this.details = ''});
  final String label, details;
  final bool selected;
  final VoidCallback onTap;
  final Widget image;
}

String episodeLabel(BaseItem item) {
  String code(String tag, int? n) => n == null ? '' : '$tag${n.toString().padLeft(2, '0')}';
  return '${code("S", item.parentIndexNumber)}${code("E", item.indexNumber)} ${item.name}'.trim();
}

String episodeDetails(BaseItem item, MediaSource? source) {
  final raw = item.raw;
  final media = source?.raw ?? (raw['MediaSources'] as List?)?.whereType<Map>().firstOrNull;
  final streams = (media?['MediaStreams'] ?? raw['MediaStreams']) as List?;
  final video = streams?.whereType<Map>().where((s) => s['Type'] == 'Video').firstOrNull;
  final height = (video?['Height'] as num?)?.toInt();
  final size = (media?['Size'] ?? raw['Size']) as num?;
  final seconds = (item.runTimeTicks ?? (media?['RunTimeTicks'] as num?)?.toInt() ?? 0) ~/ 10000000;
  String two(int n) => n.toString().padLeft(2, '0');
  return [
    if (height != null && height > 0) '${height}P',
    if (seconds > 0) [if (seconds >= 3600) '${seconds ~/ 3600}', two(seconds ~/ 60 % 60), two(seconds % 60)].join(':'),
    if (size != null && size > 0)
      size >= 1073741824 ? '${(size / 1073741824).toStringAsFixed(2)}G' : '${(size / 1048576).round()}M',
  ].join(' · ');
}

class EpisodePanel extends StatefulWidget {
  const EpisodePanel(this.items, this.close, {super.key});
  final List<EpisodeChoice> items;
  final VoidCallback close;
  @override
  State<EpisodePanel> createState() => _EpisodePanelState();
}

class _EpisodePanelState extends State<EpisodePanel> {
  ScrollController? scroll;
  @override
  void dispose() {
    scroll?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (popped, _) {
        if (!popped) widget.close();
      },
      child: Stack(
        fit: StackFit.expand,
        children: [
          GestureDetector(behavior: HitTestBehavior.opaque, onTap: widget.close),
          SafeArea(
            minimum: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
            child: LayoutBuilder(
              builder: (context, box) {
                final width = (box.maxWidth * .35).clamp(320.0, 416.0).clamp(0.0, box.maxWidth);
                final scale = MediaQuery.textScalerOf(context).scale(14) / 14;
                final extent = 78.0 * scale.clamp(1.0, 1.35);
                final index = widget.items.indexWhere((e) => e.selected);
                final offset = ((index + .5) * extent - (box.maxHeight - 14) / 2).clamp(
                  0.0,
                  (widget.items.length * extent + 14 - box.maxHeight).clamp(0.0, double.infinity),
                );
                scroll ??= ScrollController(initialScrollOffset: offset);
                return Align(
                  alignment: Alignment.centerRight,
                  child: TweenAnimationBuilder<double>(
                    duration: const Duration(milliseconds: 220),
                    curve: Curves.easeOutCubic,
                    tween: Tween(begin: 1, end: 0),
                    builder: (_, v, child) => Transform.translate(offset: Offset(v * (width + 64), 0), child: child),
                    child: Container(
                      width: width,
                      clipBehavior: Clip.antiAlias,
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(26),
                        boxShadow: const [BoxShadow(color: Color(0x24000000), blurRadius: 20)],
                      ),
                      child: BackdropFilter(
                        filter: ImageFilter.blur(sigmaX: 24, sigmaY: 24),
                        child: DecoratedBox(
                          decoration: BoxDecoration(
                            color: const Color(0xB8FFF9F0),
                            borderRadius: BorderRadius.circular(26),
                            border: Border.all(color: Colors.white54),
                          ),
                          child: MediaQuery.withClampedTextScaling(
                            maxScaleFactor: 1.35,
                            child: ListView.builder(
                              controller: scroll,
                              padding: const EdgeInsets.all(7),
                              itemExtent: extent,
                              itemCount: widget.items.length,
                              itemBuilder: (_, i) => _row(widget.items[i], width),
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
        ],
      ),
    );
  }

  Widget _row(EpisodeChoice item, double width) {
    return Semantics(
      selected: item.selected,
      button: true,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: () {
          widget.close();
          if (!item.selected) item.onTap();
        },
        child: Container(
          margin: const EdgeInsets.symmetric(vertical: 1),
          padding: const EdgeInsets.all(5),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(20),
            border: item.selected
                ? Border.all(color: Colors.white, width: 2.2, strokeAlign: BorderSide.strokeAlignOutside)
                : null,
          ),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(14),
            child: ColoredBox(
              color: item.selected ? const Color(0x26000000) : const Color(0x40FFFFFF),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  SizedBox(width: width * .285, child: item.image),
                  Expanded(
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 7),
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            item.label,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              color: Color(0xFF272320),
                              fontSize: 14,
                              height: 1.24,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          if (item.details.isNotEmpty) ...[
                            const SizedBox(height: 3),
                            Text(
                              item.details,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                color: Color(0xB32A2521),
                                fontSize: 13,
                                height: 1.2,
                                fontWeight: FontWeight.w500,
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
