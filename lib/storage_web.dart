import 'dart:convert';
import 'dart:js_interop';
import 'dart:typed_data';
import 'package:cross_file/cross_file.dart';
import 'storage.dart' show Part, Pick;

@JS('relaySlice')
external JSPromise<JSUint8Array> _slice(String url, int start, int end);
@JS('relayRelease')
external void _release(String path);
Future<void> releaseSource(String path) async => _release(path);

class BrowserFile extends XFile {
  final int size;
  BrowserFile(String url, this.size, {String? name})
    : super(url, name: name, length: size);
  @override
  Stream<Uint8List> openRead([int? start, int? end]) async* {
    yield (await _slice(path, start ?? 0, end ?? size).toDart).toDart;
  }
}

@JS('relayFiles')
external JSPromise<JSString> _call(
  String op,
  String key,
  String arg,
  JSUint8Array? bytes,
);
Future<String> invoke(
  String op, [
  String key = '',
  String arg = '',
  Uint8List? bytes,
]) async => (await _call(op, key, arg, bytes?.toJS).toDart).toDart;
Future<List<Pick>> chooseFiles(bool folder) async {
  final files =
      jsonDecode(await invoke('pick', folder ? 'folder' : 'files')) as List;
  return [
    for (final f in files)
      (
        path: f['name'] as String,
        file: BrowserFile(f['url'], f['size'], name: f['name']),
      ),
  ];
}

Future<String?> destination() async =>
    await invoke('directory') == 'ok' ? 'Selected folder' : null;
Future<String> tempAudio() async => 'voice.m4a';
Future<int?> available(String? folder) async =>
    int.tryParse(await invoke('space'));
Future<Part> partFor(String key) async => WebPart(key);

Future<String> saveBatch(List<List<String>> files) =>
    invoke('batch', '', jsonEncode(files));

Future<Map<String, String>> downloadEntries() async => {
  for (final pair in jsonDecode(await invoke('downloads')))
    pair[0] as String: pair[1] as String,
};
Future<void> manageDownload(String id, bool dismiss) async {
  await invoke(dismiss ? 'dismiss' : 'again', id);
}

class WebPart implements Part {
  final String key;
  WebPart(this.key);
  final pending = BytesBuilder(copy: false);
  @override
  Future<void> start(int offset) async {
    await invoke('start', key, '$offset');
  }

  @override
  Future<void> add(Uint8List b) async {
    pending.add(b);
    if (pending.length >= 524288) await flush();
  }

  @override
  Future<void> flush() async {
    if (pending.isNotEmpty) await invoke('add', key, '', pending.takeBytes());
  }

  @override
  Future<int> length() async => int.parse(await invoke('length', key));
  @override
  Future<XFile> file() async {
    final f = jsonDecode(await invoke('url', key));
    return BrowserFile(f[0], f[1]);
  }

  @override
  Future<void> remove() async {
    await invoke('remove', key);
  }

  @override
  Future<String> export(String relative, String? folder) =>
      invoke(folder == null ? 'save' : 'write', key, relative);
}
