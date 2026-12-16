import 'dart:io';
import 'dart:typed_data';
import 'package:flutter_test/flutter_test.dart';
import 'package:relay/storage_io.dart';
import 'package:relay/storage.dart';

void main() {
  test('resume append, digest and collision-safe export', () async {
    final root = await Directory.systemTemp.createTemp('relay-test-');
    try {
      final part = DiskPart(File('${root.path}/data.part'));
      await part.start(0);
      await part.add(Uint8List.fromList([97]));
      await part.flush();
      expect(await part.length(), 1);
      await part.start(1);
      await part.add(Uint8List.fromList([98, 99]));
      await part.flush();
      expect(
        await hashFile(await part.file()),
        'ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad',
      );
      await part.export('a/b.txt', root.path);
      await part.export('a/b.txt', root.path);
      expect(await File('${root.path}/a/b.txt').readAsString(), 'abc');
      expect(await File('${root.path}/a/b (1).txt').readAsString(), 'abc');
      await part.remove();
      expect(await part.length(), 0);
    } finally {
      await root.delete(recursive: true);
    }
  });
}
