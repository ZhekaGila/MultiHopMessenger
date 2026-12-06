import 'dart:convert';

class Receipt {
  final String id;
  final String messageId;
  final String type;
  final String senderId;
  final String receiverId;
  final DateTime createdAt;
  final int hopCount;
  final String status;
  final String? authVersion;
  final String? authMac;

  static const String authenticatedVersion = 'hmac-sha256-hkdf-v1';

  Receipt({
    required this.messageId,
    required this.type,
    required this.senderId,
    required this.receiverId,
    required this.createdAt,
    this.hopCount = 0,
    this.status = 'pending',
    this.authVersion,
    this.authMac,
  }) : id = '$type:$messageId';

  bool get isAuthenticated =>
      authVersion == authenticatedVersion &&
      authMac != null &&
      authMac!.isNotEmpty;

  List<int> authenticatedData() {
    if (messageId.isEmpty ||
        senderId.isEmpty ||
        receiverId.isEmpty ||
        senderId == receiverId ||
        (type != 'delivery_ack' && type != 'read_ack')) {
      throw ArgumentError('Invalid receipt fields');
    }

    return utf8.encode(
      jsonEncode([
        'multihop-messenger',
        authenticatedVersion,
        id,
        messageId,
        type,
        senderId,
        receiverId,
        createdAt.toUtc().toIso8601String(),
      ]),
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'id': id,
      'message_id': messageId,
      'type': type,
      'sender_id': senderId,
      'receiver_id': receiverId,
      'created_at': createdAt.toIso8601String(),
      'hop_count': hopCount,
      if (authVersion != null) 'auth_version': authVersion,
      if (authMac != null) 'auth_mac': authMac,
    };
  }

  factory Receipt.fromJson(Map<String, dynamic> json) {
    return Receipt(
      messageId: json['message_id'] as String,
      type: json['type'] as String,
      senderId: json['sender_id'] as String,
      receiverId: json['receiver_id'] as String,
      createdAt: DateTime.parse(json['created_at'] as String),
      hopCount: json['hop_count'] as int,
      authVersion: json['auth_version'] as String?,
      authMac: json['auth_mac'] as String?,
    );
  }

  Map<String, dynamic> toMap() {
    return {...toJson(), 'status': status};
  }

  factory Receipt.fromMap(Map<String, dynamic> map) {
    return Receipt(
      messageId: map['message_id'] as String,
      type: map['type'] as String,
      senderId: map['sender_id'] as String,
      receiverId: map['receiver_id'] as String,
      createdAt: DateTime.parse(map['created_at'] as String),
      hopCount: map['hop_count'] as int,
      status: map['status'] as String,
      authVersion: map['auth_version'] as String?,
      authMac: map['auth_mac'] as String?,
    );
  }

  Receipt copyWith({
    int? hopCount,
    String? status,
    String? authVersion,
    String? authMac,
  }) {
    return Receipt(
      messageId: messageId,
      type: type,
      senderId: senderId,
      receiverId: receiverId,
      createdAt: createdAt,
      hopCount: hopCount ?? this.hopCount,
      status: status ?? this.status,
      authVersion: authVersion ?? this.authVersion,
      authMac: authMac ?? this.authMac,
    );
  }
}
