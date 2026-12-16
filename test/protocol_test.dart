import 'package:flutter_test/flutter_test.dart';
import 'package:relay/core.dart';
import 'dart:typed_data';

void main() {
  final a = Item(0, '资料/空.txt', 0, '0' * 64),
      b = Item(1, 'video.mp4', 8388608, '1' * 64);
  test('roundtrip and reject new protocol', () {
    expect(Item.read(a.json).path, a.path);
    expect(() => decode('{"v":2,"type":"hello"}'), throwsFormatException);
    expect(
      () => Item.read({...a.json, 'path': '../../bad'}),
      throwsFormatException,
    );
    for (final name in [
      'C:/file',
      'AUX.txt',
      'a\\x',
      'dir/./file',
      'x:stream',
      'a.',
      '/bad',
    ]) {
      expect(() => safePath(name), throwsFormatException);
    }
  });
  test('approve only selected bytes and reject collisions', () {
    expect(select([a, b], {0}).single.size, 0);
    expect(() => select([a, b], {3}), throwsFormatException);
    expect(
      () => validate([a, Item(1, '资料/空.TXT', 2, b.digest)]),
      throwsFormatException,
    );
  });
  test('bounded packets and exact offsets', () {
    final frame = pack(4, 5000000000, Uint8List.fromList([1, 2, 3]));
    final (id, offset, bytes) = unpack(frame);
    expect([id, offset, bytes.length], [4, 5000000000, 3]);
    expect(() => unpack(Uint8List(5)), throwsFormatException);
    expect(() => pack(0, 0, Uint8List(20000)), throwsFormatException);
  });
  test('retention and trust', () {
    expect(expired(0, 7 * 86400000, 7, false), isTrue);
    expect(expired(0, 7 * 86400000, 7, true), isFalse);
    expect(expired(0, 7 * 86400000, 30, false), isFalse);
    expect(Trust().files, isFalse);
    expect(Trust(files: true).clipboard, isFalse);
    expect(Trust.read(Trust(blocked: true, files: true).json).files, isFalse);
  });
}
