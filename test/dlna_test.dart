import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:hyperstage/api/dlna.dart';

const _desc = '''<?xml version="1.0"?>
<root xmlns="urn:schemas-upnp-org:device-1-0">
  <device>
    <deviceType>urn:schemas-upnp-org:device:MediaRenderer:1</deviceType>
    <friendlyName>客厅电视</friendlyName>
    <modelName>TV-55</modelName>
    <serviceList>
      <service>
        <serviceType>urn:schemas-upnp-org:service:RenderingControl:1</serviceType>
        <controlURL>/rc</controlURL>
      </service>
      <service>
        <serviceType>urn:schemas-upnp-org:service:AVTransport:1</serviceType>
        <controlURL>upnp/control/AVTransport1</controlURL>
      </service>
    </serviceList>
  </device>
</root>''';

void main() {
  test('从 SSDP 回应里读出 LOCATION，大小写不敏感', () {
    expect(
      ssdpLocation('HTTP/1.1 200 OK\r\nST: x\r\nlocation: http://192.168.1.20:49152/desc.xml\r\n\r\n'),
      Uri.parse('http://192.168.1.20:49152/desc.xml'),
    );
    expect(ssdpLocation('HTTP/1.1 200 OK\r\n\r\n'), isNull);
  });

  test('从设备描述里取名字和 AVTransport 控制地址', () {
    final r = DlnaRenderer.fromDescription(_desc, Uri.parse('http://192.168.1.20:49152/dev/desc.xml'))!;
    expect(r.name, '客厅电视');
    expect(r.model, 'TV-55');
    expect(r.controlUrl, Uri.parse('http://192.168.1.20:49152/dev/upnp/control/AVTransport1'));
    expect(
      DlnaRenderer.fromDescription(_desc.replaceAll('AVTransport', 'ContentDirectory'), Uri.parse('http://a/')),
      isNull,
    );
  });

  test('投屏先设地址再播放，地址里的 & 会转义', () async {
    final actions = <String>[];
    final bodies = <String>[];
    final client = MockClient((req) async {
      actions.add(req.headers['SOAPAction']!);
      bodies.add(utf8.decode(req.bodyBytes));
      return http.Response('', 200);
    });
    final r = DlnaRenderer.fromDescription(_desc, Uri.parse('http://tv:1/desc.xml'))!;
    await r.play('http://nas:8098/Videos/1/stream?Static=true&api_key=k', '星际穿越', client: client);
    expect(actions.map((a) => a.split('#').last.replaceAll('"', '')), ['SetAVTransportURI', 'Play']);
    expect(bodies.first, contains('Static=true&amp;api_key=k'));
    expect(bodies.first, isNot(contains('<dc:title>')), reason: '元数据要整体转义后再放进去');
    await r.seek(const Duration(hours: 1, minutes: 2, seconds: 3), client: client);
    expect(bodies.last, contains('<Target>1:02:03</Target>'));
  });

  test('电视拒绝时报错', () async {
    final r = DlnaRenderer.fromDescription(_desc, Uri.parse('http://tv:1/desc.xml'))!;
    expect(
      () => r.play('http://x', 't', client: MockClient((_) async => http.Response('', 500))),
      throwsA(isA<Exception>()),
    );
  });
}
