import 'package:cryptography/cryptography.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:multihop_messenger/models/message.dart';
import 'package:multihop_messenger/services/encryption_service.dart';

void main() {
  final encryption = EncryptionService.instance;
  final key = SecretKey(List<int>.filled(32, 7));

  const messageId = 'message-123';
  const senderId = 'device-A';
  const receiverId = 'device-B';
  final createdAt = DateTime.utc(2026, 12, 6, 10, 30);

  List<int> aad({
    String id = 'message-123',
    String sender = 'device-A',
    String receiver = 'device-B',
    DateTime? timestamp,
  }) {
    return Message.authenticatedData(
      id: id,
      senderId: sender,
      receiverId: receiver,
      createdAt: timestamp ?? createdAt,
    );
  }

  test('valid AAD allows the intended receiver to decrypt', () async {
    const plaintext = 'Authenticated message';
    final encrypted = await encryption.encrypt(
      plaintext,
      key,
      associatedData: aad(),
    );

    final decrypted = await encryption.decrypt(
      encrypted,
      key,
      associatedData: aad(),
    );

    expect(decrypted, plaintext);
  });

  test('changing message ID invalidates the authentication tag', () async {
    final encrypted = await encryption.encrypt(
      'payload',
      key,
      associatedData: aad(),
    );

    await expectLater(
      encryption.decrypt(
        encrypted,
        key,
        associatedData: aad(id: 'message-456'),
      ),
      throwsA(isA<SecretBoxAuthenticationError>()),
    );
  });

  test('changing sender ID invalidates the authentication tag', () async {
    final encrypted = await encryption.encrypt(
      'payload',
      key,
      associatedData: aad(),
    );

    await expectLater(
      encryption.decrypt(
        encrypted,
        key,
        associatedData: aad(sender: 'device-C'),
      ),
      throwsA(isA<SecretBoxAuthenticationError>()),
    );
  });

  test('changing receiver ID invalidates the authentication tag', () async {
    final encrypted = await encryption.encrypt(
      'payload',
      key,
      associatedData: aad(),
    );

    await expectLater(
      encryption.decrypt(
        encrypted,
        key,
        associatedData: aad(receiver: 'device-C'),
      ),
      throwsA(isA<SecretBoxAuthenticationError>()),
    );
  });

  test('changing createdAt invalidates the authentication tag', () async {
    final encrypted = await encryption.encrypt(
      'payload',
      key,
      associatedData: aad(),
    );

    await expectLater(
      encryption.decrypt(
        encrypted,
        key,
        associatedData: aad(
          timestamp: createdAt.add(const Duration(seconds: 1)),
        ),
      ),
      throwsA(isA<SecretBoxAuthenticationError>()),
    );
  });

  test('AAD timestamp is normalized to UTC', () {
    final localTime = createdAt.toLocal();

    expect(
      Message.authenticatedData(
        id: messageId,
        senderId: senderId,
        receiverId: receiverId,
        createdAt: localTime,
      ),
      aad(),
    );
  });
}
