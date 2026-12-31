import 'dart:ui' show ImageFilter;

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
                  ? [const Color(0x33FFFFFF), const Color(0x14FFFFFF)]
                  : [const Color(0xCCFFFFFF), const Color(0x99FFFFFF)],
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
        padding: const EdgeInsets.symmetric(horizontal: 16),
        child: Glass(
          radius: height / 2,
          padding: const EdgeInsets.all(5),
          child: SizedBox(
            height: height - 10,
            child: Row(children: [
              for (var i = 0; i < items.length; i++)
                Expanded(
                  child: GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTap: () => onTap(i),
                    child: AnimatedContainer(
                      duration: const Duration(milliseconds: 220),
                      curve: Curves.easeOut,
                      decoration: BoxDecoration(
                        color: i == index ? scheme.primary.withValues(alpha: 0.22) : Colors.transparent,
                        borderRadius: BorderRadius.circular((height - 10) / 2),
                      ),
                      child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
                        Icon(i == index ? items[i].selectedIcon : items[i].icon,
                            size: 24, color: i == index ? scheme.primary : scheme.onSurface),
                        const SizedBox(height: 2),
                        Text(items[i].label,
                            style: TextStyle(
                              fontSize: 11,
                              fontWeight: i == index ? FontWeight.w600 : FontWeight.w400,
                              color: i == index ? scheme.primary : scheme.onSurface,
                            )),
                      ]),
                    ),
                  ),
                ),
            ]),
          ),
        ),
      ),
    );
  }
}

/// 底栏挡住的高度，列表底部要留出来。
double navInset(BuildContext context) => MediaQuery.paddingOf(context).bottom + 24;
