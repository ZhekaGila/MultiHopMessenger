class Receipt {
  final String id;
  final String messageId;
  final String type;
  final String senderId;
  final String receiverId;
  final DateTime createdAt;
  final int hopCount;
  final String status;

  Receipt({
    required this.messageId,
    required this.type,
    required this.senderId,
    required this.receiverId,
    required this.createdAt,
    this.hopCount = 0,
    this.status = 'pending',
  }) : id = '$type:$messageId';

  Map<String, dynamic> toJson() {
    return {
      'id': id,
      'message_id': messageId,
      'type': type,
      'sender_id': senderId,
      'receiver_id': receiverId,
      'created_at': createdAt.toIso8601String(),
      'hop_count': hopCount,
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
    );
  }
}
