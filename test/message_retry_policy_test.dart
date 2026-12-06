import 'package:flutter_test/flutter_test.dart';
import 'package:multihop_messenger/models/message.dart';

void main() {
  final start = DateTime.utc(2026, 12, 6, 12);

  Message retryable({required int retries, DateTime? lastAttempt}) {
    return Message(
      id: 'message-1',
      senderId: 'device-A',
      receiverId: 'device-B',
      text: 'ciphertext',
      encryptedPayload:
          '{"ciphertext":"x","nonce":"n","mac":"m",'
          '"version":"${Message.authenticatedE2eeEncryptionVersion}"}',
      createdAt: start,
      status: 'pending',
      hopCount: 0,
      retryCount: retries,
      lastAttemptAt: lastAttempt,
    );
  }

  test('first transmission is immediately eligible', () {
    expect(retryable(retries: 0).isRetryDue(start), isTrue);
  });

  test('retry delay grows exponentially and caps at five minutes', () {
    expect(retryable(retries: 1).retryDelay, const Duration(seconds: 5));
    expect(retryable(retries: 2).retryDelay, const Duration(seconds: 10));
    expect(retryable(retries: 3).retryDelay, const Duration(seconds: 20));
    expect(retryable(retries: 20).retryDelay, const Duration(seconds: 300));
  });

  test('retry is blocked until its backoff has elapsed', () {
    final message = retryable(retries: 2, lastAttempt: start);

    expect(message.isRetryDue(start.add(const Duration(seconds: 9))), isFalse);
    expect(message.isRetryDue(start.add(const Duration(seconds: 10))), isTrue);
  });

  test('wire copies start with fresh local retry state and the same TTL', () {
    final original = retryable(retries: 4, lastAttempt: start);
    final restored = Message.fromWireJson(original.toWireJson());

    expect(restored.retryCount, 0);
    expect(restored.lastAttemptAt, isNull);
    expect(restored.expiresAt, start.add(Message.defaultTtl));
  });
}
