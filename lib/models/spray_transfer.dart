import 'dart:convert';

import 'message.dart';

/// Wire envelope for a reserved Binary Spray and Wait transfer.
/// Parsing validates structure, not the identity or honesty of the relay.
class SprayTransfer {
  static const String packetType = 'spray_transfer';
  static const int maxHopCount = 5;

  final String transferId;
  final String senderDeviceId;
  final String receiverDeviceId;
  final int copiesTransferred;
  final Message message;

  SprayTransfer({
    required this.transferId,
    required this.senderDeviceId,
    required this.receiverDeviceId,
    required this.copiesTransferred,
    required this.message,
  }) {
    if (transferId.isEmpty ||
        senderDeviceId.isEmpty ||
        receiverDeviceId.isEmpty ||
        senderDeviceId == receiverDeviceId ||
        message.id.isEmpty ||
        message.senderId.isEmpty ||
        message.receiverId.isEmpty ||
        message.senderId == message.receiverId ||
        receiverDeviceId == message.senderId ||
        receiverDeviceId == message.receiverId ||
        copiesTransferred < 1 ||
        copiesTransferred > Message.defaultCopyBudget ~/ 2 ||
        message.hopCount < 0 ||
        message.hopCount >= maxHopCount ||
        !message.isEndToEndEncrypted) {
      throw const FormatException('Invalid spray transfer');
    }
  }

  /// Build from the persisted reservation, not the current remaining budget.
  factory SprayTransfer.fromReservation({
    required Map<String, Object?> reservation,
    required String localDeviceId,
    required Message message,
  }) {
    if (reservation['message_id'] != message.id ||
        reservation['status'] != 'reserved') {
      throw const FormatException('Invalid spray reservation');
    }
    return SprayTransfer(
      transferId: reservation['transfer_id'] as String,
      senderDeviceId: localDeviceId,
      receiverDeviceId: reservation['peer_device_id'] as String,
      copiesTransferred: reservation['copies_transferred'] as int,
      message: message.copyWith(
        hopCount: message.hopCount + 1,
        copiesRemaining: reservation['copies_transferred'] as int,
      ),
    );
  }

  Map<String, dynamic> toJson() => {
    'type': packetType,
    'transferId': transferId,
    'senderDeviceId': senderDeviceId,
    'receiverDeviceId': receiverDeviceId,
    'copiesTransferred': copiesTransferred,
    'message': message.toJson(),
  };

  String toWireJson() => jsonEncode(toJson());

  factory SprayTransfer.fromWireJson(String raw) {
    final data = jsonDecode(raw);
    if (data is! Map<String, dynamic> ||
        data['type'] != packetType ||
        data['transferId'] is! String ||
        data['senderDeviceId'] is! String ||
        data['receiverDeviceId'] is! String ||
        data['copiesTransferred'] is! int ||
        data['message'] is! Map<String, dynamic>) {
      throw const FormatException('Invalid spray packet');
    }
    final copies = data['copiesTransferred'] as int;
    final message = Message.fromWireJson(jsonEncode(data['message']));
    return SprayTransfer(
      transferId: data['transferId'] as String,
      senderDeviceId: data['senderDeviceId'] as String,
      receiverDeviceId: data['receiverDeviceId'] as String,
      copiesTransferred: copies,
      message: message.copyWith(copiesRemaining: copies),
    );
  }

  /// Call before persisting. The HELLO identity is not cryptographic proof.
  bool isAddressedTo({
    required String localDeviceId,
    required String connectedPeerId,
    required DateTime now,
  }) =>
      receiverDeviceId == localDeviceId &&
      senderDeviceId == connectedPeerId &&
      message.expiresAt.isAfter(now.toUtc());
}
