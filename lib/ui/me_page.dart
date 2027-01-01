import 'download_page.dart';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../api/client.dart';
import '../state/display.dart';
import '../state/playback_options.dart';
import '../state/online.dart';
import '../state/session.dart';
import 'widgets/accounts.dart';
import 'widgets/common.dart';
import 'widgets/danmu_settings.dart';
import 'widgets/glass.dart';

class MePage extends ConsumerWidget {
  const MePage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = ref.watch(sessionProvider);
    final nsfw = ref.watch(nsfwProvider);

    final fav = ref.watch(favoritesProvider).value;
    final history = ref.watch(historyProvider).value;
    final scheme = Theme.of(context).colorScheme;
    final mode = ref.watch(displayModeProvider);
    final avatar = ref.watch(_avatarProvider).value;
    final recent = history?.items ?? const [];
    return Scaffold(
      extendBodyBehindAppBar: true,
      appBar: const StageBar(glass: true),
      body: ListView(
        padding: EdgeInsets.only(top: MediaQuery.paddingOf(context).top + 56, bottom: navInset(context)),
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 18, 16, 20),
            child: Row(
              children: [
                ClipOval(
                  child: SizedBox.square(dimension: 68, child: NetImage(avatar, placeholderIcon: Icons.person_rounded)),
                ),
                const SizedBox(width: 15),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        s?.userName ?? '',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(fontSize: 23, fontWeight: FontWeight.w800),
                      ),
                      const SizedBox(height: 3),
                      Text(s?.isAdmin == true ? '管理员' : '普通用户', style: TextStyle(color: scheme.onSurfaceVariant)),
                    ],
                  ),
                ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Row(
              children: [
                Expanded(
                  child: _Shortcut(
                    Icons.favorite_outline_rounded,
                    '我的收藏',
                    fav == null ? '查看收藏' : '${fav.total} 部',
                    () => context.go('/favorites'),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: _Shortcut(
                    Icons.history_rounded,
                    '观看历史',
                    history == null ? '查看记录' : '${history.total} 次播放',
                    () => context.push('/history'),
                  ),
                ),
              ],
            ),
          ),
          if (recent.isNotEmpty)
            ItemRow(title: '最近看过', items: recent.take(10).toList(), wide: true, onMore: () => context.push('/history')),
          const SectionTitle('播放'),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Panel(
              child: Column(
                children: [
                  if (s != null) _AutoSkipSwitch(account: '${s.serverId}.${s.userId}'),
                  ListTile(
                    leading: const Icon(Icons.chat_bubble_outline),
                    title: const Text('弹幕 API'),
                    subtitle: const Text('自定义地址与自动搜索'),
                    onTap: () => editDanmu(context),
                  ),
                  ListTile(
                    leading: const Icon(Icons.download_outlined),
                    title: const Text('下载管理'),
                    onTap: () => openDownloads(context),
                  ),
                ],
              ),
            ),
          ),
          const SectionTitle('外观'),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Panel(
              child: Column(
                children: [
                  ListTile(
                    leading: const Icon(Icons.contrast_rounded),
                    title: const Text('深浅色'),
                    trailing: DropdownButton<ThemeMode>(
                      value: mode,
                      underline: const SizedBox.shrink(),
                      items: const [
                        DropdownMenuItem(value: ThemeMode.system, child: Text('跟随系统')),
                        DropdownMenuItem(value: ThemeMode.light, child: Text('浅色')),
                        DropdownMenuItem(value: ThemeMode.dark, child: Text('深色')),
                      ],
                      onChanged: (m) {
                        if (m != null) ref.read(displayModeProvider.notifier).select(m);
                      },
                    ),
                  ),
                  const _AccentPicker(),
                ],
              ),
            ),
          ),
          const SectionTitle('内容和在线片源'),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Panel(
              child: Column(
                children: [
                  SwitchListTile(
                    title: const Text('隐藏 NSFW'),
                    subtitle: const Text('存在账号上，网页和其他客户端一起生效'),
                    value: nsfw.value ?? false,
                    onChanged: nsfw.hasValue
                        ? (v) async {
                            try {
                              await ref.read(clientProvider)!.setHideNsfw(v);
                              ref.invalidate(nsfwProvider);
                              ref.invalidate(homeProvider);
                              ref.invalidate(recommendProvider);
                              ref.invalidate(categoriesProvider);
                              ref.invalidate(historyProvider);
                              ref.invalidate(favoritesProvider);
                            } catch (e) {
                              if (context.mounted) {
                                ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('$e')));
                              }
                            }
                          }
                        : null,
                  ),
                  SwitchListTile(
                    title: const Text('在线片源优先直连'),
                    subtitle: const Text('本机直接访问短剧 TV、SUB 影视、MangaDex 和包子漫画，搜索词也会发给站点。失败时改走放映台。短剧 TV 使用明文 HTTP。'),
                    value: ref.watch(directBrowsingProvider),
                    onChanged: (v) async {
                      try {
                        await ref.read(directBrowsingProvider.notifier).setEnabled(v);
                      } catch (e) {
                        if (context.mounted) {
                          ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('$e')));
                        }
                      }
                    },
                  ),
                  ListTile(
                    leading: const Icon(Icons.play_circle_outline),
                    title: const Text('在线片源'),
                    trailing: const Icon(Icons.chevron_right),
                    onTap: () => context.go('/online'),
                  ),
                ],
              ),
            ),
          ),
          const SectionTitle('账号'),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Panel(
              child: Column(
                children: [
                  ListTile(
                    leading: const Icon(Icons.dns_outlined),
                    title: Text(s?.serverName ?? ''),
                    subtitle: Text(s?.baseUrl ?? ''),
                    trailing: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text('切换', style: TextStyle(color: scheme.onSurfaceVariant)),
                        const Icon(Icons.chevron_right),
                      ],
                    ),
                    onTap: () => showAccounts(context, ref),
                  ),
                  ListTile(
                    leading: const Icon(Icons.logout),
                    title: const Text('退出登录'),
                    onTap: () async {
                      final ok = await showDialog<bool>(
                        context: context,
                        builder: (c) => AlertDialog(
                          title: const Text('退出登录？'),
                          actions: [
                            TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('取消')),
                            FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('退出')),
                          ],
                        ),
                      );
                      if (ok == true) await ref.read(sessionProvider.notifier).signOut();
                    },
                  ),
                  const AboutListTile(applicationName: '放映台', applicationVersion: appVersion),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

