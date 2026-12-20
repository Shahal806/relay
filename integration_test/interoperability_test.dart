// Run with tool/peer.cjs and a local Worker on a disposable runner.
import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'package:cross_file/cross_file.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:relay/storage.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'route_test.dart' as harness;

Future<String> driver(String path, [String body = '']) async {
  final client = HttpClient()..connectionTimeout = const Duration(seconds: 12);
  try {
    final req = await client.postUrl(Uri.parse('http://127.0.0.1:9812/$path'));
    req.write(body);
    final res = await req.close().timeout(const Duration(seconds: 30));
    if (res.statusCode != 200) throw StateError('Browser rejected $path');
    return await res.transform(utf8.decoder).join();
  } finally {
    client.close();
  }
}

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  testWidgets('native and browser each verify a selected 32 MiB file', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    final dir = await Directory.systemTemp.createTemp('relay-cross-');
    final events = <String>[];
    final app = await harness.peer('Native', dir, events, []);
    app.server = 'http://127.0.0.1:8787';
    app.confirm = (title, pin, secure) async =>
        secure && await driver('compare', pin) == 'match';
    final source = File('${dir.path}/original.bin');
    final buffer = Uint8List(1024 * 1024);
    for (var i = 0; i < buffer.length; i++) {
      buffer[i] = i % 251;
    }
    final out = source.openWrite();
    for (int i = 0; i < 32; i++) {
      out.add(buffer);
    }
    await out.close();
    final expected = await hashFile(XFile(source.path));
    try {
      final invite = await driver('invitation');
      await app.connect(invite);
      await harness.waitUntil(
        () => app.ready,
        'browser handshake',
        seconds: 70,
      );
      expect(app.link!.relay, isFalse);
      await app.send([
        (file: XFile(source.path), path: 'original.bin'),
        (
          file: XFile.fromData(Uint8List(1200), name: 'private.bin'),
          path: 'private.bin',
        ),
      ]);
      await harness.waitUntil(
        () => events.contains('Sent and verified'),
        'browser save',
        seconds: 225,
      );
      print('PASS app to browser · 33554432 bytes · $expected');
      await harness.waitUntil(
        () => events.contains('Received and verified'),
        'native save',
        seconds: 225,
      );
      expect(app.lastResult, endsWith('reverse.bin'));
      if (!Platform.isAndroid)
        expect(await hashFile(XFile(app.lastResult)), expected);
      expect(app.saved, isEmpty);
      expect(await driver('verified', expected), 'ok');
      print(
        'PASS browser to app · 33554432 bytes · $expected · peak RSS ${ProcessInfo.maxRss}',
      );
    } finally {
      final link = app.link;
      app.dispose();
      await link?.disposed;
      await dir.delete(recursive: true);
    }
  }, timeout: const Timeout(Duration(minutes: 10)));
}
