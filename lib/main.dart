import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:media_kit/media_kit.dart';

import 'router.dart';
import 'state/session.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  MediaKit.ensureInitialized();
  // 平时竖屏，播放页自己切横屏
  await SystemChrome.setPreferredOrientations(const [DeviceOrientation.portraitUp]);
  SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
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

/// 和放映台网页端一样的配色：深色底、紫色点缀。
abstract final class StageColors {
  static const bg = Color(0xFF0E0E11);
  static const surface = Color(0xFF17171C);
  static const surfaceHigh = Color(0xFF212128);
  static const ink = Color(0xFFF1F1F4);
  static const ink2 = Color(0xFFB4B4C0);
  static const ink3 = Color(0xFF85858F);
  static const violet = Color(0xFF7C64F6);
  static const coral = Color(0xFFFF5A4E);
  static const teal = Color(0xFF20B29A);
}

ThemeData stageTheme() {
  final scheme = ColorScheme.fromSeed(
    seedColor: StageColors.violet,
    brightness: Brightness.dark,
  ).copyWith(
    primary: const Color(0xFF9D8BFF),
    surface: StageColors.bg,
    onSurface: StageColors.ink,
    onSurfaceVariant: StageColors.ink2,
    surfaceContainerLowest: StageColors.bg,
    surfaceContainerLow: StageColors.surface,
    surfaceContainer: StageColors.surface,
    surfaceContainerHigh: StageColors.surfaceHigh,
    surfaceContainerHighest: StageColors.surfaceHigh,
    error: StageColors.coral,
    outline: const Color(0x33FFFFFF),
    outlineVariant: const Color(0x1FFFFFFF),
  );
  return ThemeData(
    colorScheme: scheme,
    scaffoldBackgroundColor: StageColors.bg,
    appBarTheme: const AppBarTheme(
      backgroundColor: StageColors.bg,
      surfaceTintColor: Colors.transparent,
      scrolledUnderElevation: 0,
      centerTitle: false,
      titleTextStyle: TextStyle(fontSize: 28, fontWeight: FontWeight.w800, color: StageColors.ink),
    ),
    chipTheme: ChipThemeData(
      backgroundColor: StageColors.surface,
      selectedColor: StageColors.violet.withValues(alpha: 0.32),
      side: const BorderSide(color: Color(0x1FFFFFFF)),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
      labelStyle: const TextStyle(color: StageColors.ink),
      showCheckmark: false,
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: StageColors.surface,
      border: OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: BorderSide.none),
      hintStyle: const TextStyle(color: StageColors.ink3),
    ),
    bottomSheetTheme: const BottomSheetThemeData(backgroundColor: StageColors.surface),
    dividerTheme: const DividerThemeData(color: Color(0x14FFFFFF)),
  );
}

class HyperStageApp extends ConsumerWidget {
  const HyperStageApp({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return MaterialApp.router(
      title: '放映台',
      debugShowCheckedModeBanner: false,
      theme: stageTheme(),
      themeMode: ThemeMode.dark,
      routerConfig: ref.watch(routerProvider),
    );
  }
}
