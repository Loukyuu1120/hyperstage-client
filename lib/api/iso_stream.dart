import 'dart:async';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'bluray.dart';
import 'client.dart';

/// 播放器只能读取本次选中的正片，不能把任意 URL 转发到局域网。
class IsoStream {
  IsoStream(this.entry);
  final Uri entry;
  final _http = HttpClient()
    ..autoUncompress = false
    ..userAgent = userAgent
    ..connectionTimeout = const Duration(seconds: 10);
  HttpServer? _server;
  bool _closed = false;
  Uri? _direct;
  int _size = 0;
  final _blocks = <int, Uint8List>{};
  int _requests = 0;
  late final List<Extent> _feature;
  late final int _length;
  final _path =
      '/${List.generate(16, (_) => Random.secure().nextInt(256).toRadixString(16).padLeft(2, "0")).join()}.m2ts';

  void close() {
    _closed = true;
    _http.close(force: true);
    _server?.close(force: true);
    _blocks.clear();
  }

  Future<Uri> open() async {
    try {
      await _metadata(256 * sector, sector);
      _feature = await BlurayDisc(_metadata, _size).mainFeature();
      _length = _feature.fold(0, (n, e) => n + e.length);
      final probe = BytesBuilder();
      for (final e in discSlice(_feature, 0, 192 * 5)) {
        probe.add(await _metadata(e.start, e.length));
      }
      final first = probe.takeBytes();
      for (int i = 4; i < first.length; i += 192) {
        if (first[i] != 0x47) throw const FormatException('正片不是可直接读取的 M2TS');
      }
      _blocks.clear();
      final server = _server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      if (_closed) throw StateError('播放已关闭');
      server.listen(_serve);
      return Uri(scheme: 'http', host: '127.0.0.1', port: server.port, path: _path);
    } catch (_) {
      close();
      rethrow;
    }
  }

  Future<HttpClientResponse> _range(int start, int count) async {
    var uri = _direct ?? entry;
    final last = start + count - 1;
    for (int n = 0; n < 7; n++) {
      if (_closed) throw StateError('已停止');
      final req = await _http.getUrl(uri);
      req.followRedirects = false;
      req.headers.set('Range', 'bytes=$start-$last');
      req.headers.set('Accept-Encoding', 'identity');
      final res = await req.close().timeout(const Duration(seconds: 18));
      final location = res.headers.value('location');
      if (res.isRedirect && location != null) {
        await res.listen(null).cancel();
        uri = uri.resolve(location);
        if (!['http', 'https'].contains(uri.scheme) || uri.userInfo.isNotEmpty) break;
        continue;
      }
      final m = RegExp(r'^bytes (\d+)-(\d+)/(\d+)$').firstMatch(res.headers.value('content-range') ?? '');
      if (res.statusCode == 206 &&
          m != null &&
          int.tryParse(m[1]!) == start &&
          int.parse(m[2]!) >= start &&
          int.parse(m[2]!) <= last) {
        final size = int.parse(m[3]!);
        if (size > last && (_size == 0 || _size == size)) {
          _size = size;
          _direct = uri;
          return res;
        }
      }
      await res.listen(null).cancel();
      if (uri != entry && _direct != null && [401, 403, 404, 410].contains(res.statusCode)) {
        _direct = null;
        uri = entry;
        continue;
      }
      break;
    }
    throw const FormatException('直链未返回请求的原盘区间');
  }

  Future<Uint8List> _metadata(int offset, int count) async {
    const blockSize = 128 * 1024;
    if (offset < 0 || count < 0 || (_size > 0 && offset + count > _size)) throw const FormatException('目录越界');
    final out = BytesBuilder(copy: false);
    while (count > 0) {
      final key = offset ~/ blockSize * blockSize;
      var block = _blocks[key];
      if (block == null) {
        if (++_requests > 96) throw const FormatException('镜像目录过大');
        final length = _size == 0 ? blockSize : min(_size - key, blockSize);

        final b = BytesBuilder(copy: false);
        for (int attempt = 0; b.length < length && attempt < 8; attempt++) {
          final before = b.length;
          final res = await _range(key + before, length - before);
          await for (final chunk in res.timeout(const Duration(seconds: 12))) {
            if (b.length + chunk.length > length) throw const FormatException('响应过大');
            b.add(chunk);
          }
          if (b.length == before) break;
        }
        if (b.length != length) throw const FormatException('原盘目录不完整');
        block = _blocks[key] = b.takeBytes();
      }
      final from = offset - key;
      final take = min(count, block.length - from);
      if (take <= 0) throw const FormatException('目录越界');
      out.add(Uint8List.sublistView(block, from, from + take));
      count -= take;
      offset += take;
    }
    return out.takeBytes();
  }

  Future<void> _serve(HttpRequest req) async {
    final res = req.response;
    try {
      if (req.uri.path != _path || !['HEAD', 'GET'].contains(req.method)) {
        res.statusCode = 404;
        return;
      }
      final range = req.headers.value('range');
      var start = 0, end = _length - 1;
      res.headers.set('Accept-Ranges', 'bytes');
      if (range != null) {
        final m = RegExp(r'^bytes=(\d*)-(\d*)$').firstMatch(range);
        final left = int.tryParse(m?[1] ?? ''), right = int.tryParse(m?[2] ?? '');
        if (left == null) {
          start = max(0, _length - (right ?? 0));
        } else {
          start = left;
          end = min(end, right ?? end);
        }
        if (start > end) {
          res.statusCode = 416;
          res.headers.set('Content-Range', 'bytes */$_length');
          return;
        }
        res.statusCode = 206;
        res.headers.set('Content-Range', 'bytes $start-$end/$_length');
      }
      res.headers.contentType = ContentType('video', 'mp2t');
      res.contentLength = end - start + 1;
      if (req.method == 'HEAD') return;
      for (final e in discSlice(_feature, start, end - start + 1)) {
        int sent = 0, tries = 0;
        while (sent < e.length) {
          try {
            final before = sent;
            final input = await _range(e.start + sent, min(e.length - sent, 64 * 1024 * 1024));
            await for (final chunk in input.timeout(const Duration(seconds: 25))) {
              if (sent + chunk.length > e.length) throw const FormatException('原盘响应过长');
              res.add(chunk);
              sent += chunk.length;
              await res.flush();
            }
            if (sent == before) throw const HttpException('原盘流提前结束');
            tries = 0;
          } on TimeoutException {
            if (++tries > 1) rethrow;
          } on HttpException {
            if (++tries > 1) rethrow;
          }
        }
      }
    } catch (_) {
      try {
        res.statusCode = 502;
      } catch (_) {}
    } finally {
      try {
        await res.close();
      } catch (_) {}
    }
  }
}
