import 'package:flutter_test/flutter_test.dart';
import 'package:relay/identity.dart';

void main() {
  test('signatures bind both DTLS certificates, secret and roles', () async {
    final key = await Identity.generate();
    final proof = await key.sign('host|first|second|secret');
    expect(
      await Identity.verify(key.id, proof, 'host|first|second|secret'),
      true,
    );
    for (final changed in [
      'guest|first|second|secret',
      'host|first|third|secret',
      'host|first|second|wrong',
    ]) {
      expect(await Identity.verify(key.id, proof, changed), false);
    }
    expect(
      await Identity.verify(
        (await Identity.generate()).id,
        proof,
        'host|first|second|secret',
      ),
      false,
    );
  });
}
