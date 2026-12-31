import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import 'online.dart';

class DisplayMode extends Notifier<ThemeMode> {
  @override
  ThemeMode build() {
    final saved = ref.watch(preferencesProvider).getString('display.theme');
    return ThemeMode.values.where((v) => v.name == saved).firstOrNull ?? ThemeMode.dark;
  }

  Future<void> select(ThemeMode mode) async {
    state = mode;
    await ref.read(preferencesProvider).setString('display.theme', mode.name);
  }
}

final displayModeProvider = NotifierProvider<DisplayMode, ThemeMode>(DisplayMode.new);
