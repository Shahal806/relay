import 'dart:async';
import 'dart:convert';
import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:web_socket_channel/web_socket_channel.dart';
import 'package:cross_file/cross_file.dart';
import 'core.dart';
import 'identity.dart';
import 'link.dart';
import 'invite.dart';
import 'lan_io.dart' if (dart.library.js_interop) 'lan_web.dart';
import 'engine.dart';
import 'storage.dart';

String launchToken = '';
String platformName() => kIsWeb
    ? 'Web browser'
    : switch (defaultTargetPlatform) {
        TargetPlatform.android => 'Android',
        TargetPlatform.windows => 'Windows',
        TargetPlatform.linux => 'Linux',
        TargetPlatform.iOS => 'iPhone',
        TargetPlatform.macOS => 'Mac',
        _ => 'Device',
      };
bool get android => !kIsWeb && defaultTargetPlatform == TargetPlatform.android;
const background = MethodChannel('relay/background');

class Session extends ChangeNotifier {
  late final Identity identity;
  late SharedPreferences prefs;
  bool initialized = false,
      alive = true,
      ready = false,
      discover = false,
      working = false,
      accepted = false,
      confirmed = false;
  String status = 'Starting Relay…',
      number = code(),
      secret = randomId(),
      label = '',
      server = '',
      name = platformName(),
      lastResult = '';
  int bytes = 0, total = 0, days = 7;
  String? folder;
  List<String> nearby = [];
  Map<String, Trust> trusted = {};
  Map<String, dynamic> saved = {};
  Map<String, String> downloads = {};
  Future<void> download(String id, bool dismiss) async {
    await manageDownload(id, dismiss);
    downloads = await downloadEntries();
    change();
  }

  bool activePart(String key) =>
      busy && (engine?.key == key || engine?.pending.containsKey(key) == true);
  WebSocketChannel? nearbySocket;
  Link? link;
  Engine? engine;
  Timer? clipboardTimer, invitation;
  String? previous;
  bool syncing = false;
  late Future<bool> Function(String, String, bool) confirm;
  late Future<Set<int>> Function(List<Item>) review;
  late Future<void> Function(String, String) showText;
  late Future<void> Function(XFile) playVoice;
  late void Function(String) notice;
  String get url => local
      ? 'relay://${link!.server.host}/$number.$secret'
      : '$server/#$number.$secret';
  Trust? get trust => trusted[link?.peerId];
  bool get paused => engine?.paused == true;
  bool get busy => engine?.busy == true;
  bool get canSync =>
      !kIsWeb && !android && defaultTargetPlatform != TargetPlatform.iOS;
  void change() {
    if (alive) notifyListeners();
  }

  void setStatus(String s) {
    status = s;
    change();
  }

  Future<void> load() async {
    prefs = await SharedPreferences.getInstance();
    identity = await Identity.load();
    server = kIsWeb
        ? Uri.base.origin
        : prefs.getString('endpoint') ??
              const String.fromEnvironment('RELAY_URL');
    name = prefs.getString('name') ?? name;
    days = prefs.getInt('days') ?? 7;
    discover = prefs.getBool('nearby') ?? false;
    final records = jsonDecode(prefs.getString('trust') ?? '{}') as Map;
    trusted = restoreGrants(
      records,
      prefs.getString('trustOwner'),
      identity.id,
    );
    await prefs.setString(
      'trust',
      jsonEncode(trusted.map((k, v) => MapEntry(k, v.json))),
    );
    await prefs.setString('trustOwner', identity.id);
    saved = jsonDecode(prefs.getString('saved') ?? '{}');
    initialized = true;
    await cleanup();
    if (!alive) return;
    if (android)
      background.setMethodCallHandler((call) async {
        if (call.method == 'pause') await pause();
        if (call.method == 'cancel') disconnect();
      });
    if (kIsWeb && launchToken.isNotEmpty) {
      final token = launchToken;
      if (RegExp(r'^\d{8}\.[a-zA-Z0-9_-]{32}$').hasMatch(token)) {
        connect(token);
        return;
      }
    }
    host();
  }

  Future<void> configure(
    String device,
    String endpoint,
    int keep,
    bool visible,
  ) async {
    final u = Uri.tryParse(endpoint);
    if (endpoint.isNotEmpty &&
        (u == null ||
            u.host.isEmpty ||
            u.userInfo.isNotEmpty ||
            !(u.scheme == 'https' ||
                (u.scheme == 'http' &&
                    ['localhost', '127.0.0.1'].contains(u.host)))))
      throw const FormatException('Enter a secure HTTPS pairing address');
    final next = endpoint.isEmpty ? '' : u!.origin;
    final refresh =
        server != next || name != device || local && discover != visible;
    final previousLocal = local ? link?.server.host : null;
    server = next;
    name = device.isEmpty ? platformName() : device;
    days = keep;
    discover = visible;
    await prefs.setString('endpoint', server);
    await prefs.setString('name', name);
    await prefs.setInt('days', days);
    await prefs.setBool('nearby', discover);
    await cleanup();
    if (refresh && !ready) {
      if (previousLocal != null && next.isEmpty) {
        await hostLocal(previousLocal);
      } else {
        host();
      }
    } else {
      discoverPeers();
      change();
    }
  }

