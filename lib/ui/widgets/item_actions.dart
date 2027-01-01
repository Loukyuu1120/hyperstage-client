import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../api/client.dart';
import '../../api/models.dart';
import '../../api/media_marks.dart';
import '../../state/session.dart';
import '../../state/downloads.dart';
import '../download_page.dart';
import '../player_page.dart';
import 'playback_host.dart';
import 'glass.dart';

enum _Action { play, cast, download, manage, favorite, played, versions, copy, refresh, delete }

void _notify(BuildContext context, String message) {
  if (context.mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(message)));
}

Future<void> itemActions(
  BuildContext context,
  WidgetRef ref,
  BaseItem item, {
  Offset? point,
  bool detail = false,
  bool closeDeleted = true,
  BaseItem? media,
}) async {
  final box = MediaQuery.sizeOf(context);
  final anchor = point ?? Offset(box.width - 16, MediaQuery.paddingOf(context).top + 54);
  final group = item.type == 'Series' || item.type == 'Season';
  final action = await showGeneralDialog<_Action>(
    context: context,
    barrierLabel: '关闭菜单',
    barrierDismissible: true,
    barrierColor: Colors.black12,
    transitionDuration: const Duration(milliseconds: 150),
    pageBuilder: (c, _, _) {
      Widget row(_Action action, String label, IconData icon, {bool danger = false}) => ListTile(
        dense: true,
        minLeadingWidth: 24,
        title: Text(label, style: const TextStyle(fontSize: 16)),
        textColor: danger ? Colors.red : null,
        iconColor: danger ? Colors.red : null,
        leading: Icon(icon, size: 22),
        onTap: () => Navigator.pop(c, action),
      );
      return SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: LayoutBuilder(
            builder: (context, bounds) {
              final width = bounds.maxWidth.clamp(0.0, 260.0);
              final above = anchor.dy > box.height * .55;
              final y = (above ? box.height - anchor.dy : anchor.dy).clamp(0.0, bounds.maxHeight * .36);
              return Stack(
                children: [
                  Positioned(
                    left: (anchor.dx - width / 2 - 14).clamp(0.0, bounds.maxWidth - width),
                    top: above ? null : y,
                    bottom: above ? y : null,
                    width: width,
                    child: ConstrainedBox(
                      constraints: BoxConstraints(maxHeight: bounds.maxHeight - y),
                      child: Glass(
                        radius: 26,
                        child: Material(
                          type: MaterialType.transparency,
                          child: SingleChildScrollView(
                            padding: const EdgeInsets.symmetric(vertical: 7),
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                if (item.isPlayable || group) row(_Action.play, '播放', Icons.play_arrow_outlined),
                                if ((item.isPlayable || group) && (Platform.isIOS || Platform.isAndroid))
                                  row(_Action.cast, '投屏播放', Icons.cast),
                                if (detail) ...[
                                  row(_Action.download, '下载', Icons.download_outlined),
                                  row(_Action.manage, '下载管理', Icons.download_done_outlined),
                                  const Divider(indent: 16, endIndent: 16),
                                ],
                                row(
                                  _Action.favorite,
                                  item.favorite ? '取消收藏' : '添加到收藏夹',
                                  item.favorite ? Icons.favorite : Icons.favorite_border,
                                ),
                                row(
                                  _Action.played,
                                  item.played ? '标记为未观看' : '标记为已观看',
                                  item.played ? Icons.check_circle : Icons.check_circle_outline,
                                ),
                                if (detail) ...[
                                  row(_Action.versions, '搜索其他版本', Icons.manage_search),
                                  row(_Action.copy, '复制片名', Icons.copy_outlined),
                                  row(_Action.refresh, '刷新详情', Icons.refresh),
                                ],
                                if (group || item.type == 'Movie' || item.type == 'Episode') ...[
                                  const Divider(indent: 16, endIndent: 16),
                                  row(_Action.delete, '删除', Icons.delete_outline, danger: true),
                                ],
                              ],
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ],
              );
            },
          ),
        ),
      );
    },
  );
  if (action == null || !context.mounted) return;
  final client = ref.read(clientProvider)!;
  try {
    switch (action) {
      case _Action.refresh:
        ref.invalidate(itemProvider(item.id));
        return;
      case _Action.copy:
        await Clipboard.setData(ClipboardData(text: item.name));
        if (context.mounted) _notify(context, '已复制片名');
        return;
      case _Action.manage:
        openDownloads(context);
        return;
      case _Action.versions:
        await versions(context, client, item, media: media);
        return;
      case _Action.play:
      case _Action.cast:
      case _Action.download:
        BaseItem? target = media ?? item;
        if (group && (media == null || action == _Action.download)) {
          final episodes = await client.episodes(
            item.seriesId ?? item.id,
            seasonId: item.type == 'Season' ? item.id : null,
          );
          if (!context.mounted) return;
          if (episodes.isEmpty) {
            _notify(context, '暂无可播放的剧集');
            return;
          }
          target = action == _Action.download
              ? await _choose(context, '选择下载剧集', episodes, (e) => e.caption)
              : episodes.where((e) => !e.played && e.positionTicks > 0).firstOrNull ??
                    episodes.where((e) => !e.played).firstOrNull ??
                    episodes.first;
        }
        if (!context.mounted || target == null) return;
        if (action == _Action.download) {
          final info = await client.playbackInfo(target.id);
          if (!context.mounted) return;
          if (info.sources.isEmpty) {
            _notify(context, '没有可下载的版本');
            return;
          }
          final src = await _choose(
            context,
            '选择下载版本',
            info.sources,
            (s) => [
              s.name,
              s.container ?? '',
              if (s.raw['Size'] is num) '${(s.raw['Size'] / 1048576).round()} MB',
            ].where((v) => v.isNotEmpty).join(' · '),
          );
          if (src == null || !context.mounted) return;
          await ref.read(downloadsProvider).add(target, src);
          if (context.mounted) openDownloads(context);
          return;
        }
        if (action == _Action.cast) {
          if (Platform.isIOS) {
            final ok = await showDialog<bool>(
              context: context,
              builder: (c) => AlertDialog(
                title: const Text('投屏播放'),
                content: const Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text('选择 AirPlay 设备。如果只传出声音，请在控制中心开启屏幕镜像。'),
                    SizedBox(width: 64, height: 64, child: UiKitView(viewType: 'hyperstage/route')),
                  ],
                ),
                actions: [
                  TextButton(onPressed: () => Navigator.pop(c), child: const Text('取消')),
                  FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('开始播放')),
                ],
              ),
            );
            if (ok != true || !context.mounted) return;
          } else {
            await const MethodChannel('hyperstage/levels').invokeMethod<void>('cast');
            if (!context.mounted) return;
          }
        }
        _play(context, target);
        return;
      case _Action.favorite:
        await client.setFavorite(item.id, !item.favorite);
        break;
      case _Action.played:
        await client.setPlayed(item.id, !item.played);
        break;
      case _Action.delete:
        final result = await _delete(context, client, item);
        if (result == null || !context.mounted) return;
        final errors = (result['errors'] as List?) ?? [];
        _notify(context, errors.isEmpty ? '已删除所选文件' : '部分文件删除失败：${errors.first}');
        if (detail && closeDeleted && result['gone'] == true && context.canPop()) context.pop();
    }
    if (!context.mounted) return;
    ref.invalidate(itemProvider(item.id));
    ref.invalidate(libraryChangeProvider);
    ref.invalidate(favoritesProvider);
    ref.invalidate(homeProvider);
    ref.invalidate(recommendProvider);
    ref.invalidate(episodesProvider);
    ref.invalidate(similarProvider);
    ref.invalidate(historyProvider);
    if (action == _Action.favorite) _notify(context, item.favorite ? '已取消收藏' : '已收藏');
    if (action == _Action.played) _notify(context, item.played ? '已标记为未观看' : '已标记为已观看');
  } catch (e) {
    if (context.mounted) _notify(context, e is ApiError ? e.message : '操作失败，请检查设备和服务器是否支持');
  }
}

