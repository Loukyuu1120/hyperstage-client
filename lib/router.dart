import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import 'state/session.dart';
import 'ui/connect_page.dart';
import 'ui/detail_page.dart';
import 'ui/download_page.dart';
import 'ui/home_page.dart';
import 'ui/library_page.dart';
import 'ui/me_page.dart';
import 'ui/online_detail_page.dart';
import 'ui/online_page.dart';
import 'ui/player_page.dart';
import 'ui/search_page.dart';
import 'ui/widgets/glass.dart';

/// 登录状态变化时让路由重新判断要不要跳到连接页。
class _SessionListenable extends ChangeNotifier {
  void ping() => notifyListeners();
}

final routerProvider = Provider<GoRouter>((ref) {
  final listenable = _SessionListenable();
  ref.listen(sessionProvider, (_, _) => listenable.ping());
  ref.onDispose(listenable.dispose);

  return GoRouter(
    initialLocation: '/home',
    refreshListenable: listenable,
    redirect: (context, state) {
      final loggedIn = ref.read(sessionProvider) != null;
      final atConnect = state.matchedLocation == '/connect';
      if (!loggedIn) return atConnect ? null : '/connect';
      if (atConnect) return '/home';
      return null;
    },
    routes: [
      GoRoute(path: '/connect', builder: (_, _) => const ConnectPage()),
      StatefulShellRoute.indexedStack(
        builder: (context, state, shell) => _Shell(shell),
        branches: [
          StatefulShellBranch(
            routes: [GoRoute(path: '/home', builder: (_, _) => const HomePage())],
          ),
          StatefulShellBranch(
            routes: [GoRoute(path: '/categories', builder: (_, _) => const CategoriesPage())],
          ),
          StatefulShellBranch(
            routes: [GoRoute(path: '/online', builder: (_, _) => const OnlinePage())],
          ),
          StatefulShellBranch(
            routes: [GoRoute(path: '/favorites', builder: (_, _) => const CollectionPage())],
          ),
          StatefulShellBranch(
            routes: [GoRoute(path: '/me', builder: (_, _) => const MePage())],
          ),
        ],
      ),
      GoRoute(path: '/views', builder: (_, _) => const ViewsPage()),
      GoRoute(path: '/downloads', builder: (_, _) => const DownloadPage()),
      GoRoute(path: '/search', builder: (_, _) => const SearchPage()),
      GoRoute(path: '/history', builder: (_, _) => const CollectionPage(history: true)),
      GoRoute(
        path: '/library/:id',
        builder: (_, s) => LibraryPage(
          id: s.pathParameters['id']!,
          name: s.uri.queryParameters['name'] ?? '',
          collectionType: s.uri.queryParameters['type'],
          genreId: s.uri.queryParameters['genre'],
          tagId: s.uri.queryParameters['tag'],
        ),
      ),
      GoRoute(
        path: '/online/:src/:id',
        builder: (_, s) => OnlineDetailPage(sourceId: s.pathParameters['src']!, id: s.pathParameters['id']!),
      ),
      GoRoute(
        path: '/item/:id',
        builder: (_, s) => DetailPage(id: s.pathParameters['id']!),
      ),
      GoRoute(
        path: '/play/:id',
        builder: (_, s) => PlayerPage(
          itemId: s.pathParameters['id']!,
          audioOrdinal: int.tryParse(s.uri.queryParameters['audio'] ?? ''),
          sourceId: s.uri.queryParameters['source'],
          startTicks: int.tryParse(s.uri.queryParameters['start'] ?? '') ?? 0,
        ),
      ),
    ],
  );
});

class _Shell extends StatelessWidget {
  const _Shell(this.shell);
  final StatefulNavigationShell shell;

  static const _items = [
    GlassNavItem(Icons.home_outlined, Icons.home_rounded, '首页'),
    GlassNavItem(Icons.sell_outlined, Icons.sell_rounded, '分类'),
    GlassNavItem(Icons.play_arrow_outlined, Icons.play_arrow_rounded, '在线'),
    GlassNavItem(Icons.favorite_border_rounded, Icons.favorite_rounded, '收藏'),
    GlassNavItem(Icons.person_outline_rounded, Icons.person_rounded, '我的'),
  ];

  void _go(int i) {
    if (i != shell.currentIndex) HapticFeedback.selectionClick();
    shell.goBranch(i, initialLocation: i == shell.currentIndex);
  }

  @override
  Widget build(BuildContext context) {
    // 平板和以后的桌面端：导航放在左边，页面往右让出位置
    if (useNavRail(context)) {
      return Scaffold(
        body: Row(
          children: [
            GlassNavRail(items: _items, index: shell.currentIndex, onTap: _go),
            Expanded(
              child: MediaQuery.removePadding(context: context, removeLeft: true, child: shell),
            ),
          ],
        ),
      );
    }
    return Scaffold(
      extendBody: true,
      body: shell,
      bottomNavigationBar: GlassNavBar(items: _items, index: shell.currentIndex, onTap: _go),
    );
  }
}
