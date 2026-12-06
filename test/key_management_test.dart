import 'dart:convert';

import 'package:cryptography/cryptography.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:multihop_messenger/services/key_management_service.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  final algorithm = X25519();
  final hkdf = Hkdf(hmac: Hmac.sha256(), outputLength: 32);

  final service = KeyManagementService.instance;

  late SimpleKeyPair keyPairC;
  late String publicKeyC;

  setUpAll(() async {
    FlutterSecureStorage.setMockInitialValues({});

    keyPairC = await algorithm.newKeyPair();

    final publicKey = await keyPairC.extractPublicKey();

    publicKeyC = base64Encode(publicKey.bytes);
  });

  test('Sender and receiver derive the same AES key', () async {
    final keyA = await service.deriveMessageKey(
      remotePublicKey: publicKeyC,
      senderId: 'device-A',
      receiverId: 'device-C',
    );

    final publicKeyA = SimplePublicKey(
      base64Decode(await service.getPublicKey()),
      type: KeyPairType.x25519,
    );

    final sharedSecretC = await algorithm.sharedSecretKey(
      keyPair: keyPairC,
      remotePublicKey: publicKeyA,
    );

    final keyC = await hkdf.deriveKey(
      secretKey: sharedSecretC,
      nonce: utf8.encode('multihop-messenger-hkdf-v1'),
      info: utf8.encode(
        jsonEncode([
          'multihop-messenger',
          'aes-256-gcm',
          'chat',
          1,
          'device-A',
          'device-C',
        ]),
      ),
    );

    final bytesA = await keyA.extractBytes();
    final bytesC = await keyC.extractBytes();

    expect(bytesA.length, 32);
    expect(bytesA, equals(bytesC));
  });

  test('Receipt authentication key agrees at both endpoints', () async {
    final keyA = await service.deriveReceiptAuthenticationKey(
      remotePublicKey: publicKeyC,
      senderId: 'device-C',
      receiverId: 'device-A',
    );

    final publicKeyA = SimplePublicKey(
      base64Decode(await service.getPublicKey()),
      type: KeyPairType.x25519,
    );
    final sharedSecretC = await algorithm.sharedSecretKey(
      keyPair: keyPairC,
      remotePublicKey: publicKeyA,
    );
    final keyC = await hkdf.deriveKey(
      secretKey: sharedSecretC,
      nonce: utf8.encode('multihop-messenger-receipt-hkdf-v1'),
      info: utf8.encode(
        jsonEncode([
          'multihop-messenger',
          'receipt-authentication',
          'hmac-sha256-hkdf-v1',
          'device-C',
          'device-A',
        ]),
      ),
    );

    expect(await keyA.extractBytes(), equals(await keyC.extractBytes()));
  });

  test('Control authentication key agrees at both endpoints', () async {
    final keyA = await service.deriveControlAuthenticationKey(
      remotePublicKey: publicKeyC,
      purpose: 'hop-ack',
      senderId: 'device-C',
      receiverId: 'device-A',
    );

    final publicKeyA = SimplePublicKey(
      base64Decode(await service.getPublicKey()),
      type: KeyPairType.x25519,
    );
    final sharedSecretC = await algorithm.sharedSecretKey(
      keyPair: keyPairC,
      remotePublicKey: publicKeyA,
    );
    final keyC = await hkdf.deriveKey(
      secretKey: sharedSecretC,
      nonce: utf8.encode('multihop-messenger-control-hkdf-v1'),
      info: utf8.encode(
        jsonEncode([
          'multihop-messenger',
          'peer-control-authentication',
          'hmac-sha256-hkdf-v1',
          'hop-ack',
          'device-C',
          'device-A',
        ]),
      ),
    );

    expect(await keyA.extractBytes(), equals(await keyC.extractBytes()));
  });

  test('Opposite directions use different keys', () async {
    final keyAC = await service.deriveMessageKey(
      remotePublicKey: publicKeyC,
      senderId: 'device-A',
      receiverId: 'device-C',
    );

    final keyCA = await service.deriveMessageKey(
      remotePublicKey: publicKeyC,
      senderId: 'device-C',
      receiverId: 'device-A',
    );

    expect(
      await keyAC.extractBytes(),
      isNot(equals(await keyCA.extractBytes())),
    );
  });

  test('Different peers use different keys', () async {
    final keyPairB = await algorithm.newKeyPair();
    final publicKeyB = await keyPairB.extractPublicKey();

    final keyAB = await service.deriveMessageKey(
      remotePublicKey: base64Encode(publicKeyB.bytes),
      senderId: 'device-A',
      receiverId: 'device-B',
    );

    final keyAC = await service.deriveMessageKey(
      remotePublicKey: publicKeyC,
      senderId: 'device-A',
      receiverId: 'device-C',
    );

    expect(
      await keyAB.extractBytes(),
      isNot(equals(await keyAC.extractBytes())),
    );
  });

  test('Repeated derivation produces the same key', () async {
    final firstKey = await service.deriveMessageKey(
      remotePublicKey: publicKeyC,
      senderId: 'device-A',
      receiverId: 'device-C',
    );

    final secondKey = await service.deriveMessageKey(
      remotePublicKey: publicKeyC,
      senderId: 'device-A',
      receiverId: 'device-C',
    );

    expect(
      await firstKey.extractBytes(),
      equals(await secondKey.extractBytes()),
    );
  });

  test('Invalid public key is rejected', () async {
    await expectLater(
      service.deriveMessageKey(
        remotePublicKey: base64Encode(List.filled(32, 0)),
        senderId: 'device-A',
        receiverId: 'device-C',
      ),
      throwsArgumentError,
    );
  });

  test('Identical sender and receiver are rejected', () async {
    await expectLater(
      service.deriveMessageKey(
        remotePublicKey: publicKeyC,
        senderId: 'device-A',
        receiverId: 'device-A',
      ),
      throwsArgumentError,
    );
  });
}
