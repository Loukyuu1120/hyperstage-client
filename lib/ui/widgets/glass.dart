import 'dart:ui' show ImageFilter;

import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

/// 毛玻璃的底色：跟随主题，或者固定浅色（播放器上的菜单）/深色
enum GlassTone { auto, light, dark }

/// 提高饱和度的颜色矩阵，让透出来的颜色更鲜亮，接近系统毛玻璃的质感
List<double> saturationMatrix(double s) {
  const r = 0.2126, g = 0.7152, b = 0.0722;
  final i = 1 - s;
  return [
    i * r + s, i * g, i * b, 0, 0, //
    i * r, i * g + s, i * b, 0, 0, //
    i * r, i * g, i * b + s, 0, 0, //
    0, 0, 0, 1, 0,
  ];
}

/// 毛玻璃面板：背后的内容模糊并提亮饱和度透出来，外加一圈上亮下暗的高光描边、
/// 顶部一层柔光和外侧的软阴影，层次接近 iOS 的系统材质。
class Glass extends StatelessWidget {
  const Glass({
    super.key,
    required this.child,
    this.radius = 28,
    this.padding = EdgeInsets.zero,
    this.tone = GlassTone.auto,
    this.blur = 30,
    this.shadow = true,
  });
  final Widget child;
  final double radius;
  final EdgeInsets padding;
  final GlassTone tone;
  final double blur;
  final bool shadow;

  static ImageFilter filter(double blur) => ImageFilter.compose(
    outer: ColorFilter.matrix(saturationMatrix(1.8)),
    inner: ImageFilter.blur(sigmaX: blur, sigmaY: blur, tileMode: TileMode.mirror),
  );

  @override
  Widget build(BuildContext context) {
    final dark = switch (tone) {
      GlassTone.auto => Theme.of(context).brightness == Brightness.dark,
      GlassTone.light => false,
      GlassTone.dark => true,
    };
    final shape = BorderRadius.circular(radius);
    Widget panel = ClipRRect(
      borderRadius: shape,
      child: BackdropFilter(
        filter: filter(blur),
        child: CustomPaint(
          foregroundPainter: GlassRimPainter(radius: radius, dark: dark),
          child: DecoratedBox(
            decoration: BoxDecoration(
              borderRadius: shape,
              // 底色淡一些，让背后的颜色透出来；上面再叠一层从上往下渐隐的柔光
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: dark
                    ? const [Color(0x8C2E2E36), Color(0x9E1A1A20)]
                    : const [Color(0xB8FFFFFF), Color(0xA6F4F4F8)],
              ),
            ),
            child: DecoratedBox(
              decoration: BoxDecoration(
                borderRadius: shape,
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.center,
                  colors: [
                    Colors.white.withValues(alpha: dark ? .07 : .35),
                    Colors.white.withValues(alpha: 0),
                  ],
                ),
              ),
              child: Padding(padding: padding, child: child),
            ),
          ),
        ),
      ),
    );
    if (shadow) {
      panel = DecoratedBox(
        decoration: BoxDecoration(
          borderRadius: shape,
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: dark ? .35 : .12),
              blurRadius: 24,
              spreadRadius: -4,
              offset: const Offset(0, 8),
            ),
          ],
        ),
        child: panel,
      );
    }
    return panel;
  }
}

/// 毛玻璃边缘的高光：左上亮、中间淡、右下再微微亮一点，像光打在玻璃边上
class GlassRimPainter extends CustomPainter {
  const GlassRimPainter({required this.radius, required this.dark});
  final double radius;
  final bool dark;

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    final rrect = RRect.fromRectAndRadius(rect.deflate(.5), Radius.circular(radius));
    final paint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1
      ..shader = LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: dark
            ? [
                Colors.white.withValues(alpha: .34),
                Colors.white.withValues(alpha: .06),
                Colors.white.withValues(alpha: .16),
              ]
            : [
                Colors.white.withValues(alpha: .95),
                Colors.white.withValues(alpha: .35),
                Colors.black.withValues(alpha: .08),
              ],
        stops: const [0, .5, 1],
      ).createShader(rect);
    canvas.drawRRect(rrect, paint);
  }

  @override
  bool shouldRepaint(GlassRimPainter old) => old.radius != radius || old.dark != dark;
}

/// 选中项底下那块亮一点的小药丸
LinearGradient _pill(bool dark) => LinearGradient(
  begin: Alignment.topCenter,
  end: Alignment.bottomCenter,
  colors: dark
      ? [Colors.white.withValues(alpha: .16), Colors.white.withValues(alpha: .07)]
      : [Colors.black.withValues(alpha: .05), Colors.black.withValues(alpha: .09)],
);

/// 底栏的一项：选中时图标轻轻放大一下再回来
class _NavLabel extends StatelessWidget {
  const _NavLabel({required this.item, required this.selected, required this.scheme, this.textScale = 1.25});
  final GlassNavItem item;
  final bool selected;
  final ColorScheme scheme;
  final double textScale;

