import 'package:material_ui/material_ui.dart';
import 'package:media_kit/media_kit.dart';
import 'package:xml/xml.dart';

import '../../api/danmu.dart';

List<Comment> parseComments(String xml) {
  final result = <Comment>[];
  for (final node in XmlDocument.parse(xml).findAllElements('d')) {
    final fields = node.getAttribute('p')?.split(',');
    if (fields == null) continue;
    final time = double.tryParse(fields.first);
    final text = node.innerText.trim();
    if (time == null || !time.isFinite || time < 0 || time > 864000 || text.isEmpty) {
      continue;
    }
    final color = fields.length > 3 ? int.tryParse(fields[3]) : null;
    result.add((ms: (time * 1000).round(), text: text, color: 0xff000000 | (color ?? 0xffffff)));
  }
  return result..sort((a, b) => a.ms.compareTo(b.ms));
}

class CommentLayer extends StatefulWidget {
  const CommentLayer(this.player, this.comments, {super.key, this.offset = Duration.zero});
  final Duration offset;
  final Player player;
  final List<Comment> comments;
  @override
  State<CommentLayer> createState() => _CommentLayerState();
}

class _CommentLayerState extends State<CommentLayer> with SingleTickerProviderStateMixin {
  late final AnimationController clock = AnimationController(vsync: this, duration: const Duration(seconds: 1));
  @override
  void dispose() {
    clock.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final state = widget.player.state;
    if (state.playing && !state.buffering) {
      if (!clock.isAnimating) clock.repeat();
    } else {
      clock.stop();
    }
    return IgnorePointer(
      child: RepaintBoundary(
        child: CustomPaint(painter: _Comments(widget.player, widget.comments, widget.offset, clock)),
      ),
    );
  }
}

class _Comments extends CustomPainter {
  _Comments(this.player, this.items, this.offset, AnimationController clock) : super(repaint: clock);
  final Duration offset;
  final Player player;
  final List<Comment> items;
  final elapsed = Stopwatch();
  int last = -1;
  @override
  void paint(Canvas canvas, Size size) {
    final state = player.state;
    final pos = (state.position + offset).inMilliseconds;
    if (last != pos) {
      last = pos;
      elapsed
        ..reset()
        ..start();
    }
    final now = pos + (state.playing && !state.buffering ? elapsed.elapsedMilliseconds.clamp(0, 250) * state.rate : 0);
    var low = 0, high = items.length;
    while (low < high) {
      final mid = (low + high) ~/ 2;
      if (items[mid].ms <= now) {
        low = mid + 1;
      } else {
        high = mid;
      }
    }
    final rows = (size.height * .5 / 30).floor().clamp(1, 12);
    final used = <int>{};
    for (var i = low - 1; i >= 0 && used.length < rows && i >= low - 100; i--) {
      final item = items[i];
      final progress = (now - item.ms) / 8000;
      if (progress >= 1) break;
      final row = i % rows;
      if (!used.add(row)) continue;
      final label = TextPainter(
        text: TextSpan(
          text: item.text,
          style: TextStyle(
            color: Color(item.color),
            fontSize: 19,
            fontWeight: FontWeight.w600,
            shadows: const [Shadow(color: Colors.black, blurRadius: 3, offset: Offset(1, 1))],
          ),
        ),
        textDirection: TextDirection.ltr,
        maxLines: 1,
        ellipsis: '…',
      )..layout(maxWidth: size.width);
      label.paint(canvas, Offset(size.width - (size.width + label.width) * progress, 12 + row * 30.0));
      label.dispose();
    }
  }

  @override
  bool shouldRepaint(_Comments old) => true;
}
