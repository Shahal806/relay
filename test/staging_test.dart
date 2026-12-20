import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:relay/storage_io.dart';

void main() {
  test('cancel a temporary recording and never erase an original', () async {
    final dir = await Directory.systemTemp.createTemp('relay-stage-');
    try {
      final source = await File(
        '${dir.path}/original.wav',
      ).writeAsString('original');
      final recording = await File(
        '${dir.path}/staged.wav',
      ).writeAsString('sample');
      ownSource(recording.path);
      await releaseSource(source.path);
      expect(await source.readAsString(), 'original');
      await releaseSource(recording.path);
      expect(await recording.exists(), isFalse);
      await recording.writeAsString('replacement');
      await releaseSource(recording.path);
      expect(await recording.readAsString(), 'replacement');
    } finally {
      await dir.delete(recursive: true);
    }
  });
}
