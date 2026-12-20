import 'dart:async';
import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';
import 'package:cross_file/cross_file.dart';
import 'package:crypto/crypto.dart';
import 'core.dart';
import 'storage.dart';

enum Phase {
  idle,
  preparing,
  offered,
  reviewing,
  accepting,
  receiving,
  sending,
  ack,
  done,
}

class Engine {
  final bool Function(List<Item>)? useBundle;
  final pending = <String, Item>{};
  final String peer;
  final Future<Part> Function(String) part;
  final Future<void> Function(Map<String, dynamic>) send;
  final Future<void> Function(Uint8List) chunk;
  final Future<Set<int>> Function(List<Item>) offer;
  final void Function(String, int, int) progress;
  final Future<void> Function(String, Item, int) checkpoint;
  final Future<void> Function(Item, XFile) complete;
  final void Function(String) finish;
  final void Function(Object) error;
  Engine({
    this.useBundle,
    required this.peer,
    required this.part,
    required this.send,
    required this.chunk,
    required this.offer,
    required this.progress,
    required this.checkpoint,
    required this.complete,
    required this.finish,
    required this.error,
  });
  Phase phase = Phase.idle;
  List<Item> items = [];
  List<Pick> sources = [];
  int index = 0, offset = 0;
  Part? sink;
  bool paused = false, remotePause = false, stopped = false;
  String transfer = '', key = '';
  bool get busy => phase != Phase.idle;
  Item get current => items[index];
  Future<void> emit(String type, [Map<String, dynamic> body = const {}]) =>
      send({'type': type, 'transfer': transfer, ...body});
  Never invalid() => throw const FormatException('Unexpected transfer data');
  Future<void> start(List<Pick> picks, [String kind = 'file']) async {
    if (busy || picks.isEmpty || picks.length > 1000)
      throw const FormatException('Select 1–1000 files when ready');
    transfer = randomId();
    phase = Phase.preparing;
    sources = picks;
    items = [];
    try {
      for (final f in picks) {
        if (stopped) return;
        progress('Checking ${f.path}', 0, 0);
        final size = await f.file.length();
        items.add(
          Item(
            items.length,
            safePath(f.path),
            size,
            await hashFile(f.file),
            kind,
          ),
        );
      }
      validate(items);
      final list = items.map((i) => i.json).toList();
      if (utf8.encode(jsonEncode(list)).length > 56000)
        throw const FormatException(
          'Offer too large. Send fewer files together.',
        );
      if (stopped) return;
      phase = Phase.offered;
      progress('Waiting for approval', 0, 0);
      await emit('offer', {'items': list});
    } catch (_) {
      phase = Phase.idle;
      for (final p in sources) {
        releaseSource(p.file.path);
      }
      sources = [];
      rethrow;
    }
  }

  Future<void> receive(Map m) async {
    if (stopped) return;
    if (m['type'] == 'offer') {
      if (busy) {
        await send({'type': 'decline', 'transfer': m['transfer']});
        return;
      }
      transfer = m['transfer'];
      if (transfer.length > 64) invalid();
      items = [for (final raw in m['items']) Item.read(raw)];
      validate(items);
      phase = Phase.reviewing;
      final ids = await offer(items);
      if (stopped) return;
      if (ids.isEmpty) {
        await emit('decline');
        reset('Declined');
        return;
      }
      items = select(items, ids);
      index = 0;
      phase = Phase.accepting;
      await emit('accept', {'ids': ids.toList()});
      await prepare();
      return;
    }
    if (m['transfer'] != transfer || !busy) return;
    switch (m['type']) {
      case 'pause':
        remotePause = m['value'] == true;
        if (!remotePause) resumeSend();
        break;
      case 'decline':
        if (phase != Phase.offered) invalid();
        reset('Transfer declined');
        break;
      case 'accept':
        if (phase != Phase.offered) invalid();
        items = select(items, Set<int>.from(m['ids']));
        index = 0;
        phase = Phase.sending;
        break;
      case 'want':
        if (phase != Phase.sending || m['id'] != current.id) invalid();
        offset = m['offset'];
        if (offset < 0 || offset > current.size) invalid();
        if (offset > 0 &&
            await hashFile(sources[current.id].file, offset) != m['digest']) {
          await emit('restart');
          break;
        }
        sent = offset;
        phase = Phase.ack;
        resumeSend();
        break;
      case 'restart':
        if (phase != Phase.receiving || offset == 0) invalid();
        await sink!.remove();
        await prepare();
        break;
      case 'ack':
        if (phase != Phase.ack || m['offset'] != sent) invalid();
        offset = sent;
        resumeSend();
        break;
      case 'end':
        if (phase != Phase.receiving || offset != current.size) invalid();
        final out = sink!;
        await out.flush();
        final file = await out.file();
        if (await hashFile(file) != current.digest) {
          await out.remove();
          await checkpoint(key, current, -1);
          throw const FormatException(
            'File changed. Select it again to restart.',
          );
        }
        pending[key] = current;
        final archive = useBundle?.call(items) ?? false;
        if (!archive || index == items.length - 1) {
          await complete(current, file);
          for (final entry in pending.entries) {
            final finished = entry.key == key ? out : await part(entry.key);
            await finished.remove();
            await checkpoint(entry.key, entry.value, -1);
          }
          pending.clear();
        }
        sink = null;
        await emit('saved', {'id': current.id});
        if (++index < items.length) {
          await prepare();
        } else {
          reset('Received and verified');
        }
        break;
      case 'saved':
        if (phase != Phase.done || m['id'] != current.id) invalid();
        if (++index == items.length) {
          reset('Sent and verified');
        } else {
          phase = Phase.sending;
        }
        break;
      default:
        invalid();
    }
  }

