import 'dart:async';

import 'item_actions.dart';
import '../player_page.dart';
import 'playback_host.dart';

import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../api/models.dart';
import '../../api/media_marks.dart';
import '../../state/session.dart';

/// 带鉴权头的网络图片。打不开时自动重试一次，还不行就显示片名（和网页端一样）。
class NetImage extends ConsumerStatefulWidget {
  const NetImage(
    this.url, {
    super.key,
    this.fit = BoxFit.cover,
    this.placeholderIcon = Icons.movie_outlined,
    this.fallbackTitle,
    this.hideOnError = false,
    this.fallback,
  });
  final bool hideOnError;
  final Widget? fallback;
  final String? url;
  final BoxFit fit;
  final IconData placeholderIcon;
  final String? fallbackTitle;

  @override
  ConsumerState<NetImage> createState() => _NetImageState();
}

class _NetImageState extends ConsumerState<NetImage> {
  int _attempt = 0;

  @override
  void didUpdateWidget(NetImage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.url != widget.url) _attempt = 0;
  }

  Widget _placeholder(BuildContext context, {bool failed = false}) {
    if (failed && widget.fallback != null) return widget.fallback!;
    if (widget.hideOnError) return const SizedBox.shrink();
    final t = widget.fallbackTitle;
    final hue = ((t ?? widget.url ?? '').hashCode % 360).abs().toDouble();
    return Container(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            HSLColor.fromAHSL(1, hue, 0.35, 0.22).toColor(),
            HSLColor.fromAHSL(1, (hue + 40) % 360, 0.35, 0.12).toColor(),
          ],
        ),
      ),
      alignment: Alignment.center,
      padding: const EdgeInsets.all(10),
      child: failed && t != null && t.isNotEmpty
          ? Text(
              t,
              maxLines: 4,
              overflow: TextOverflow.ellipsis,
              textAlign: TextAlign.center,
              style: const TextStyle(color: Colors.white70, fontSize: 13, height: 1.3),
            )
          : Icon(widget.placeholderIcon, color: Colors.white24),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (widget.url == null) return _placeholder(context, failed: true);
    final headers = ref.watch(clientProvider)?.mediaHeaders;
    return CachedNetworkImage(
      key: ValueKey('${widget.url}#$_attempt'),
      imageUrl: widget.url!,
      cacheKey: _attempt == 0 ? null : '${widget.url}#$_attempt',
      httpHeaders: headers,
      fit: widget.fit,
      fadeInDuration: const Duration(milliseconds: 180),
      placeholder: (c, _) => _placeholder(c),
      errorWidget: (c, _, _) {
        if (_attempt == 0) {
          final url = widget.url;
          Future.delayed(const Duration(milliseconds: 1500), () {
            if (mounted && widget.url == url) setState(() => _attempt = 1);
          });
          return _placeholder(c);
        }
        return _placeholder(c, failed: true);
      },
    );
  }
}

const accentRed = Color(0xFFFF3949);

/// 当前主题色里较浓的那一档，用在角标、进度条这类白字或细条上
class StageAccent extends ThemeExtension<StageAccent> {
  const StageAccent(this.strong);
  final Color strong;

  static Color of(BuildContext context) => Theme.of(context).extension<StageAccent>()?.strong ?? accentRed;

  @override
  StageAccent copyWith({Color? strong}) => StageAccent(strong ?? this.strong);

  @override
  StageAccent lerp(StageAccent? other, double t) =>
      other == null ? this : StageAccent(Color.lerp(strong, other.strong, t)!);
}

class SectionTitle extends StatelessWidget {
  const SectionTitle(this.title, {super.key, this.onMore, this.trailing});
  final String title;
  final VoidCallback? onMore;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 20, 16, 10),
      child: Row(
        children: [
          Expanded(
            child: Text(
              title,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700),
            ),
          ),
          ?trailing,
          if (onMore != null)
            InkWell(
              onTap: onMore,
              borderRadius: BorderRadius.circular(12),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
                child: Row(
                  children: [
                    Text('更多', style: TextStyle(fontSize: 13, color: Theme.of(context).colorScheme.onSurfaceVariant)),
                    const Icon(Icons.chevron_right_rounded, size: 17),
                  ],
                ),
              ),
            ),
        ],
      ),
    );
  }
}

double captionHeight(BuildContext context) => 14 + MediaQuery.textScalerOf(context).scale(14) * 2.8;