  @override
  Widget build(BuildContext context) {
    final color = selected ? scheme.onSurface : scheme.onSurfaceVariant;
    return Column(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        TweenAnimationBuilder<double>(
          key: ValueKey(selected),
          tween: Tween(begin: selected ? .82 : 1, end: 1),
          duration: const Duration(milliseconds: 380),
          curve: Curves.elasticOut,
          builder: (_, v, child) => Transform.scale(scale: v, child: child),
          child: Icon(selected ? item.selectedIcon : item.icon, size: 24, color: color),
        ),
        const SizedBox(height: 2),
        AnimatedDefaultTextStyle(
          duration: const Duration(milliseconds: 200),
          style: DefaultTextStyle.of(context).style
              .merge(TextStyle(fontSize: 11, fontWeight: selected ? FontWeight.w600 : FontWeight.w400, color: color)),
          child: Text(item.label, textScaler: MediaQuery.textScalerOf(context).clamp(maxScaleFactor: textScale)),
        ),
      ],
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

/// 宽屏（平板、以后的桌面端）时导航改放左边，不占底部
const wideNavBreakpoint = 760.0;

bool useNavRail(BuildContext context) => MediaQuery.sizeOf(context).width >= wideNavBreakpoint;

/// 底栏挡住的高度，列表底部要留出来。宽屏时导航在左边，只留一点边距。
double navInset(BuildContext context) =>
    MediaQuery.viewPaddingOf(context).bottom + (useNavRail(context) ? 24 : GlassNavBar.height + 24);

/// 宽屏用的毛玻璃侧栏，样式和底栏一样
class GlassNavRail extends StatelessWidget {
  const GlassNavRail({super.key, required this.items, required this.index, required this.onTap});
  final List<GlassNavItem> items;
  final int index;
  final ValueChanged<int> onTap;

  static const width = 80.0;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return SafeArea(
      right: false,
      minimum: const EdgeInsets.only(left: 10),
      child: Center(
        child: Glass(
          radius: 30,
          padding: const EdgeInsets.all(5),
          child: SizedBox(
            width: width - 10,
            height: items.length * 68.0 - 4,
            child: Stack(
              children: [
                AnimatedPositioned(
                  top: index * 68.0,
                  left: 0,
                  right: 0,
                  height: 64,
                  duration: const Duration(milliseconds: 420),
                  curve: Curves.easeOutBack,
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      gradient: _pill(Theme.of(context).brightness == Brightness.dark),
                      border: Border.all(color: Colors.white.withValues(alpha: .14), width: .8),
                      borderRadius: BorderRadius.circular(24),
                    ),
                  ),
                ),
                Column(
                  children: [
                    for (var i = 0; i < items.length; i++)
                      Semantics(
                        button: true,
                        selected: i == index,
                        label: items[i].label,
                        child: GestureDetector(
                          behavior: HitTestBehavior.opaque,
                          onTap: () => onTap(i),
                          child: Container(
                            height: 64,
                            width: double.infinity,
                            margin: EdgeInsets.only(top: i == 0 ? 0 : 4),
                            child: _NavLabel(item: items[i], selected: i == index, scheme: scheme, textScale: 1.2),
                          ),
                        ),
                      ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class StageBar extends StatelessWidget implements PreferredSizeWidget {
  const StageBar({super.key, this.overlay = false, this.glass = false});
  final bool overlay;

  /// 页面内容从顶栏下面滚过时，顶栏是一条毛玻璃（配合 Scaffold 的 extendBodyBehindAppBar）
  final bool glass;
  @override
  Size get preferredSize => const Size.fromHeight(56);

  @override
  Widget build(BuildContext context) {
    final bar = _bar(context);
    if (!glass) return bar;
    final dark = Theme.of(context).brightness == Brightness.dark;
    return ClipRect(
      child: BackdropFilter(
        filter: Glass.filter(24),
        child: DecoratedBox(
          decoration: BoxDecoration(
            color: (dark ? const Color(0xFF0D0D11) : Colors.white).withValues(alpha: .72),
            border: Border(
              bottom: BorderSide(color: (dark ? Colors.white : Colors.black).withValues(alpha: .07), width: .6),
            ),
          ),
          child: bar,
        ),
      ),
    );
  }

  Widget _bar(BuildContext context) {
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

/// 毛玻璃样式的底部弹出面板：浮在底部、四角圆、左右留边，上面有一根拖动条
Future<T?> showGlassSheet<T>(BuildContext context, WidgetBuilder builder, {GlassTone tone = GlassTone.auto}) =>
    showModalBottomSheet<T>(
      context: context,
      backgroundColor: Colors.transparent,
      elevation: 0,
      isScrollControlled: true,
      barrierColor: Colors.black38,
      sheetAnimationStyle: const AnimationStyle(
        duration: Duration(milliseconds: 420),
        reverseDuration: Duration(milliseconds: 240),
        curve: Curves.easeOutCubic,
        reverseCurve: Curves.easeInCubic,
      ),
      builder: (c) => SafeArea(
        minimum: const EdgeInsets.fromLTRB(10, 0, 10, 10),
        child: Glass(
          tone: tone,
          radius: 30,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                margin: const EdgeInsets.only(top: 10, bottom: 12),
                width: 36,
                height: 4,
                decoration: BoxDecoration(
                  color: Theme.of(c).colorScheme.onSurfaceVariant.withValues(alpha: .4),
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
              Flexible(child: builder(c)),
            ],
          ),
        ),
      ),
    );
