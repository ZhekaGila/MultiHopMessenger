import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:multihop_messenger/models/message.dart';

void main() {
  final legacyPayload = jsonEncode({
    'ciphertext': 'test-ciphertext',
    'nonce': 'test-nonce',
    'mac': 'test-mac',
  });

  final e2eePayload = jsonEncode({
    'ciphertext': 'test-ciphertext',
    'nonce': 'test-nonce',
    'mac': 'test-mac',
    'version': Message.e2eeEncryptionVersion,
  });

  final authenticatedE2eePayload = jsonEncode({
    'ciphertext': 'test-ciphertext',
    'nonce': 'test-nonce',
    'mac': 'test-mac',
    'version': Message.authenticatedE2eeEncryptionVersion,
  });

  Message createMessage(String payload) {
    return Message.create(
      senderId: 'device-A',
      receiverId: 'device-C',
      text: 'Secret message',
      encryptedPayload: payload,
    );
  }

  test('Legacy encryption is recognized', () {
    final message = createMessage(legacyPayload);

    expect(message.usesLegacyEncryption, isTrue);
    expect(message.isEndToEndEncrypted, isFalse);
  });

  test('E2EE encryption version is recognized', () {
    final message = createMessage(e2eePayload);

    expect(message.isEndToEndEncrypted, isTrue);
    expect(message.usesLegacyEncryption, isFalse);
  });

  test('AAD E2EE encryption version is recognized', () {
    final message = createMessage(authenticatedE2eePayload);

    expect(message.isEndToEndEncrypted, isTrue);
    expect(message.hasAuthenticatedMetadata, isTrue);
    expect(message.usesLegacyEncryption, isFalse);
  });

  test('Encryption version survives wire serialization', () {
    final original = createMessage(e2eePayload);

    final restored = Message.fromWireJson(original.toWireJson());

    expect(restored.isEndToEndEncrypted, isTrue);

    expect(restored.encryptedPayload, equals(original.encryptedPayload));
  });

  test('Plaintext is not included in wire packet', () {
    final message = createMessage(e2eePayload);

    final wire = message.toWireJson();

    expect(wire.contains('Secret message'), isFalse);
  });

  test('Encryption version survives database mapping', () {
    final original = createMessage(e2eePayload);

    final restored = Message.fromMap(original.toMap());

    expect(restored.isEndToEndEncrypted, isTrue);

    expect(restored.encryptedPayload, equals(original.encryptedPayload));
  });

  test('Relay preserves encrypted payload', () {
    final original = createMessage(e2eePayload);

    final relayMessage = Message.fromWireJson(original.toWireJson());

    final forwarded = relayMessage.copyWith(
      hopCount: relayMessage.hopCount + 1,
    );

    final received = Message.fromWireJson(forwarded.toWireJson());

    expect(received.hopCount, equals(1));

    expect(received.encryptedPayload, equals(original.encryptedPayload));

    expect(received.isEndToEndEncrypted, isTrue);
  });

  test('Relay preserves authenticated E2EE version and payload', () {
    final original = createMessage(authenticatedE2eePayload);

    final relayMessage = Message.fromWireJson(original.toWireJson());
    final forwarded = relayMessage.copyWith(
      hopCount: relayMessage.hopCount + 1,
    );
    final received = Message.fromWireJson(forwarded.toWireJson());

    expect(received.hopCount, 1);
    expect(received.encryptedPayload, original.encryptedPayload);
    expect(received.hasAuthenticatedMetadata, isTrue);
  });

  test('Unknown version is not treated as legacy', () {
    final payload = jsonEncode({
      'ciphertext': 'test-ciphertext',
      'nonce': 'test-nonce',
      'mac': 'test-mac',
      'version': 'future-version',
    });

    final message = createMessage(payload);

    expect(message.encryptionVersion, equals('future-version'));

    expect(message.usesLegacyEncryption, isFalse);
    expect(message.isEndToEndEncrypted, isFalse);
  });

  test('Malformed encryption version is rejected', () {
    final payload = jsonEncode({
      'ciphertext': 'test-ciphertext',
      'nonce': 'test-nonce',
      'mac': 'test-mac',
      'version': 123,
    });

    final message = createMessage(payload);

    expect(message.encryptionVersion, isNull);

    expect(
      () => Message.fromWireJson(message.toWireJson()),
      throwsFormatException,
    );
  });
}
