import 'package:cryptography/cryptography.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final algorithm = X25519();

  test('A and C derive the same shared secret', () async {
    final keyPairA = await algorithm.newKeyPair();
    final keyPairC = await algorithm.newKeyPair();

    final publicKeyA = await keyPairA.extractPublicKey();
    final publicKeyC = await keyPairC.extractPublicKey();

    final secretA = await algorithm.sharedSecretKey(
      keyPair: keyPairA,
      remotePublicKey: publicKeyC,
    );

    final secretC = await algorithm.sharedSecretKey(
      keyPair: keyPairC,
      remotePublicKey: publicKeyA,
    );

    final bytesA = await secretA.extractBytes();
    final bytesC = await secretC.extractBytes();

    expect(bytesA.length, 32);
    expect(bytesC.length, 32);
    expect(bytesA, equals(bytesC));
  });

  test('Relay B derives a different shared secret', () async {
    final keyPairA = await algorithm.newKeyPair();
    final keyPairB = await algorithm.newKeyPair();
    final keyPairC = await algorithm.newKeyPair();

    final publicKeyA = await keyPairA.extractPublicKey();
    final publicKeyC = await keyPairC.extractPublicKey();

    final secretAC = await algorithm.sharedSecretKey(
      keyPair: keyPairA,
      remotePublicKey: publicKeyC,
    );

    final secretBA = await algorithm.sharedSecretKey(
      keyPair: keyPairB,
      remotePublicKey: publicKeyA,
    );

    final secretBC = await algorithm.sharedSecretKey(
      keyPair: keyPairB,
      remotePublicKey: publicKeyC,
    );

    final bytesAC = await secretAC.extractBytes();
    final bytesBA = await secretBA.extractBytes();
    final bytesBC = await secretBC.extractBytes();

    expect(bytesBA, isNot(equals(bytesAC)));
    expect(bytesBC, isNot(equals(bytesAC)));
  });
}
