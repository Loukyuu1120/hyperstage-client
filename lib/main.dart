import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:media_kit/media_kit.dart';

import 'router.dart';
import 'state/session.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  MediaKit.ensureInitialized();
  final deviceId = await loadDeviceId();
  final session = await SessionNotifier.load();
  runApp(ProviderScope(
    overrides: [
      deviceIdProvider.overrideWithValue(deviceId),
      sessionProvider.overrideWith(() => SessionNotifier(session)),
    ],
    child: const HyperStageApp(),
  ));
}

class HyperStageApp extends ConsumerWidget {
  const HyperStageApp({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    const seed = Color(0xFF6C5CE7);
    return MaterialApp.router(
      title: '放映台',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(colorSchemeSeed: seed, brightness: Brightness.light),
      darkTheme: ThemeData(colorSchemeSeed: seed, brightness: Brightness.dark),
      themeMode: ThemeMode.system,
      routerConfig: ref.watch(routerProvider),
    );
  }
}
