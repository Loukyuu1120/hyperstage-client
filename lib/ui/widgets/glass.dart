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

/// 浮在页面上的毛玻璃底栏，选中的那一项有一块亮一点的底。
class GlassNavBar extends StatelessWidget {
  const GlassNavBar({super.key, required this.items, required this.index, required this.onTap});
  final List<GlassNavItem> items;
  final int index;
  final ValueChanged<int> onTap;

  static const height = 64.0;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return SafeArea(
      top: false,
      minimum: const EdgeInsets.only(bottom: 8),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12),
        child: Glass(
          radius: height / 2,
          padding: const EdgeInsets.all(5),
          child: SizedBox(
            height: height - 10,
            child: Row(
              children: [
                for (var i = 0; i < items.length; i++)
                  Expanded(
                    child: GestureDetector(
                      behavior: HitTestBehavior.opaque,
                      onTap: () => onTap(i),
                      child: AnimatedContainer(
                        duration: const Duration(milliseconds: 220),
                        curve: Curves.easeOut,
                        decoration: BoxDecoration(
                          color: i == index ? scheme.onSurface.withValues(alpha: 0.09) : Colors.transparent,
                          borderRadius: BorderRadius.circular((height - 10) / 2),
                        ),
                        child: Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            Icon(
                              i == index ? items[i].selectedIcon : items[i].icon,
                              size: 24,
                              color: i == index ? scheme.onSurface : scheme.onSurfaceVariant,
                            ),
                            const SizedBox(height: 2),
                            Text(
                              items[i].label,
                              textScaler: MediaQuery.textScalerOf(context).clamp(maxScaleFactor: 1.25),
                              style: TextStyle(
                                fontSize: 11,
                                fontWeight: i == index ? FontWeight.w600 : FontWeight.w400,
                                color: i == index ? scheme.onSurface : scheme.onSurfaceVariant,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
              ],
            ),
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
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                for (var i = 0; i < items.length; i++)
                  Semantics(
                    button: true,
                    selected: i == index,
                    label: items[i].label,
                    child: GestureDetector(
                      behavior: HitTestBehavior.opaque,
                      onTap: () => onTap(i),
                      child: AnimatedContainer(
                        duration: const Duration(milliseconds: 220),
                        curve: Curves.easeOut,
                        height: 64,
                        width: double.infinity,
                        margin: EdgeInsets.only(top: i == 0 ? 0 : 4),
                        decoration: BoxDecoration(
                          color: i == index ? scheme.onSurface.withValues(alpha: 0.09) : Colors.transparent,
                          borderRadius: BorderRadius.circular(24),
                        ),
                        child: Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            Icon(
                              i == index ? items[i].selectedIcon : items[i].icon,
                              size: 25,
                              color: i == index ? scheme.onSurface : scheme.onSurfaceVariant,
                            ),
                            const SizedBox(height: 3),
                            Text(
                              items[i].label,
                              textScaler: MediaQuery.textScalerOf(context).clamp(maxScaleFactor: 1.2),
                              style: TextStyle(
                                fontSize: 11,
                                fontWeight: i == index ? FontWeight.w600 : FontWeight.w400,
                                color: i == index ? scheme.onSurface : scheme.onSurfaceVariant,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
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
