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
}
