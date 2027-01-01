import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:hyperstage/api/client.dart';
import 'package:hyperstage/api/models.dart';
import 'package:hyperstage/state/downloads.dart';

void main() {
  test('原片按版本下载，重定向不携带令牌，完成后可以恢复及移除', () async {
    final dir = await Directory.systemTemp.createTemp('stage-download-test');
    addTearDown(() => dir.delete(recursive: true));
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() => server.close(force: true));
    server.listen((request) async {
      if (request.uri.path == '/Items/a/Download') {
        expect(request.uri.queryParameters['MediaSourceId'], 'b');
        expect(request.uri.queryParameters['api_key'], 'test');
        await request.response.redirect(Uri.parse('/cdn'));
        return;
      }
      expect(request.uri.path, '/cdn');
      expect(request.uri.query, isEmpty);
      expect(request.headers.value('User-Agent'), userAgent);
      expect(request.headers.value('X-Emby-Token'), isNull);
      request.response.headers.contentType = ContentType('video', 'mp4');
      request.response.contentLength = 4;
      request.response.add([1, 2, 3, 4]);
      await request.response.close();
    });
    final client = HyperStageClient(
      baseUrl: 'http://127.0.0.1:${server.port}',
      deviceId: 'd',
      deviceName: 'n',
      userId: 'u',
      token: 'test',
    );
    final first = Downloads(client, directory: dir);
    final task = await first.add(BaseItem({'Id': 'a', 'Name': '样片'}), MediaSource({'Id': 'b', 'Container': 'mp4'}));
    while (task.active) {
      await Future<void>.delayed(const Duration(milliseconds: 10));
    }
    expect(task.complete, isTrue, reason: task.error);
    expect(await task.file.readAsBytes(), [1, 2, 3, 4]);
    first.dispose();
    final second = Downloads(client, directory: dir);
    await second.ready;
    expect(second.tasks.single.bytes, 4);
    await second.remove(second.tasks.single);
    expect(await task.file.exists(), isFalse);
    second.dispose();
  });
}
