import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

/// Visual feedback only. The child retains gesture arbitration and semantics.
class WaterTap extends StatefulWidget {
  const WaterTap({super.key, required this.child, this.enabled = true});
  final Widget child;
  final bool enabled;

  @override
  State<WaterTap> createState() => _WaterTapState();
}

class _WaterTapState extends State<WaterTap> with TickerProviderStateMixin {
  late final _wave = AnimationController(vsync: this, duration: const Duration(milliseconds: 490));
  late final _press = AnimationController(vsync: this);
  Offset _origin = Offset.zero;
  int? _pointer;

  void _release(PointerEvent event) {
    if (_pointer != event.pointer) return;
    _pointer = null;
    _press.animateTo(0, duration: const Duration(milliseconds: 320), curve: Curves.easeOutBack);
  }

  @override
  void dispose() {
    _wave.dispose();
    _press.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (!widget.enabled || MediaQuery.disableAnimationsOf(context)) return widget.child;
    return Listener(
      onPointerDown: (event) {
        _pointer = event.pointer;
        _origin = event.localPosition;
        _press.animateTo(1, duration: const Duration(milliseconds: 95), curve: Curves.easeOut);
        _wave.forward(from: 0);
      },
      onPointerUp: _release,
      onPointerCancel: _release,
      child: AnimatedBuilder(
        animation: Listenable.merge([_press, _wave]),
        child: widget.child,
        builder: (_, child) => CustomPaint(
          painter: _WaterPainter(_origin, _wave.value),
          child: Transform.scale(
            transformHitTests: false,
            scale:
                1 -
                .105 * _press.value +
                .036 * math.sin(_wave.value * math.pi * 2 - math.pi) * math.sin(_wave.value * math.pi),
            child: child,
          ),
        ),
      ),
    );
  }
}

class _WaterPainter extends CustomPainter {
  const _WaterPainter(this.origin, this.t);
  final Offset origin;
  final double t;

  @override
  void paint(Canvas canvas, Size size) {
    if (t <= 0 || t >= 1 || size.isEmpty) return;
    final bounds = Offset.zero & size;
    final center = Offset.lerp(origin, bounds.center, Curves.easeOut.transform(t))!;
    final radius = size.shortestSide * (.07 + .49 * Curves.easeOutCubic.transform(t));
    final alpha = math.min(1.0, t * 10) * (1 - t);
    final circle = Rect.fromCircle(center: center, radius: radius);
    canvas.save();
    canvas.clipRRect(RRect.fromRectAndRadius(bounds, Radius.circular(size.shortestSide / 2)));
    canvas.drawCircle(
      center,
      radius,
      Paint()
        ..shader = RadialGradient(
          colors: [
            Colors.white.withValues(alpha: .26 * alpha),
            Colors.white.withValues(alpha: .06 * alpha),
            const Color(0xffc1edff).withValues(alpha: .32 * alpha),
          ],
          stops: const [0, .76, 1],
        ).createShader(circle),
    );
    canvas.drawCircle(
      center,
      radius,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.4 - t
        ..shader = LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            Colors.white.withValues(alpha: .95 * alpha),
            Colors.transparent,
            Colors.white.withValues(alpha: .58 * alpha),
          ],
        ).createShader(circle),
    );
    canvas.restore();
  }

  @override
  bool shouldRepaint(_WaterPainter old) => t != old.t || origin != old.origin;
}
