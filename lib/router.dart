import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import 'state/session.dart';
import 'ui/connect_page.dart';
import 'ui/detail_page.dart';
import 'ui/home_page.dart';
import 'ui/library_page.dart';
import 'ui/me_page.dart';
import 'ui/online_detail_page.dart';
import 'ui/online_page.dart';
import 'ui/player_page.dart';
import 'ui/search_page.dart';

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
          StatefulShellBranch(routes: [GoRoute(path: '/home', builder: (_, _) => const HomePage())]),
          StatefulShellBranch(routes: [GoRoute(path: '/views', builder: (_, _) => const ViewsPage())]),
          StatefulShellBranch(routes: [GoRoute(path: '/online', builder: (_, _) => const OnlinePage())]),
          StatefulShellBranch(routes: [GoRoute(path: '/search', builder: (_, _) => const SearchPage())]),
          StatefulShellBranch(routes: [GoRoute(path: '/me', builder: (_, _) => const MePage())]),
        ],
      ),
      GoRoute(
        path: '/library/:id',
        builder: (_, s) => LibraryPage(
          id: s.pathParameters['id']!,
          name: s.uri.queryParameters['name'] ?? '',
          collectionType: s.uri.queryParameters['type'],
        ),
      ),
      GoRoute(
        path: '/online/:src/:id',
        builder: (_, s) => OnlineDetailPage(sourceId: s.pathParameters['src']!, id: s.pathParameters['id']!),
      ),
      GoRoute(path: '/item/:id', builder: (_, s) => DetailPage(id: s.pathParameters['id']!)),
      GoRoute(
        path: '/play/:id',
        builder: (_, s) => PlayerPage(
          itemId: s.pathParameters['id']!,
          startTicks: int.tryParse(s.uri.queryParameters['start'] ?? '') ?? 0,
        ),
      ),
    ],
  );
});

class _Shell extends StatelessWidget {
  const _Shell(this.shell);
  final StatefulNavigationShell shell;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: shell,
      bottomNavigationBar: NavigationBar(
        selectedIndex: shell.currentIndex,
        onDestinationSelected: (i) => shell.goBranch(i, initialLocation: i == shell.currentIndex),
        destinations: const [
          NavigationDestination(icon: Icon(Icons.home_outlined), selectedIcon: Icon(Icons.home), label: '首页'),
          NavigationDestination(
              icon: Icon(Icons.video_library_outlined), selectedIcon: Icon(Icons.video_library), label: '媒体库'),
          NavigationDestination(
              icon: Icon(Icons.live_tv_outlined), selectedIcon: Icon(Icons.live_tv), label: '在线'),
          NavigationDestination(icon: Icon(Icons.search), label: '搜索'),
          NavigationDestination(icon: Icon(Icons.person_outline), selectedIcon: Icon(Icons.person), label: '我的'),
        ],
      ),
    );
  }
}
