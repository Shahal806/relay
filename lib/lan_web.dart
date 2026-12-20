// A browser cannot listen for local connections or broadcast discovery packets.
class LanRoom {
  Uri get endpoint => throw UnsupportedError('Native app only');
  static Future<LanRoom> open(
    String number,
    String address,
    bool visible,
  ) async => throw UnsupportedError('Native app only');
  Future<void> close() async {}
}

Future<List<String>> lanAddresses() async => [];
Future<List<String>> findLan([String number = '*']) async => [];
