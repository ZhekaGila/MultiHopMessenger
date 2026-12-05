import '../models/message.dart';

import '../database/database_helper.dart';
import 'encryption_service.dart';
import 'key_management_service.dart';

class EndToEndEncryptionService {
  EndToEndEncryptionService._();

  static final EndToEndEncryptionService instance =
      EndToEndEncryptionService._();

  static const String encryptionVersion = Message.e2eeEncryptionVersion;

  final DatabaseHelper _database = DatabaseHelper.instance;

  final KeyManagementService _keyManagement = KeyManagementService.instance;

  final EncryptionService _encryption = EncryptionService.instance;

  Future<Map<String, String>> encryptForPeer({
    required String plaintext,
    required String localDeviceId,
    required String receiverId,
  }) async {
    if (localDeviceId.isEmpty ||
        receiverId.isEmpty ||
        localDeviceId == receiverId) {
      throw ArgumentError('Invalid message participants');
    }

    final receiverPublicKey = await _database.getVerifiedDevicePublicKey(
      receiverId,
    );

    if (receiverPublicKey == null) {
      throw StateError('Receiver public key is missing or unverified');
    }

    final messageKey = await _keyManagement.deriveMessageKey(
      remotePublicKey: receiverPublicKey,
      senderId: localDeviceId,
      receiverId: receiverId,
    );

    final encrypted = await _encryption.encrypt(plaintext, messageKey);

    return {...encrypted, 'version': encryptionVersion};
  }

  Future<String> decryptFromPeer({
    required Map<String, String> encrypted,
    required String senderId,
    required String localDeviceId,
  }) async {
    if (senderId.isEmpty ||
        localDeviceId.isEmpty ||
        senderId == localDeviceId) {
      throw ArgumentError('Invalid message participants');
    }

    if (encrypted['version'] != encryptionVersion) {
      throw StateError('Unsupported encryption version');
    }

    final senderPublicKey = await _database.getVerifiedDevicePublicKey(
      senderId,
    );

    if (senderPublicKey == null) {
      throw StateError('Sender public key is missing or unverified');
    }

    final messageKey = await _keyManagement.deriveMessageKey(
      remotePublicKey: senderPublicKey,
      senderId: senderId,
      receiverId: localDeviceId,
    );

    return _encryption.decrypt(encrypted, messageKey);
  }
}
