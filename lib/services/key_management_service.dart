import 'dart:convert';
import 'dart:math';

import 'package:cryptography/cryptography.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

class KeyManagementService {
  KeyManagementService._();

  static final KeyManagementService instance = KeyManagementService._();

  static const String _privateKeyStorageKey = 'x25519_private_key_v1';

  final FlutterSecureStorage _storage = const FlutterSecureStorage();

  final X25519 _algorithm = X25519();

  final Hkdf _hkdf = Hkdf(hmac: Hmac.sha256(), outputLength: 32);

  Future<SimpleKeyPair>? _keyPairFuture;

  Future<SimpleKeyPair> getOrCreateKeyPair() {
    return _keyPairFuture ??= _loadOrCreateKeyPair();
  }

  Future<SimpleKeyPair> _loadOrCreateKeyPair() async {
    final savedKey = await _storage.read(key: _privateKeyStorageKey);

    if (savedKey != null) {
      final seed = base64Decode(savedKey);

      if (seed.length != 32) {
        throw StateError('Invalid stored X25519 key');
      }

      return _algorithm.newKeyPairFromSeed(seed);
    }

    final random = Random.secure();

    final seed = List<int>.generate(32, (_) => random.nextInt(256));

    final keyPair = await _algorithm.newKeyPairFromSeed(seed);

    await _storage.write(key: _privateKeyStorageKey, value: base64Encode(seed));

    return keyPair;
  }

  Future<String> getPublicKey() async {
    final keyPair = await getOrCreateKeyPair();

    final publicKey = await keyPair.extractPublicKey();

    return base64Encode(publicKey.bytes);
  }

  Future<SecretKey> deriveSharedSecret(String remotePublicKey) async {
    final remoteKeyBytes = base64Decode(remotePublicKey);

    if (remoteKeyBytes.length != 32) {
      throw ArgumentError('Invalid X25519 public key length');
    }

    if (remoteKeyBytes.every((byte) => byte == 0)) {
      throw ArgumentError('Invalid X25519 public key');
    }

    final localKeyPair = await getOrCreateKeyPair();

    final remoteKey = SimplePublicKey(remoteKeyBytes, type: KeyPairType.x25519);

    final sharedSecret = await _algorithm.sharedSecretKey(
      keyPair: localKeyPair,
      remotePublicKey: remoteKey,
    );

    final secretBytes = await sharedSecret.extractBytes();

    if (secretBytes.length != 32 || secretBytes.every((byte) => byte == 0)) {
      throw StateError('Invalid X25519 shared secret');
    }

    return sharedSecret;
  }

  Future<SecretKey> deriveMessageKey({
    required String remotePublicKey,
    required String senderId,
    required String receiverId,
  }) async {
    if (senderId.isEmpty || receiverId.isEmpty || senderId == receiverId) {
      throw ArgumentError('Invalid message participants');
    }

    final sharedSecret = await deriveSharedSecret(remotePublicKey);

    final salt = utf8.encode('multihop-messenger-hkdf-v1');

    final info = utf8.encode(
      jsonEncode([
        'multihop-messenger',
        'aes-256-gcm',
        'chat',
        1,
        senderId,
        receiverId,
      ]),
    );

    return _hkdf.deriveKey(secretKey: sharedSecret, nonce: salt, info: info);
  }

  Future<SecretKey> deriveReceiptAuthenticationKey({
    required String remotePublicKey,
    required String senderId,
    required String receiverId,
  }) async {
    if (senderId.isEmpty || receiverId.isEmpty || senderId == receiverId) {
      throw ArgumentError('Invalid receipt participants');
    }

    final sharedSecret = await deriveSharedSecret(remotePublicKey);
    final info = utf8.encode(
      jsonEncode([
        'multihop-messenger',
        'receipt-authentication',
        'hmac-sha256-hkdf-v1',
        senderId,
        receiverId,
      ]),
    );

    return _hkdf.deriveKey(
      secretKey: sharedSecret,
      nonce: utf8.encode('multihop-messenger-receipt-hkdf-v1'),
      info: info,
    );
  }

  Future<SecretKey> deriveControlAuthenticationKey({
    required String remotePublicKey,
    required String purpose,
    required String senderId,
    required String receiverId,
  }) async {
    if (purpose.isEmpty ||
        senderId.isEmpty ||
        receiverId.isEmpty ||
        senderId == receiverId) {
      throw ArgumentError('Invalid control packet participants');
    }

    final sharedSecret = await deriveSharedSecret(remotePublicKey);
    final info = utf8.encode(
      jsonEncode([
        'multihop-messenger',
        'peer-control-authentication',
        'hmac-sha256-hkdf-v1',
        purpose,
        senderId,
        receiverId,
      ]),
    );

    return _hkdf.deriveKey(
      secretKey: sharedSecret,
      nonce: utf8.encode('multihop-messenger-control-hkdf-v1'),
      info: info,
    );
  }

  Future<String> getPublicKeyFingerprint({
    required String deviceId,
    required String publicKey,
  }) async {
    if (deviceId.isEmpty) {
      throw ArgumentError('Invalid device ID');
    }

    final keyBytes = base64Decode(publicKey);

    if (keyBytes.length != 32 || keyBytes.every((byte) => byte == 0)) {
      throw ArgumentError('Invalid X25519 public key');
    }

    final fingerprintData = utf8.encode(
      jsonEncode([
        'multihop-messenger',
        'x25519-fingerprint',
        1,
        deviceId,
        base64Encode(keyBytes),
      ]),
    );

    final hash = await Sha256().hash(fingerprintData);

    final hex = hash.bytes
        .map((byte) => byte.toRadixString(16).padLeft(2, '0'))
        .join()
        .toUpperCase();

    return List.generate(
      hex.length ~/ 4,
      (index) => hex.substring(index * 4, index * 4 + 4),
    ).join(' ');
  }

  Future<String> getLocalFingerprint(String localDeviceId) async {
    final publicKey = await getPublicKey();

    return getPublicKeyFingerprint(
      deviceId: localDeviceId,
      publicKey: publicKey,
    );
  }
}
