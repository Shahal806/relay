import 'dart:typed_data';
import 'package:cross_file/cross_file.dart';
import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'dart:math';
import 'core.dart';
export 'storage_io.dart' if (dart.library.js_interop) 'storage_web.dart';

abstract class Part {
  Future<void> start(int offset);
  Future<void> add(Uint8List bytes);
  Future<void> flush();
  Future<int> length();
  Future<XFile> file();
  Future<String> export(String relative, String? folder);
  Future<void> remove();
}

Stream<Uint8List> readBlocks(XFile file, [int start = 0, int? end]) async* {
  final length = end ?? await file.length();
  if (!kIsWeb) {
    yield* file.openRead(start, length);
    return;
  }
  for (int i = start; i < length; i += 524288) {
    yield* file.openRead(i, min(i + 524288, length));
  }
}

Future<String> hashFile(XFile file, [int? end]) async =>
    (await sha256.bind(readBlocks(file, 0, end)).first).toString();
Future<bool> matchesSource(XFile file, Item item) async =>
    await file.length() == item.size &&
    await hashFile(file) == item.digest &&
    await file.length() == item.size;
typedef Pick = ({String path, XFile file});
