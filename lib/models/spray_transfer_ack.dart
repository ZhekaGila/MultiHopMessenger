import 'dart:convert';

import 'message.dart';
import 'spray_transfer.dart';

/// Advisory custody acknowledgement, not an end-to-end delivery receipt.
/// Only use after the receiver has committed its SQLite transaction.
class SprayTransferAck {
  static const String packetType = 'spray_transfer_ack';

  final String transferId;
  final String messageId;
  final String senderDeviceId;
  final String receiverDeviceId;
  final int copiesTransferred;

  SprayTransferAck({
    required this.transferId,
    required this.messageId,
    required this.senderDeviceId,
    required this.receiverDeviceId,
    required this.copiesTransferred,
  }) {
    if (transferId.isEmpty ||
        messageId.isEmpty ||
        senderDeviceId.isEmpty ||
        receiverDeviceId.isEmpty ||
        senderDeviceId == receiverDeviceId ||
        copiesTransferred < 1 ||
        copiesTransferred > Message.defaultCopyBudget ~/ 2) {
      throw const FormatException('Invalid spray acknowledgement');
    }
  }

  factory SprayTransferAck.forAcceptedTransfer(SprayTransfer transfer) {
    return SprayTransferAck(
      transferId: transfer.transferId,
      messageId: transfer.message.id,
      senderDeviceId: transfer.receiverDeviceId,
      receiverDeviceId: transfer.senderDeviceId,
      copiesTransferred: transfer.copiesTransferred,
    );
  }

  Map<String, dynamic> toJson() => {
    'type': packetType,
    'transferId': transferId,
    'messageId': messageId,
    'senderDeviceId': senderDeviceId,
    'receiverDeviceId': receiverDeviceId,
    'copiesTransferred': copiesTransferred,
  };

  String toWireJson() => jsonEncode(toJson());

  factory SprayTransferAck.fromWireJson(String raw) {
    final data = jsonDecode(raw);
    if (data is! Map<String, dynamic> ||
        data['type'] != packetType ||
        data['transferId'] is! String ||
        data['messageId'] is! String ||
        data['senderDeviceId'] is! String ||
        data['receiverDeviceId'] is! String ||
        data['copiesTransferred'] is! int) {
      throw const FormatException('Invalid spray acknowledgement packet');
    }
    return SprayTransferAck(
      transferId: data['transferId'] as String,
      messageId: data['messageId'] as String,
      senderDeviceId: data['senderDeviceId'] as String,
      receiverDeviceId: data['receiverDeviceId'] as String,
      copiesTransferred: data['copiesTransferred'] as int,
    );
  }

  /// Correlation only: HELLO identity is not cryptographic authentication.
  bool matchesReservation({
    required Map<String, Object?> reservation,
    required String localDeviceId,
    required String connectedPeerId,
  }) {
    return receiverDeviceId == localDeviceId &&
        senderDeviceId == connectedPeerId &&
        reservation['message_id'] == messageId &&
        reservation['peer_device_id'] == senderDeviceId &&
        reservation['transfer_id'] == transferId &&
        reservation['copies_transferred'] == copiesTransferred &&
        (reservation['status'] == 'reserved' ||
            reservation['status'] == 'confirmed');
  }
}
