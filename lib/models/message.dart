import 'dart:convert';

import 'package:uuid/uuid.dart';

class Message {
  final String id;
  final String senderId;
  final String receiverId;
  final String text;
  final String? encryptedPayload;
  final DateTime createdAt;
  final String status;
  final int hopCount;
  final bool isRead;
  final int retryCount;
  final DateTime? lastAttemptAt;
  final DateTime expiresAt;
  final int copiesRemaining;

  static const int defaultCopyBudget = 8;

  static const Duration defaultTtl = Duration(hours: 24);

  static const String legacyEncryptionVersion = 'legacy-demo-key';

  static const String e2eeEncryptionVersion = 'x25519-hkdf-aes256gcm-v1';

  static const String authenticatedE2eeEncryptionVersion =
      'x25519-hkdf-aes256gcm-aad-v2';

  String? get encryptionVersion {
    final payload = encryptedPayload;

    if (payload == null || payload.isEmpty) {
      return null;
    }

    try {
      final decoded = jsonDecode(payload);

      if (decoded is! Map<String, dynamic>) {
        return null;
      }

      if (decoded['ciphertext'] is! String ||
          decoded['nonce'] is! String ||
          decoded['mac'] is! String) {
        return null;
      }

      if (!decoded.containsKey('version')) {
        return legacyEncryptionVersion;
      }

      final version = decoded['version'];

      if (version is! String || version.isEmpty) {
        return null;
      }

      return version;
    } on FormatException {
      return null;
    }
  }

  bool get isEndToEndEncrypted =>
      encryptionVersion == e2eeEncryptionVersion ||
      encryptionVersion == authenticatedE2eeEncryptionVersion;

  bool get hasAuthenticatedMetadata =>
      encryptionVersion == authenticatedE2eeEncryptionVersion;

  static List<int> authenticatedData({
    required String id,
    required String senderId,
    required String receiverId,
    required DateTime createdAt,
  }) {
    if (id.isEmpty || senderId.isEmpty || receiverId.isEmpty) {
      throw ArgumentError('Message metadata must not be empty');
    }

    return utf8.encode(
      jsonEncode([
        'multihop-messenger',
        authenticatedE2eeEncryptionVersion,
        id,
        senderId,
        receiverId,
        createdAt.toUtc().toIso8601String(),
      ]),
    );
  }

  bool get usesLegacyEncryption => encryptionVersion == legacyEncryptionVersion;

  Message({
    required this.id,
    required this.senderId,
    required this.receiverId,
    required this.text,
    this.encryptedPayload,
    required this.createdAt,
    required this.status,
    required this.hopCount,
    this.isRead = true,
    this.retryCount = 0,
    this.lastAttemptAt,
    this.copiesRemaining = 1,
    DateTime? expiresAt,
  }) : expiresAt = expiresAt ?? createdAt.toUtc().add(Message.defaultTtl);

  factory Message.create({
    required String senderId,
    required String receiverId,
    required String text,
    String? encryptedPayload,
  }) {
    return Message(
      id: Uuid().v4(),
      senderId: senderId,
      receiverId: receiverId,
      text: text,
      encryptedPayload: encryptedPayload,
      createdAt: DateTime.now().toUtc(),
      status: 'pending',
      hopCount: 0,
      copiesRemaining: defaultCopyBudget,
    );
  }

  Map<String, dynamic> toJson() {
    final payload = encryptedPayload;

    if (payload == null || payload.isEmpty) {
      throw StateError('Cannot send unencrypted message');
    }

    return {
      'type': 'chat',
      'id': id,
      'senderId': senderId,
      'receiverId': receiverId,
      'text': payload,
      'createdAt': createdAt.toUtc().toIso8601String(),
      'hopCount': hopCount,
    };
  }

  String toWireJson() {
    return jsonEncode(toJson());
  }

