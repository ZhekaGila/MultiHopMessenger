import 'dart:convert';

import 'package:cryptography/cryptography.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:multihop_messenger/services/key_management_service.dart';

void main() {
  final service = KeyManagementService.instance;
  final algorithm = X25519();

  late String publicKeyA;
  late String publicKeyB;

  setUpAll(() async {
    final keyPairA = await algorithm.newKeyPair();
    final keyPairB = await algorithm.newKeyPair();

    publicKeyA = base64Encode((await keyPairA.extractPublicKey()).bytes);

    publicKeyB = base64Encode((await keyPairB.extractPublicKey()).bytes);
  });

  test('Same identity produces the same fingerprint', () async {
    final first = await service.getPublicKeyFingerprint(
      deviceId: 'device-A',
      publicKey: publicKeyA,
    );

    final second = await service.getPublicKeyFingerprint(
      deviceId: 'device-A',
      publicKey: publicKeyA,
    );

    expect(first, equals(second));
  });

  test('Public key substitution changes fingerprint', () async {
    final original = await service.getPublicKeyFingerprint(
      deviceId: 'device-A',
      publicKey: publicKeyA,
    );

    final substituted = await service.getPublicKeyFingerprint(
      deviceId: 'device-A',
      publicKey: publicKeyB,
    );

    expect(original, isNot(equals(substituted)));
  });

  test('Different device IDs change fingerprint', () async {
    final first = await service.getPublicKeyFingerprint(
      deviceId: 'device-A',
      publicKey: publicKeyA,
    );

    final second = await service.getPublicKeyFingerprint(
      deviceId: 'device-B',
      publicKey: publicKeyA,
    );

    expect(first, isNot(equals(second)));
  });

  test('Fingerprint contains 256 bits', () async {
    final fingerprint = await service.getPublicKeyFingerprint(
      deviceId: 'device-A',
      publicKey: publicKeyA,
    );

    final hex = fingerprint.replaceAll(' ', '');

    expect(hex.length, 64);
    expect(RegExp(r'^[0-9A-F]{64}$').hasMatch(hex), isTrue);
    expect(fingerprint.split(' ').length, 16);
  });

  test('Invalid public key is rejected', () async {
    await expectLater(
      service.getPublicKeyFingerprint(
        deviceId: 'device-A',
        publicKey: base64Encode(List.filled(32, 0)),
      ),
      throwsArgumentError,
    );
  });

  test('Empty device ID is rejected', () async {
    await expectLater(
      service.getPublicKeyFingerprint(deviceId: '', publicKey: publicKeyA),
      throwsArgumentError,
    );
  });
}
