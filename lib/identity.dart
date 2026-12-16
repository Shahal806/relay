import 'dart:convert';
import 'package:cryptography/cryptography.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'core.dart';

class Identity {
  final SimpleKeyPair pair;
  final String id;
  final bool persistent;
  Identity._(this.pair, this.id, this.persistent);
  static final algorithm = Ed25519();
  static Future<Identity> generate([
    String? seed,
    bool persistent = false,
  ]) async {
    final pair = await algorithm.newKeyPairFromSeed(
      base64Url.decode(base64Url.normalize(seed ?? randomId(32))),
    );
    return Identity._(
      pair,
      base64Url.encode((await pair.extractPublicKey()).bytes),
      persistent,
    );
  }

  static Future<Identity> load() async {
    try {
      const vault = FlutterSecureStorage();
      var seed = await vault.read(key: 'relay.device.v1');
      if (seed == null) {
        seed = randomId(32);
        await vault.write(key: 'relay.device.v1', value: seed);
      }
      return await generate(seed, true);
    } catch (_) {
      return generate();
    }
  }

  Future<String> sign(String body) async => base64Url.encode(
    (await algorithm.sign(utf8.encode(body), keyPair: pair)).bytes,
  );
  static Future<bool> verify(String id, String proof, String body) async {
    final pub = SimplePublicKey(
      base64Url.decode(id),
      type: KeyPairType.ed25519,
    );
    return algorithm.verify(
      utf8.encode(body),
      signature: Signature(base64Url.decode(proof), publicKey: pub),
    );
  }
}
