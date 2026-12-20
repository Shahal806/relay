import 'package:flutter_test/flutter_test.dart';
import 'package:relay/core.dart';
import 'package:relay/engine.dart';
import 'dart:typed_data';
import 'dart:io';
import 'package:relay/storage_io.dart';
import 'package:cross_file/cross_file.dart';
import 'package:relay/storage.dart';
import 'dart:async';

void main() {
  test(
    'two peers only deliver selected items and resume partial bytes',
    () async {
      final root = await Directory.systemTemp.createTemp('relay-stream-');
      try {
        final data = Uint8List.fromList(List.generate(1100000, (i) => i % 251));
        final src = XFile.fromData(data, name: 'sample');
        final target = DiskPart(File('${root.path}/partial'));
        await target.start(0);
        await target.add(Uint8List.sublistView(data, 0, 80000));
        await target.flush();
        final done = Completer<void>();
        var sent = 0;
        late Engine a, b;
        Future<void> l = Future.value(), r = Future.value();
        Engine create(bool sender) => Engine(
          peer: 'peer',
          part: (_) async => target,
          send: (m) async {
            if (sender) {
              r = r.then((_) => b.receive(m));
            } else {
              l = l.then((_) => a.receive(m));
            }
          },
          chunk: (bytes) async {
            sent += bytes.length - 12;
            r = r.then((_) => b.bytes(bytes));
          },
          progress: (_, __, ___) {},
          offer: (items) async => {1},
          checkpoint: (_, __, ___) async {},
          complete: (item, file) async {
            expect(item.path, 'sample');
            expect(await hashFile(file), await hashFile(src));
          },
          finish: (s) {
            if (sender && !done.isCompleted) done.complete();
          },
          error: (e) {
            if (!done.isCompleted) done.completeError(e);
          },
        );
        a = create(true);
        b = create(false);
        await a.start([
          (path: 'ignore', file: XFile.fromData(Uint8List(8 * 1024 * 1024))),
          (path: 'sample', file: src),
        ]);
        await done.future.timeout(const Duration(seconds: 15));
        expect(sent, 1020000);
        expect(() => b.bytes(pack(0, 0, Uint8List(10))), throwsFormatException);
      } finally {
        await root.delete(recursive: true);
      }
    },
  );
}
