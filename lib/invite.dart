const lanPort = 44737;
const discoveryPort = 44738;
bool privateAddress(String ip) {
  final segments = ip.split('.');
  if (segments.length != 4 ||
      segments.any(
        (s) => !RegExp(r'^(0|[1-9]\d{0,2})$').hasMatch(s) || int.parse(s) > 255,
      ))
    return false;
  final first = int.parse(segments[0]), second = int.parse(segments[1]);
  return first == 10 ||
      first == 192 && second == 168 ||
      first == 172 && second >= 16 && second < 32;
}

String? discoveryReply(String query, String number, bool visible) {
  if (query == 'relay/1 find $number' || visible && query == 'relay/1 find *')
    return 'relay/1 here $number';
  return null;
}

class Invitation {
  final String number, secret;
  final Uri? endpoint;
  final bool local;
  const Invitation(this.number, this.secret, this.endpoint, this.local);
  static Invitation read(String input) {
    const bad = FormatException(
      'Enter an eight-digit code or a Relay invitation',
    );
    final raw = input.trim();
    Uri? endpoint;
    var token = raw;
    var local = false;
    if (raw.startsWith('https://') || raw.startsWith('http://')) {
      final u = Uri.tryParse(raw);
      if (u == null ||
          u.host.isEmpty ||
          u.userInfo.isNotEmpty ||
          u.hasQuery ||
          (u.path != '/' && u.path != '') ||
          (u.scheme == 'http' && !['localhost', '127.0.0.1'].contains(u.host)))
        throw bad;
      endpoint = Uri.parse(u.origin);
      token = u.fragment;
    } else if (raw.contains('/')) {
      final value = raw.startsWith('relay://') ? raw.substring(8) : raw;
      final parts = value.split('/');
      if (parts.length != 2 || !privateAddress(parts.first)) throw bad;
      local = true;
      endpoint = Uri.http('${parts.first}:$lanPort', '');
      token = parts.last;
    }
    final match = RegExp(
      r'^(\d{4})\s?(\d{4})(?:\.([a-zA-Z0-9_-]{32}))?$',
    ).firstMatch(token);
    if (match == null) throw bad;
    return Invitation(
      '${match[1]}${match[2]}',
      match[3] ?? '',
      endpoint,
      local,
    );
  }
}
