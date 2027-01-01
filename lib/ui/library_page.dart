import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../api/models.dart';
import '../state/session.dart';
import 'widgets/common.dart';
import 'widgets/glass.dart';

/// 每个媒体库里有多少部，卡片角上显示。
final _libraryCountProvider = FutureProvider.autoDispose.family<int, String>((ref, id) async {
  final page = await requireClient(ref).items(parentId: id, includeTypes: 'Movie,Series,BoxSet,Video', limit: 1);
  return page.total;
});

/// 媒体库列表：上面几个快捷入口，下面两列的媒体库卡片。
class ViewsPage extends ConsumerWidget {
  const ViewsPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final views = ref.watch(viewsProvider);
    return Scaffold(
      appBar: AppBar(title: const Text('媒体库')),
      body: RefreshIndicator(
        onRefresh: () => ref.refresh(viewsProvider.future),
        child: AsyncBody(
          value: views,
          onRetry: () => ref.invalidate(viewsProvider),
          builder: (list) => CustomScrollView(
            physics: const AlwaysScrollableScrollPhysics(),
            slivers: [
              const SliverToBoxAdapter(child: _QuickEntries()),
              if (list.isEmpty)
                const SliverFillRemaining(
                  hasScrollBody: false,
                  child: EmptyPanel(Icons.video_library_outlined, '还没有你能看的媒体库'),
                )
              else
                SliverPadding(
                  padding: EdgeInsets.fromLTRB(16, 8, 16, navInset(context)),
                  sliver: SliverGrid.builder(
                    gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
                      maxCrossAxisExtent: 260,
                      childAspectRatio: 16 / 10,
                      crossAxisSpacing: 12,
                      mainAxisSpacing: 12,
                    ),
                    itemCount: list.length,
                    itemBuilder: (_, i) => _ViewTile(list[i]),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class _QuickEntries extends StatelessWidget {
  const _QuickEntries();

  @override
  Widget build(BuildContext context) {
    const entries = [
      (Icons.favorite_rounded, '收藏', '/favorites', Color(0xFFFF5A7A)),
      (Icons.history_rounded, '观看记录', '/history', Color(0xFF7C64F6)),
      (Icons.category_rounded, '分类', '/categories', Color(0xFF20B29A)),
      (Icons.download_rounded, '下载', '/downloads', Color(0xFFF0A33A)),
    ];
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 12),
      child: Row(
        children: [
          for (final (icon, label, path, color) in entries)
            Expanded(
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 4),
                child: Material(
                  color: Theme.of(context).colorScheme.surfaceContainer,
                  borderRadius: BorderRadius.circular(16),
                  child: InkWell(
                    borderRadius: BorderRadius.circular(16),
                    onTap: () => path == '/favorites' || path == '/categories' ? context.go(path) : context.push(path),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(vertical: 14),
                      child: Column(
                        children: [
                          Container(
                            width: 38,
                            height: 38,
                            decoration: BoxDecoration(
                              color: color.withValues(alpha: 0.18),
                              borderRadius: BorderRadius.circular(12),
                            ),
                            child: Icon(icon, color: color, size: 22),
                          ),
                          const SizedBox(height: 8),
                          Text(label, style: const TextStyle(fontSize: 12.5)),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class _ViewTile extends ConsumerWidget {
  const _ViewTile(this.view);
  final BaseItem view;

  IconData get _icon => switch (view.collectionType) {
        'movies' => Icons.movie_rounded,
        'tvshows' => Icons.live_tv_rounded,
        'music' => Icons.music_note_rounded,
        'photos' => Icons.photo_library_rounded,
        'boxsets' => Icons.collections_bookmark_rounded,
        _ => Icons.video_library_rounded,
      };

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = ref.watch(clientProvider);
    final count = ref.watch(_libraryCountProvider(view.id)).value;
    return PressScale(child: Material(
      color: Colors.transparent,
      child: InkWell(
        borderRadius: BorderRadius.circular(16),
        onTap: () => openItem(context, view),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(16),
          child: Stack(
            fit: StackFit.expand,
            children: [
              NetImage(c?.posterFor(view, maxWidth: 640), placeholderIcon: _icon, fallbackTitle: ''),
              const DecoratedBox(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    colors: [Color(0x14000000), Color(0xCC000000)],
                  ),
                ),
              ),
              Positioned(
                left: 12,
                top: 10,
                child: Container(
                  padding: const EdgeInsets.all(6),
                  decoration: BoxDecoration(color: Colors.black38, borderRadius: BorderRadius.circular(10)),
                  child: Icon(_icon, size: 16, color: Colors.white),
                ),
              ),
              Positioned(
                left: 14,
                right: 14,
                bottom: 12,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(view.name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w800, color: Colors.white)),
                    if (count != null)
                      Text('$count 部', style: const TextStyle(fontSize: 12, color: Colors.white70)),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    ));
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
  const LibraryPage({
    super.key,
    required this.id,
    required this.name,
    this.collectionType,
    this.genreId,
    this.tagId,
    this.studioId,
    this.person,
    this.folder = false,
  });
  final String? studioId;
  final ({String id, String name})? person;
  final bool folder;
  final String? genreId, tagId;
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
  int _seq = 0;

  late int _tab;
  bool get _folders => _tab == 3;
  bool get _facets => _tab == 1 || _tab == 2;
  bool get _tabs =>
      !widget.folder &&
      widget.genreId == null &&
      widget.tagId == null &&
      widget.person == null &&
      widget.studioId == null &&
      widget.collectionType != 'boxsets';
  String? get _types => switch (widget.collectionType) {
    'movies' => 'Movie',
    'tvshows' => 'Series',
    'boxsets' => 'BoxSet',
    _ => 'Movie,Series',
  };

  @override
  void initState() {
    super.initState();
    _tab = widget.folder ? 3 : 0;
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
    _seq++;
    setState(() {
      _loading = false;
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
    final seq = _seq;
    setState(() => _loading = true);
    try {
      if (_facets) {
        final data = await c.getJson(_tab == 1 ? '/Genres' : '/Studios', {
          'ParentId': widget.id,
          'StartIndex': _items.length,
          'Limit': 60,
        });
        if (!mounted || seq != _seq) return;
        final list = BaseItem.listOf(data);
        setState(() {
          _items.addAll(list);
          _total = list.isEmpty ? _items.length : (data['TotalRecordCount'] as num?)?.toInt() ?? _items.length;
        });
        return;
      }
      final page = await c.items(
        parentId: widget.id.isEmpty || widget.id == 'filter' ? null : widget.id,
        studioId: widget.studioId,
        person: widget.person,
        recursive: !_folders,
        genreId: widget.genreId,
        tagId: widget.tagId,
        includeTypes: _folders ? null : _types,
        start: _items.length,
        sortBy: _sort.sortBy,
        sortOrder: _sort.order,
        filters: _folders ? null : _filter.value,
      );
      if (!mounted || seq != _seq) return;
      setState(() {
        _items.addAll(page.items);
        _total = page.total;
      });
    } catch (e) {
      if (mounted && seq == _seq) setState(() => _error = e);
    } finally {
      if (mounted && seq == _seq) setState(() => _loading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    ref.listen(libraryChangeProvider, (_, _) => _reset());
    return Scaffold(
      appBar: AppBar(
        title: Text(widget.name),
        bottom: !_tabs
            ? null
            : PreferredSize(
                preferredSize: const Size.fromHeight(48),
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
                  child: SegmentedButton<int>(
                    showSelectedIcon: false,
                    expandedInsets: EdgeInsets.zero,
                    segments: [
                      for (final (i, label) in [
                        widget.collectionType == 'movies' ? '电影' : '节目',
                        '风格',
                        '工作室',
                        '文件夹',
                      ].indexed)
                        ButtonSegment(
                          value: i,
                          label: FittedBox(fit: BoxFit.scaleDown, child: Text(label, maxLines: 1)),
                        ),
                    ],
                    selected: {_tab},
                    onSelectionChanged: (value) {
                      _tab = value.single;
                      if (_scroll.hasClients) _scroll.jumpTo(0);
                      _reset();
                    },
                  ),
                ),
              ),

        actions: [
          if (!_facets && !_folders)
            PopupMenuButton<_Filter>(
              icon: const Icon(Icons.filter_list),
              initialValue: _filter,
              onSelected: (f) {
                _filter = f;
                _reset();
              },
              itemBuilder: (_) => [for (final f in _Filter.values) PopupMenuItem(value: f, child: Text(f.label))],
            ),
          if (!_facets)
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
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text('$_error'),
                  const SizedBox(height: 12),
                  FilledButton.tonal(onPressed: _reset, child: const Text('重试')),
                ],
              ),
            )
          : _items.isEmpty && !_loading && _total == 0
          ? const Center(child: Text('这里还没有内容'))
          : _facets || _folders
          ? ListView.builder(
              controller: _scroll,
              padding: EdgeInsets.only(bottom: navInset(context)),
              itemCount: _items.length + (_loading ? 1 : 0),
              itemBuilder: (context, index) {
                if (index == _items.length) return const Center(child: CircularProgressIndicator());
                final item = _items[index];
                final folder = item.type == 'Folder';
                return ListTile(
                  leading: Icon(
                    _facets
                        ? (_tab == 1 ? Icons.category_outlined : Icons.business)
                        : folder
                        ? Icons.folder_outlined
                        : Icons.movie_outlined,
                  ),
                  title: Text(item.name),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: () {
                    if (!_facets && !folder) {
                      openItem(context, item);
                      return;
                    }
                    Navigator.push(
                      context,
                      MaterialPageRoute(
                        builder: (_) => LibraryPage(
                          id: folder ? item.id : widget.id,
                          name: item.name,
                          collectionType: widget.collectionType,
                          genreId: _tab == 1 ? item.id : null,
                          studioId: _tab == 2 ? item.id : null,
                          folder: folder,
                        ),
                      ),
                    );
                  },
                );
              },
            )
          : GridView.builder(
              controller: _scroll,
              padding: const EdgeInsets.all(16),
              gridDelegate: posterGrid(context, MediaQuery.sizeOf(context).width - 32),
              itemCount: _items.length + (_loading ? 1 : 0),
              itemBuilder: (_, i) => i >= _items.length
                  ? const Center(child: CircularProgressIndicator())
                  : EntryFade(index: i, child: PosterCard(_items[i], width: double.infinity)),
            ),
    );
  }
}

class CategoriesPage extends ConsumerStatefulWidget {
  const CategoriesPage({super.key});
  @override
  ConsumerState<CategoriesPage> createState() => _CategoriesPageState();
}

class _CategoriesPageState extends ConsumerState<CategoriesPage> {
  bool _tags = false;
  bool _busy = false;

  Future<void> _pick() async {
    setState(() => _busy = true);
    try {
      final page = await ref.read(clientProvider)!.items(includeTypes: 'Movie,Series', sortBy: 'Random', limit: 1);
      if (!mounted) return;
      if (page.items.isEmpty) {
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('暂无可选影片')));
      } else {
        openItem(context, page.items.first);
      }
    } catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('$e')));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final data = ref.watch(categoriesProvider);
    return Scaffold(
      appBar: const StageBar(),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 14, 12, 10),
            child: Row(
              children: [
                const Expanded(
                  child: Text('分类', style: TextStyle(fontSize: 27, fontWeight: FontWeight.w800)),
                ),
                FilledButton.tonalIcon(
                  onPressed: _busy ? null : _pick,
                  icon: const Icon(Icons.casino_outlined, size: 18),
                  label: const Text('随便看一部'),
                ),
                IconButton(
                  tooltip: '媒体库',
                  onPressed: () => context.push('/views'),
                  icon: const Icon(Icons.video_library_outlined),
                ),
              ],
            ),
          ),
          Expanded(
            child: AsyncBody(
              value: data,
              onRetry: () => ref.invalidate(categoriesProvider),
              builder: (d) {
                final tags = d.genres.isEmpty || (_tags && d.tags.isNotEmpty);
                final rows = tags ? d.tags : d.genres;
                return Column(
                  children: [
                    Padding(
                      padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
                      child: Row(
                        children: [
                          ChoiceChip(
                            label: Text('类型  ${d.genres.length}'),
                            selected: !tags,
                            onSelected: d.genres.isEmpty ? null : (_) => setState(() => _tags = false),
                          ),
                          const SizedBox(width: 10),
                          ChoiceChip(
                            label: Text('标签  ${d.tags.length}'),
                            selected: tags,
                            onSelected: d.tags.isEmpty ? null : (_) => setState(() => _tags = true),
                          ),
                        ],
                      ),
                    ),
                    if (rows.isEmpty)
                      const EmptyPanel(Icons.sell_outlined, '媒体库中还没有类型或标签')
                    else
                      Expanded(
                        child: RefreshIndicator(
                          onRefresh: () => ref.refresh(categoriesProvider.future),
                          child: GridView.builder(
                            key: PageStorageKey(tags),
                            physics: const AlwaysScrollableScrollPhysics(),
                            padding: EdgeInsets.fromLTRB(16, 0, 16, navInset(context)),
                            gridDelegate: SliverGridDelegateWithMaxCrossAxisExtent(
                              maxCrossAxisExtent: 255,
                              mainAxisExtent: 64 + MediaQuery.textScalerOf(context).scale(16) * 1.8,
                              crossAxisSpacing: 11,
                              mainAxisSpacing: 11,
                            ),
                            itemCount: rows.length,
                            itemBuilder: (_, i) => _CategoryTile(rows[i], tags, i),
                          ),
                        ),
                      ),
                  ],
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}

class _CategoryTile extends StatelessWidget {
  const _CategoryTile(this.entry, this.tags, this.index);
  final CategoryEntry entry;
  final bool tags;
  final int index;
  static const _tones = [
    [0xFF26846D, 0xFF143943],
    [0xFF2B873E, 0xFF173F2A],
    [0xFFA8417D, 0xFF532130],
    [0xFF978331, 0xFF414C1B],
    [0xFF986838, 0xFF503825],
    [0xFF307C96, 0xFF193E5B],
    [0xFF3C679D, 0xFF1E214D],
    [0xFF6254B1, 0xFF322467],
    [0xFF983B94, 0xFF461C43],
    [0xFF5359B5, 0xFF202752],
  ];

  @override
  Widget build(BuildContext context) {
    final tone = _tones[index % _tones.length];
    return Material(
      borderRadius: BorderRadius.circular(13),
      clipBehavior: Clip.antiAlias,
      child: Ink(
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: tone.map(Color.new).toList(),
          ),
        ),
        child: InkWell(
          onTap: () => context.push(
            Uri(
              path: '/library/filter',
              queryParameters: {'name': entry.name, (tags ? 'tag' : 'genre'): entry.id},
            ).toString(),
          ),
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.end,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  entry.name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w700, color: Colors.white),
                ),
                const SizedBox(height: 3),
                Text('${entry.count} 部', style: const TextStyle(color: Colors.white70, fontSize: 13)),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class CollectionPage extends ConsumerWidget {
  const CollectionPage({super.key, this.history = false});
  final bool history;
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final provider = history ? historyProvider : favoritesProvider;
    final data = ref.watch(provider);
    return Scaffold(
      appBar: history ? AppBar(title: const Text('观看历史')) : const StageBar(),
      body: AsyncBody(
        value: data,
        onRetry: () => ref.invalidate(provider),
        builder: (page) => RefreshIndicator(
          onRefresh: () => ref.refresh(provider.future),
          child: _CollectionGrid(key: ObjectKey(page.items), history: history, first: page),
        ),
      ),
    );
  }
}

class _CollectionGrid extends ConsumerStatefulWidget {
  const _CollectionGrid({super.key, required this.history, required this.first});
  final bool history;
  final ItemPage first;
  @override
  ConsumerState<_CollectionGrid> createState() => _CollectionGridState();
}

class _CollectionGridState extends ConsumerState<_CollectionGrid> {
  late final _items = [...widget.first.items];
  late int _total = widget.first.total;
  bool _loading = false;
  bool _error = false;
  Future<void> _more() async {
    if (_loading || _items.length >= _total) return;
    setState(() {
      _loading = true;
      _error = false;
    });
    final client = ref.read(clientProvider)!;
    try {
      final p = await (widget.history ? client.history(start: _items.length) : client.favorites(start: _items.length));
      if (!mounted) return;
      setState(() {
        _items.addAll(p.items);
        _total = p.items.isEmpty ? _items.length : p.total;
      });
    } catch (_) {
      if (mounted) setState(() => _error = true);
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return NotificationListener<ScrollNotification>(
      onNotification: (n) {
        if (!_error && n.metrics.extentAfter < 500) _more();
        return false;
      },
      child: CustomScrollView(
        physics: const AlwaysScrollableScrollPhysics(),
        slivers: [
          if (!widget.history)
            SliverToBoxAdapter(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 18, 16, 14),
                child: Row(
                  children: [
                    const Text('我的收藏', style: TextStyle(fontSize: 27, fontWeight: FontWeight.w800)),
                    const SizedBox(width: 12),
                    Text('$_total 部', style: TextStyle(color: Theme.of(context).colorScheme.onSurfaceVariant)),
                  ],
                ),
              ),
            ),
          if (_items.isEmpty)
            SliverToBoxAdapter(
              child: EmptyPanel(
                widget.history ? Icons.history : Icons.folder_open_rounded,
                widget.history ? '还没有观看记录' : '还没有收藏。在详情页点心形按钮就会出现在这里',
              ),
            )
          else
            SliverPadding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              sliver: SliverGrid.builder(
                gridDelegate: posterGrid(context, MediaQuery.sizeOf(context).width - 32),
                itemCount: _items.length,
                itemBuilder: (_, i) => EntryFade(index: i, child: PosterCard(_items[i], width: double.infinity)),
              ),
            ),
          if (_items.length < _total)
            SliverToBoxAdapter(
              child: Center(
                child: _loading
                    ? const CircularProgressIndicator()
                    : TextButton(onPressed: _more, child: Text(_error ? '加载失败，重试' : '加载更多')),
              ),
            ),
          SliverToBoxAdapter(child: SizedBox(height: widget.history ? 32 : navInset(context))),
        ],
      ),
    );
  }
}
