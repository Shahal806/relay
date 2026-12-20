// Only use an isolated CI runner or test device. All fixtures are generated locally.
import 'dart:async';
import 'dart:io';
import 'dart:typed_data';
import 'package:cross_file/cross_file.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:relay/core.dart';
import 'package:relay/identity.dart';
import 'package:relay/lan_io.dart';
import 'package:relay/session.dart';
import 'package:relay/storage.dart';
import 'package:shared_preferences/shared_preferences.dart';

Future<void> waitUntil(
  bool Function() check,
  String state, {
  int seconds = 40,
}) async {
  final end = DateTime.now().add(Duration(seconds: seconds));
  while (!check()) {
    if (DateTime.now().isAfter(end)) throw TimeoutException(state);
    await Future<void>.delayed(const Duration(milliseconds: 80));
  }
}

Future<Session> peer(
  String name,
  Directory target,
  List<String> events,
  List<String> pins,
) async {
  final session = Session();
  session.name = name;
  session.identity = await Identity.generate();
  session.prefs = await SharedPreferences.getInstance();
  session.initialized = true;
  session.notice = events.add;
  session.confirm = (name, pin, secret) async {
    pins.add(pin);
    return secret;
  };
  session.review = (items) async {
    expect(items.length, 2);
    expect(items.last.path, 'private.bin');
    if (!Platform.isAndroid) session.folder = target.path;
    return {items.first.id};
  };
  String previous = '';
  session.addListener(() {
    if (previous != session.status) {
      previous = session.status;
      if (!previous.startsWith('Compare ')) print('$name · $previous');
    }
  });
  return session;
}

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  testWidgets(
    'two native WebRTC peers exchange selected original bytes over LAN',
    (tester) async {
      SharedPreferences.setMockInitialValues({});
      final dir = await Directory.systemTemp.createTemp('relay-native-test-');
      final pins = <String>[], events = <String>[];
      final a = await peer('A', dir, events, pins),
          b = await peer('B', dir, events, pins);
      final codeA = code();
      final room = await LanRoom.listen(
        codeA,
        InternetAddress.loopbackIPv4,
        port: 0,
        discovery: false,
      );
      try {
        a.number = b.number = codeA;
        b.secret = a.secret;
        a.begin(
          true,
          endpoint: room.endpoint,
          localRoom: room,
          localOnly: true,
        );
        await waitUntil(
          () => a.status == 'Ready to pair',
          'waiting for invite',
        );
        b.begin(false, endpoint: room.endpoint, localOnly: true);
        await waitUntil(() => a.ready && b.ready, 'no native peer connection');
        expect(pins.length, 2);
        expect(pins.first, pins.last);
        expect(a.link!.relay, isFalse);
        expect(b.link!.relay, isFalse);
        final bytes = Uint8List(2 * 1024 * 1024 + 27);
        for (int i = 0; i < bytes.length; i++) {
          bytes[i] = i % 251;
        }
        final source = XFile.fromData(bytes, name: 'test.bin');
        final expected = await hashFile(source);
        for (final sender in [a, b]) {
          final receiver = sender == a ? b : a;
          events.clear();
          final filename = 'relay-${sender.name}-${randomId(4)}.bin';
          await sender.send([
            (file: source, path: filename),
            (
              file: XFile.fromData(Uint8List(8192), name: 'private.bin'),
              path: 'private.bin',
            ),
          ]);
          await waitUntil(
            () => events.contains('Sent and verified'),
            'unacknowledged native transfer',
            seconds: 120,
          );
          expect(events, contains('Received and verified'));
          expect(receiver.lastResult, endsWith(filename));
          expect(receiver.saved, isEmpty);
          if (!Platform.isAndroid) {
            expect(await hashFile(XFile(receiver.lastResult)), expected);
            expect(File('${dir.path}/private.bin').existsSync(), isFalse);
          }
          print(
            'PASS native ${sender.name} · ${bytes.length} bytes · $expected',
          );
        }
      } finally {
        final first = a.link, second = b.link;
        a.dispose();
        b.dispose();
        await first?.disposed;
        await second?.disposed;
        await room.close();
        await dir.delete(recursive: true);
      }
    },
    timeout: const Timeout(Duration(minutes: 6)),
  );
}
