import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path_provider/path_provider.dart';
import 'package:uuid/uuid.dart';

import '../api/client.dart';
import '../api/models.dart';
import 'session.dart';

final downloadsProvider = Provider((ref) {
  final store = Downloads(requireClient(ref));
  ref.onDispose(store.dispose);
  return store;
});

class DownloadTask {
  DownloadTask(this.title, this.itemId, this.sourceId, this.file);
  final String title, itemId, sourceId;
  final File file;
  int bytes = 0, total = 0;
  bool complete = false;
  String? error;
  HttpClient? connection;
  bool get active => connection != null;
}

class Downloads extends ChangeNotifier {
  Downloads(this.client, {Directory? directory}) {
    ready = _restore(directory);
  }
  final HyperStageClient client;
  late final Future<void> ready;
  late Directory folder;
  final tasks = <DownloadTask>[];
  bool closed = false;
  String? storageError;

  Future<void> _restore(Directory? root) async {
    try {
      final owner = base64Url.encode(utf8.encode('${client.baseUrl}|${client.userId}'));
      final base = root ?? await getApplicationSupportDirectory();
      folder = await Directory('${base.path}/downloads/$owner').create(recursive: true);
      await for (final f in folder.list(followLinks: false)) {
        if (closed) return;
        if (f is File && f.path.endsWith('.part')) {
          await f.delete().catchError((_) => f);
          continue;
        }
        if (f is! File || !f.path.endsWith('.json')) continue;
        try {
          final meta = jsonDecode(await f.readAsString());
          final file = File(f.path.substring(0, f.path.length - 5));
          final size = await file.length();
          if (size != meta['bytes']) continue;
          tasks.add(
            DownloadTask(meta['title'], meta['item'], meta['source'], file)
              ..complete = true
              ..bytes = size
              ..total = size,
          );
        } catch (_) {
          continue;
        }
      }
    } catch (_) {
      storageError = '无法访问本地下载目录';
    }
    if (!closed) notifyListeners();
  }

  Future<DownloadTask> add(BaseItem item, MediaSource source) async {
    await ready;
    if (closed || storageError != null) throw ApiError(storageError ?? '账号已切换');
    final existing = tasks.where((t) => t.itemId == item.id && t.sourceId == source.id).firstOrNull;
    if (existing != null) {
      if (existing.error != null) unawaited(start(existing));
      return existing;
    }
    final ext = source.container?.toLowerCase() ?? '';
    final suffix = RegExp(r'^[a-z0-9]{1,8}$').hasMatch(ext) ? ext : 'video';
    final title = [
      item.displayName,
      if (item.type == 'Episode') item.caption,
      source.name,
    ].where((v) => v.isNotEmpty).join(' · ');
    final task = DownloadTask(title, item.id, source.id, File('${folder.path}/${const Uuid().v4()}.$suffix'));
    tasks.insert(0, task);
    unawaited(start(task));
    return task;
  }

  Future<void> start(DownloadTask task) async {
    if (closed || task.active || task.complete) return;
    final http = HttpClient()
      ..userAgent = userAgent
      ..autoUncompress = false
      ..connectionTimeout = const Duration(seconds: 15);
    task.connection = http;
    task.error = null;
    task.bytes = task.total = 0;
    notifyListeners();
    final tmp = File('${task.file.path}.part');
    try {
      final uri = Uri.parse('${client.baseUrl}/Items/${Uri.encodeComponent(task.itemId)}/Download')
          .replace(queryParameters: {'Static': 'true', 'MediaSourceId': task.sourceId, 'api_key': ?client.token});
      final req = await http.getUrl(uri);
      req.headers.set('Accept-Encoding', 'identity');
      final response = await req.close().timeout(const Duration(seconds: 30));
      final mime = response.headers.contentType?.mimeType;
      if (response.statusCode != 200 || mime == 'application/json' || mime?.startsWith('text/') == true) {
        throw ApiError('下载失败（HTTP ${response.statusCode}）');
      }
      task.total = response.contentLength;
      final clock = Stopwatch()..start();
      final sink = tmp.openWrite();
      try {
        await sink.addStream(
          response.timeout(const Duration(seconds: 45)).map((chunk) {
            task.bytes += chunk.length;
            if (!closed && clock.elapsedMilliseconds >= 250) {
              clock.reset();
              notifyListeners();
            }
            return chunk;
          }),
        );
      } finally {
        await sink.close();
      }
      if (closed || task.bytes == 0 || (task.total > 0 && task.total != task.bytes)) throw ApiError('下载不完整');
      await tmp.rename(task.file.path);
      await File('${task.file.path}.json').writeAsString(
        jsonEncode({'item': task.itemId, 'source': task.sourceId, 'title': task.title, 'bytes': task.bytes}),
        flush: true,
      );
      task.complete = true;
    } catch (e) {
      debugPrint('download ${e.runtimeType}');
      task.error = task.error ?? (e is ApiError ? e.message : '下载中断，请检查网络及剩余空间');
      if (await tmp.exists()) await tmp.delete().catchError((_) => tmp);
    } finally {
      http.close(force: true);
      task.connection = null;
      if (!closed) notifyListeners();
    }
  }

  void cancel(DownloadTask task) {
    task.error = '已取消';
    task.connection?.close(force: true);
  }

  Future<void> remove(DownloadTask task) async {
    if (task.active) return;
    for (final file in [task.file, File('${task.file.path}.json')]) {
      if (await file.exists()) await file.delete();
    }
    tasks.remove(task);
    if (!closed) notifyListeners();
  }

  @override
  void dispose() {
    closed = true;
    for (final t in tasks) {
      t.connection?.close(force: true);
    }
    super.dispose();
  }
}