  Future<void> prepare() async {
    final i = current;
    key = sha256.convert(utf8.encode('$peer|${i.digest}|${i.path}')).toString();
    final out = sink = await part(key);
    offset = await out.length();
    if (offset > i.size) {
      await out.remove();
      offset = 0;
    }
    final digest = offset == 0 ? '' : await hashFile(await out.file());
    await out.start(offset);
    await checkpoint(key, i, offset);
    phase = Phase.receiving;
    progress('Receiving ${i.path}', offset, i.size);
    await emit('want', {'id': i.id, 'offset': offset, 'digest': digest});
  }

  Future<void> bytes(Uint8List data) async {
    if (phase != Phase.receiving || stopped) invalid();
    final (id, pos, block) = unpack(data);
    if (id != current.id || pos != offset || pos + block.length > current.size)
      invalid();
    await sink!.add(block);
    offset += block.length;
    if (offset % window == 0 || offset == current.size) {
      await sink!.flush();
      await checkpoint(key, current, offset);
      progress('Receiving ${current.path}', offset, current.size);
      if (offset < current.size) await sink!.start(offset);
      if (!stopped) await emit('ack', {'offset': offset});
    }
  }

  static const window = 524288;
  int sent = 0;
  bool pumping = false;
  void resumeSend() {
    if (stopped ||
        paused ||
        remotePause ||
        phase != Phase.ack ||
        pumping ||
        sent != offset)
      return;
    pumping = true;
    pump().catchError(error).whenComplete(() {
      pumping = false;
      if (sent == offset && phase == Phase.ack) resumeSend();
    });
  }

  Future<void> pump() async {
    final item = current;
    progress('Sending ${item.path}', offset, item.size);
    if (offset == item.size) {
      if (!await matchesSource(sources[item.id].file, item))
        throw const FormatException("Source changed. Select the file again.");
      if (stopped) return;
      phase = Phase.done;
      await emit('end');
      return;
    }
    final end = min(item.size, ((offset ~/ window) + 1) * window);
    final source = sources[item.id].file;
    await for (final block in readBlocks(source, offset, end)) {
      for (int pos = 0; pos < block.length; pos += chunkSize) {
        if (stopped) return;
        final frame = Uint8List.sublistView(
          block,
          pos,
          min(pos + chunkSize, block.length),
        );
        final packet = pack(item.id, sent, frame);
        sent += frame.length;
        await chunk(packet);
      }
    }
    if (sent != end) throw const FormatException('File changed while sending');
  }

  Future<void> pause(bool value) async {
    paused = value;
    await emit('pause', {'value': value});
    if (!value) resumeSend();
  }

  Future<void> stop() async {
    stopped = true;
    await sink?.flush();
    for (final p in sources) {
      releaseSource(p.file.path);
    }
    sources = [];
  }

  void reset(String text) {
    items = [];
    for (final pick in sources) {
      releaseSource(pick.file.path);
    }
    sources = [];
    phase = Phase.idle;
    paused = false;
    remotePause = false;
    index = offset = sent = 0;
    finish(text);
  }
}
