import 'dart:convert';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:uuid/uuid.dart';

import '../api/client.dart';
import '../api/models.dart';

const _storage = FlutterSecureStorage();
const _sessionKey = 'hyperstage.session';
const _deviceKey = 'hyperstage.deviceId';
const _savedKey = 'hyperstage.accounts';

/// 设备编号：放映台按设备算同时播放的名额，所以要固定下来。
Future<String> loadDeviceId() async {
  final prefs = await SharedPreferences.getInstance();
  var id = prefs.getString(_deviceKey);
  if (id == null) {
    id = const Uuid().v4().replaceAll('-', '');
    await prefs.setString(_deviceKey, id);
  }
  return id;
}

String get deviceName {
  if (Platform.isIOS) return 'iPhone';
  if (Platform.isAndroid) return 'Android';
  return Platform.operatingSystem;
}

/// 启动时读到的设备编号，在 main() 里覆盖。
final deviceIdProvider = Provider<String>((ref) => throw UnimplementedError());

/// 当前登录的服务器；没登录时是 null。
class SessionNotifier extends Notifier<ServerSession?> {
  SessionNotifier(this._initial);
  final ServerSession? _initial;

  @override
  ServerSession? build() => _initial;

  Future<void> signIn(ServerSession s) async {
    await _storage.write(key: _sessionKey, value: jsonEncode(s.toJson()));
    state = s;
    await ref.read(savedSessionsProvider.notifier).remember(s);
  }

  /// 换到另一个已保存的服务器或账号，旧账号的登录保留，随时能换回来
  Future<void> switchTo(ServerSession s) => signIn(s);

  /// 回到连接页添加新的服务器或账号，当前账号的登录保留在已保存列表里
  Future<void> leave() async {
    await _storage.delete(key: _sessionKey);
    state = null;
  }

  Future<void> signOut() async {
    final c = ref.read(clientProvider);
    final current = state;
    await c?.logout();
    await _storage.delete(key: _sessionKey);
    state = null;
    if (current != null) await ref.read(savedSessionsProvider.notifier).forget(current);
  }

  static Future<ServerSession?> load() async {
    try {
      final raw = await _storage.read(key: _sessionKey);
      if (raw == null) return null;
      return ServerSession.fromJson((jsonDecode(raw) as Map).cast());
    } catch (_) {
      return null;
    }
  }
}

/// 登录过的服务器和账号，像 SenPlayer 的服务器列表。令牌存在系统的安全存储里。
class SavedSessions extends Notifier<List<ServerSession>> {
  @override
  List<ServerSession> build() {
    _loaded = _load();
    return const [];
  }

  late Future<void> _loaded;

  static String _id(ServerSession s) => '${s.serverId}|${s.userId}';

  Future<void> _load() async {
    try {
      final raw = await _storage.read(key: _savedKey);
      final list = raw == null
          ? <ServerSession>[]
          : [for (final m in (jsonDecode(raw) as List).whereType<Map>()) ServerSession.fromJson(m.cast())];
      // 老版本只存了当前账号，第一次读时把它补进列表
      final current = ref.read(sessionProvider);
      if (current != null && !list.any((x) => _id(x) == _id(current))) list.insert(0, current);
      state = list;
    } catch (_) {}
  }

  Future<void> _save() async {
    try {
      await _storage.write(key: _savedKey, value: jsonEncode([for (final s in state) s.toJson()]));
    } catch (_) {}
  }

  /// 登录或换账号后放到最前面；同一个服务器同一个用户只留一份
  Future<void> remember(ServerSession s) async {
    await _loaded;
    state = [s, ...state.where((x) => _id(x) != _id(s))];
    await _save();
  }

  Future<void> forget(ServerSession s) async {
    await _loaded;
    state = [...state.where((x) => _id(x) != _id(s))];
    await _save();
  }
}

final savedSessionsProvider = NotifierProvider<SavedSessions, List<ServerSession>>(SavedSessions.new);

final sessionProvider = NotifierProvider<SessionNotifier, ServerSession?>(
  () => throw UnimplementedError('在 main() 里覆盖'),
);

/// 已登录时的接口客户端。
final clientProvider = Provider<HyperStageClient?>((ref) {
  final s = ref.watch(sessionProvider);
  if (s == null) return null;
  return HyperStageClient(
    baseUrl: s.baseUrl,
    deviceId: ref.watch(deviceIdProvider),
    deviceName: deviceName,
    token: s.token,
    userId: s.userId,
  );
});

/// 页面里用：一定已登录。
HyperStageClient requireClient(Ref ref) {
  final c = ref.watch(clientProvider);
  if (c == null) throw StateError('未登录');
  return c;
}

final libraryChangeProvider = Provider((ref) => Object());

final homeProvider = FutureProvider.autoDispose<HomeData>((ref) => requireClient(ref).home());

final recommendProvider = FutureProvider.autoDispose<List<RecommendRow>>((ref) => requireClient(ref).recommend());

final viewsProvider = FutureProvider.autoDispose<List<BaseItem>>((ref) => requireClient(ref).views());

final categoriesProvider = FutureProvider.autoDispose((ref) => requireClient(ref).categories());
final favoritesProvider = FutureProvider.autoDispose((ref) => requireClient(ref).favorites());
final historyProvider = FutureProvider.autoDispose((ref) => requireClient(ref).history());

final itemProvider = FutureProvider.autoDispose.family<BaseItem, String>((ref, id) => requireClient(ref).item(id));

final seasonsProvider = FutureProvider.autoDispose.family<List<BaseItem>, String>(
  (ref, id) => requireClient(ref).seasons(id),
);

final episodesProvider = FutureProvider.autoDispose.family<List<BaseItem>, ({String seriesId, String? seasonId})>(
  (ref, k) => requireClient(ref).episodes(k.seriesId, seasonId: k.seasonId),
);

final similarProvider = FutureProvider.autoDispose.family<List<BaseItem>, String>(
  (ref, id) => requireClient(ref).similar(id),
);

final ratingsProvider = FutureProvider.autoDispose.family<List<({String source, String score})>, String>(
  (ref, id) => requireClient(ref).ratings(id),
);

final nsfwProvider = FutureProvider.autoDispose<bool>((ref) => requireClient(ref).hideNsfw());
