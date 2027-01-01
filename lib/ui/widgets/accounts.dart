import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../api/client.dart';
import '../../api/models.dart';
import '../../state/session.dart';
import 'playback_host.dart';

bool sameAccount(ServerSession a, ServerSession b) => a.serverId == b.serverId && a.userId == b.userId;

/// 已保存的服务器和账号，一行一个：点一下换过去，右边的按钮移除
class AccountList extends ConsumerWidget {
  const AccountList({super.key, this.onSwitched});
  final VoidCallback? onSwitched;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final saved = ref.watch(savedSessionsProvider);
    final current = ref.watch(sessionProvider);
    final scheme = Theme.of(context).colorScheme;
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        for (final a in saved)
          ListTile(
            contentPadding: const EdgeInsets.symmetric(horizontal: 16),
            leading: CircleAvatar(
              backgroundColor: scheme.primary.withValues(alpha: .16),
              foregroundColor: scheme.primary,
              child: Text(
                a.userName.isEmpty ? '?' : a.userName.characters.first.toUpperCase(),
                style: const TextStyle(fontWeight: FontWeight.w800),
              ),
            ),
            title: Text('${a.userName} · ${a.serverName}', maxLines: 1, overflow: TextOverflow.ellipsis),
            subtitle: Text(a.baseUrl, maxLines: 1, overflow: TextOverflow.ellipsis),
            trailing: current != null && sameAccount(a, current)
                ? Icon(Icons.check_circle_rounded, color: scheme.primary)
                : IconButton(
                    tooltip: '移除',
                    icon: const Icon(Icons.close_rounded),
                    onPressed: () => _remove(context, ref, a),
                  ),
            onTap: current != null && sameAccount(a, current)
                ? null
                : () async {
                    PlaybackHost.of(context)?.close(); // 正在放的是旧账号的片子，先停掉
                    await ref.read(sessionProvider.notifier).switchTo(a);
                    onSwitched?.call();
                  },
          ),
      ],
    );
  }

  Future<void> _remove(BuildContext context, WidgetRef ref, ServerSession a) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text('移除 ${a.userName} · ${a.serverName}？'),
        content: const Text('会在这台服务器上退出这个账号，以后要重新输密码。'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('取消')),
          FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('移除')),
        ],
      ),
    );
    if (ok != true) return;
    await ref.read(savedSessionsProvider.notifier).forget(a);
    // 顺手让服务器作废这个令牌，连不上也不影响移除
    await HyperStageClient(
      baseUrl: a.baseUrl,
      deviceId: ref.read(deviceIdProvider),
      deviceName: deviceName,
      token: a.token,
      userId: a.userId,
    ).logout();
  }
}

/// 我的页面里点「服务器与账号」弹出的面板
Future<void> showAccounts(BuildContext context, WidgetRef ref) => showModalBottomSheet<void>(
  context: context,
  showDragHandle: true,
  isScrollControlled: true,
  builder: (c) => SafeArea(
    child: Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Padding(
            padding: EdgeInsets.fromLTRB(20, 0, 20, 8),
            child: Text('服务器与账号', style: TextStyle(fontSize: 20, fontWeight: FontWeight.w800)),
          ),
          Flexible(
            child: SingleChildScrollView(child: AccountList(onSwitched: () => Navigator.pop(c))),
          ),
          ListTile(
            leading: const Icon(Icons.add_rounded),
            title: const Text('添加服务器或账号'),
            onTap: () async {
              PlaybackHost.of(context)?.close();
              Navigator.pop(c);
              await ref.read(sessionProvider.notifier).leave();
            },
          ),
        ],
      ),
    ),
  ),
);
