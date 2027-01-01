import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

class WaveSeek extends StatefulWidget {
  const WaveSeek({super.key, required this.progress, required this.playing, required this.child});
  final double progress;
  final bool playing;
  final Widget child;
  @override
  State<WaveSeek> createState() => _WaveSeekState();
}

class _WaveSeekState extends State<WaveSeek> with SingleTickerProviderStateMixin {
  late final _time = AnimationController(vsync: this, duration: const Duration(milliseconds: 1050));
  void sync() {
    if (widget.playing && !MediaQuery.disableAnimationsOf(context)) {
      if (!_time.isAnimating) _time.repeat();
    } else {
      _time.stop();
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    sync();
  }

  @override
  void didUpdateWidget(WaveSeek oldWidget) {
    super.didUpdateWidget(oldWidget);
    sync();
  }

  @override
  void dispose() {
    _time.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => RepaintBoundary(
    child: CustomPaint(painter: _Wave(widget.progress, _time), child: widget.child),
  );
}

class _Wave extends CustomPainter {
  _Wave(this.progress, this.time) : super(repaint: time);
  final double progress;
  final Animation<double> time;
  @override
  void paint(Canvas canvas, Size size) {
    final length = (size.width - 16) * progress;
    final y = size.height / 2;
    final path = Path()..moveTo(8, y);
    for (double x = 0; x < length; x += 1) {
      final taper = math.min(1.0, math.min(x, length - x) / 7);
      path.lineTo(x + 8, y + 3.4 * taper * math.sin(2 * math.pi * (x / 38 - time.value)));
    }
    canvas.drawPath(
      path,
      Paint()
        ..color = const Color(0xffb4d5ff)
        ..strokeWidth = 3.6
        ..strokeCap = StrokeCap.round
        ..style = PaintingStyle.stroke,
    );
  }

  @override
  bool shouldRepaint(_Wave old) => old.progress != progress || old.time != time;
}
