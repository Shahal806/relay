import 'dart:convert';
import 'dart:io';
import 'dart:async';
import 'package:flutter_test/flutter_test.dart';
import 'package:relay/lan_io.dart';
import 'package:relay/invite.dart';

void main() {
  test(
    'LAN invitation parser confines local connections to private addresses and a fixed port',
    () {
      for (final address in ['192.168.10.42', '10.1.2.3', '172.22.9.5']) {
        final parsed = Invitation.read(
          'relay://$address/12345678.abcdefghijklmnopqrstuvwxyz012345',
        );
        expect(parsed.number, '12345678');
        expect(parsed.local, true);
        expect(parsed.endpoint, Uri.parse('http://$address:$lanPort'));
        expect(Invitation.read('$address/1234 5678').number, '12345678');
      }
      for (final bad in [
        'relay://example.com/12345678',
        '8.8.8.8/12345678',
        '127.0.0.1/12345678',
        '192.168.999.1/12345678',
        '172.32.16.32/12345678',
        '169.254.169.254/12345678',
        '192.168.1.1:1234/12345678',
        'relay://192.168.0.1:1234/12345678',
        'relay://guest@10.0.0.1/12345678',
        'http://test/#12345678',
        'https://x.com/wrong#12345678',
        'ftp://bad/#12345678',
        '192.168.1.02/12345678',
      ]) {
        expect(() => Invitation.read(bad), throwsFormatException, reason: bad);
      }
      expect(Invitation.read('1234 5678').endpoint, isNull);
      expect(
        Invitation.read(
          'https://pair.example/#12345678.abcdefghijklmnopqrstuvwxyz012345',
        ).endpoint,
        Uri.parse('https://pair.example'),
      );
    },
  );
  test(
    'local room pairs once, filters signals and rejects a third device',
    () async {
      final server = await LanRoom.listen(
        '12345678',
        InternetAddress.loopbackIPv4,
        port: 0,
        discovery: false,
      );
      addTearDown(server.close);
      final endpoint = 'ws://127.0.0.1:${server.endpoint.port}/room/12345678';
      Future<WebSocket> join(String role) =>
          WebSocket.connect('$endpoint/$role');
      await expectLater(join('guest'), throwsA(isA<WebSocketException>()));
      final host = await join('host');
      addTearDown(host.close);
      final h = StreamIterator(host);
      expect(await h.moveNext(), isTrue);
      expect(jsonDecode(h.current)['type'], 'waiting');
      final guest = await join('guest');
      addTearDown(guest.close);
      final g = StreamIterator(guest);
      for (final peer in [g, h]) {
        expect(await peer.moveNext(), isTrue);
        expect(jsonDecode(peer.current)['type'], 'paired');
      }
      await expectLater(join('guest'), throwsA(isA<WebSocketException>()));
      guest.add('{"type":"ready","ignored":"x"}');
      expect(await h.moveNext(), isTrue);
      expect(jsonDecode(h.current), {'type': 'ready'});
      host.add('{"type":"offer","sdp":"sample"}');
      expect(await g.moveNext(), isTrue);
      expect(jsonDecode(g.current), {'type': 'offer', 'sdp': 'sample'});
      await h.cancel();
      await g.cancel();
    },
  );
  test(
    'local discovery does not advertise a hidden code or accept malformed requests',
    () {
      expect(discoveryReply('relay/1 find *', '12345678', false), isNull);
      expect(
        discoveryReply('relay/1 find *', '12345678', true),
        'relay/1 here 12345678',
      );
      expect(
        discoveryReply('relay/1 find 12345678', '12345678', false),
        'relay/1 here 12345678',
      );
      expect(discoveryReply('relay/1 find 12345679', '12345678', true), isNull);
      expect(discoveryReply('relay/1 find', '12345678', true), isNull);
    },
  );
}
