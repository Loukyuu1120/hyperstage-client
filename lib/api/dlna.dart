import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:http/http.dart' as http;
import 'package:xml/xml.dart';

/// 局域网里能投屏的电视、盒子（DLNA / UPnP 的 MediaRenderer）
class DlnaRenderer {
  DlnaRenderer({required this.name, required this.location, required this.controlUrl, this.model = ''});

  final String name;
  final String model;

  /// 设备描述文件的地址，同一台设备用它去重
  final Uri location;

  /// AVTransport 服务的控制地址，投屏、暂停、停止都发到这里
  final Uri controlUrl;

  /// 从设备描述 XML 里取出名字和 AVTransport 的控制地址；不是播放器就返回 null
  static DlnaRenderer? fromDescription(String xml, Uri location) {
    final doc = XmlDocument.parse(xml);
    String? text(XmlElement e, String name) => e.findAllElements(name).firstOrNull?.innerText.trim();
    final root = doc.rootElement;
    final base = text(root, 'URLBase');
    final baseUri = base == null || base.isEmpty ? location : Uri.parse(base);
    for (final service in root.findAllElements('service')) {
      final type = text(service, 'serviceType') ?? '';
      if (!type.contains(':service:AVTransport:')) continue;
      final control = text(service, 'controlURL');
      if (control == null || control.isEmpty) continue;
      final device = root.findAllElements('device').firstOrNull;
      return DlnaRenderer(
        name: (device == null ? null : text(device, 'friendlyName')) ?? location.host,
        model: (device == null ? null : text(device, 'modelName')) ?? '',
        location: location,
        controlUrl: baseUri.resolve(control),
      );
    }
    return null;
  }

  Future<void> _soap(String action, String body, {http.Client? client}) async {
    final c = client ?? http.Client();
    try {
      final envelope =
          '<?xml version="1.0" encoding="utf-8"?>'
          '<s:Envelope xmlns:s="http://schemas.xmlsoap.org/soap/envelope/" '
          's:encodingStyle="http://schemas.xmlsoap.org/soap/encoding/"><s:Body>'
          '<u:$action xmlns:u="urn:schemas-upnp-org:service:AVTransport:1"><InstanceID>0</InstanceID>$body</u:$action>'
          '</s:Body></s:Envelope>';
      final r = await c
          .post(
            controlUrl,
            headers: {
              'Content-Type': 'text/xml; charset="utf-8"',
              'SOAPAction': '"urn:schemas-upnp-org:service:AVTransport:1#$action"',
            },
            body: utf8.encode(envelope),
          )
          .timeout(const Duration(seconds: 8));
      if (r.statusCode >= 300) throw HttpException('$name 拒绝了投屏（$action ${r.statusCode}）');
    } finally {
      if (client == null) c.close();
    }
  }

  /// 把地址交给电视播放。有些电视不带元数据就不播，所以附上一份最简单的 DIDL-Lite
  Future<void> play(String url, String title, {http.Client? client}) async {
    final meta = didl(url, title);
    await _soap(
      'SetAVTransportURI',
      '<CurrentURI>${_escape(url)}</CurrentURI><CurrentURIMetaData>${_escape(meta)}</CurrentURIMetaData>',
      client: client,
    );
    await _soap('Play', '<Speed>1</Speed>', client: client);
  }

  Future<void> pause({http.Client? client}) => _soap('Pause', '', client: client);
  Future<void> resume({http.Client? client}) => _soap('Play', '<Speed>1</Speed>', client: client);
  Future<void> stop({http.Client? client}) => _soap('Stop', '', client: client);

  /// 跳到某个时间点，格式 H:MM:SS
  Future<void> seek(Duration to, {http.Client? client}) {
    final h = to.inHours, m = to.inMinutes % 60, s = to.inSeconds % 60;
    final target = '$h:${'$m'.padLeft(2, '0')}:${'$s'.padLeft(2, '0')}';
    return _soap('Seek', '<Unit>REL_TIME</Unit><Target>$target</Target>', client: client);
  }

  static String didl(String url, String title) =>
      '<DIDL-Lite xmlns="urn:schemas-upnp-org:metadata-1-0/DIDL-Lite/" '
      'xmlns:dc="http://purl.org/dc/elements/1.1/" xmlns:upnp="urn:schemas-upnp-org:metadata-1-0/upnp/">'
      '<item id="0" parentID="-1" restricted="1"><dc:title>${_escape(title)}</dc:title>'
      '<upnp:class>object.item.videoItem</upnp:class>'
      '<res protocolInfo="http-get:*:video/*:*">${_escape(url)}</res></item></DIDL-Lite>';

  static String _escape(String s) => s
      .replaceAll('&', '&amp;')
      .replaceAll('<', '&lt;')
      .replaceAll('>', '&gt;')
      .replaceAll('"', '&quot;')
      .replaceAll("'", '&apos;');
}

/// 从 SSDP 回应里取出 LOCATION
Uri? ssdpLocation(String response) {
  for (final line in const LineSplitter().convert(response)) {
    final i = line.indexOf(':');
    if (i > 0 && line.substring(0, i).trim().toLowerCase() == 'location') {
      return Uri.tryParse(line.substring(i + 1).trim());
    }
  }
  return null;
}

/// 在局域网里广播找投屏设备，边找边通过 [onFound] 报给界面，[timeout] 后结束
Future<List<DlnaRenderer>> discoverRenderers({
  Duration timeout = const Duration(seconds: 4),
  void Function(DlnaRenderer)? onFound,
}) async {
  final found = <String, DlnaRenderer>{};
  final pending = <Future<void>>[];
  final seen = <String>{};
  final socket = await RawDatagramSocket.bind(InternetAddress.anyIPv4, 0);
  final client = http.Client();
  try {
    socket.broadcastEnabled = true;
    socket.multicastHops = 4;
    final sub = socket.listen((event) {
      if (event != RawSocketEvent.read) return;
      final packet = socket.receive();
      if (packet == null) return;
      final location = ssdpLocation(utf8.decode(packet.data, allowMalformed: true));
      if (location == null || !location.isScheme('http') || !seen.add(location.toString())) return;
      pending.add(
        client
            .get(location)
            .timeout(const Duration(seconds: 3))
            .then((r) {
              if (r.statusCode != 200) return;
              final renderer = DlnaRenderer.fromDescription(utf8.decode(r.bodyBytes, allowMalformed: true), location);
              if (renderer == null || found.containsKey(renderer.location.toString())) return;
              found[renderer.location.toString()] = renderer;
              onFound?.call(renderer);
            })
            .catchError((_) {}),
      );
    });
    final target = InternetAddress('239.255.255.250');
    for (final st in const [
      'urn:schemas-upnp-org:service:AVTransport:1',
      'urn:schemas-upnp-org:device:MediaRenderer:1',
    ]) {
      final msg =
          'M-SEARCH * HTTP/1.1\r\nHOST: 239.255.255.250:1900\r\nMAN: "ssdp:discover"\r\nMX: 2\r\nST: $st\r\n\r\n';
      // 丢包常见，发两次
      socket.send(utf8.encode(msg), target, 1900);
      await Future<void>.delayed(const Duration(milliseconds: 150));
      socket.send(utf8.encode(msg), target, 1900);
    }
    await Future<void>.delayed(timeout);
    await sub.cancel();
    await Future.wait(pending);
  } finally {
    socket.close();
    client.close();
  }
  return found.values.toList();
}