SliverGridDelegate posterGrid(BuildContext context, double available, {bool wide = false}) {
  final cols = wide
      ? (available / 200).round().clamp(2, 6)
      : available < 270
      ? 2
      : (available / 125).round().clamp(3, 8);
  final w = (available - (cols - 1) * 12) / cols;
  return SliverGridDelegateWithFixedCrossAxisCount(
    crossAxisCount: cols,
    crossAxisSpacing: 12,
    mainAxisSpacing: 10,
    mainAxisExtent: w * (wide ? 9 / 16 : 1.5) + captionHeight(context),
  );
}

/// 列表项进场：从下面一点点浮上来并淡入。前一屏的项目按顺序错开一点点出现，
/// 往下滚出来的项目直接淡入，不用等。
class EntryFade extends StatefulWidget {
  const EntryFade({super.key, required this.index, required this.child});
  final int index;
  final Widget child;

  static const stagger = Duration(milliseconds: 28);
  static const duration = Duration(milliseconds: 380);

  @override
  State<EntryFade> createState() => _EntryFadeState();
}

class _EntryFadeState extends State<EntryFade> with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(vsync: this, duration: EntryFade.duration);
  late final Animation<double> _t = CurvedAnimation(parent: _c, curve: Curves.easeOutCubic);
  Timer? _delay;

  @override
  void initState() {
    super.initState();
    // 系统开了「减少动态效果」时直接显示
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      if (MediaQuery.maybeDisableAnimationsOf(context) == true) {
        _c.value = 1;
        return;
      }
      final i = widget.index;
      if (i < 12) {
        _delay = Timer(EntryFade.stagger * i, () => mounted ? _c.forward() : null);
      } else {
        _c.forward();
      }
    });
  }

  @override
  void dispose() {
    _delay?.cancel();
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: _t,
    child: widget.child,
    builder: (_, child) => Opacity(
      opacity: _t.value,
      child: Transform.translate(offset: Offset(0, 18 * (1 - _t.value)), child: child),
    ),
  );
}

/// 状态切换的图标（收藏、已看）：换图标时弹一下，打开时还会轻震
class PopIcon extends StatelessWidget {
  const PopIcon(this.icon, {super.key, this.color, this.on = false});
  final IconData icon;
  final Color? color;
  final bool on;

  @override
  Widget build(BuildContext context) => AnimatedSwitcher(
    duration: const Duration(milliseconds: 420),
    switchInCurve: Curves.elasticOut,
    switchOutCurve: Curves.easeIn,
    transitionBuilder: (child, a) => ScaleTransition(
      scale: Tween(begin: on ? .4 : .7, end: 1.0).animate(a),
      child: FadeTransition(opacity: a, child: child),
    ),
    child: Icon(icon, key: ValueKey((icon, on)), color: color),
  );
}

/// 按下时轻轻缩小一点，松手弹回，手指一滑（在滚动）就不缩
class PressScale extends StatefulWidget {
  const PressScale({super.key, required this.child, this.scale = .96});
  final Widget child;
  final double scale;

  @override
  State<PressScale> createState() => _PressScaleState();
}

class _PressScaleState extends State<PressScale> {
  bool _down = false;
  Offset _start = Offset.zero;

  void _set(bool v) {
    if (_down != v && mounted) setState(() => _down = v);
  }

  @override
  Widget build(BuildContext context) => Listener(
    onPointerDown: (e) {
      _start = e.position;
      _set(true);
    },
    onPointerMove: (e) {
      if ((e.position - _start).distance > 8) _set(false);
    },
    onPointerUp: (_) => _set(false),
    onPointerCancel: (_) => _set(false),
    child: AnimatedScale(
      scale: _down ? widget.scale : 1,
      duration: Duration(milliseconds: _down ? 90 : 160),
      curve: Curves.easeOut,
      child: widget.child,
    ),
  );
}

