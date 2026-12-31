import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../api/online.dart';
import '../api/online_browser.dart';
import 'session.dart';

final preferencesProvider = Provider<SharedPreferences>((ref) => throw UnimplementedError('在 main() 里覆盖'));

class DirectBrowsing extends Notifier<bool> {
  String get _key {
    final session = ref.read(sessionProvider)!;
    return 'online.direct.${session.serverId}.${session.userId}';
  }

  @override
  bool build() {
    if (ref.watch(sessionProvider) == null) return false;
    return ref.watch(preferencesProvider).getBool(_key) ?? false;
  }

  Future<void> setEnabled(bool enabled) async {
    final key = _key;
    if (!await ref.read(preferencesProvider).setBool(key, enabled)) {
      throw Exception('无法保存直连设置');
    }
    if (ref.mounted && ref.read(sessionProvider) != null && key == _key) state = enabled;
  }
}

final directBrowsingProvider = NotifierProvider<DirectBrowsing, bool>(DirectBrowsing.new);

final onlineBrowserProvider = Provider<OnlineBrowser>((ref) {
  final browser = OnlineBrowser(requireClient(ref), direct: ref.watch(directBrowsingProvider));
  ref.onDispose(browser.dispose);
  return browser;
});

final onlineSourcesProvider = FutureProvider.autoDispose<List<OnlineSource>>(
  (ref) => ref.watch(onlineBrowserProvider).sources(),
);
