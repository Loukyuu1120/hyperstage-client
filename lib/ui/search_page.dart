import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../api/models.dart';
import '../api/online.dart';
import '../state/online.dart';
import '../state/session.dart';
import 'widgets/common.dart';
import 'widgets/glass.dart';
import 'online_page.dart' show OnlineCardView;

final _suggestions = FutureProvider.autoDispose((ref) async {
  final page = await requireClient(ref).items(includeTypes: 'Movie,Series', limit: 30, sortBy: 'Random');
  return page.items;
});

class SearchPage extends ConsumerStatefulWidget {
  const SearchPage({super.key});
  @override
  ConsumerState<SearchPage> createState() => _SearchPageState();
}

class _SearchPageState extends ConsumerState<SearchPage> {
  final _q = TextEditingController();
  final _focus = FocusNode();
  final _scroll = ScrollController();
  Timer? _debounce;
  int _seq = 0;
  String _term = '';
  AsyncValue<List<BaseItem>> _results = const AsyncData([]);

  /// 同时在各个在线片源里搜（不搜 18+ 片源），结果按片源分组放在媒体库结果下面
  List<OnlineSource> _onlineSources = const [];
  final Map<String, OnlineList> _online = {};
  int _onlinePending = 0;

  Future<void> _searchOnline(String term, int seq) async {
    final browser = ref.read(onlineBrowserProvider);
    List<OnlineSource> sources;
    try {
      sources = (await browser.sources()).where((s) => !s.adult).toList();
    } catch (_) {
      return;
    }
    if (!mounted || seq != _seq) return;
    setState(() {
      _onlineSources = sources;
      _onlinePending = sources.length;
    });
    await Future.wait([
      for (final s in sources)
        browser
            .list(s.id, query: term)
            .timeout(const Duration(seconds: 15))
            .then((r) {
              if (mounted && seq == _seq && r.items.isNotEmpty) setState(() => _online[s.id] = r);
            })
            .catchError((_) {})
            .whenComplete(() {
              if (mounted && seq == _seq) setState(() => _onlinePending--);
            }),
    ]);
  }

  void _search(String input, {bool submit = false}) {
    final term = input.trim();
    _debounce?.cancel();
    final seq = ++_seq;
    if (_scroll.hasClients) _scroll.jumpTo(0);
    setState(() {
      _term = term;
      _results = const AsyncLoading();
      _online.clear();
      _onlinePending = 0;
    });
    if (term.isEmpty) return;
    Future<void> run() async {
      _searchOnline(term, seq);
      final result = await AsyncValue.guard(() => ref.read(clientProvider)!.search(term));
      if (mounted && seq == _seq) setState(() => _results = result);
    }

    if (submit) {
      run();
    } else {
      _debounce = Timer(const Duration(milliseconds: 350), run);
    }
  }

