import '../models/message.dart';
import '../models/network_log.dart';

import '../database/database_helper.dart';
import 'encryption_service.dart';
import 'key_management_service.dart';
import 'network_logger.dart';

class EndToEndEncryptionService {
  EndToEndEncryptionService._();

  static final EndToEndEncryptionService instance =
      EndToEndEncryptionService._();

  static const String encryptionVersion =
      Message.authenticatedE2eeEncryptionVersion;

  final DatabaseHelper _database = DatabaseHelper.instance;

  final KeyManagementService _keyManagement = KeyManagementService.instance;

  final EncryptionService _encryption = EncryptionService.instance;

  Future<void> _logEvent({
    required String eventType,
    required String deviceId,
    required String messageId,
    required String peerId,
    required String details,
  }) async {
    await NetworkLogger.instance.log(
      eventType: eventType,
      deviceId: deviceId,
      messageId: messageId,
      peerId: peerId,
      details: details,
    );
  }

  Future<Map<String, String>> encryptForPeer({
    required String plaintext,
    required String localDeviceId,
    required String receiverId,
    required String messageId,
    required DateTime createdAt,
  }) async {
    await _logEvent(
      eventType: NetworkLogEventTypes.encryptionStarted,
      deviceId: localDeviceId,
      messageId: messageId,
      peerId: receiverId,
      details: 'E2EE encryption started',
    );

    try {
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

      final aad = Message.authenticatedData(
        id: messageId,
        senderId: localDeviceId,
        receiverId: receiverId,
        createdAt: createdAt,
      );

      final encrypted = await _encryption.encrypt(
        plaintext,
        messageKey,
        associatedData: aad,
      );

      final result = {...encrypted, 'version': encryptionVersion};
      await _logEvent(
        eventType: NetworkLogEventTypes.encryptionSuccess,
        deviceId: localDeviceId,
        messageId: messageId,
        peerId: receiverId,
        details: 'E2EE encryption completed successfully',
      );
      return result;
    } catch (error) {
      await _logEvent(
        eventType: NetworkLogEventTypes.encryptionFailed,
        deviceId: localDeviceId,
        messageId: messageId,
        peerId: receiverId,
        details: 'E2EE encryption failed (${error.runtimeType})',
      );
      rethrow;
    }
  }

  Future<String> decryptFromPeer({
    required Map<String, String> encrypted,
    required String senderId,
    required String localDeviceId,
    required String messageId,
    required DateTime createdAt,
  }) async {
    await _logEvent(
      eventType: NetworkLogEventTypes.decryptionStarted,
      deviceId: localDeviceId,
      messageId: messageId,
      peerId: senderId,
      details: 'E2EE decryption started',
    );

    try {
      if (senderId.isEmpty ||
          localDeviceId.isEmpty ||
          senderId == localDeviceId) {
        throw ArgumentError('Invalid message participants');
      }

      final version = encrypted['version'];
      if (version != encryptionVersion &&
          version != Message.e2eeEncryptionVersion) {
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

      final String plaintext;
      if (version == Message.e2eeEncryptionVersion) {
        // Compatibility path for messages created before metadata AAD was added.
        plaintext = await _encryption.decrypt(encrypted, messageKey);
      } else {
        final aad = Message.authenticatedData(
          id: messageId,
          senderId: senderId,
          receiverId: localDeviceId,
          createdAt: createdAt,
        );

        plaintext = await _encryption.decrypt(
          encrypted,
          messageKey,
          associatedData: aad,
        );
      }

      await _logEvent(
        eventType: NetworkLogEventTypes.decryptionSuccess,
        deviceId: localDeviceId,
        messageId: messageId,
        peerId: senderId,
        details: 'E2EE decryption completed successfully',
      );
      return plaintext;
    } catch (error) {
      await _logEvent(
        eventType: NetworkLogEventTypes.decryptionFailed,
        deviceId: localDeviceId,
        messageId: messageId,
        peerId: senderId,
        details: 'E2EE decryption failed (${error.runtimeType})',
      );
      rethrow;
    }
  }
}
