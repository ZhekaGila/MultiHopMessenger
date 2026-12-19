class NetworkLogEventTypes {
  static const encryptionStarted = 'ENCRYPTION_STARTED';
  static const encryptionSuccess = 'ENCRYPTION_SUCCESS';
  static const encryptionFailed = 'ENCRYPTION_FAILED';

  static const decryptionStarted = 'DECRYPTION_STARTED';
  static const decryptionSuccess = 'DECRYPTION_SUCCESS';
  static const decryptionFailed = 'DECRYPTION_FAILED';

  static const queueEnqueued = 'QUEUE_ENQUEUED';
  static const queueWaiting = 'QUEUE_WAITING';
  static const queueRetry = 'QUEUE_RETRY';
  static const queueSent = 'QUEUE_SENT';
  static const ackRejected = 'ACK_REJECTED';
  static const ackVerified = 'ACK_VERIFIED';
  static const routingSent = 'ROUTING_SENT';
  static const routingFailed = 'ROUTING_FAILED';
  static const storageCleanup = 'STORAGE_CLEANUP';
  static const queueExpired = 'QUEUE_EXPIRED';
}

class NetworkLog {
  final int? id;
  final DateTime timestamp;
  final String eventType;
  final String? messageId;
  final String deviceId;
  final String? peerId;
  final int? hopCount;
  final String? details;

  const NetworkLog({
    this.id,
    required this.timestamp,
    required this.eventType,
    this.messageId,
    required this.deviceId,
    this.peerId,
    this.hopCount,
    this.details,
  });

  Map<String, dynamic> toMap() {
    return {
      'id': id,
      'timestamp': timestamp.toUtc().toIso8601String(),
      'event_type': eventType,
      'message_id': messageId,
      'device_id': deviceId,
      'peer_id': peerId,
      'hop_count': hopCount,
      'details': details,
    };
  }

  factory NetworkLog.fromMap(Map<String, dynamic> map) {
    return NetworkLog(
      id: map['id'] as int?,
      timestamp: DateTime.parse(map['timestamp'] as String),
      eventType: map['event_type'] as String,
      messageId: map['message_id'] as String?,
      deviceId: map['device_id'] as String,
      peerId: map['peer_id'] as String?,
      hopCount: map['hop_count'] as int?,
      details: map['details'] as String?,
    );
  }
}
