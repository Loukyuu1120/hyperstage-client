import 'dart:ui' show ImageFilter;

import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

/// 毛玻璃面板：背后的内容模糊透出来。
class Glass extends StatelessWidget {
  const Glass({super.key, required this.child, this.radius = 28, this.padding = EdgeInsets.zero});
  final Widget child;
  final double radius;
  final EdgeInsets padding;

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    return ClipRRect(
      borderRadius: BorderRadius.circular(radius),
      child: BackdropFilter(
        filter: ImageFilter.blur(sigmaX: 24, sigmaY: 24),
        child: Container(
          padding: padding,
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(radius),
            gradient: LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: dark
                  ? [const Color(0xCC23232A), const Color(0xBD16161C)]
                  : [const Color(0xE6FFFFFF), const Color(0xC2F7F7FA)],
            ),
            border: Border.all(color: dark ? const Color(0x26FFFFFF) : const Color(0x14000000), width: 0.8),
          ),
          child: child,
        ),
      ),
    );
  }
}

class GlassNavItem {
  const GlassNavItem(this.icon, this.selectedIcon, this.label);
  final IconData icon;
  final IconData selectedIcon;
  final String label;
}

class GlassNavBar extends StatefulWidget {
  const GlassNavBar({super.key, required this.items, required this.index, required this.onTap});
  final List<GlassNavItem> items;
  final int index;
  final ValueChanged<int> onTap;
  static const height = 64.0;

  @override
  State<GlassNavBar> createState() => _GlassNavBarState();
}

class _GlassNavBarState extends State<GlassNavBar> with SingleTickerProviderStateMixin {
  late final _motion = AnimationController(vsync: this, value: 1, duration: const Duration(milliseconds: 460));
  late double _from = widget.index.toDouble();
  late double _to = widget.index.toDouble();
  double? _drag;
  double _initialLift = 0;

  double get _position => _drag ?? _from + (_to - _from) * Curves.easeOutBack.transform(_motion.value);
  double get _lift {
    if (_drag != null) return 1;
    final t = _motion.value;
    return t < .26
        ? _initialLift + (1 - _initialLift) * Curves.easeOut.transform(t / .26)
        : 1 - Curves.easeInOut.transform((t - .26) / .74);
  }

  void _move(int index) {
    final start = _position;
    _initialLift = _lift;
    _drag = null;
    _from = start;
    _to = index.toDouble();
    if (MediaQuery.disableAnimationsOf(context)) {
      _motion.value = 1;
    } else {
      _motion.forward(from: 0);
    }
  }

