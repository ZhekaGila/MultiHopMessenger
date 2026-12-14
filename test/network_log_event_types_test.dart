import 'package:flutter_test/flutter_test.dart';

import 'package:multihop_messenger/models/network_log.dart';

void main() {
  test('encryption and queue event types are defined', () {
    expect(NetworkLogEventTypes.encryptionStarted, 'ENCRYPTION_STARTED');
    expect(NetworkLogEventTypes.encryptionSuccess, 'ENCRYPTION_SUCCESS');
    expect(NetworkLogEventTypes.encryptionFailed, 'ENCRYPTION_FAILED');
    expect(NetworkLogEventTypes.decryptionSuccess, 'DECRYPTION_SUCCESS');
    expect(NetworkLogEventTypes.queueEnqueued, 'QUEUE_ENQUEUED');
    expect(NetworkLogEventTypes.queueWaiting, 'QUEUE_WAITING');
    expect(NetworkLogEventTypes.queueRetry, 'QUEUE_RETRY');
    expect(NetworkLogEventTypes.queueExpired, 'QUEUE_EXPIRED');
  });

  test('network log preserves new event types when serialized', () {
    const eventTypes = [
      NetworkLogEventTypes.encryptionStarted,
      NetworkLogEventTypes.encryptionSuccess,
      NetworkLogEventTypes.encryptionFailed,
      NetworkLogEventTypes.decryptionStarted,
      NetworkLogEventTypes.decryptionSuccess,
      NetworkLogEventTypes.decryptionFailed,
      NetworkLogEventTypes.queueEnqueued,
      NetworkLogEventTypes.queueWaiting,
      NetworkLogEventTypes.queueRetry,
      NetworkLogEventTypes.queueExpired,
    ];

    for (final eventType in eventTypes) {
      final log = NetworkLog(
        timestamp: DateTime.utc(2026, 12, 15),
        eventType: eventType,
        deviceId: 'test-device',
        messageId: 'test-message',
        peerId: 'test-peer',
        details: 'Safe diagnostic event',
      );

      final restored = NetworkLog.fromMap(log.toMap());

      expect(restored.eventType, eventType);
      expect(restored.deviceId, 'test-device');
      expect(restored.messageId, 'test-message');
      expect(restored.peerId, 'test-peer');
      expect(restored.details, 'Safe diagnostic event');
    }
  });
}
