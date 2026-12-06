import 'dart:convert';

import 'package:cryptography/cryptography.dart';

import '../database/database_helper.dart';
import '../models/receipt.dart';
import 'key_management_service.dart';

class ReceiptAuthenticationService {
  ReceiptAuthenticationService._();

  static final ReceiptAuthenticationService instance =
      ReceiptAuthenticationService._();

  final DatabaseHelper _database = DatabaseHelper.instance;
  final KeyManagementService _keyManagement = KeyManagementService.instance;
  final Hmac _hmac = Hmac.sha256();

  Future<Receipt> authenticate({
    required Receipt receipt,
    required String localDeviceId,
  }) async {
    if (receipt.senderId != localDeviceId) {
      throw ArgumentError('Receipt sender must be the local device');
    }

    final remotePublicKey = await _database.getVerifiedDevicePublicKey(
      receipt.receiverId,
    );
    if (remotePublicKey == null) {
      throw StateError('Receipt receiver key is missing or unverified');
    }

    final key = await _keyManagement.deriveReceiptAuthenticationKey(
      remotePublicKey: remotePublicKey,
      senderId: receipt.senderId,
      receiverId: receipt.receiverId,
    );
    final mac = await _hmac.calculateMac(
      receipt.authenticatedData(),
      secretKey: key,
    );

    return receipt.copyWith(
      authVersion: Receipt.authenticatedVersion,
      authMac: base64Encode(mac.bytes),
    );
  }

  Future<bool> verify({
    required Receipt receipt,
    required String localDeviceId,
  }) async {
    if (!receipt.isAuthenticated ||
        receipt.receiverId != localDeviceId ||
        (receipt.type != 'delivery_ack' && receipt.type != 'read_ack')) {
      return false;
    }

    try {
      final senderPublicKey = await _database.getVerifiedDevicePublicKey(
        receipt.senderId,
      );
      if (senderPublicKey == null) return false;

      final key = await _keyManagement.deriveReceiptAuthenticationKey(
        remotePublicKey: senderPublicKey,
        senderId: receipt.senderId,
        receiverId: receipt.receiverId,
      );
      final expected = await _hmac.calculateMac(
        receipt.authenticatedData(),
        secretKey: key,
      );
      final actualBytes = base64Decode(receipt.authMac!);

      return _constantTimeEquals(expected.bytes, actualBytes);
    } on FormatException {
      return false;
    } on ArgumentError {
      return false;
    }
  }

  Future<Map<String, dynamic>> createHopAck({
    required String messageId,
    required String senderId,
    required String receiverId,
  }) async {
    final authMac = await _createControlMac(
      purpose: 'hop-ack',
      packetType: 'ack',
      token: messageId,
      senderId: senderId,
      receiverId: receiverId,
    );
    return {
      'type': 'ack',
      'messageId': messageId,
      'deviceId': senderId,
      'receiverId': receiverId,
      'authVersion': 'hmac-sha256-hkdf-v1',
      'authMac': authMac,
    };
  }

  Future<bool> verifyHopAck({
    required Map<String, dynamic> packet,
    required String localDeviceId,
    required String peerId,
  }) async {
    final messageId = packet['messageId'];
    if (packet['type'] != 'ack' ||
        packet['deviceId'] != peerId ||
        packet['receiverId'] != localDeviceId ||
        messageId is! String ||
        messageId.isEmpty ||
        packet['authVersion'] != 'hmac-sha256-hkdf-v1' ||
        packet['authMac'] is! String) {
      return false;
    }

    return _verifyControlMac(
      purpose: 'hop-ack',
      packetType: 'ack',
      token: messageId,
      senderId: peerId,
      receiverId: localDeviceId,
      encodedMac: packet['authMac'] as String,
    );
  }

  Future<Map<String, dynamic>> createReceiptAck({
    required String receiptId,
    required String senderId,
    required String receiverId,
  }) async {
    final authMac = await _createControlMac(
      purpose: 'receipt-ack',
      packetType: 'receipt_ack',
      token: receiptId,
      senderId: senderId,
      receiverId: receiverId,
    );
    return {
      'type': 'receipt_ack',
      'receipt_id': receiptId,
      'sender_id': senderId,
      'receiver_id': receiverId,
      'auth_version': 'hmac-sha256-hkdf-v1',
      'auth_mac': authMac,
    };
  }

  Future<bool> verifyReceiptAck({
    required Map<String, dynamic> packet,
    required String localDeviceId,
    required String peerId,
  }) async {
    final receiptId = packet['receipt_id'];
    if (packet['type'] != 'receipt_ack' ||
        packet['sender_id'] != peerId ||
        packet['receiver_id'] != localDeviceId ||
        receiptId is! String ||
        receiptId.isEmpty ||
        packet['auth_version'] != 'hmac-sha256-hkdf-v1' ||
        packet['auth_mac'] is! String) {
      return false;
    }

    return _verifyControlMac(
      purpose: 'receipt-ack',
      packetType: 'receipt_ack',
      token: receiptId,
      senderId: peerId,
      receiverId: localDeviceId,
      encodedMac: packet['auth_mac'] as String,
    );
  }

  Future<String> _createControlMac({
    required String purpose,
    required String packetType,
    required String token,
    required String senderId,
    required String receiverId,
  }) async {
    if (senderId.isEmpty || receiverId.isEmpty || token.isEmpty) {
      throw ArgumentError('Invalid control packet');
    }
    final remotePublicKey = await _database.getVerifiedDevicePublicKey(
      receiverId,
    );
    if (remotePublicKey == null) {
      throw StateError('Control peer key is missing or unverified');
    }
    final key = await _keyManagement.deriveControlAuthenticationKey(
      remotePublicKey: remotePublicKey,
      purpose: purpose,
      senderId: senderId,
      receiverId: receiverId,
    );
    final data = utf8.encode(
      jsonEncode([
        'multihop-messenger',
        'hmac-sha256-hkdf-v1',
        packetType,
        token,
        senderId,
        receiverId,
      ]),
    );
    final mac = await _hmac.calculateMac(data, secretKey: key);
    return base64Encode(mac.bytes);
  }

  Future<bool> _verifyControlMac({
    required String purpose,
    required String packetType,
    required String token,
    required String senderId,
    required String receiverId,
    required String encodedMac,
  }) async {
    try {
      final senderPublicKey = await _database.getVerifiedDevicePublicKey(
        senderId,
      );
      if (senderPublicKey == null) return false;
      final key = await _keyManagement.deriveControlAuthenticationKey(
        remotePublicKey: senderPublicKey,
        purpose: purpose,
        senderId: senderId,
        receiverId: receiverId,
      );
      final data = utf8.encode(
        jsonEncode([
          'multihop-messenger',
          'hmac-sha256-hkdf-v1',
          packetType,
          token,
          senderId,
          receiverId,
        ]),
      );
      final expected = await _hmac.calculateMac(data, secretKey: key);
      return _constantTimeEquals(expected.bytes, base64Decode(encodedMac));
    } on FormatException {
      return false;
    } on ArgumentError {
      return false;
    }
  }

  bool _constantTimeEquals(List<int> first, List<int> second) {
    if (first.length != second.length) return false;

    var difference = 0;
    for (var index = 0; index < first.length; index++) {
      difference |= first[index] ^ second[index];
    }
    return difference == 0;
  }
}