  @override
  void didUpdateWidget(GlassNavBar oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.index != widget.index && _to != widget.index) _move(widget.index);
  }

  @override
  void dispose() {
    _motion.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final reduced = MediaQuery.disableAnimationsOf(context);
    final rtl = Directionality.of(context) == TextDirection.rtl;
    final items = widget.items;
    return SafeArea(
      top: false,
      minimum: const EdgeInsets.only(bottom: 8),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12),
        child: SizedBox(
          height: GlassNavBar.height,
          child: LayoutBuilder(
            builder: (_, constraints) {
              final width = constraints.maxWidth - 10;
              final step = width / items.length;
              double slot(double x) => ((rtl ? width - x : x) / step - .5).clamp(0, items.length - 1.0);
              return AnimatedBuilder(
                animation: _motion,
                builder: (_, _) {
                  final position = reduced ? widget.index.toDouble() : _position;
                  final lift = reduced ? 0.0 : _lift;
                  final active = _drag?.round() ?? widget.index;
                  final stretch = (_to - position).abs().clamp(0.0, 1.0);
                  final rest = scheme.onSurface.withValues(alpha: .09);
                  final lensWidth = step * (1 + lift * (.27 + .32 * stretch));
                  final start = ((position + .5) * step - lensWidth / 2).clamp(
                    -9.0,
                    (width - lensWidth + 9).clamp(-9.0, double.infinity),
                  );
                  return Stack(
                    clipBehavior: Clip.none,
                    children: [
                      Positioned.fill(
                        child: Transform.scale(
                          scaleX: 1 + .025 * lift,
                          child: const Glass(radius: 32, child: SizedBox.expand()),
                        ),
                      ),
                      PositionedDirectional(
                        start: start + 5,
                        width: lensWidth,
                        top: 5 - 5 * lift,
                        bottom: 5 - 5 * lift,
                        child: IgnorePointer(
                          child: DecoratedBox(
                            decoration: BoxDecoration(
                              borderRadius: BorderRadius.circular(40),
                              gradient: LinearGradient(
                                begin: Alignment.topLeft,
                                end: Alignment.bottomRight,
                                colors: [
                                  Color.lerp(rest, Colors.white.withValues(alpha: .46), lift)!,
                                  Color.lerp(rest, scheme.surface.withValues(alpha: .08), lift)!,
                                  Color.lerp(rest, scheme.primary.withValues(alpha: .06), lift)!,
                                  Color.lerp(rest, Colors.white.withValues(alpha: .32), lift)!,
                                ],
                                stops: const [0, .26, .78, 1],
                              ),
                              border: Border.all(color: Colors.white.withValues(alpha: .72 * lift), width: 1.1),
                              boxShadow: [
                                BoxShadow(
                                  color: Colors.black.withValues(alpha: .17 * lift),
                                  blurRadius: 10,
                                  offset: const Offset(0, 4),
                                ),
                                BoxShadow(color: scheme.surface.withValues(alpha: .74 * lift), blurRadius: 2),
                              ],
                            ),
                          ),
                        ),
                      ),
                      Positioned.fill(
                        left: 5,
                        right: 5,
                        child: GestureDetector(
                          onHorizontalDragUpdate: (e) => setState(() => _drag = slot(e.localPosition.dx)),
                          onHorizontalDragCancel: () {
                            if (_drag != null) _move(widget.index);
                          },
                          onHorizontalDragEnd: (_) {
                            final next = _drag?.round() ?? widget.index;
                            _move(next);
                            if (next != widget.index) widget.onTap(next);
                          },
                          child: Row(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              for (var i = 0; i < items.length; i++)
                                Expanded(
                                  child: Semantics(
                                    button: true,
                                    selected: active == i,
                                    child: GestureDetector(
                                      behavior: HitTestBehavior.opaque,
                                      onTap: () {
                                        _move(i);
                                        widget.onTap(i);
                                      },
                                      child: Transform.scale(
                                        scale: 1 + lift * .17 * (1 - (position - i).abs()).clamp(0.0, 1.0),
                                        transformHitTests: false,
                                        child: Column(
                                          mainAxisAlignment: MainAxisAlignment.center,
                                          children: [
                                            Icon(
                                              active == i ? items[i].selectedIcon : items[i].icon,
                                              size: 24,
                                              color: active == i ? scheme.primary : scheme.onSurfaceVariant,
                                            ),
                                            const SizedBox(height: 2),
                                            Text(
                                              items[i].label,
                                              textScaler: MediaQuery.textScalerOf(context).clamp(maxScaleFactor: 1.25),
                                              style: TextStyle(
                                                fontSize: 11,
                                                fontWeight: active == i ? FontWeight.w600 : FontWeight.w400,
                                                color: active == i ? scheme.primary : scheme.onSurfaceVariant,
                                              ),
                                            ),
                                          ],
                                        ),
                                      ),
                                    ),
                                  ),
                                ),
                            ],
                          ),
                        ),
                      ),
                    ],
                  );
                },
              );
            },
          ),
        ),
      ),
    );
  }
}

/// 底栏挡住的高度，列表底部要留出来。
double navInset(BuildContext context) => MediaQuery.viewPaddingOf(context).bottom + GlassNavBar.height + 24;

class StageBar extends StatelessWidget implements PreferredSizeWidget {
  const StageBar({super.key, this.overlay = false});
  final bool overlay;
  @override
  Size get preferredSize => const Size.fromHeight(56);

  @override
  Widget build(BuildContext context) {
    final color = overlay ? Colors.white : Theme.of(context).colorScheme.onSurface;
    return SafeArea(
      bottom: false,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16),
        child: SizedBox(
          height: 56,
          child: Row(
            children: [
              ClipRRect(
                borderRadius: BorderRadius.circular(9),
                child: Image.asset('assets/logo.png', width: 30, height: 30),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  'HyperStage',
                  style: TextStyle(color: color, fontWeight: FontWeight.w700, fontSize: 16, letterSpacing: 0.4),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              IconButton.filledTonal(
                tooltip: '搜索',
                onPressed: () => context.push('/search'),
                style: IconButton.styleFrom(
                  backgroundColor: overlay ? Colors.black26 : color.withValues(alpha: .06),
                  foregroundColor: color,
                  side: BorderSide(color: color.withValues(alpha: .12)),
                ),
                icon: const Icon(Icons.search_rounded, size: 21),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class Panel extends StatelessWidget {
  const Panel({super.key, required this.child});
  final Widget child;
  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Material(
      color: scheme.surfaceContainer,
      clipBehavior: Clip.antiAlias,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(18),
        side: BorderSide(color: scheme.outlineVariant),
      ),
      child: child,
    );
  }
}