  Future<void> cleanup() async {
    for (final key in saved.keys.toList()) {
      final record = saved[key];
      if (expired(
        record['changed'],
        DateTime.now().millisecondsSinceEpoch,
        days,
        activePart(key),
      ))
        await remove(key);
    }
  }

  Future<void> remove(String key) async {
    if (activePart(key)) return;
    await (await partFor(key)).remove();
    saved.remove(key);
    await prefs.setString('saved', jsonEncode(saved));
    change();
  }

  Future<void> refreshTrust() async {
    if (!kIsWeb) return;
    await prefs.reload();
    trusted = restoreGrants(
      jsonDecode(prefs.getString('trust') ?? '{}'),
      prefs.getString('trustOwner'),
      identity.id,
    );
  }

  Future<void> saveTrust(String id, Trust? value) async {
    await refreshTrust();
    if (value == null) {
      trusted.remove(id);
    } else {
      trusted[id] = value;
    }
    await prefs.setString(
      'trust',
      jsonEncode(trusted.map((k, v) => MapEntry(k, v.json))),
    );
    if (link?.peerId == id) {
      if (value == null || value.blocked) {
        disconnect();
      } else {
        await setupClipboard();
      }
    } else if (!ready) {
      discoverPeers();
    }
    change();
  }

  final contacts = <String, WebSocketChannel>{};
  final availablePeers = <String, String>{};
  void closeContacts() {
    for (final socket in contacts.values) {
      socket.sink.close();
    }
    contacts.clear();
    availablePeers.clear();
  }

  void discoverPeers() {
    closeContacts();
    if (local || server.isEmpty) {
      if (discover && !ready) searchLocal();
      return;
    }
    if (!ready && link?.host == true && server.isNotEmpty) {
      final uri = Uri.parse(server);
      for (final id
          in trusted.keys.where((id) => !trusted[id]!.blocked).take(15)) {
        final keys = [id, identity.id]..sort();
        final token = sha256.convert(utf8.encode(keys.join('|'))).toString();
        final socket = contacts[id] = WebSocketChannel.connect(
          uri.replace(
            scheme: uri.scheme == 'https' ? 'wss' : 'ws',
            path: '/local/$number/host',
            queryParameters: {'contact': token},
          ),
        );
        void drop() {
          if (contacts[id] == socket) {
            availablePeers.remove(id);
            change();
          }
        }

        socket.stream.listen(
          (raw) {
            if (contacts[id] != socket) return;
            final codes = List<String>.from(jsonDecode(raw)['codes']);
            if (codes.isEmpty) {
              availablePeers.remove(id);
            } else {
              availablePeers[id] = codes.first;
            }
            change();
          },
          onError: (_) => drop(),
          onDone: drop,
        );
      }
    }
    nearbySocket?.sink.close();
    nearbySocket = null;
    nearby = [];
    if (!discover || link?.host != true || ready || server.isEmpty) return;
    final uri = Uri.parse(server);
    final s = nearbySocket = WebSocketChannel.connect(
      uri.replace(
        scheme: uri.scheme == 'https' ? 'wss' : 'ws',
        path: '/local/$number/host',
      ),
    );
    s.stream.listen(
      (raw) {
        if (s == nearbySocket) {
          nearby = List<String>.from(jsonDecode(raw)['codes']);
          change();
        }
      },
      onError: (_) {},
      onDone: () {
        if (nearbySocket == s) {
          nearby = [];
          change();
        }
      },
    );
  }

  void host() {
    if (!initialized) return;
    number = code();
    secret = randomId();
    begin(true);
  }

  LanRoom? room;
  int epoch = 0;
  bool get local => link?.local == true;
  bool looking = false;
  late Future<bool> Function(String) confirmEndpoint;

  Future<void> hostLocal(String address) async {
    if (!initialized || kIsWeb || ready) return;
    clear();
    final attempt = epoch;
    number = code();
    secret = randomId();
    setStatus('Starting Wi-Fi invitation…');
    try {
      final active = await LanRoom.open(number, address, discover);
      if (!alive || attempt != epoch) {
        await active.close();
        return;
      }
      begin(
        true,
        endpoint: active.endpoint,
        localRoom: active,
        localOnly: true,
      );
    } catch (_) {
      if (attempt == epoch)
        setStatus('Wi-Fi unavailable. Choose a different network or retry.');
    }
  }