final _avatarProvider = FutureProvider.autoDispose<String?>((ref) async {
  final c = requireClient(ref);
  final info = await c.getJson('/Users/${c.userId}');
  final tag = info['PrimaryImageTag'] as String?;
  if (tag == null || tag.isEmpty) return null;
  return Uri.parse('${c.baseUrl}/Users/${c.userId}/Images/Primary')
      .replace(queryParameters: {'tag': tag, 'maxWidth': '200'})
      .toString();
});

class _Shortcut extends StatelessWidget {
  const _Shortcut(this.icon, this.title, this.value, this.onTap);
  final IconData icon;
  final String title, value;
  final VoidCallback onTap;
  @override
  Widget build(BuildContext context) {
    final muted = Theme.of(context).colorScheme.onSurfaceVariant;
    return Panel(
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(15),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(icon, color: muted, size: 21),
              const SizedBox(height: 13),
              Text(title, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
              const SizedBox(height: 3),
              Text(value, style: TextStyle(color: muted, fontSize: 13)),
            ],
          ),
        ),
      ),
    );
  }
}

class _AccentPicker extends ConsumerWidget {
  const _AccentPicker();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final current = ref.watch(accentProvider);
    final scheme = Theme.of(context).colorScheme;
    final dark = Theme.of(context).brightness == Brightness.dark;
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(Icons.palette_outlined, color: scheme.onSurfaceVariant),
              const SizedBox(width: 16),
              const Text('主题色', style: TextStyle(fontSize: 16)),
              const Spacer(),
              Text(current.name, style: TextStyle(color: scheme.onSurfaceVariant)),
            ],
          ),
          const SizedBox(height: 12),
          Wrap(
            spacing: 12,
            runSpacing: 10,
            children: [
              for (final a in Accent.presets)
                Semantics(
                  button: true,
                  selected: a.id == current.id,
                  label: a.name,
                  child: GestureDetector(
                    onTap: () => ref.read(accentProvider.notifier).select(a),
                    child: AnimatedContainer(
                      duration: const Duration(milliseconds: 180),
                      width: 34,
                      height: 34,
                      padding: const EdgeInsets.all(3),
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        border: Border.all(color: a.id == current.id ? scheme.onSurface : Colors.transparent, width: 2),
                      ),
                      child: DecoratedBox(
                        decoration: BoxDecoration(shape: BoxShape.circle, color: dark ? a.dark : a.light),
                        child: a.id == current.id
                            ? Icon(Icons.check_rounded, size: 16, color: dark ? Colors.black : Colors.white)
                            : null,
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ],
      ),
    );
  }
}


class _AutoSkipSwitch extends ConsumerStatefulWidget {
  const _AutoSkipSwitch({required this.account});
  final String account;

  @override
  ConsumerState<_AutoSkipSwitch> createState() => _AutoSkipSwitchState();
}

class _AutoSkipSwitchState extends ConsumerState<_AutoSkipSwitch> {
  late final _options = PlaybackOptions(ref.read(preferencesProvider), widget.account);

  @override
  Widget build(BuildContext context) => SwitchListTile(
    secondary: const Icon(Icons.fast_forward_outlined),
    title: const Text('自动跳过片头片尾'),
    subtitle: const Text('用放映台标记的片段，所有剧集都生效。手动标记过的剧以手动标记为准'),
    value: _options.autoSkipServer,
    onChanged: (v) => setState(() => _options.autoSkipServer = v),
  );
}
