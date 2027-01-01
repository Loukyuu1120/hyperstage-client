import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hyperstage/api/models.dart';
import 'package:hyperstage/state/session.dart';

ServerSession _s(String server, String user, {String url = 'http://nas:8098'}) => ServerSession(
  baseUrl: url,
  serverId: server,
  serverName: server,
  userId: user,
  userName: user,
  token: 't-$server-$user',
  isAdmin: false,
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('登录过的账号都记下来，换账号不丢，同一个账号只留一份', () async {
    FlutterSecureStorage.setMockInitialValues({});
    final c = ProviderContainer(
      overrides: [sessionProvider.overrideWith(() => SessionNotifier(null)), deviceIdProvider.overrideWithValue('dev')],
    );
    addTearDown(c.dispose);
    final session = c.read(sessionProvider.notifier);
    await session.signIn(_s('home', 'kyuu'));
    await session.signIn(_s('home', 'guest'));
    await session.switchTo(_s('home', 'kyuu', url: 'https://stage.example.com'));
    final saved = c.read(savedSessionsProvider);
    expect(saved.map((s) => s.userName), ['kyuu', 'guest']);
    expect(saved.first.baseUrl, 'https://stage.example.com');
    expect(c.read(sessionProvider)?.userName, 'kyuu');

    await session.leave();
    expect(c.read(sessionProvider), isNull);
    expect(c.read(savedSessionsProvider).length, 2);

    // 重新打开 App 时能从安全存储读回来
    final again = ProviderContainer(overrides: [sessionProvider.overrideWith(() => SessionNotifier(null))]);
    addTearDown(again.dispose);
    again.read(savedSessionsProvider);
    await Future<void>.delayed(Duration.zero);
    await Future<void>.delayed(Duration.zero);
    expect(again.read(savedSessionsProvider).map((s) => s.userName), ['kyuu', 'guest']);

    await again.read(savedSessionsProvider.notifier).forget(_s('home', 'guest'));
    expect(again.read(savedSessionsProvider).map((s) => s.userName), ['kyuu']);
  });

  test('老版本只存了当前账号，读列表时会补进去', () async {
    FlutterSecureStorage.setMockInitialValues({});
    final c = ProviderContainer(overrides: [sessionProvider.overrideWith(() => SessionNotifier(_s('old', 'kyuu')))]);
    addTearDown(c.dispose);
    c.read(savedSessionsProvider);
    await Future<void>.delayed(Duration.zero);
    await Future<void>.delayed(Duration.zero);
    expect(c.read(savedSessionsProvider).map((s) => s.serverId), ['old']);
  });
}