  Future<List<String>> networks() => lanAddresses();

  Future<void> searchLocal() async {
    if (looking || ready || kIsWeb) return;
    final attempt = epoch;
    looking = true;
    change();
    try {
      final found = await findLan();
      if (!alive || epoch != attempt) return;
      nearby = found.where((n) => !n.endsWith('/$number')).toList();
      if (nearby.isEmpty)
        notice(
          'No devices found. Try a QR code or paste the Wi-Fi address and code.',
        );
    } catch (_) {
      notice('Discovery unavailable. Scan the QR code instead.');
    } finally {
      looking = false;
      change();
    }
  }

  Future<void> connect(String token, {String? expected}) async {
    if (ready || !initialized) return;
    final attempt = epoch;
    try {
      var invite = Invitation.read(token);
      if (invite.number == number && link?.host == true) {
        notice('Enter the other device’s code');
        return;
      }
      if (!kIsWeb && invite.endpoint == null && (server.isEmpty || local)) {
        notice('Looking for the code on Wi-Fi…');
        final results = await findLan(invite.number);
        if (!alive || epoch != attempt) return;
        if (results.length != 1) {
          notice(
            'Could not find a unique device. Scan its QR or paste address/code.',
          );
          return;
        }
        invite = Invitation.read(results.single);
      }
      if (kIsWeb && invite.local) {
        notice('Open this Wi-Fi invitation in an installed Relay app.');
        return;
      }
      final uri = invite.endpoint;
      if (uri != null && !invite.local && uri.origin != server) {
        if (kIsWeb) {
          notice('Open this link in a new tab on its own Relay site.');
          return;
        }
        if (uri.scheme != 'https' || !await confirmEndpoint(uri.origin)) return;
      }
      if (!alive || attempt != epoch || ready) return;
      number = invite.number;
      secret = invite.secret;
      begin(false, expected: expected, endpoint: uri, localOnly: invite.local);
    } on FormatException catch (e) {
      notice(e.message);
    } catch (_) {
      notice('Could not join. Check the invitation and try again.');
    }
  }

  void clear() {
    epoch++;
    room?.close();
    room = null;
    closeContacts();
    invitation?.cancel();
    clipboardTimer?.cancel();
    final old = link;
    link = null;
    old?.close();
    nearbySocket?.sink.close();
    nearbySocket = null;
    nearby = [];
    engine?.stop();
    engine = null;
    accepted = confirmed = ready = working = false;
    label = '';
    folder = null;
    stopService();
  }

  void disconnect() {
    clear();
    host();
  }

  void begin(
    bool hosting, {
    String? expected,
    Uri? endpoint,
    LanRoom? localRoom,
    bool localOnly = false,
  }) {
    clear();
    room = localRoom;
    if (server.isEmpty && endpoint == null) {
      setStatus('Ready for Wi-Fi sharing');
      if (discover) searchLocal();
      return;
    }
    late Link session;
    session = Link(
      server: endpoint ?? Uri.parse(server),
      local: localOnly,
      identity: identity,
      number: number,
      secret: secret,
      name: name,
      host: hosting,
      status: (s) {
        if (link == session) {
          setStatus(s);
          if (s == 'Ready to pair') discoverPeers();
        }
      },
      disconnected: () {
        if (link == session) {
          clear();
          change();
        }
      },
      verifyPeer: (id, title, pin, viaLink) async {
        if (session != link) return;
        if (expected != null && id != expected)
          throw const FormatException(
            'Device identity changed. Pair again manually.',
          );
        await refreshTrust();
        final known = trusted[id];
        if (known?.blocked == true)
          throw const FormatException('Blocked device');
        if (known == null && !await confirm(title, pin, viaLink))
          throw const FormatException('Pairing declined');
        if (session != link) return;
        accepted = true;
        setStatus('Compare $pin on the other device');
        await session.send({'type': 'verified'});
        paired(session);
      },
      message: (m) async {
        if (link != session) return;
        if (m['type'] == 'verified') {
          confirmed = true;
          paired(session);
          return;
        }
        if (!ready) throw const FormatException('Pairing incomplete');
        if (m['type'] == 'clip') {
          final body = m['text'] as String;
          if (canSync && trust?.clipboard == true && body.length <= 8192) {
            previous = body;
            await Clipboard.setData(ClipboardData(text: body));
          }
          return;
        }
        await engine!.receive(m);
        change();
      },
      binary: (b) async {
        if (session == link) await engine!.bytes(b);
      },
    );
    link = session;
    session.start();
    if (hosting)
      invitation = Timer(const Duration(minutes: 4, seconds: 55), () {
        if (alive && link == session && !session.open) host();
      });
    change();
  }

