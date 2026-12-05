import 'dart:convert';

import 'package:cryptography/cryptography.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:multihop_messenger/services/encryption_service.dart';
import 'package:multihop_messenger/services/key_management_service.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  final algorithm = X25519();

  final keyManagement = KeyManagementService.instance;

  final encryption = EncryptionService.instance;

  late SecretKey keyAC;
  late SecretKey keyCA;
  late SecretKey keyAB;
  late SecretKey receiverKey;

  const message = 'Hello from A to C! Привет!';

  setUpAll(() async {
    FlutterSecureStorage.setMockInitialValues({});

    final keyPairB = await algorithm.newKeyPair();
    final keyPairC = await algorithm.newKeyPair();

    final publicKeyB = base64Encode((await keyPairB.extractPublicKey()).bytes);

    final publicKeyC = base64Encode((await keyPairC.extractPublicKey()).bytes);

    keyAC = await keyManagement.deriveMessageKey(
      remotePublicKey: publicKeyC,
      senderId: 'device-A',
      receiverId: 'device-C',
    );

    keyCA = await keyManagement.deriveMessageKey(
      remotePublicKey: publicKeyC,
      senderId: 'device-C',
      receiverId: 'device-A',
    );

    keyAB = await keyManagement.deriveMessageKey(
      remotePublicKey: publicKeyB,
      senderId: 'device-A',
      receiverId: 'device-B',
    );

    final publicKeyA = SimplePublicKey(
      base64Decode(await keyManagement.getPublicKey()),
      type: KeyPairType.x25519,
    );

    final sharedSecretC = await algorithm.sharedSecretKey(
      keyPair: keyPairC,
      remotePublicKey: publicKeyA,
    );

    receiverKey = await Hkdf(hmac: Hmac.sha256(), outputLength: 32).deriveKey(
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
  });

  test('Receiver decrypts sender message', () async {
    final encrypted = await encryption.encrypt(message, keyAC);

    final decrypted = await encryption.decrypt(encrypted, receiverKey);

    expect(decrypted, equals(message));
  });

  test('Relay key cannot decrypt message', () async {
    final encrypted = await encryption.encrypt(message, keyAC);

    await expectLater(
      encryption.decrypt(encrypted, keyAB),
      throwsA(isA<SecretBoxAuthenticationError>()),
    );
  });

  test('Reverse direction key cannot decrypt', () async {
    final encrypted = await encryption.encrypt(message, keyAC);

    await expectLater(
      encryption.decrypt(encrypted, keyCA),
      throwsA(isA<SecretBoxAuthenticationError>()),
    );
  });

  test('Repeated encryption uses different nonces', () async {
    final first = await encryption.encrypt(message, keyAC);

    final second = await encryption.encrypt(message, keyAC);

    expect(first['nonce'], isNot(equals(second['nonce'])));

    expect(first['ciphertext'], isNot(equals(second['ciphertext'])));
  });

  test('Modified ciphertext is rejected', () async {
    final encrypted = await encryption.encrypt(message, keyAC);

    final ciphertext = base64Decode(encrypted['ciphertext']!);

    ciphertext[0] ^= 1;

    final modified = {...encrypted, 'ciphertext': base64Encode(ciphertext)};

    await expectLater(
      encryption.decrypt(modified, receiverKey),
      throwsA(isA<SecretBoxAuthenticationError>()),
    );
  });

  test('Modified MAC is rejected', () async {
    final encrypted = await encryption.encrypt(message, keyAC);

    final mac = base64Decode(encrypted['mac']!);

    mac[0] ^= 1;

    final modified = {...encrypted, 'mac': base64Encode(mac)};

    await expectLater(
      encryption.decrypt(modified, receiverKey),
      throwsA(isA<SecretBoxAuthenticationError>()),
    );
  });
}
