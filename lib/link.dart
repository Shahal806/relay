import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';
import 'package:crypto/crypto.dart';
import 'package:flutter_webrtc/flutter_webrtc.dart';
import 'package:web_socket_channel/web_socket_channel.dart';
import 'core.dart';
import 'identity.dart';

String fingerprint(String sdp) {
  final m = RegExp(r'a=fingerprint:sha-256 ([0-9A-Fa-f:]+)').firstMatch(sdp);
  if (m == null || m[1]!.length != 95)
    throw const FormatException('Missing secure fingerprint');
  return m[1]!.toUpperCase();
}

/// Send one offer per route, even if the guest gets credentials first.
class RouteGate {
  int route = 0;
  bool _local = false, _peer = false, _offered = false;
  bool arrive({required bool local, required int route}) {
    if (route != this.route || _offered) return false;
    if (local) {
      _local = true;
    } else {
      _peer = true;
    }
    _offered = _local && _peer;
    return _offered;
  }

  void fallback() {
    route = 1;
    _local = _peer = _offered = false;
  }
}

class Link {
  final gate = RouteGate();
  final Uri server;
  final Identity identity;
  final String number, secret, name;
  final bool host, local;
  final void Function(String) status;
  final Future<void> Function(String, String, String, bool) verifyPeer;
  final Future<void> Function(Map<String, dynamic>) message;
  final Future<void> Function(Uint8List) binary;
  final void Function() disconnected;
  Link({
    required this.server,
    required this.identity,
    required this.number,
    required this.secret,
    required this.name,
    required this.host,
    this.local = false,
    required this.status,
    required this.verifyPeer,
    required this.message,
    required this.binary,
    required this.disconnected,
  });
  WebSocketChannel? ws;
  RTCPeerConnection? pc;
  RTCDataChannel? dc;
  Timer? timeout;
  bool closed = false,
      open = false,
      authorized = false,
      relay = false,
      _hello = false,
      _proved = false;
  String peerId = '',
      peerName = '',
      _context = '',
      _nonce = '',
      _peerNonce = '';
  final waiting = <RTCIceCandidate>[];
  bool remote = false;
  Future<void> serial = Future.value(), events = Future.value();
  void fail(Object e) {
    if (closed) return;
    status(
      e is FormatException
          ? e.message
          : 'Connection interrupted. Reconnect to try again.',
    );
    close();
  }

  void start() {
    status(host ? 'Creating invitation…' : 'Joining…');
    final socket = ws = WebSocketChannel.connect(
      server.replace(
        scheme: server.scheme == 'https' ? 'wss' : 'ws',
        path: '/room/$number/${host ? "host" : "guest"}',
        fragment: null,
      ),
    );
    socket.ready.catchError((Object e) {
      if (!open)
        fail(
          FormatException(
            local
                ? 'Cannot reach this device on Wi-Fi. Check the address and try again.'
                : 'Pairing unavailable. Check your network or request a new code.',
          ),
        );
    });
    socket.stream.listen(
      (raw) {
        serial = serial
            .then((_) async {
              if (!closed && !open) await signal(jsonDecode(raw));
            })
            .catchError(fail);
      },
      onError: (Object e) {
        if (!open) fail(e);
      },
      onDone: () {
        if (!closed && !open)
          fail(
            const FormatException(
              'Invitation expired or unavailable. Try a new code.',
            ),
          );
      },
    );
  }

  void tell(Map data) {
    if (!closed)
      ws?.sink.add(jsonEncode({...data, if (relay) 'generation': 1}));
  }

