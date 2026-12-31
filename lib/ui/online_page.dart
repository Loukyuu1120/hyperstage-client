import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../api/online.dart';
import '../state/session.dart';
import 'widgets/common.dart';

final onlineSourcesProvider =
    FutureProvider.autoDispose<List<OnlineSource>>((ref) => requireClient(ref).onlineSources());

final onlineHistoryProvider = FutureProvider.autoDispose<List<OnlineHistory>>((ref) {
  final s = ref.watch(sessionProvider)!;
  return OnlineHistory.load(s.serverId, s.userId);
});

/// 在线片源：短剧、视频、漫画。
class OnlinePage extends ConsumerStatefulWidget {
  const OnlinePage({super.key});

  @override
  ConsumerState<OnlinePage> createState() => _OnlinePageState();
}

class _OnlinePageState extends ConsumerState<OnlinePage> {
  String? _sourceId;

  @override
  Widget build(BuildContext context) {
    final sources = ref.watch(onlineSourcesProvider);
    return Scaffold(
      appBar: AppBar(title: const Text('在线')),
      body: AsyncBody(
        value: sources,
        onRetry: () => ref.invalidate(onlineSourcesProvider),
        builder: (list) {
          if (list.isEmpty) {
            return const Center(
              child: Padding(
                padding: EdgeInsets.all(32),
                child: Text('还没有你能看的片源，要管理员先在控制台装好片源插件并给你开权限', textAlign: TextAlign.center),
              ),
            );
          }
          final src = list.firstWhere((s) => s.id == _sourceId, orElse: () => list.first);
          return Column(children: [
            if (list.length > 1)
              SizedBox(
                height: 52,
                child: ListView(
                  scrollDirection: Axis.horizontal,
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                  children: [
                    for (final s in list)
                      Padding(
                        padding: const EdgeInsets.only(right: 8),
                        child: ChoiceChip(
                          label: Text(s.adult ? '${s.name} 18+' : s.name),
                          selected: s.id == src.id,
                          onSelected: (_) => setState(() => _sourceId = s.id),
                        ),
                      ),
                  ],
                ),
              ),
            Expanded(child: _SourceBrowser(key: ValueKey(src.id), source: src)),
          ]);
        },
      ),
    );
  }
}

class _SourceBrowser extends ConsumerStatefulWidget {
  const _SourceBrowser({super.key, required this.source});
  final OnlineSource source;

  @override
  ConsumerState<_SourceBrowser> createState() => _SourceBrowserState();
}

class _SourceBrowserState extends ConsumerState<_SourceBrowser> {
  final _q = TextEditingController();
  List<({String id, String name})> _cats = const [];
  String? _cat;
  String? _search;
  final _items = <OnlineCard>[];
  int _page = 1;
  bool _more = false;
  bool _loading = false;
  String? _error;

  OnlineSource get src => widget.source;

  @override
  void initState() {
    super.initState();
    _reload();
  }

  @override
  void dispose() {
    _q.dispose();
    super.dispose();
  }

  Future<void> _reload() async {
    setState(() {
      _items.clear();
      _page = 1;
      _more = false;
      _error = null;
    });
    await _fetch();
  }

