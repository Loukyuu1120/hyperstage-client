import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import 'glass.dart';

/// 顶边跟随视口，底边跟随正文。封面按可见高度重新裁切，片名独立滚动。
class DetailBackdrop extends StatelessWidget {
  const DetailBackdrop({super.key, required this.image, this.foreground, this.portrait = false});
  final bool portrait;
  final Widget image;
  final Widget? foreground;

  static const physics = BouncingScrollPhysics(parent: AlwaysScrollableScrollPhysics());

  @override
  Widget build(BuildContext context) {
    final size = MediaQuery.sizeOf(context);
    final height = portrait
        ? (size.width * 1.43).clamp(240.0, (size.height * .59).clamp(240.0, 760.0))
        : (size.width * 1.06).clamp(280.0, size.height.clamp(280.0, 500.0));
    final scroll = Scrollable.of(context).position;
    final surface = Theme.of(context).scaffoldBackgroundColor;
    final reduced = MediaQuery.disableAnimationsOf(context);
    return SizedBox(
      height: height,
      child: AnimatedBuilder(
        animation: scroll,
        child: IgnorePointer(
          child: ClipRect(
            child: Stack(
              fit: StackFit.expand,
              children: [
                // 进详情页时封面从微微放大慢慢退到原大，像镜头推开
                if (reduced)
                  image
                else
                  TweenAnimationBuilder<double>(
                    tween: Tween(begin: 1.08, end: 1),
                    duration: const Duration(milliseconds: 1400),
                    curve: Curves.easeOutCubic,
                    builder: (_, v, child) => Transform.scale(scale: v, child: child),
                    child: image,
                  ),
                const DecoratedBox(
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.topCenter,
                      end: Alignment.bottomCenter,
                      colors: [Colors.black38, Colors.transparent],
                      stops: [0, .34],
                    ),
                  ),
                ),
                Positioned(
                  left: 0,
                  right: 0,
                  bottom: 0,
                  height: portrait ? height * .53 : 110,
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment.topCenter,
                        end: Alignment.bottomCenter,
                        colors: [
                          surface.withValues(alpha: 0),
                          surface.withValues(alpha: .22),
                          surface.withValues(alpha: .9),
                          surface,
                        ],
                        stops: portrait ? const [0, .42, .92, 1] : const [0, .32, .78, 1],
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
        builder: (context, child) {
          final y = scroll.hasPixels ? scroll.pixels : 0.0;
          final top = reduced && y > 0 ? 0.0 : y.clamp(-double.infinity, height - 1);
          return Stack(
            clipBehavior: Clip.none,
            children: [
              Positioned(left: 0, right: 0, top: top, bottom: 0, child: child!),
              if (foreground != null) Positioned.fill(child: foreground!),
            ],
          );
        },
      ),
    );
  }
}

AppBar detailBar(
  BuildContext context, {
  required VoidCallback refresh,
  required String? title,
  VoidCallback? search,
  VoidCallback? more,
}) {
  final ink = Theme.of(context).colorScheme.onSurface;
  return AppBar(
    automaticallyImplyLeading: false,
    backgroundColor: Colors.transparent,
    scrolledUnderElevation: 0,
    elevation: 0,
    leadingWidth: 72,
    leading: Center(
      child: Glass(
        child: IconButton(
          tooltip: '返回',
          color: ink,
          icon: const Icon(Icons.arrow_back_ios_new_rounded, size: 19),
          onPressed: () => Navigator.of(context).maybePop(),
        ),
      ),
    ),
    actions: [
      Glass(
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (search != null)
              IconButton(tooltip: '搜索', color: ink, onPressed: search, icon: const Icon(Icons.search_rounded)),
            if (more != null)
              IconButton(
                tooltip: '更多',
                icon: Icon(Icons.more_horiz, color: ink),
                onPressed: more,
              )
            else
              PopupMenuButton<String>(
                tooltip: '更多',
                icon: Icon(Icons.more_horiz, color: ink),
                position: PopupMenuPosition.under,
                onSelected: (value) async {
                  if (value == 'refresh') {
                    refresh();
                    return;
                  }
                  if (title == null) return;
                  await Clipboard.setData(ClipboardData(text: title));
                  if (context.mounted) {
                    ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('已复制片名')));
                  }
                },
                itemBuilder: (_) => [
                  if (title != null) const PopupMenuItem(value: 'copy', child: Text('复制片名')),
                  const PopupMenuItem(value: 'refresh', child: Text('刷新详情')),
                ],
              ),
          ],
        ),
      ),
      const SizedBox(width: 14),
    ],
  );
}
