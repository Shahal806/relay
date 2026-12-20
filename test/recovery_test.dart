import 'dart:io';
import 'package:cross_file/cross_file.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:relay/link.dart';
import 'package:relay/core.dart';
import 'package:relay/storage.dart';

void main() {
  test('forwarding waits for matching peer and local route', () {
    for (final order in [true, false]) {
      final gate = RouteGate();
      expect(gate.arrive(local: order, route: 0), isFalse);
      expect(gate.arrive(local: !order, route: 0), isTrue);
      gate.fallback();
      expect(gate.arrive(local: order, route: 1), isFalse);
      expect(gate.arrive(local: !order, route: 0), isFalse);
      expect(gate.arrive(local: !order, route: 1), isTrue);
      expect(gate.arrive(local: order, route: 1), isFalse);
    }
  });
  test('identity loss revokes grants and preserves blocks', () {
    final saved = {
      'friend': Trust(files: true, clipboard: true).json,
      'ignored': Trust(blocked: true).json,
    };
    expect(restoreGrants(saved, 'one', 'one')['friend']!.files, isTrue);
    expect(restoreGrants(saved, 'one', 'two').keys, ['ignored']);
    expect(restoreGrants(saved, null, 'two').keys, ['ignored']);
  });
  test('reject appended data even if transferred prefix matches', () async {
    final dir = await Directory.systemTemp.createTemp('relay-append-');
    try {
      final file = File('${dir.path}/test.txt');
      await file.writeAsString('original');
      final source = XFile(file.path);
      final item = Item(0, 'test.txt', 8, await hashFile(source));
      expect(await matchesSource(source, item), isTrue);
      await file.writeAsString('extra', mode: FileMode.append);
      expect(await matchesSource(source, item), isFalse);
      await file.writeAsString('modified');
      expect(await matchesSource(source, item), isFalse);
    } finally {
      await dir.delete(recursive: true);
    }
  });
}