  void paired(Link l) {
    if (!accepted || !confirmed || ready || link != l) return;
    l.authorized = ready = true;
    invitation?.cancel();
    discoverPeers();
    engine = Engine(
      peer: l.peerId,
      useBundle: (items) => kIsWeb && bundle(items, folder != null),
      part: partFor,
      send: l.send,
      chunk: l.chunk,
      progress: (s, n, t) {
        if (link != l) return;
        label = s;
        bytes = n;
        total = t;
        working = true;
        change();
        if (s.startsWith('Sending') || s.startsWith('Receiving')) service();
      },
      offer: (items) async {
        await refreshTrust();
        if (link != l || trust?.blocked == true) return {};
        if (trust?.files == true && items.every((i) => i.kind == 'file'))
          return items.map((i) => i.id).toSet();
        return review(items);
      },
      checkpoint: (key, i, n) async {
        if (n < 0) {
          saved.remove(key);
        } else {
          saved[key] = {
            'path': i.path,
            'size': i.size,
            'bytes': n,
            'changed': DateTime.now().millisecondsSinceEpoch,
            'device': l.peerName,
          };
        }
        await prefs.setString('saved', jsonEncode(saved));
      },
      complete: (i, file) async {
        if (l != link) return;
        if (['note', 'clipboard', 'link'].contains(i.kind) && i.size <= 65536) {
          await showText(await file.readAsString(), i.kind);
        } else {
          final e = engine!;
          final out = kIsWeb && bundle(e.items, folder != null)
              ? await saveBatch([
                  for (final entry in e.pending.entries)
                    [entry.key, entry.value.path],
                ])
              : await e.sink!.export(i.path, folder);
          lastResult = out;
          if (kIsWeb) downloads = await downloadEntries();
          if (i.kind == 'voice') await playVoice(file);
        }
      },
      finish: (s) {
        if (link != l) return;
        working = false;
        label = '';
        stopService();
        notice(s);
        change();
      },
      error: l.fail,
    );
    setStatus(
      l.relay
          ? 'Forwarded · Turnix'
          : l.local
          ? 'Direct · Wi-Fi'
          : 'Direct connection',
    );
    setupClipboard();
  }

  Future<void> setupClipboard() async {
    clipboardTimer?.cancel();
    if (!ready || trust?.clipboard != true || !canSync) return;
    final current = link;
    try {
      previous = (await Clipboard.getData('text/plain'))?.text;
    } catch (_) {
      return;
    }
    if (current != link || trust?.clipboard != true) return;
    clipboardTimer = Timer.periodic(const Duration(seconds: 2), (timer) async {
      if (syncing || !ready || trust?.clipboard != true || link != current)
        return;
      syncing = true;
      try {
        final s = (await Clipboard.getData('text/plain'))?.text;
        if (s != null &&
            s.isNotEmpty &&
            s != previous &&
            s.length <= 8192 &&
            link == current &&
            trust?.clipboard == true) {
          previous = s;
          await current!.send({'type': 'clip', 'text': s});
        }
      } catch (_) {
        timer.cancel();
      } finally {
        syncing = false;
      }
    });
  }

  Future<void> send(List<Pick> picks, [String kind = 'file']) async {
    if (!ready || busy || picks.isEmpty) return;
    try {
      lastResult = '';
      await engine!.start(picks, kind);
    } catch (e) {
      working = false;
      label = '';
      notice(e is FormatException ? e.message : 'Could not read the selection');
      change();
    }
  }

  Future<void> sendText(String text, String kind) async {
    final bytes = Uint8List.fromList(utf8.encode(text));
    if (bytes.isEmpty || bytes.length > 65536) {
      notice('Choose up to 64 KB of text');
      return;
    }
    await send([
      (file: XFile.fromData(bytes, name: '$kind.txt'), path: '$kind.txt'),
    ], kind);
  }

  Future<void> pause() async {
    if (!busy) return;
    await engine!.pause(!paused);
    service();
    change();
  }

  DateTime lastUpdate = DateTime(2000);
  void service() async {
    if (!android) return;
    if (!paused && DateTime.now().difference(lastUpdate).inMilliseconds < 500)
      return;
    lastUpdate = DateTime.now();
    try {
      await background.invokeMethod('progress', {
        'percent': total == 0 ? 0 : bytes * 100 ~/ total,
        'paused': paused,
      });
    } catch (_) {}
  }

  void stopService() async {
    if (android) {
      try {
        await background.invokeMethod('stop');
      } catch (_) {}
    }
  }

  @override
  void dispose() {
    alive = false;
    clear();
    super.dispose();
  }
}