  factory Message.fromWireJson(String raw) {
    final data = jsonDecode(raw);

    if (data is! Map<String, dynamic>) {
      throw const FormatException('Invalid JSON object');
    }

    if (data['type'] != 'chat') {
      throw const FormatException('Not a chat message');
    }

    final payload = data['text'] as String;
    final encrypted = jsonDecode(payload);

    if (encrypted is! Map<String, dynamic> ||
        encrypted['ciphertext'] is! String ||
        encrypted['nonce'] is! String ||
        encrypted['mac'] is! String) {
      throw const FormatException('Invalid encrypted payload');
    }

    if (encrypted.containsKey('version')) {
      final version = encrypted['version'];

      if (version is! String || version.isEmpty) {
        throw const FormatException('Invalid encryption version');
      }
    }

    return Message(
      id: data['id'] as String,
      senderId: data['senderId'] as String,
      receiverId: data['receiverId'] as String,
      text: '',
      encryptedPayload: payload,
      createdAt: DateTime.parse(data['createdAt'] as String),
      status: 'received',
      hopCount: data['hopCount'] as int,
    );
  }

  Map<String, Object?> toMap() {
    return {
      'id': id,
      'sender_id': senderId,
      'receiver_id': receiverId,
      'text': text,
      'encrypted_payload': encryptedPayload,
      'created_at': createdAt.toIso8601String(),
      'status': status,
      'hop_count': hopCount,
      'is_read': isRead ? 1 : 0,
      'retry_count': retryCount,
      'last_attempt_at': lastAttemptAt?.toUtc().toIso8601String(),
      'expires_at': expiresAt.toUtc().toIso8601String(),
      'copies_remaining': copiesRemaining,
    };
  }

  factory Message.fromMap(Map<String, Object?> map) {
    return Message(
      id: map['id'] as String,
      senderId: map['sender_id'] as String,
      receiverId: map['receiver_id'] as String,
      text: map['text'] as String,
      encryptedPayload: map['encrypted_payload'] as String?,
      createdAt: DateTime.parse(map['created_at'] as String),
      status: map['status'] as String,
      hopCount: map['hop_count'] as int,
      isRead: (map['is_read'] as int? ?? 1) == 1,
      retryCount: map['retry_count'] as int? ?? 0,
      lastAttemptAt: map['last_attempt_at'] == null
          ? null
          : DateTime.parse(map['last_attempt_at'] as String),
      copiesRemaining: map['copies_remaining'] as int? ?? 1,
      expiresAt: map['expires_at'] == null
          ? DateTime.parse(map['created_at'] as String).toUtc().add(defaultTtl)
          : DateTime.parse(map['expires_at'] as String),
    );
  }

  Message copyWith({
    String? text,
    String? encryptedPayload,
    String? status,
    int? hopCount,
    bool? isRead,
    int? retryCount,
    DateTime? lastAttemptAt,
    int? copiesRemaining,
    DateTime? expiresAt,
  }) {
    return Message(
      id: id,
      senderId: senderId,
      receiverId: receiverId,
      text: text ?? this.text,
      encryptedPayload: encryptedPayload ?? this.encryptedPayload,
      createdAt: createdAt,
      status: status ?? this.status,
      hopCount: hopCount ?? this.hopCount,
      isRead: isRead ?? this.isRead,
      retryCount: retryCount ?? this.retryCount,
      lastAttemptAt: lastAttemptAt ?? this.lastAttemptAt,
      expiresAt: expiresAt ?? this.expiresAt,
      copiesRemaining: copiesRemaining ?? this.copiesRemaining,
    );
  }

  Duration get retryDelay {
    final exponent = (retryCount - 1).clamp(0, 6).toInt();
    final seconds = (5 * (1 << exponent)).clamp(5, 300).toInt();
    return Duration(seconds: seconds);
  }

  bool isRetryDue(DateTime now) {
    final lastAttempt = lastAttemptAt;
    return retryCount == 0 ||
        lastAttempt == null ||
        now.toUtc().difference(lastAttempt.toUtc()) >= retryDelay;
  }
}
