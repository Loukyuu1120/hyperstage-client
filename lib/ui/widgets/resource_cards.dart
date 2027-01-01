import 'package:material_ui/material_ui.dart';

import '../../api/media_marks.dart';
import 'glass.dart';
import 'media_marks.dart';

class ResourceCards extends StatefulWidget {
  const ResourceCards(this.sources, this.active, this.choose, {super.key, this.panel = false, this.server});
  final List<Map> sources;
  final String? active, server;
  final ValueChanged<int> choose;
  final bool panel;
  @override
  State<ResourceCards> createState() => _ResourceCardsState();
}

class _ResourceCardsState extends State<ResourceCards> {
  String? filter;
  @override
  Widget build(BuildContext context) {
    final sources = widget.sources;
    final marks = [for (final s in sources) sourceMarks(s)];
    final resolutions = marks.expand((m) => m).where((m) => RegExp(r'^\d+[KP]$').hasMatch(m)).toSet();
    final current = resolutions.contains(filter) ? filter : null;
    final color = Theme.of(context).colorScheme;
    Widget card(int i) {
      final s = sources[i];
      final selected = widget.active == null ? i == 0 : s['Id']?.toString() == widget.active;
      final bytes = num.tryParse('${s['Size']}');
      final bits = num.tryParse('${s['Bitrate'] ?? s['BitRate']}');
      final name = s['Name']?.toString();
      final info = [
        if (bytes != null && bytes > 0)
          bytes >= 1073741824
              ? '${(bytes / 1073741824).toStringAsFixed(2)} GB'
              : '${(bytes / 1048576).toStringAsFixed(1)} MB',
        if (bits != null && bits > 0) '${(bits / 1000000).toStringAsFixed(2)} Mbps',
      ];
      final range = marks[i].where((m) => RegExp('HDR|SDR|Dolby Vision|HLG').hasMatch(m)).firstOrNull;
      return Semantics(
        selected: selected,
        button: true,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: () => widget.choose(i),
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 180),
            width: widget.panel ? double.infinity : 218,
            margin: const EdgeInsets.only(right: 10, bottom: 10),
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(21),
              color: color.onSurface.withValues(alpha: selected ? .10 : .045),
              border: Border.all(color: color.onSurface.withValues(alpha: selected ? .74 : .16)),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        range ?? s['Container']?.toString().toUpperCase() ?? '资源 ${i + 1}',
                        style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
                      ),
                    ),
                    Icon(
                      selected ? Icons.check_circle : Icons.radio_button_unchecked,
                      size: 17,
                      color: selected ? const Color(0xff83c733) : color.outline,
                    ),
                  ],
                ),
                const SizedBox(height: 7),
                Text(
                  name != null && name.isNotEmpty ? name : '版本 ${i + 1}',
                  maxLines: widget.panel ? 3 : 1,
                  overflow: TextOverflow.ellipsis,
                ),
                if (info.isNotEmpty)
                  Text(info.join('  ·  '), style: TextStyle(color: color.onSurfaceVariant, fontSize: 12)),
                if (widget.server != null)
                  Text(
                    widget.server!,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontSize: 12),
                  ),
                if (marks[i].isNotEmpty) MediaMarks(marks[i], compact: true),
              ],
            ),
          ),
        ),
      );
    }

    final cards = [
      for (var i = 0; i < sources.length; i++)
        if (current == null || marks[i].contains(current)) card(i),
    ];
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            const Text('播放资源', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 17)),
            const SizedBox(width: 12),
            Expanded(
              child: SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: Row(
                  children: [
                    for (final r in resolutions)
                      Padding(
                        padding: const EdgeInsets.only(right: 6),
                        child: FilterChip(
                          label: Text(r),
                          selected: current == r,
                          onSelected: (v) => setState(() => filter = v ? r : null),
                        ),
                      ),
                  ],
                ),
              ),
            ),
            if (widget.panel)
              IconButton(tooltip: '关闭', onPressed: () => Navigator.pop(context), icon: const Icon(Icons.close)),
          ],
        ),
        const SizedBox(height: 10),
        if (widget.panel)
          Flexible(child: ListView(shrinkWrap: true, children: cards))
        else
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: cards),
          ),
      ],
    );
  }
}

Future<int?> resourcePanel(BuildContext context, List<Map> sources, String? active, String? server) =>
    showGeneralDialog<int>(
      context: context,
      barrierDismissible: true,
      barrierLabel: '关闭',
      barrierColor: Colors.black38,
      transitionDuration: const Duration(milliseconds: 260),
      transitionBuilder: (_, animation, _, child) => SlideTransition(
        position: Tween(
          begin: const Offset(1, 0),
          end: Offset.zero,
        ).animate(CurvedAnimation(parent: animation, curve: Curves.easeOutCubic)),
        child: child,
      ),
      pageBuilder: (ctx, _, _) => SafeArea(
        child: Align(
          alignment: Alignment.centerRight,
          child: Padding(
            padding: const EdgeInsets.all(10),
            child: SizedBox(
              width: 380,
              child: Material(
                type: MaterialType.transparency,
                child: Glass(
                  radius: 28,
                  padding: const EdgeInsets.fromLTRB(16, 8, 6, 8),
                  child: ResourceCards(sources, active, (i) => Navigator.pop(ctx, i), panel: true, server: server),
                ),
              ),
            ),
          ),
        ),
      ),
    );
