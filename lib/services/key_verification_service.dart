import '../database/database_helper.dart';
import 'key_management_service.dart';

class KeyVerificationService {
  KeyVerificationService._();

  static final KeyVerificationService instance = KeyVerificationService._();

  final DatabaseHelper _database = DatabaseHelper.instance;

  final KeyManagementService _keyManagement = KeyManagementService.instance;

  String normalizeFingerprint(String fingerprint) {
    return fingerprint.replaceAll(RegExp(r'\s+'), '').toUpperCase();
  }

  bool fingerprintsMatch(String first, String second) {
    final normalizedFirst = normalizeFingerprint(first);
    final normalizedSecond = normalizeFingerprint(second);

    final validFormat = RegExp(r'^[0-9A-F]{64}$');

    if (!validFormat.hasMatch(normalizedFirst) ||
        !validFormat.hasMatch(normalizedSecond)) {
      return false;
    }

    return normalizedFirst == normalizedSecond;
  }

  Future<String?> getPeerFingerprint(String deviceId) async {
    final publicKey = await _database.getDevicePublicKey(deviceId);

    if (publicKey == null) {
      return null;
    }

    return _keyManagement.getPublicKeyFingerprint(
      deviceId: deviceId,
      publicKey: publicKey,
    );
  }

  Future<bool> verifyPeer({
    required String deviceId,
    required String trustedFingerprint,
  }) async {
    if (deviceId.isEmpty) {
      return false;
    }

    final publicKey = await _database.getDevicePublicKey(deviceId);

    if (publicKey == null) {
      return false;
    }

    final actualFingerprint = await _keyManagement.getPublicKeyFingerprint(
      deviceId: deviceId,
      publicKey: publicKey,
    );

    if (!fingerprintsMatch(actualFingerprint, trustedFingerprint)) {
      return false;
    }

    return _database.markDevicePublicKeyAsVerified(
      deviceId: deviceId,
      expectedPublicKey: publicKey,
    );
  }

  Future<bool> isPeerVerified(String deviceId) async {
    final publicKey = await _database.getVerifiedDevicePublicKey(deviceId);

    return publicKey != null;
  }

  Future<void> revokeVerification(String deviceId) async {
    await _database.revokeDevicePublicKeyVerification(deviceId);
  }
}
