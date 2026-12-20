import 'package:flutter_test/flutter_test.dart';
import 'package:relay/core.dart';

void main() {
  final a = Item(0, 'abc.png', 20, '0' * 64),
      b = Item(1, 'sub/file', 8, '1' * 64);
  test('bundle downloads only when needed', () {
    expect(bundle([a], false), isFalse);
    expect(bundle([a, b], false), isTrue);
    expect(bundle([b], false), isTrue);
    expect(bundle([a, b], true), isFalse);
  });
  test('offer names cannot shadow directories', () {
    expect(
      () => validate([Item(0, 'sub', 1, a.digest), b]),
      throwsFormatException,
    );
  });
}
