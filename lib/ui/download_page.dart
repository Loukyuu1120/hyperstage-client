import '../state/subtitle_selection.dart';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:media_kit/media_kit.dart';
import 'package:media_kit_video/media_kit_video.dart';

import '../state/downloads.dart';

void openDownloads(BuildContext context) =>
    Navigator.of(context).push(MaterialPageRoute(builder: (_) => const DownloadPage()));

class DownloadPage extends ConsumerWidget {
  const DownloadPage({super.key});
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final downloads = ref.watch(downloadsProvider);
    return Scaffold(
      appBar: AppBar(title: const Text('下载管理')),
      body: SafeArea(
        child: ListenableBuilder(
          listenable: downloads,
          builder: (context, _) => downloads.tasks.isEmpty
              ? Center(child: Text(downloads.storageError ?? '暂无下载'))
              : ListView(
                  children: [
                    const Padding(padding: EdgeInsets.all(16), child: Text('下载保存在本机。下载期间请保持应用在前台。')),
                    for (final t in downloads.tasks)
                      ListTile(
                        title: Text(t.title, maxLines: 2, overflow: TextOverflow.ellipsis),
                        leading: Icon(t.complete ? Icons.play_circle_outline : Icons.download_outlined),
                        onTap: t.complete
                            ? () => Navigator.push(context, MaterialPageRoute(builder: (_) => _LocalVideo(t)))
                            : null,
                        subtitle: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            if (t.active) LinearProgressIndicator(value: t.total > 0 ? t.bytes / t.total : null),
                            Text(
                              t.error ??
                                  '${(t.bytes / 1048576).toStringAsFixed(1)} MB ${t.complete
                                      ? '· 已完成'
                                      : t.total > 0
                                      ? ' / ${(t.total / 1048576).toStringAsFixed(1)} MB'
                                      : ''}',
                            ),
                          ],
                        ),
                        trailing: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            if (t.error != null && !t.active)
                              IconButton(
                                tooltip: '重试',
                                onPressed: () => downloads.start(t),
                                icon: const Icon(Icons.refresh),
                              ),
                            if (t.active)
                              IconButton(
                                tooltip: '取消下载',
                                onPressed: () => downloads.cancel(t),
                                icon: const Icon(Icons.close),
                              )
                            else
                              IconButton(
                                tooltip: '移除下载',
                                onPressed: () async {
                                  final ok = await showDialog<bool>(
                                    context: context,
                                    builder: (c) => AlertDialog(
                                      title: const Text('移除本机下载？'),
                                      content: Text(t.title),
                                      actions: [
                                        TextButton(onPressed: () => Navigator.pop(c), child: const Text('取消')),
                                        TextButton(onPressed: () => Navigator.pop(c, true), child: const Text('移除')),
                                      ],
                                    ),
                                  );
                                  if (ok == true) {
                                    try {
                                      await downloads.remove(t);
                                    } catch (_) {
                                      if (context.mounted) {
                                        ScaffoldMessenger.of(context)
                                            .showSnackBar(const SnackBar(content: Text('移除失败')));
                                      }
                                    }
                                  }
                                },
                                icon: const Icon(Icons.delete_outline),
                              ),
                          ],
                        ),
                      ),
                  ],
                ),
        ),
      ),
    );
  }
}

class _LocalVideo extends StatefulWidget {
  const _LocalVideo(this.task);
  final DownloadTask task;
  @override
  State<_LocalVideo> createState() => _LocalVideoState();
}

class _LocalVideoState extends State<_LocalVideo> {
  final player = Player();
  late final subtitles = SubtitleSelection(player);
  late final VideoController controller;
  @override
  void initState() {
    super.initState();
    controller = VideoController(player);
    player.open(Media(widget.task.file.uri.toString())).then((_) {
      if (mounted) subtitles.watch();
    });
  }

  @override
  void dispose() {
    subtitles.reset();
    player.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: Text(widget.task.title)),
    backgroundColor: Colors.black,
    body: Center(child: Video(controller: controller)),
  );
}
