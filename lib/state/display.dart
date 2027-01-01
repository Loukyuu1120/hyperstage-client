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

/// 主题色预设。dark/light 是两种外观下的主色，seed 用来生成其余配色
class Accent {
  const Accent(this.id, this.name, this.dark, this.light, this.seed);
  final String id;
  final String name;
  final Color dark;
  final Color light;
  final Color seed;

  static const stage = Accent('stage', '放映台红', Color(0xFFFF696B), Color(0xFFD8233B), Color(0xFFFF454F));

  static const presets = [
    stage,
    Accent('violet', '紫', Color(0xFFB69CFF), Color(0xFF6E4BD8), Color(0xFF7C5CFF)),
    Accent('blue', '蓝', Color(0xFF7DB5FF), Color(0xFF1F6FD6), Color(0xFF2F80ED)),
    Accent('teal', '青', Color(0xFF5FD8C8), Color(0xFF00897B), Color(0xFF14B8A6)),
    Accent('green', '绿', Color(0xFF8ADB7E), Color(0xFF2E8B3A), Color(0xFF3DBA4E)),
    Accent('amber', '琥珀', Color(0xFFFFC15E), Color(0xFFB86E00), Color(0xFFF59E0B)),
    Accent('pink', '粉', Color(0xFFFF8CC6), Color(0xFFC2307E), Color(0xFFEC4899)),
  ];
}

class AccentChoice extends Notifier<Accent> {
  @override
  Accent build() {
    final saved = ref.watch(preferencesProvider).getString('display.accent');
    return Accent.presets.where((a) => a.id == saved).firstOrNull ?? Accent.presets.first;
  }

  Future<void> select(Accent accent) async {
    state = accent;
    await ref.read(preferencesProvider).setString('display.accent', accent.id);
  }
}

final accentProvider = NotifierProvider<AccentChoice, Accent>(AccentChoice.new);