  Future<void> signal(Map data) async {
    if (const ['ready', 'offer', 'answer', 'ice'].contains(data['type']) &&
        (data['generation'] ?? 0) != gate.route)
      return;
    switch (data['type']) {
      case 'waiting':
        status('Ready to pair');
        break;
      case 'paired':
        status('Connecting directly…');
        await init([]);
        break;
      case 'retry':
        if (!host && !relay && !open) {
          gate.fallback();
          relay = true;
          status('Checking forwarding…');
          tell({'type': 'turn'});
        }
        break;
      case 'servers':
        if (!relay || gate._local) return;
        final servers = data['iceServers'] as List;
        if (servers.isEmpty)
          throw const FormatException(
            'Forwarding unavailable. Try a shared network or retry later.',
          );
        status('Connecting via Turnix…');
        await init(servers);
        break;
      case 'ready':
        if (host && gate.arrive(local: false, route: gate.route)) await offer();
        break;
      case 'offer':
      case 'answer':
        final p = pc!;
        await p.setRemoteDescription(
          RTCSessionDescription(data['sdp'], data['type']),
        );
        remote = true;
        for (final c in waiting) {
          await p.addCandidate(c);
        }
        waiting.clear();
        if (!host) {
          final answer = await p.createAnswer();
          await p.setLocalDescription(answer);
          tell({'type': 'answer', 'sdp': answer.sdp});
        }
        break;
      case 'ice':
        final c = RTCIceCandidate(
          data['candidate'],
          data['mid'],
          data['index'],
        );
        if (remote) {
          await pc!.addCandidate(c);
        } else {
          waiting.add(c);
        }
    }
  }

  Future<void> offer() async {
    final p = pc!;
    final o = await p.createOffer();
    await p.setLocalDescription(o);
    tell({'type': 'offer', 'sdp': o.sdp});
  }

  Future<void> init(List servers) async {
    final route = gate.route;
    final old = pc;
    pc = null;
    dc = null;
    remote = false;
    waiting.clear();
    await old?.dispose();
    final p = await createPeerConnection({
      'iceServers': local
          ? []
          : servers.isEmpty
          ? [
              {'urls': 'stun:stun.turnix.io:3478'},
            ]
          : servers,
      'iceTransportPolicy': relay ? 'relay' : 'all',
    });
    if (closed) {
      await p.dispose();
      return;
    }
    pc = p;
    p.onIceCandidate = (c) {
      if (route == gate.route &&
          pc == p &&
          !open &&
          c.candidate?.isNotEmpty == true)
        tell({
          'type': 'ice',
          'candidate': c.candidate,
          'mid': c.sdpMid,
          'index': c.sdpMLineIndex ?? 0,
        });
    };
    p.onConnectionState = (s) {
      if (pc == p &&
          open &&
          (s == RTCPeerConnectionState.RTCPeerConnectionStateFailed ||
              s == RTCPeerConnectionState.RTCPeerConnectionStateClosed))
        fail(const FormatException('Connection lost. Pair again to resume.'));
    };
    if (host) {
      attach(
        await p.createDataChannel(
          'relay-v1',
          RTCDataChannelInit()
            ..ordered = true
            ..binaryType = 'arraybuffer',
        ),
        route,
      );
      if (gate.arrive(local: true, route: route)) await offer();
    } else {
      p.onDataChannel = (c) {
        if (pc == p && route == gate.route) attach(c, route);
      };
      tell({'type': 'ready'});
    }
    timeout?.cancel();
    timeout = Timer(Duration(seconds: relay ? 24 : 14), () {
      if (open || closed) return;
      if (local) {
        fail(
          const FormatException(
            'Wi-Fi pairing timed out. Check the network and firewall.',
          ),
        );
        return;
      }
      if (host && !relay) {
        gate.fallback();
        relay = true;
        status('Checking forwarding…');
        tell({'type': 'retry'});
        tell({'type': 'turn'});
      } else if (host)
        fail(const FormatException('Could not connect. Try another network.'));
    });
  }

