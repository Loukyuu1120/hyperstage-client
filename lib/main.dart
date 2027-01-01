import 'ui/widgets/playback_host.dart';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:media_kit/media_kit.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'router.dart';
import 'state/online.dart';
import 'state/display.dart';
import 'state/session.dart';
import 'ui/widgets/common.dart' show StageAccent;

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  MediaKit.ensureInitialized();
  // 平时竖屏，播放页自己切横屏
  await SystemChrome.setPreferredOrientations(const [DeviceOrientation.portraitUp]);
  SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
  final deviceId = await loadDeviceId();
  final session = await SessionNotifier.load();
  final preferences = await SharedPreferences.getInstance();
  runApp(
    ProviderScope(
      overrides: [
        preferencesProvider.overrideWithValue(preferences),
        deviceIdProvider.overrideWithValue(deviceId),
        sessionProvider.overrideWith(() => SessionNotifier(session)),
      ],
      child: const HyperStageApp(),
    ),
  );
}

ThemeData stageTheme([Brightness brightness = Brightness.dark, Accent accent = Accent.stage]) {
  final dark = brightness == Brightness.dark;
  final bg = Color(dark ? 0xFF0D0D11 : 0xFFFFFFFF);
  final card = Color(dark ? 0xFF1B1B20 : 0xFFF4F4F7);
  final ink = Color(dark ? 0xFFF7F6F9 : 0xFF161619);
  final muted = Color(dark ? 0xFFACABB5 : 0xFF6A6972);
  final stroke = Color(dark ? 0x1CFFFFFF : 0x16000000);
  final scheme = ColorScheme.fromSeed(seedColor: accent.seed, brightness: brightness).copyWith(
    primary: dark ? accent.dark : accent.light,
    onPrimary: dark ? Colors.black : Colors.white,
    surface: bg,
    onSurface: ink,
    onSurfaceVariant: muted,
    surfaceContainerLowest: bg,
    surfaceContainerLow: card,
    surfaceContainer: card,
    surfaceContainerHigh: Color(dark ? 0xFF26262D : 0xFFECECF1),
    outlineVariant: stroke,
  );
  return ThemeData(
    colorScheme: scheme,
    // 页面转场：安卓用新的淡入前推；苹果不在表里，沿用系统的右滑进入和边缘返回
    pageTransitionsTheme: const PageTransitionsTheme(
      builders: {
        TargetPlatform.android: FadeForwardsPageTransitionsBuilder(),
        TargetPlatform.windows: FadeForwardsPageTransitionsBuilder(),
        TargetPlatform.linux: FadeForwardsPageTransitionsBuilder(),
      },
    ),
    extensions: [StageAccent(accent.seed)],
    scaffoldBackgroundColor: bg,
    appBarTheme: AppBarTheme(
      backgroundColor: bg,
      surfaceTintColor: Colors.transparent,
      scrolledUnderElevation: 0,
      centerTitle: false,
      foregroundColor: ink,
      titleTextStyle: Typography.material2021().black.titleLarge!.copyWith(
        fontSize: 24,
        fontWeight: FontWeight.w800,
        color: ink,
      ),
    ),
    chipTheme: ChipThemeData(
      backgroundColor: card,
      selectedColor: ink,
      side: BorderSide.none,
      labelStyle: Typography.material2021().black.labelLarge!.copyWith(
        color: WidgetStateColor.resolveWith((states) => states.contains(WidgetState.selected) ? bg : ink),
        fontWeight: FontWeight.w600,
      ),
      showCheckmark: false,
      shape: const StadiumBorder(),
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: card,
      border: OutlineInputBorder(borderRadius: BorderRadius.circular(16), borderSide: BorderSide.none),
      hintStyle: TextStyle(color: muted),
    ),
    bottomSheetTheme: BottomSheetThemeData(backgroundColor: card),
    dividerTheme: DividerThemeData(color: stroke),
    switchTheme: SwitchThemeData(
      trackColor: WidgetStateProperty.resolveWith(
        (states) => states.contains(WidgetState.selected) ? accent.seed : muted.withValues(alpha: .35),
      ),
      trackOutlineColor: const WidgetStatePropertyAll(Colors.transparent),
      thumbColor: const WidgetStatePropertyAll(Colors.white),
    ),
  );
}

class HyperStageApp extends ConsumerWidget {
  const HyperStageApp({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final accent = ref.watch(accentProvider);
    return MaterialApp.router(
      title: '放映台',
      debugShowCheckedModeBanner: false,
      theme: stageTheme(Brightness.light, accent),
      darkTheme: stageTheme(Brightness.dark, accent),
      themeMode: ref.watch(displayModeProvider),
      routerConfig: ref.watch(routerProvider),
      builder: (context, child) => PlaybackHost(child: child!),
    );
  }
}
