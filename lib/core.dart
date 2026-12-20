import 'dart:convert';
import 'dart:typed_data';
import 'dart:math';

const chunkSize = 16384;
String randomId([int length = 24]) {
  final rng = Random.secure();
  return base64Url
      .encode(List.generate(length, (_) => rng.nextInt(256)))
      .replaceAll('=', '');
}

String code() => (10000000 + Random.secure().nextInt(90000000)).toString();
Map<String, dynamic> decode(String raw) {
  if (raw.length > 1048576) throw const FormatException('Message too large');
  final data = jsonDecode(raw);
  if (data is! Map<String, dynamic> ||
      data['v'] != 1 ||
      data['type'] is! String)
    throw const FormatException('Unsupported Relay version');
  return data;
}

String safePath(String path) {
  if (path.length > 1024) throw const FormatException('Path too long');
  for (final part in path.split('/')) {
    if (part.isEmpty ||
        part.length > 240 ||
        part.endsWith('.') ||
        part.endsWith(' ') ||
        RegExp(
          r'[\x00-\x1f<>:"\\|?*\u202a-\u202e\u2066-\u2069]',
        ).hasMatch(part) ||
        RegExp(
          r'^(con|prn|aux|nul|com[0-9]|lpt[0-9])(\.|$)',
          caseSensitive: false,
        ).hasMatch(part)) {
      throw const FormatException('Unsafe filename');
    }
  }
  return path;
}

class Item {
  final int id, size;
  final String path, digest, kind;
  const Item(this.id, this.path, this.size, this.digest, [this.kind = 'file']);
  Map<String, dynamic> get json => {
    'id': id,
    'size': size,
    'path': path,
    'digest': digest,
    'kind': kind,
  };
  factory Item.read(Map data) {
    final i = Item(
      data['id'],
      safePath(data['path']),
      data['size'],
      data['digest'],
      data['kind'],
    );
    if (i.size < 0 ||
        i.size > 9007199254740991 ||
        i.id < 0 ||
        i.id > 9999 ||
        !RegExp(r'^[a-f0-9]{64}$').hasMatch(i.digest) ||
        !['file', 'note', 'link', 'voice', 'clipboard'].contains(i.kind))
      throw const FormatException('Invalid item');
    return i;
  }
}

bool bundle(List<Item> items, bool directory) =>
    !directory &&
    items.every((i) => i.kind == 'file') &&
    (items.length > 1 || items.any((i) => i.path.contains('/')));
void validate(List<Item> items) {
  final names = <String>{}, ids = <int>{};
  if (items.isEmpty || items.length > 1000)
    throw const FormatException('Select 1–1000 files');
  for (final i in items) {
    safePath(i.path);
    if (!names.add(i.path.toLowerCase()) || !ids.add(i.id))
      throw const FormatException('Duplicate filename or identifier');
  }
  for (final path in names) {
    var parent = path;
    while (parent.contains('/')) {
      parent = parent.substring(0, parent.lastIndexOf('/'));
      if (names.contains(parent))
        throw const FormatException('A file shadows a folder');
    }
  }
}

List<Item> select(List<Item> items, Set<int> ids) {
  validate(items);
  final result = items.where((i) => ids.contains(i.id)).toList();
  if (result.isEmpty || result.length != ids.length)
    throw const FormatException('Invalid selection');
  return result;
}

Uint8List pack(int id, int offset, Uint8List bytes) {
  if (bytes.isEmpty || bytes.length > chunkSize || offset < 0)
    throw const FormatException('Invalid chunk');
  final out = Uint8List(12 + bytes.length);
  ByteData.sublistView(out)
    ..setUint32(0, id)
    ..setUint32(4, offset ~/ 4294967296)
    ..setUint32(8, offset % 4294967296);
  out.setRange(12, out.length, bytes);
  return out;
}

(int, int, Uint8List) unpack(Uint8List frame) {
  if (frame.length <= 12 || frame.length > chunkSize + 12)
    throw const FormatException('Invalid frame');
  final d = ByteData.sublistView(frame);
  return (
    d.getUint32(0),
    d.getUint32(4) * 4294967296 + d.getUint32(8),
    Uint8List.sublistView(frame, 12),
  );
}

bool expired(int last, int now, int days, bool active) =>
    !active && now - last >= days * 86400000;

Map<String, Trust> restoreGrants(Map records, String? owner, String localId) {
  final result = <String, Trust>{};
  for (final e in records.entries) {
    final t = Trust.read(e.value);
    if (t.blocked || owner == localId) result[e.key] = t;
  }
  return result;
}

class Trust {
  final bool files, clipboard, blocked;
  final String name;
  const Trust({
    this.name = '',
    this.files = false,
    this.clipboard = false,
    this.blocked = false,
  });
  Map get json => {
    'name': name,
    'files': files,
    'clipboard': clipboard,
    'blocked': blocked,
  };
  factory Trust.read(Map m) => Trust(
    name: m['name'],
    blocked: m['blocked'] == true,
    files: m['blocked'] != true && m['files'] == true,
    clipboard: m['blocked'] != true && m['clipboard'] == true,
  );
}

String sizeLabel(int bytes) {
  const units = ['B', 'KB', 'MB', 'GB', 'TB'];
  var x = bytes.toDouble();
  var i = 0;
  while (x >= 1024 && i < 4) {
    i++;
    x /= 1024;
  }
  return '${x.toStringAsFixed(i == 0 ? 0 : 1)} ${units[i]}';
}