void _play(BuildContext context, BaseItem item, {String? source}) {
  final host = PlaybackHost.of(context);
  final ticks = item.played ? 0 : item.positionTicks;
  if (host != null) {
    host.open(PlayerPage(itemId: item.id, startTicks: ticks, sourceId: source));
  } else {
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => PlayerPage(itemId: item.id, startTicks: ticks, sourceId: source),
      ),
    );
  }
}

Future<T?> _choose<T>(BuildContext context, String title, List<T> choices, String Function(T) label) =>
    showModalBottomSheet<T>(
      context: context,
      showDragHandle: true,
      builder: (c) => SafeArea(
        child: ListView.builder(
          shrinkWrap: true,
          itemCount: choices.length + 1,
          itemBuilder: (_, i) => i == 0
              ? ListTile(title: Text(title, style: Theme.of(c).textTheme.titleLarge))
              : ListTile(title: Text(label(choices[i - 1])), onTap: () => Navigator.pop(c, choices[i - 1])),
        ),
      ),
    );

Future<Map<String, dynamic>?> _delete(BuildContext context, HyperStageClient client, BaseItem item) async {
  final path = '/HyperStage/Delete/${Uri.encodeComponent(item.id)}';
  final preview = await client.getJson(path);
  if (!context.mounted) return null;
  final files = (preview['files'] as List).whereType<Map>().toList();
  final picked = <String, String>{};
  final ok = await showDialog<bool>(
    context: context,
    builder: (c) => StatefulBuilder(
      builder: (c, update) => AlertDialog(
        title: Text('删除「${item.name}」中的文件？'),
        content: SizedBox(
          width: 400,
          child: ListView(
            shrinkWrap: true,
            children: [
              const Text('请逐项核对。所选文件的本地 STRM、附属文件和记录将一并清理。'),
              if (files.isEmpty) const Text('没有可删除的文件'),
              for (final f in files)
                CheckboxListTile(
                  contentPadding: EdgeInsets.zero,
                  title: Text(f['name'].toString()),
                  subtitle: Text(
                    [
                      switch (f['action']) {
                        'cloud' => '115 源文件也将移入回收站',
                        'local' => '仅清理本地文件',
                        _ => '不可删除',
                      },
                      if (f['note'] != null) f['note'],
                    ].join(' '),
                    style: TextStyle(color: f['action'] == 'cloud' ? Colors.red : null),
                  ),
                  value: picked.containsKey(f['id']),
                  onChanged: !['cloud', 'local'].contains(f['action'])
                      ? null
                      : (v) => update(() {
                          if (v == true) {
                            picked[f['id']] = f['action'];
                          } else {
                            picked.remove(f['id']);
                          }
                        }),
                ),
            ],
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c), child: const Text('取消')),
          TextButton(
            onPressed: picked.isEmpty ? null : () => Navigator.pop(c, true),
            child: Text('确认删除 ${picked.length} 项', style: const TextStyle(color: Colors.red)),
          ),
        ],
      ),
    ),
  );
  if (ok != true || !context.mounted) return null;
  return client.postJson(path, data: {'files': picked});
}