  void attach(RTCDataChannel c, int route) {
    dc = c;
    void onState(RTCDataChannelState s) {
      if (route != gate.route || dc != c || closed) return;
      if (s == RTCDataChannelState.RTCDataChannelOpen && !open) {
        open = true;
        timeout?.cancel();
        status('Verifying devices…');
        events = events.then((_) => hello()).catchError(fail);
      }
      if (s == RTCDataChannelState.RTCDataChannelClosed && open)
        fail(const FormatException('Device disconnected'));
    }

    c.onDataChannelState = onState;
    c.onMessage = (m) {
      if (route != gate.route || dc != c || closed) return;
      events = events
          .then((_) async {
            if (closed) return;
            if (!authorized && m.isBinary)
              throw const FormatException('Unexpected file data');
            if (m.isBinary) {
              await binary(m.binary);
              return;
            }
            final data = decode(m.text);
            if (data['type'] == 'hello' || data['type'] == 'proof') {
              await handshake(data);
              return;
            }
            if (!authorized && data['type'] != 'verified')
              throw const FormatException('Waiting for verification');
            if (!_proved) throw const FormatException('Unverified device');
            await message(data);
          })
          .catchError(fail);
    };
    if (c.state != null) onState(c.state!);
  }

  Future<void> hello() async {
    final local = fingerprint((await pc!.getLocalDescription())!.sdp!);
    final other = fingerprint((await pc!.getRemoteDescription())!.sdp!);
    _context =
        'relay-v1|$number|${host ? local : other}|${host ? other : local}';
    _nonce = randomId();
    await send({
      'type': 'hello',
      'key': identity.id,
      'nonce': _nonce,
      'name': name,
      'link': !host && secret.isNotEmpty,
    });
  }

  bool useSecret = false;
  Future<void> handshake(Map data) async {
    if (data['type'] == 'hello' && !_hello) {
      _hello = true;
      ws?.sink.close();
      peerId = data['key'];
      peerName = data['name'];
      _peerNonce = data['nonce'];
      if (peerId.length != 44 ||
          peerName.length > 64 ||
          _peerNonce.length != 32 ||
          peerId == identity.id)
        throw const FormatException(
          'Use two separate devices or browser profiles',
        );
      useSecret = host ? data['link'] == true : secret.isNotEmpty;
      _context +=
          '|${host ? _nonce : _peerNonce}|${host ? _peerNonce : _nonce}|${useSecret ? secret : "manual"}';
      await send({
        'type': 'proof',
        'signature': await identity.sign(
          '$_context|${host ? "host" : "guest"}',
        ),
      });
      return;
    }
    if (data['type'] != 'proof' ||
        !_hello ||
        _proved ||
        !await Identity.verify(
          peerId,
          data['signature'],
          '$_context|${host ? "guest" : "host"}',
        ))
      throw const FormatException('Device verification failed');
    _proved = true;
    final pin = sha256
        .convert(utf8.encode(_context))
        .toString()
        .substring(0, 8)
        .toUpperCase();
    await verifyPeer(
      peerId,
      peerName,
      '${pin.substring(0, 4)} ${pin.substring(4)}',
      useSecret,
    );
  }

  Future<void> send(Map data) async {
    if (!open || closed) throw const FormatException('Disconnected');
    await dc!.send(RTCDataChannelMessage(jsonEncode({'v': 1, ...data})));
  }

  Future<void> chunk(Uint8List data) async {
    final c = dc!;
    while (!closed && (c.bufferedAmount ?? 0) > 512 * 1024) {
      await Future<void>.delayed(const Duration(milliseconds: 15));
    }
    if (closed || !authorized) throw const FormatException('Disconnected');
    await c.send(RTCDataChannelMessage.fromBinary(data));
  }

  Future<void> disposed = Future<void>.value();
  void close() {
    if (closed) return;
    closed = true;
    timeout?.cancel();
    ws?.sink.close();
    // The pinned plugin disposes its channels first. Closing them separately
    // races peerConnectionDispose and can drop the native channel handler.
    final active = pc;
    pc = null;
    dc = null;
    if (active != null) disposed = active.dispose();
    disconnected();
  }
}
