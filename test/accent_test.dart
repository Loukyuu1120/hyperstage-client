import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hyperstage/main.dart';
import 'package:hyperstage/state/display.dart';
import 'package:hyperstage/state/online.dart';
import 'package:hyperstage/ui/widgets/common.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  test('主题色默认放映台红，选过的会记住，未知值回到默认', () async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    final c = ProviderContainer(overrides: [preferencesProvider.overrideWithValue(prefs)]);
    addTearDown(c.dispose);
    expect(c.read(accentProvider).id, 'stage');
    await c.read(accentProvider.notifier).select(Accent.presets[2]);
    expect(prefs.getString('display.accent'), Accent.presets[2].id);

    final again = ProviderContainer(overrides: [preferencesProvider.overrideWithValue(prefs)]);
    addTearDown(again.dispose);
    expect(again.read(accentProvider).id, Accent.presets[2].id);

    await prefs.setString('display.accent', 'nope');
    final fallback = ProviderContainer(overrides: [preferencesProvider.overrideWithValue(prefs)]);
    addTearDown(fallback.dispose);
    expect(fallback.read(accentProvider).id, 'stage');
  });

  test('主题色进入配色和角标颜色', () {
    final teal = Accent.presets.firstWhere((a) => a.id == 'teal');
    final dark = stageTheme(Brightness.dark, teal);
    final light = stageTheme(Brightness.light, teal);
    expect(dark.colorScheme.primary, teal.dark);
    expect(light.colorScheme.primary, teal.light);
    expect(dark.extension<StageAccent>()!.strong, teal.seed);
    expect({for (final a in Accent.presets) a.id}.length, Accent.presets.length);
  });
}