Future<void> versions(BuildContext context, HyperStageClient client, BaseItem item, {BaseItem? media}) async {
  final search = client
      .search(item.name)
      .then((list) => list.where((i) => i.id != item.id && i.type == item.type).toList());
  final sources = (media ?? item).sources.map((s) => MediaSource(s.cast<String, dynamic>())).toList();
  final choice = await showModalBottomSheet<Object>(
    context: context,
    backgroundColor: Colors.transparent,
    isScrollControlled: true,
    useSafeArea: true,
    builder: (c) => FractionallySizedBox(
      heightFactor: .67,
      child: Glass(
        child: SafeArea(
          child: Column(
            children: [
              const SizedBox(width: 46, child: Divider(height: 26, thickness: 5)),
              Text('搜索其他版本', style: Theme.of(c).textTheme.titleLarge),
              Expanded(
                child: FutureBuilder<List<BaseItem>>(
                  future: search,
                  builder: (c, snapshot) {
                    final matches = snapshot.data ?? [];
                    return ListView(
                      children: [
                        if (snapshot.connectionState != ConnectionState.done)
                          const LinearProgressIndicator()
                        else if (snapshot.hasError)
                          const Center(child: Text('同名搜索失败'))
                        else
                          Center(child: Text('当前条目 ${sources.length} 个片源 · 相关条目 ${matches.length} 个')),
                        for (final source in sources)
                          ListTile(
                            leading: const Icon(Icons.play_circle_outline),
                            title: Text(source.name.isEmpty ? '播放此版本' : source.name),
                            subtitle: Text(sourceMarks(source.raw).join(' · ')),
                            onTap: () => Navigator.pop(c, source),
                          ),
                        for (final match in matches)
                          ListTile(
                            title: Text(match.name),
                            subtitle: Text(match.caption),
                            trailing: const Icon(Icons.chevron_right),
                            onTap: () => Navigator.pop(c, match),
                          ),
                      ],
                    );
                  },
                ),
              ),
            ],
          ),
        ),
      ),
    ),
  );
  if (!context.mounted) return;
  if (choice is BaseItem) context.push('/item/${choice.id}');
  if (choice is MediaSource) _play(context, media ?? item, source: choice.id);
}
