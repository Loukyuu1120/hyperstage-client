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

/// 弹幕样式：透明度、字号倍数、速度倍数、占屏幕高度的比例
typedef CommentStyle = ({double opacity, double scale, double speed, double area});

const defaultCommentStyle = (opacity: 1.0, scale: 1.0, speed: 1.0, area: .5);

/// 去掉含屏蔽词的弹幕，不区分大小写
List<Comment> filterComments(List<Comment> items, List<String> block) {
  final words = [
    for (final w in block)
      if (w.trim().isNotEmpty) w.trim().toLowerCase(),
  ];
  if (words.isEmpty) return items;
  return [
    for (final c in items)
      if (!words.any(c.text.toLowerCase().contains)) c,
  ];
}

class CommentLayer extends StatefulWidget {
  const CommentLayer(
    this.player,
    this.comments, {
    super.key,
    this.offset = Duration.zero,
    this.style = defaultCommentStyle,
  });
  final Duration offset;
  final CommentStyle style;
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
        child: Opacity(
          opacity: widget.style.opacity.clamp(.1, 1.0),
          child: CustomPaint(painter: _Comments(widget.player, widget.comments, widget.offset, clock, widget.style)),
        ),
      ),
    );
  }
}

class _Comments extends CustomPainter {
  _Comments(this.player, this.items, this.offset, AnimationController clock, this.style) : super(repaint: clock);
  final Duration offset;
  final CommentStyle style;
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
    final font = 19 * style.scale;
    final line = font * 1.55;
    final life = (8000 / style.speed).round();
    final rows = (size.height * style.area / line).floor().clamp(1, 24);
    final used = <int>{};
    for (var i = low - 1; i >= 0 && used.length < rows && i >= low - 200; i--) {
      final item = items[i];
      final progress = (now - item.ms) / life;
      if (progress >= 1) break;
      final row = i % rows;
      if (!used.add(row)) continue;
      final label = TextPainter(
        text: TextSpan(
          text: item.text,
          style: TextStyle(
            color: Color(item.color),
            fontSize: font,
            fontWeight: FontWeight.w600,
            shadows: const [Shadow(color: Colors.black, blurRadius: 3, offset: Offset(1, 1))],
          ),
        ),
        textDirection: TextDirection.ltr,
        maxLines: 1,
        ellipsis: '…',
      )..layout(maxWidth: size.width);
      label.paint(canvas, Offset(size.width - (size.width + label.width) * progress, 12 + row * line));
      label.dispose();
    }
  }

  @override
  bool shouldRepaint(_Comments old) => true;
}