class PosterCard extends ConsumerWidget {
  const PosterCard(this.item, {super.key, this.width = 112, this.wide = false});
  final BaseItem item;
  final double width;
  final bool wide;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = ref.watch(clientProvider);
    final pct = item.progress;
    final score = item.communityRating;
    final episode = item.episodeMark;
    final specs = item.marks.take(2).join(' · ');
    final image = wide
        ? (item.type == 'Episode' && item.primaryTag != null
              ? c?.posterFor(item, maxWidth: 640)
              : c?.backdropFor(item, maxWidth: 640) ?? c?.posterFor(item, maxWidth: 640))
        : item.type == 'Episode' && item.seriesPrimaryTag != null && item.seriesId != null
        ? c?.imageUrl(item.seriesId!, tag: item.seriesPrimaryTag)
        : c?.posterFor(item);
    return SizedBox(
      width: width,
      child: PressScale(
        child: InkWell(
          borderRadius: BorderRadius.circular(12),
          onTap: () => openItem(context, item),
          onLongPress: !item.isPlayable && item.type != 'Series' && item.type != 'Season'
              ? null
              : () {
                  final box = context.findRenderObject() as RenderBox;
                  itemActions(context, ref, item, point: box.localToGlobal(box.size.center(Offset.zero)));
                },
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              AspectRatio(
                aspectRatio: wide ? 16 / 9 : 2 / 3,
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(11),
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      NetImage(image, fallbackTitle: wide ? null : item.displayName),
                      if (episode.isNotEmpty || specs.isNotEmpty)
                        Positioned(
                          left: 5,
                          right: item.played || (item.unplayedCount ?? 0) > 0 ? 32 : 5,
                          top: 6,
                          child: Align(
                            alignment: Alignment.topLeft,
                            child: FittedBox(
                              fit: BoxFit.scaleDown,
                              child: DecoratedBox(
                                decoration: BoxDecoration(
                                  color: const Color(0xdc151925),
                                  borderRadius: BorderRadius.circular(5),
                                ),
                                child: Padding(
                                  padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 3),
                                  child: Text(
                                    [
                                      if (episode.isNotEmpty) episode,
                                      if (specs.isNotEmpty && (wide || episode.isEmpty)) specs,
                                    ].join('   '),
                                    style: const TextStyle(
                                      fontSize: 11,
                                      color: Colors.white,
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ),
                      if (wide && item.isPlayable)
                        Center(
                          child: IconButton(
                            tooltip: '播放',
                            style: IconButton.styleFrom(
                              backgroundColor: Colors.black38,
                              side: const BorderSide(color: Colors.white, width: 1.5),
                              foregroundColor: Colors.white,
                            ),
                            icon: const Icon(Icons.play_arrow_rounded, size: 27),
                            onPressed: () => playItem(context, item),
                          ),
                        ),
                      if (item.played || (item.unplayedCount ?? 0) > 0)
                        Positioned(
                          top: 6,
                          right: 6,
                          child: Container(
                            constraints: const BoxConstraints(minWidth: 21, minHeight: 21),
                            alignment: Alignment.center,
                            padding: const EdgeInsets.symmetric(horizontal: 4),
                            decoration: BoxDecoration(
                              color: StageAccent.of(context),
                              borderRadius: BorderRadius.circular(14),
                            ),
                            child: item.played
                                ? const Icon(Icons.check_rounded, size: 15, color: Colors.white)
                                : Text(
                                    '${item.unplayedCount}',
                                    style: const TextStyle(
                                      fontSize: 11,
                                      color: Colors.white,
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                          ),
                        ),
                      if (!wide && score != null && score > 0)
                        Positioned(
                          left: -19,
                          bottom: 4,
                          child: Transform.rotate(
                            angle: .7854,
                            child: Container(
                              color: StageAccent.of(context),
                              alignment: Alignment.center,
                              width: 66,
                              height: 17,
                              child: Text(
                                score.toStringAsFixed(1),
                                textScaler: TextScaler.noScaling,
                                style: const TextStyle(color: Colors.white, fontSize: 11, fontWeight: FontWeight.bold),
                              ),
                            ),
                          ),
                        ),
                      if (pct > 0 && pct < 1)
                        Positioned(
                          bottom: 0,
                          left: 0,
                          right: 0,
                          child: LinearProgressIndicator(
                            value: pct,
                            color: StageAccent.of(context),
                            backgroundColor: Colors.white38,
                            minHeight: 3,
                          ),
                        ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 6),
              Text(
                item.displayName,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(fontSize: 14, height: 1.35, fontWeight: FontWeight.w600),
              ),
              const SizedBox(height: 2),
              Text(
                item.caption,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(fontSize: 12, height: 1.3, color: Theme.of(context).colorScheme.onSurfaceVariant),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

void playItem(BuildContext context, BaseItem item, {int? start, int? audioOrdinal, String? sourceId, String? cover}) {
  final ticks = start ?? (item.played ? 0 : item.positionTicks);
  final host = PlaybackHost.of(context);
  if (host != null) {
    host.open(
      PlayerPage(itemId: item.id, startTicks: ticks, audioOrdinal: audioOrdinal, sourceId: sourceId, cover: cover),
    );
    return;
  }
  context.push(
    Uri(
      path: '/play/${item.id}',
      queryParameters: {'start': '$ticks', 'source': ?sourceId, if (audioOrdinal != null) 'audio': '$audioOrdinal'},
    ).toString(),
  );
}

class ItemRow extends StatelessWidget {
  const ItemRow({super.key, required this.title, required this.items, this.onMore, this.wide = false});
  final String title;
  final List<BaseItem> items;
  final VoidCallback? onMore;
  final bool wide;

  @override
  Widget build(BuildContext context) {
    if (items.isEmpty) return const SizedBox.shrink();
    final w = wide ? (MediaQuery.sizeOf(context).width * .54).clamp(172.0, 285.0) : 112.0;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SectionTitle(title, onMore: onMore),
        SizedBox(
          height: w * (wide ? 9 / 16 : 1.5) + captionHeight(context),
          child: ListView.separated(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            scrollDirection: Axis.horizontal,
            itemCount: items.length,
            separatorBuilder: (_, _) => const SizedBox(width: 12),
            itemBuilder: (_, i) => EntryFade(
              index: i,
              child: PosterCard(items[i], width: w, wide: wide),
            ),
          ),
        ),
      ],
    );
  }
}

class EmptyPanel extends StatelessWidget {
  const EmptyPanel(this.icon, this.message, {super.key});
  final IconData icon;
  final String message;
  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Container(
      margin: const EdgeInsets.all(16),
      padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 42),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: scheme.outlineVariant),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          DecoratedBox(
            decoration: BoxDecoration(color: const Color(0x207D69FF), borderRadius: BorderRadius.circular(14)),
            child: Padding(
              padding: const EdgeInsets.all(13),
              child: Icon(icon, color: const Color(0xFF8973FF), size: 27),
            ),
          ),
          const SizedBox(height: 14),
          Text(
            message,
            textAlign: TextAlign.center,
            style: TextStyle(color: scheme.onSurfaceVariant, height: 1.5),
          ),
        ],
      ),
    );
  }
}

/// 统一的加载中、出错、内容三态。
class AsyncBody<T> extends StatelessWidget {
  const AsyncBody({super.key, required this.value, required this.builder, this.onRetry});
  final AsyncValue<T> value;
  final Widget Function(T data) builder;
  final VoidCallback? onRetry;

  @override
  Widget build(BuildContext context) {
    // 骨架、内容、出错之间交叉淡入，内容出来时还会从下面轻轻浮上来一点
    final (key, child) = value.when(
      data: (d) => ('data', builder(d)),
      loading: () => ('loading', const LoadingSkeleton()),
      error: (e, _) => (
        'error',
        Center(
          child: SingleChildScrollView(child: ErrorPanel('$e', onRetry: onRetry)),
        ),
      ),
    );
    return AnimatedSwitcher(
      duration: const Duration(milliseconds: 320),
      switchInCurve: Curves.easeOutCubic,
      switchOutCurve: Curves.easeIn,
      layoutBuilder: (current, previous) => Stack(alignment: Alignment.topCenter, children: [...previous, ?current]),
      transitionBuilder: (child, animation) => FadeTransition(
        opacity: animation,
        child: (child.key as ValueKey?)?.value == 'data'
            ? SlideTransition(
                position: Tween(begin: const Offset(0, .025), end: Offset.zero).animate(animation),
                child: child,
              )
            : child,
      ),
      child: KeyedSubtree(key: ValueKey(key), child: child),
    );
  }
}

/// 出错时的面板：图标按原因换（连不上、登录失效、其他），下面是原因和重试。
class ErrorPanel extends StatelessWidget {
  const ErrorPanel(this.message, {super.key, this.onRetry, this.hint});
  final String message;
  final String? hint;
  final VoidCallback? onRetry;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final offline = RegExp('连不上|超时|网络|timeout|connection', caseSensitive: false).hasMatch(message);
    final auth = message.contains('登录');
    final icon = offline
        ? Icons.wifi_off_rounded
        : auth
        ? Icons.lock_clock_rounded
        : Icons.cloud_off_rounded;
    final title = offline
        ? '连不上服务器'
        : auth
        ? '需要重新登录'
        : '没加载出来';
    return Container(
      margin: const EdgeInsets.all(16),
      constraints: const BoxConstraints(maxWidth: 420),
      padding: const EdgeInsets.fromLTRB(22, 30, 22, 24),
      decoration: BoxDecoration(
        color: scheme.surfaceContainerLow,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: scheme.outlineVariant),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(color: const Color(0x26FF5A4E), borderRadius: BorderRadius.circular(16)),
            child: Icon(icon, size: 28, color: const Color(0xFFFF7A70)),
          ),
          const SizedBox(height: 14),
          Text(title, style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w700)),
          const SizedBox(height: 6),
          Text(
            message,
            textAlign: TextAlign.center,
            style: TextStyle(color: scheme.onSurfaceVariant, height: 1.5),
          ),
          if (hint != null) ...[
            const SizedBox(height: 8),
            Text(
              hint!,
              textAlign: TextAlign.center,
              style: TextStyle(color: scheme.onSurfaceVariant, fontSize: 12.5, height: 1.5),
            ),
          ],
          if (onRetry != null) ...[
            const SizedBox(height: 18),
            FilledButton.tonalIcon(
              onPressed: onRetry,
              icon: const Icon(Icons.refresh_rounded, size: 18),
              label: const Text('重试'),
            ),
          ],
        ],
      ),
    );
  }
}

/// 点卡片：文件夹进列表，其他进详情页。
void openItem(BuildContext context, BaseItem item) {
  if (item.type == 'CollectionFolder' || item.type == 'UserView' || item.type == 'BoxSet' || item.type == 'Folder') {
    context.push('/library/${item.id}?name=${Uri.encodeComponent(item.name)}&type=${item.collectionType ?? ''}');
  } else {
    context.push('/item/${item.id}');
  }
}

String formatTicks(int ticks) {
  final d = Duration(microseconds: ticks ~/ 10);
  final h = d.inHours, m = d.inMinutes % 60;
  return h > 0 ? '$h 小时 $m 分钟' : '$m 分钟';
}

/// 加载中的骨架：几排灰块慢慢闪，比转圈更像页面马上要出来。地方太小时还是转圈。
class LoadingSkeleton extends StatefulWidget {
  const LoadingSkeleton({super.key});
  @override
  State<LoadingSkeleton> createState() => _LoadingSkeletonState();
}

class _LoadingSkeletonState extends State<LoadingSkeleton> with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(vsync: this, duration: const Duration(milliseconds: 1100))
    ..repeat(reverse: true);

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final base = Theme.of(context).colorScheme.surfaceContainerHigh;
    Widget block(double w, double h, {double r = 12}) => Container(
      width: w,
      height: h,
      decoration: BoxDecoration(color: base, borderRadius: BorderRadius.circular(r)),
    );
    return LayoutBuilder(
      builder: (context, box) {
        if (box.maxHeight < 320 || box.maxWidth < 240) return const Center(child: CircularProgressIndicator());
        return FadeTransition(
          opacity: Tween(begin: 0.45, end: 1.0).animate(CurvedAnimation(parent: _c, curve: Curves.easeInOut)),
          child: ClipRect(
            child: SingleChildScrollView(
              physics: const NeverScrollableScrollPhysics(),
              padding: EdgeInsets.fromLTRB(16, MediaQuery.paddingOf(context).top + 12, 16, 0),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  block(box.maxWidth - 32, (box.maxWidth - 32) * 9 / 16, r: 18),
                  for (var row = 0; row < 3; row++) ...[
                    const SizedBox(height: 22),
                    block(120, 18, r: 6),
                    const SizedBox(height: 12),
                    Row(
                      children: [
                        for (var i = 0; i < 3; i++) ...[
                          if (i > 0) const SizedBox(width: 12),
                          Expanded(
                            child: AspectRatio(
                              aspectRatio: 2 / 3,
                              child: DecoratedBox(
                                decoration: BoxDecoration(color: base, borderRadius: BorderRadius.circular(12)),
                              ),
                            ),
                          ),
                        ],
                      ],
                    ),
                  ],
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}
