import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:go_router/go_router.dart';
import 'package:hyperstage/ui/widgets/playback_host.dart';

void main() {
  testWidgets('等待系统画中画确认时保留播放界面，失败后仍可操作', (tester) async {
    final key = GlobalKey<PlaybackHostState>();
    final messenger = tester.binding.defaultBinaryMessenger;
    final reply = Completer<bool>();
    messenger.setMockMethodCallHandler(PlaybackHostState.channel, (call) async {
      expect(call.method, 'enter');
      return reply.future;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(PlaybackHostState.channel, null));
    await tester.pumpWidget(MaterialApp(home: PlaybackHost(key: key, child: const SizedBox())));
    final host = key.currentState!;
    host.open(const Scaffold(body: Text('播放中')));
    await tester.pumpAndSettle();
    final result = host.enterSystem(false);
    await tester.pump();
    expect(host.system, isFalse);
    reply.complete(false);
    expect(await result, isFalse);
    await tester.pump();
    expect(find.text('播放中'), findsOneWidget);
    host.close();
    await tester.pumpAndSettle();
  });

  testWidgets('小窗可拖动、浏览、恢复及返回，保持同一播放状态', (tester) async {
    final key = GlobalKey<PlaybackHostState>();
    final player = GlobalKey();
    final router = GoRouter(
      routes: [
        GoRoute(
          path: '/',
          builder: (c, _) => Scaffold(
            body: TextButton(onPressed: () => c.push('/next'), child: const Text('浏览')),
          ),
        ),
        GoRoute(
          path: '/next',
          builder: (_, _) => const Scaffold(body: Text('下一页')),
        ),
      ],
    );
    addTearDown(router.dispose);
    await tester.pumpWidget(
      MaterialApp.router(
        routerConfig: router,
        builder: (_, child) => PlaybackHost(key: key, child: child!),
      ),
    );
    await tester.pumpAndSettle();
    final host = key.currentState!;
    host.open(
      Scaffold(
        key: player,
        body: const Center(child: Text('播放')),
      ),
    );
    await tester.pumpAndSettle();
    final original = player.currentState;
    expect(original, isNotNull);
    host.minimize();
    await tester.pumpAndSettle();
    expect(tester.getSize(find.byKey(player)).width, lessThan(300));
    await tester.drag(find.text('播放'), const Offset(-480, 20));
    await tester.pumpAndSettle();
    expect(tester.getTopLeft(find.byKey(player)).dx, lessThan(20));
    await tester.tap(find.text('浏览'));
    await tester.pumpAndSettle();
    expect(find.text('下一页'), findsOneWidget);
    host.expand();
    await tester.pumpAndSettle();
    expect(player.currentState, same(original));
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.text('播放'), findsNothing);
    expect(find.text('下一页'), findsOneWidget);
  });
}
