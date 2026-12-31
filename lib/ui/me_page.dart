import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../api/client.dart';
import '../state/session.dart';
import 'widgets/glass.dart';

class MePage extends ConsumerWidget {
  const MePage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = ref.watch(sessionProvider);
    final nsfw = ref.watch(nsfwProvider);
    return Scaffold(
      appBar: AppBar(title: const Text('我的')),
      body: ListView(padding: EdgeInsets.only(bottom: navInset(context)), children: [
        ListTile(
          leading: const CircleAvatar(child: Icon(Icons.person)),
          title: Text(s?.userName ?? ''),
          subtitle: Text('${s?.serverName ?? ''}\n${s?.baseUrl ?? ''}'),
          isThreeLine: true,
        ),
        const Divider(),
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
                  } catch (e) {
                    if (context.mounted) {
                      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('$e')));
                    }
                  }
                }
              : null,
        ),
        const Divider(),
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
      ]),
    );
  }
}
