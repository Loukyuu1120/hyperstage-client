import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../api/models.dart';
import '../state/session.dart';
import 'widgets/common.dart';
import 'widgets/glass.dart';

/// 媒体库列表。
class ViewsPage extends ConsumerWidget {
  const ViewsPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final views = ref.watch(viewsProvider);
    return Scaffold(
      appBar: AppBar(title: const Text('媒体库')),
      body: AsyncBody(
        value: views,
        onRetry: () => ref.invalidate(viewsProvider),
        builder: (list) => ListView.separated(
          padding: EdgeInsets.fromLTRB(16, 16, 16, navInset(context)),
          itemCount: list.length,
          separatorBuilder: (_, _) => const SizedBox(height: 12),
          itemBuilder: (_, i) => _ViewTile(list[i]),
        ),
      ),
    );
  }
}

class _ViewTile extends ConsumerWidget {
  const _ViewTile(this.view);
  final BaseItem view;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = ref.watch(clientProvider);
    return InkWell(
      borderRadius: BorderRadius.circular(12),
      onTap: () => openItem(context, view),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(12),
        child: AspectRatio(
          aspectRatio: 16 / 7,
          child: Stack(fit: StackFit.expand, children: [
            NetImage(c?.posterFor(view, maxWidth: 800), placeholderIcon: Icons.video_library_outlined),
            const DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: [Colors.transparent, Colors.black54],
                ),
              ),
            ),
            Positioned(
              left: 16,
              bottom: 12,
              child: Text(view.name,
                  style: Theme.of(context).textTheme.titleLarge?.copyWith(color: Colors.white)),
            ),
          ]),
        ),
      ),
    );
  }
}

enum _Sort {
  added('最近添加', 'DateCreated,SortName', 'Descending'),
  name('片名', 'SortName', 'Ascending'),
  year('年份', 'ProductionYear,SortName', 'Descending'),
  rating('评分', 'CommunityRating,SortName', 'Descending');

  const _Sort(this.label, this.sortBy, this.order);
  final String label;
  final String sortBy;
  final String order;
}

enum _Filter {
  all('全部', null),
  unplayed('没看过', 'IsUnplayed'),
  favorite('收藏', 'IsFavorite');

  const _Filter(this.label, this.value);
  final String label;
  final String? value;
}

/// 一个媒体库里的影片，往下滑自动加载。
class LibraryPage extends ConsumerStatefulWidget {
  const LibraryPage({super.key, required this.id, required this.name, this.collectionType});
  final String id;
  final String name;
  final String? collectionType;

  @override
  ConsumerState<LibraryPage> createState() => _LibraryPageState();
}

class _LibraryPageState extends ConsumerState<LibraryPage> {
  final _items = <BaseItem>[];
  int _total = -1;
  bool _loading = false;
  Object? _error;
  _Sort _sort = _Sort.added;
  _Filter _filter = _Filter.all;
  final _scroll = ScrollController();

  String? get _types => switch (widget.collectionType) {
        'movies' => 'Movie',
        'tvshows' => 'Series',
        'boxsets' => 'BoxSet',
        _ => 'Movie,Series',
      };

  @override
  void initState() {
    super.initState();
    _scroll.addListener(() {
      if (_scroll.position.pixels > _scroll.position.maxScrollExtent - 600) _load();
    });
    _load();
  }

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  void _reset() {
    setState(() {
      _items.clear();
      _total = -1;
      _error = null;
    });
    _load();
  }

  Future<void> _load() async {
    if (_loading || (_total >= 0 && _items.length >= _total)) return;
    final c = ref.read(clientProvider);
    if (c == null) return;
    setState(() => _loading = true);
    try {
      final page = await c.items(
        parentId: widget.id,
        includeTypes: _types,
        start: _items.length,
        sortBy: _sort.sortBy,
        sortOrder: _sort.order,
        filters: _filter.value,
      );
      if (!mounted) return;
      setState(() {
        _items.addAll(page.items);
        _total = page.total;
      });
    } catch (e) {
      if (mounted) setState(() => _error = e);
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text(widget.name),
        actions: [
          PopupMenuButton<_Filter>(
            icon: const Icon(Icons.filter_list),
            initialValue: _filter,
            onSelected: (f) {
              _filter = f;
              _reset();
            },
            itemBuilder: (_) => [for (final f in _Filter.values) PopupMenuItem(value: f, child: Text(f.label))],
          ),
          PopupMenuButton<_Sort>(
            icon: const Icon(Icons.sort),
            initialValue: _sort,
            onSelected: (s) {
              _sort = s;
              _reset();
            },
            itemBuilder: (_) => [for (final s in _Sort.values) PopupMenuItem(value: s, child: Text(s.label))],
          ),
        ],
      ),
      body: _items.isEmpty && _error != null
          ? Center(
              child: Column(mainAxisSize: MainAxisSize.min, children: [
                Text('$_error'),
                const SizedBox(height: 12),
                FilledButton.tonal(onPressed: _reset, child: const Text('重试')),
              ]),
            )
          : _items.isEmpty && !_loading && _total == 0
              ? const Center(child: Text('这里还没有内容'))
              : GridView.builder(
                  controller: _scroll,
                  padding: const EdgeInsets.all(16),
                  gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
                    maxCrossAxisExtent: 140,
                    childAspectRatio: 0.52,
                    crossAxisSpacing: 12,
                    mainAxisSpacing: 12,
                  ),
                  itemCount: _items.length + (_loading ? 1 : 0),
                  itemBuilder: (_, i) => i >= _items.length
                      ? const Center(child: CircularProgressIndicator())
                      : PosterCard(_items[i], width: double.infinity),
                ),
    );
  }
}