  List<Widget> _onlineSlivers(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return [
      for (final src in _onlineSources)
        if (_online[src.id] case final list?) ...[
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 22, 16, 10),
              child: Row(
                children: [
                  Icon(Icons.public_rounded, size: 18, color: scheme.onSurfaceVariant),
                  const SizedBox(width: 6),
                  Text('在线 · ${src.name}', style: const TextStyle(fontSize: 17, fontWeight: FontWeight.bold)),
                  const Spacer(),
                  Text('${list.items.length} 个', style: TextStyle(color: scheme.onSurfaceVariant)),
                ],
              ),
            ),
          ),
          SliverToBoxAdapter(
            child: SizedBox(
              height: src.isVideo ? 170 : 236,
              child: ListView.separated(
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.symmetric(horizontal: 16),
                itemCount: list.items.length,
                separatorBuilder: (_, _) => const SizedBox(width: 10),
                itemBuilder: (_, i) => OnlineCardView(source: src, card: list.items[i], width: src.isVideo ? 200 : 120),
              ),
            ),
          ),
        ],
      if (_onlinePending > 0)
        SliverToBoxAdapter(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 22, 16, 0),
            child: Row(
              children: [
                const SizedBox(width: 14, height: 14, child: CircularProgressIndicator(strokeWidth: 2)),
                const SizedBox(width: 10),
                Text('还在搜 $_onlinePending 个在线片源…', style: TextStyle(color: scheme.onSurfaceVariant)),
              ],
            ),
          ),
        ),
    ];
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _q.dispose();
    _scroll.dispose();
    _focus.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    ref.listen(libraryChangeProvider, (_, _) {
      if (_term.isEmpty) {
        ref.invalidate(_suggestions);
      } else {
        _search(_term, submit: true);
      }
    });
    final idle = _term.isEmpty;
    final suggestions = ref.watch(_suggestions);
    final rows = idle ? suggestions : _results;
    final scheme = Theme.of(context).colorScheme;
    return Scaffold(
      body: SafeArea(
        child: Stack(
          children: [
            CustomScrollView(
              controller: _scroll,
              keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
              slivers: [
                SliverAppBar(
                  automaticallyImplyLeading: false,
                  toolbarHeight: 66,
                  title: const Text('搜索', style: TextStyle(fontSize: 29, fontWeight: FontWeight.w800)),
                  actions: [
                    IconButton(
                      tooltip: '关闭搜索',
                      icon: const Icon(Icons.close_rounded),
                      onPressed: () => Navigator.of(context).maybePop(),
                    ),
                    const SizedBox(width: 6),
                  ],
                ),
                SliverToBoxAdapter(
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(16, 0, 10, 8),
                    child: Row(
                      children: [
                        Expanded(
                          child: Text(
                            idle ? '推荐观看' : '搜索结果',
                            style: const TextStyle(fontSize: 17, fontWeight: FontWeight.bold),
                          ),
                        ),
                        if (idle)
                          IconButton(
                            tooltip: '换一批',
                            onPressed: () => ref.invalidate(_suggestions),
                            icon: Icon(Icons.refresh_rounded, color: scheme.onSurfaceVariant),
                          ),
                      ],
                    ),
                  ),
                ),
                rows.when(
                  loading: () => const SliverToBoxAdapter(child: Center(child: CircularProgressIndicator())),
                  error: (e, _) => SliverToBoxAdapter(
                    child: Column(
                      children: [
                        Text('$e'),
                        TextButton(
                          onPressed: () {
                            if (idle) {
                              ref.invalidate(_suggestions);
                            } else {
                              _search(_term, submit: true);
                            }
                          },
                          child: const Text('重试'),
                        ),
                      ],
                    ),
                  ),
                  data: (items) => items.isEmpty
                      ? SliverToBoxAdapter(
                          child: EmptyPanel(Icons.search_off_rounded, idle ? '媒体库暂无推荐' : '媒体库里没找到，换个关键词试试'),
                        )
                      : SliverPadding(
                          padding: const EdgeInsets.symmetric(horizontal: 16),
                          sliver: SliverGrid.builder(
                            gridDelegate: posterGrid(context, MediaQuery.sizeOf(context).width - 32),
                            itemCount: items.length,
                            itemBuilder: (_, i) => EntryFade(index: i, child: PosterCard(items[i], width: double.infinity)),
                          ),
                        ),
                ),
                if (!idle) ..._onlineSlivers(context),
                const SliverToBoxAdapter(child: SizedBox(height: 94)),
              ],
            ),
            Positioned(
              bottom: 10,
              left: 14,
              right: 14,
              child: Row(
                children: [
                  Expanded(
                    child: Glass(
                      radius: 30,
                      child: TextField(
                        controller: _q,
                        focusNode: _focus,
                        textInputAction: TextInputAction.search,
                        onChanged: _search,
                        onSubmitted: (v) => _search(v, submit: true),
                        decoration: InputDecoration(
                          hintText: '搜索片名、剧名、标签',
                          prefixIcon: const Icon(Icons.search_rounded),
                          filled: false,
                          border: InputBorder.none,
                          contentPadding: const EdgeInsets.symmetric(vertical: 16),
                          suffixIcon: _q.text.isEmpty
                              ? null
                              : IconButton(
                                  tooltip: '清空',
                                  icon: const Icon(Icons.cancel_rounded),
                                  onPressed: () {
                                    _q.clear();
                                    _search('');
                                    _focus.requestFocus();
                                  },
                                ),
                        ),
                      ),
                    ),
                  ),
                  ListenableBuilder(
                    listenable: _focus,
                    builder: (_, _) => _focus.hasFocus
                        ? Padding(
                            padding: const EdgeInsets.only(left: 8),
                            child: Glass(
                              child: IconButton(
                                tooltip: '收起键盘',
                                onPressed: _focus.unfocus,
                                icon: const Icon(Icons.close_rounded),
                              ),
                            ),
                          )
                        : const SizedBox.shrink(),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