  Future<void> _fetch() async {
    if (_loading) return;
    final c = ref.read(clientProvider)!;
    setState(() => _loading = true);
    try {
      final OnlineList r;
      if (_search != null) {
        r = await c.onlineSearch(src.id, _search!, _page);
      } else if (_cat != null) {
        r = await c.onlineCategory(src.id, _cat!, _page);
      } else {
        r = await c.onlineHome(src.id);
        _cats = r.categories;
      }
      if (!mounted) return;
      setState(() {
        _items.addAll(r.items);
        _more = r.more;
      });
    } catch (e) {
      if (mounted) setState(() => _error = '$e');
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  void _nextPage() {
    if (_loading || !_more) return;
    // 首页那一页之后接着翻当前分类
    if (_search == null && _cat == null && _cats.isNotEmpty) _cat = _cats.first.id;
    _page++;
    _fetch();
  }

  @override
  Widget build(BuildContext context) {
    final history = (ref.watch(onlineHistoryProvider).value ?? const []).where((h) => h.src == src.id).take(12).toList();
    final wide = src.isVideo;
    final c = ref.watch(clientProvider)!;
    return NotificationListener<ScrollNotification>(
      onNotification: (n) {
        if (n.metrics.pixels > n.metrics.maxScrollExtent - 400) _nextPage();
        return false;
      },
      child: RefreshIndicator(
        onRefresh: _reload,
        child: CustomScrollView(slivers: [
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
              child: TextField(
                controller: _q,
                textInputAction: TextInputAction.search,
                maxLength: 60,
                decoration: InputDecoration(
                  counterText: '',
                  hintText: '在「${src.name}」里搜',
                  prefixIcon: const Icon(Icons.search),
                  suffixIcon: _search == null
                      ? null
                      : IconButton(
                          icon: const Icon(Icons.close),
                          onPressed: () {
                            _q.clear();
                            _search = null;
                            _reload();
                          }),
                  border: const OutlineInputBorder(),
                  isDense: true,
                ),
                onSubmitted: (v) {
                  final t = v.trim();
                  _search = t.isEmpty ? null : t;
                  _reload();
                },
              ),
            ),
          ),
          if (_search == null && history.isNotEmpty)
            SliverToBoxAdapter(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
                  child: Text('接着看', style: Theme.of(context).textTheme.titleMedium),
                ),
                SizedBox(
                  height: wide ? 150 : 230,
                  child: ListView.separated(
                    padding: const EdgeInsets.symmetric(horizontal: 16),
                    scrollDirection: Axis.horizontal,
                    itemCount: history.length,
                    separatorBuilder: (_, _) => const SizedBox(width: 12),
                    itemBuilder: (_, i) {
                      final h = history[i];
                      return _OnlineCardView(
                        source: src,
                        card: OnlineCard({'id': h.id, 'title': h.title, 'cover': h.cover, 'remarks': src.isVideo ? '' : '看到 ${h.epName}'}),
                        width: wide ? 200 : 120,
                        imageUrl: h.cover == null ? null : c.onlineImage(src.id, h.cover!),
                      );
                    },
                  ),
                ),
              ]),
            ),
          if (_search == null && _cats.length > 1)
            SliverToBoxAdapter(
              child: SizedBox(
                height: 48,
                child: ListView(
                  scrollDirection: Axis.horizontal,
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                  children: [
                    for (final cat in _cats)
                      Padding(
                        padding: const EdgeInsets.only(right: 8),
                        child: ChoiceChip(
                          label: Text(cat.name),
                          selected: (_cat ?? _cats.first.id) == cat.id,
                          onSelected: (_) {
                            _cat = cat.id;
                            _reload();
                          },
                        ),
                      ),
                  ],
                ),
              ),
            ),
          if (_items.isEmpty && _error != null)
            SliverFillRemaining(
              hasScrollBody: false,
              child: Center(
                child: Column(mainAxisSize: MainAxisSize.min, children: [
                  Text('「${src.name}」没打开：$_error', textAlign: TextAlign.center),
                  const SizedBox(height: 12),
                  FilledButton.tonal(onPressed: _reload, child: const Text('重试')),
                ]),
              ),
            )
          else if (_items.isEmpty && !_loading)
            SliverFillRemaining(
              hasScrollBody: false,
              child: Center(child: Text(_search != null ? '没搜到，换个名字或换个片源试试' : '这里没有内容')),
            )
          else
            SliverPadding(
              padding: const EdgeInsets.all(16),
              sliver: SliverGrid.builder(
                gridDelegate: SliverGridDelegateWithMaxCrossAxisExtent(
                  maxCrossAxisExtent: wide ? 220 : 140,
                  childAspectRatio: wide ? 1.1 : 0.52,
                  crossAxisSpacing: 12,
                  mainAxisSpacing: 12,
                ),
                itemCount: _items.length,
                itemBuilder: (_, i) => _OnlineCardView(
                  source: src,
                  card: _items[i],
                  width: double.infinity,
                  imageUrl: _items[i].cover == null ? null : c.onlineImage(src.id, _items[i].cover!),
                ),
              ),
            ),
          if (_loading)
            const SliverToBoxAdapter(
              child: Padding(padding: EdgeInsets.all(16), child: Center(child: CircularProgressIndicator())),
            ),
        ]),
      ),
    );
  }
}

class _OnlineCardView extends StatelessWidget {
  const _OnlineCardView({required this.source, required this.card, required this.width, this.imageUrl});
  final OnlineSource source;
  final OnlineCard card;
  final double width;
  final String? imageUrl;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return SizedBox(
      width: width,
      child: InkWell(
        borderRadius: BorderRadius.circular(8),
        onTap: () => context.push('/online/${Uri.encodeComponent(source.id)}/${Uri.encodeComponent(card.id)}'),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          AspectRatio(
            aspectRatio: source.isVideo ? 16 / 9 : 2 / 3,
            child: ClipRRect(borderRadius: BorderRadius.circular(8), child: NetImage(imageUrl)),
          ),
          const SizedBox(height: 6),
          Text(card.title, maxLines: source.isVideo ? 2 : 1, overflow: TextOverflow.ellipsis, style: text.bodyMedium),
          if (card.remarks.isNotEmpty)
            Text(card.remarks, maxLines: 1, overflow: TextOverflow.ellipsis, style: text.bodySmall),
        ]),
      ),
    );
  }
}
