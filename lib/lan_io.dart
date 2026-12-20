import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'invite.dart';

Future<List<String>> lanAddresses() async {
  final interfaces = await NetworkInterface.list(
    type: InternetAddressType.IPv4,
  );
  // Offer real Wi-Fi and Ethernet adapters before virtual switches and VPNs.
  interfaces.sort((a, b) {
    int order(String name) =>
        RegExp(
          r'virtual|vmware|vEthernet|tunnel|docker|wsl',
          caseSensitive: false,
        ).hasMatch(name)
        ? 1
        : 0;
    return order(a.name).compareTo(order(b.name));
  });
  return {
    for (final device in interfaces)
      for (final address in device.addresses)
        if (privateAddress(address.address)) address.address,
  }.toList();
}

Future<List<String>> findLan([String number = '*']) async {
  final answers = <String>{};
  final sockets = <RawDatagramSocket>[];
  try {
    for (final address in await lanAddresses()) {
      try {
        final socket = await RawDatagramSocket.bind(address, 0);
        sockets.add(socket);
        socket.broadcastEnabled = true;
        socket.listen((event) {
          if (event != RawSocketEvent.read) return;
          final packet = socket.receive();
          if (packet == null ||
              packet.port != discoveryPort ||
              packet.data.length != 21 ||
              !privateAddress(packet.address.address) ||
              answers.length >= 24)
            return;
          final reply = ascii.decode(packet.data, allowInvalid: true);
          final m = RegExp(r'^relay/1 here (\d{8})$').firstMatch(reply);
          if (m != null && (number == '*' || number == m[1]))
            answers.add('${packet.address.address}/${m[1]}');
        }, onError: (_) {});
        socket.send(
          ascii.encode('relay/1 find $number'),
          InternetAddress('255.255.255.255'),
          discoveryPort,
        );
      } on SocketException {
        continue;
      }
    }
    if (sockets.isNotEmpty)
      await Future<void>.delayed(const Duration(milliseconds: 1300));
    return answers.toList();
  } finally {
    for (final socket in sockets) {
      socket.close();
    }
  }
}

/// A temporary two-person signaling room for installed apps on a private LAN.
/// No file frames, peer keys or invitation secret pass through this listener.
class LanRoom {
  final HttpServer _server;
  final String number;
  final bool visible;
  final Map<String, WebSocket> _peers = {};
  bool _closed = false;
  int _attempts = 0;
  Timer? _expire;
  RawDatagramSocket? _udp;
  LanRoom._(this._server, this.number, this.visible);
  Uri get endpoint =>
      Uri(scheme: 'http', host: _server.address.address, port: _server.port);
  static Future<LanRoom> open(String number, String address, bool visible) {
    if (!privateAddress(address))
      throw const FormatException('Choose a private Wi-Fi network');
    return listen(number, InternetAddress(address), visible: visible);
  }

  static Future<LanRoom> listen(
    String number,
    InternetAddress address, {
    int port = lanPort,
    bool visible = false,
    bool discovery = true,
  }) async {
    if (!RegExp(r'^\d{8}$').hasMatch(number) ||
        (!address.isLoopback && !privateAddress(address.address)))
      throw const FormatException('Invalid local invitation');
    final server = await HttpServer.bind(address, port, backlog: 6);
    server.idleTimeout = const Duration(seconds: 5);
    final room = LanRoom._(server, number, visible);
    room._expire = Timer(const Duration(minutes: 5), room.close);
    if (discovery) await room._enableDiscovery();
    unawaited(room._accept());
    return room;
  }

  Future<void> _enableDiscovery() async {
    try {
      final socket = _udp = await RawDatagramSocket.bind(
        InternetAddress.anyIPv4,
        discoveryPort,
      );
      var replies = 0;
      socket.listen((event) {
        if (event != RawSocketEvent.read) return;
        final packet = socket.receive();
        if (packet == null ||
            !privateAddress(packet.address.address) ||
            packet.data.length > 24 ||
            _peers.length != 1 ||
            replies >= 60)
          return;
        final reply = discoveryReply(
          ascii.decode(packet.data, allowInvalid: true),
          number,
          visible,
        );
        if (reply != null) {
          replies++;
          try {
            socket.send(ascii.encode(reply), packet.address, packet.port);
          } on SocketException {
            return;
          }
        }
      }, onError: (_) {});
    } on SocketException {
      // Some networks prohibit UDP broadcasts. The QR and address still work.
    }
  }

  Future<void> _accept() async {
    try {
      await for (final req in _server) {
        final origin = req.headers.value('origin');
        final sender = req.connectionInfo?.remoteAddress;
        final role = req.uri.pathSegments.lastOrNull;
        final local =
            sender != null &&
            (privateAddress(sender.address) || sender.isLoopback);
        final admitted = role == 'host'
            ? _peers.isEmpty && sender?.address == _server.address.address
            : role == 'guest' &&
                  _peers.containsKey('host') &&
                  _peers.length == 1;
        if (_closed ||
            origin != null ||
            !local ||
            !admitted ||
            req.uri.path != '/room/$number/$role' ||
            req.uri.hasQuery ||
            !WebSocketTransformer.isUpgradeRequest(req)) {
          req.response.statusCode = 403;
          req.response.persistentConnection = false;
          await req.response.close();
          if (++_attempts >= 40) {
            await close();
            break;
          }
          continue;
        }
        final socket = await WebSocketTransformer.upgrade(
          req,
          compression: CompressionOptions.compressionOff,
        );
        if (_closed) {
          await socket.close();
          break;
        }
        _peers[role!] = socket;
        if (_peers.length == 1) {
          socket.add('{"type":"waiting"}');
        } else {
          _udp?.close();
          for (final peer in _peers.values) {
            peer.add('{"type":"paired"}');
          }
        }
        var count = 0;
        socket.listen(
          (packet) {
            if (_closed) return;
            if (packet is! String ||
                packet.length > 65536 ||
                ++count > 512 ||
                _peers.length != 2) {
              close();
              return;
            }
            try {
              final m = jsonDecode(packet) as Map;
              final type = m['type'];
              final clean = switch (type) {
                'ready' when role == 'guest' => {'type': 'ready'},
                'offer' || 'answer'
                    when m['sdp'] is String &&
                        (type == 'offer') == (role == 'host') =>
                  {'type': type, 'sdp': m['sdp']},
                'ice'
                    when m['candidate'] is String &&
                        m['candidate'].length < 4096 &&
                        m['index'] is int &&
                        (m['mid'] == null || m['mid'] is String) =>
                  {
                    'type': 'ice',
                    'candidate': m['candidate'],
                    'index': m['index'],
                    'mid': m['mid'],
                  },
                _ => null,
              };
              if (clean == null) {
                close();
                return;
              }
              _peers[role == 'host' ? 'guest' : 'host']?.add(jsonEncode(clean));
            } catch (_) {
              close();
            }
          },
          onDone: close,
          onError: (_) => close(),
        );
      }
    } catch (_) {
      await close();
    }
  }

  Future<void> close() async {
    if (_closed) return;
    _closed = true;
    _expire?.cancel();
    _udp?.close();
    for (final socket in _peers.values) {
      socket.close();
    }
    _peers.clear();
    await _server.close(force: true);
  }
}
