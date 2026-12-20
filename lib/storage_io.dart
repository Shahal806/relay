import 'dart:io';
import 'dart:typed_data';
import 'package:cross_file/cross_file.dart';
import 'package:file_picker/file_picker.dart';
import 'package:path_provider/path_provider.dart';
import 'package:path/path.dart' as p;
import 'package:flutter/services.dart';
import 'storage.dart' show Part, Pick;
import 'core.dart';

const _platform = MethodChannel('relay/background');
// Only temporary copies created by Relay are eligible for deletion.
final _staged = <String>{};
String ownSource(String path) {
  _staged.add(path);
  return path;
}

Future<void> releaseSource(String path) async {
  if (!_staged.remove(path)) return;
  try {
    await File(path).delete();
  } on FileSystemException {
    // The OS may already have cleared a cache file.
  }
}

Future<List<Pick>> chooseFiles(bool folder) async {
  if (folder && Platform.isAndroid) {
    final files = await _platform.invokeListMethod<dynamic>('pickTree') ?? [];
    final picks = <Pick>[
      for (final item in files)
        (
          file: XFile(ownSource(item['file'] as String)),
          path: item['path'] as String,
        ),
    ];
    try {
      for (final pick in picks) {
        safePath(pick.path);
      }
    } catch (_) {
      for (final pick in picks) {
        await releaseSource(pick.file.path);
      }
      rethrow;
    }
    return picks;
  }
  if (folder) {
    final root = await FilePicker.platform.getDirectoryPath();
    if (root == null) return [];
    final files = <Pick>[];
    await for (final f in Directory(
      root,
    ).list(recursive: true, followLinks: false)) {
      if (f is File)
        files.add((
          path: p.relative(f.path, from: p.dirname(root)).replaceAll('\\', '/'),
          file: XFile(f.path),
        ));
      if (files.length > 1000)
        throw const FormatException('Choose a folder with at most 1,000 files');
    }
    return files;
  }
  final result = await FilePicker.platform.pickFiles(
    allowMultiple: true,
    withData: false,
  );
  return [
    for (final f in result?.files ?? <PlatformFile>[])
      if (f.path != null) (path: f.name, file: XFile(f.path!)),
  ];
}

Future<String?> destination() => Platform.isAndroid
    ? _platform.invokeMethod<String>('destination')
    : FilePicker.platform.getDirectoryPath();
Future<String> tempAudio() async => ownSource(
  p.join((await getTemporaryDirectory()).path, 'relay-${randomId()}.m4a'),
);
Future<int?> available(String? folder) async {
  try {
    if (Platform.isAndroid)
      return await const MethodChannel(
        'relay/background',
      ).invokeMethod<int>('space');
    if (Platform.isLinux) {
      final row = (await Process.run('df', [
        '-B1',
        '--output=avail',
        folder ?? (await getApplicationSupportDirectory()).path,
      ])).stdout.toString().trim().split('\n').last;
      return int.tryParse(row.trim());
    }
    if (Platform.isWindows) {
      final drive = p.rootPrefix(
        folder ?? (await getApplicationSupportDirectory()).path,
      );
      if (!RegExp(r'^[a-zA-Z]:').hasMatch(drive)) return null;
      final v = await Process.run('powershell.exe', [
        '-NoProfile',
        '-NonInteractive',
        '-Command',
        '(Get-PSDrive -Name ${drive[0]}).Free',
      ], runInShell: false);
      return int.tryParse(v.stdout.toString().trim());
    }
  } catch (_) {}
  return null;
}

Future<Part> partFor(String key) async {
  final root = await getApplicationSupportDirectory();
  return DiskPart(File(p.join(root.path, 'partial', safePath(key))));
}

Future<String> saveBatch(List<List<String>> files) =>
    throw UnsupportedError('Browser only');

Future<Map<String, String>> downloadEntries() async => {};
Future<void> manageDownload(String id, bool dismiss) async {}

class DiskPart implements Part {
  final File data;
  RandomAccessFile? _out;
  DiskPart(this.data);
  @override
  Future<void> start(int offset) async {
    await flush();
    await data.parent.create(recursive: true);
    if (offset != 0 && offset != await length())
      throw const FormatException('Saved progress changed');
    _out = await data.open(
      mode: offset == 0 ? FileMode.write : FileMode.append,
    );
  }

  @override
  Future<void> add(Uint8List b) async {
    await _out!.writeFrom(b);
  }

  @override
  Future<void> flush() async {
    final out = _out;
    _out = null;
    if (out != null) {
      try {
        await out.flush();
      } finally {
        await out.close();
      }
    }
  }

  @override
  Future<int> length() async => await data.exists() ? await data.length() : 0;
  @override
  Future<XFile> file() async => XFile(data.path);
  @override
  Future<void> remove() async {
    await flush();
    if (await data.exists()) await data.delete();
  }

  @override
  Future<String> export(String relative, String? folder) async {
    safePath(relative);
    if (Platform.isAndroid) {
      return (await const MethodChannel(
        'relay/background',
      ).invokeMethod<String>('export', {
        'file': data.path,
        'path': relative,
        'folder': folder,
      }))!;
    }
    final root =
        folder ??
        p.join(
          (await getDownloadsDirectory() ??
                  await getApplicationDocumentsDirectory())
              .path,
          'Relay',
        );
    var parent = Directory(root);
    await parent.create(recursive: true);
    for (final d in relative.split('/')..removeLast()) {
      final sub = Directory(p.join(parent.path, d));
      if (await FileSystemEntity.isLink(sub.path))
        throw const FormatException('Unsafe destination');
      await sub.create();
      parent = sub;
    }
    final name = relative.split('/').last;
    for (var n = 0; n < 10000; n++) {
      final leaf = n == 0
          ? name
          : '${p.basenameWithoutExtension(name)} ($n)${p.extension(name)}';
      final out = File(p.join(parent.path, leaf));
      try {
        await out.create(exclusive: true);
      } on FileSystemException {
        if (await out.exists() || await FileSystemEntity.isLink(out.path))
          continue;
        rethrow;
      }
      try {
        await data.openRead().pipe(out.openWrite());
        return out.path;
      } catch (_) {
        await out.delete();
        rethrow;
      }
    }
    throw const FormatException('Too many duplicate files');
  }
}
