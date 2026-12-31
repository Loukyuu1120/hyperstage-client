import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../api/models.dart';
import '../../state/session.dart';

/// 带鉴权头的网络图片。打不开时自动重试一次，还不行就显示片名（和网页端一样）。
class NetImage extends ConsumerStatefulWidget {
  const NetImage(this.url,
      {super.key, this.fit = BoxFit.cover, this.placeholderIcon = Icons.movie_outlined, this.fallbackTitle});
  final String? url;
  final BoxFit fit;
  final IconData placeholderIcon;
  final String? fallbackTitle;

  @override
  ConsumerState<NetImage> createState() => _NetImageState();
}

class _NetImageState extends ConsumerState<NetImage> {
  int _attempt = 0;

  Widget _placeholder(BuildContext context, {bool failed = false}) {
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
          ? Text(t,
              maxLines: 4,
              overflow: TextOverflow.ellipsis,
              textAlign: TextAlign.center,
              style: const TextStyle(color: Colors.white70, fontSize: 13, height: 1.3))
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
          Future.delayed(const Duration(milliseconds: 1500), () {
            if (mounted) setState(() => _attempt = 1);
          });
          return _placeholder(c);
        }
        return _placeholder(c, failed: true);
      },
    );
  }
}

/// 竖版海报卡片：海报、进度条、片名和年份。
class PosterCard extends ConsumerWidget {
  const PosterCard(this.item, {super.key, this.width = 120});
  final BaseItem item;
  final double width;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = ref.watch(clientProvider);
    final text = Theme.of(context).textTheme;
    final pct = item.playedPercentage;
    return SizedBox(
      width: width,
      child: InkWell(
        borderRadius: BorderRadius.circular(8),
        onTap: () => openItem(context, item),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            AspectRatio(
              aspectRatio: 2 / 3,
              child: ClipRRect(
                borderRadius: BorderRadius.circular(12),
                child: Stack(fit: StackFit.expand, children: [
                  NetImage(c?.posterFor(item), fallbackTitle: item.name),
                  if (item.played)
                    const Positioned(top: 4, right: 4, child: _Badge(icon: Icons.check)),
                  if (!item.played && (item.unplayedCount ?? 0) > 0)
                    Positioned(top: 4, right: 4, child: _Badge(text: '${item.unplayedCount}')),
                  if (pct != null && pct > 0 && pct < 100)
                    Positioned(
                      left: 0,
                      right: 0,
                      bottom: 0,
                      child: LinearProgressIndicator(value: pct / 100, minHeight: 3),
                    ),
                ]),
              ),
            ),
            const SizedBox(height: 6),
            Text(item.type == 'Episode' ? (item.seriesName ?? item.name) : item.name,
                maxLines: 1, overflow: TextOverflow.ellipsis, style: text.bodyMedium),
            Text(item.type == 'Episode' ? item.subtitle.split(' · ').last : item.subtitle,
                maxLines: 1, overflow: TextOverflow.ellipsis, style: text.bodySmall),
          ],
        ),
      ),
    );
  }
}

class _Badge extends StatelessWidget {
  const _Badge({this.icon, this.text});
  final IconData? icon;
  final String? text;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
      decoration: BoxDecoration(color: scheme.primary, borderRadius: BorderRadius.circular(10)),
      child: icon != null
          ? Icon(icon, size: 14, color: scheme.onPrimary)
          : Text(text!, style: TextStyle(fontSize: 12, color: scheme.onPrimary)),
    );
  }
}

/// 一排横向滚动的卡片，带标题。
class ItemRow extends StatelessWidget {
  const ItemRow({super.key, required this.title, required this.items, this.onMore});
  final String title;
  final List<BaseItem> items;
  final VoidCallback? onMore;

  @override
  Widget build(BuildContext context) {
    if (items.isEmpty) return const SizedBox.shrink();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 16, 8, 8),
          child: Row(children: [
            Expanded(child: Text(title, style: Theme.of(context).textTheme.titleMedium)),
            if (onMore != null) TextButton(onPressed: onMore, child: const Text('更多')),
          ]),
        ),
        SizedBox(
          height: 230,
          child: ListView.separated(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            scrollDirection: Axis.horizontal,
            itemCount: items.length,
            separatorBuilder: (_, _) => const SizedBox(width: 12),
            itemBuilder: (_, i) => PosterCard(items[i]),
          ),
        ),
      ],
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
    return value.when(
      data: builder,
      loading: () => const Center(child: CircularProgressIndicator()),
      error: (e, _) => Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            Text('$e', textAlign: TextAlign.center),
            if (onRetry != null) ...[
              const SizedBox(height: 12),
              FilledButton.tonal(onPressed: onRetry, child: const Text('重试')),
            ],
          ]),
        ),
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
