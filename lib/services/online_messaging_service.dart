import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import 'key_management_service.dart';

/// HTTPS mailbox transport. Message bodies remain encrypted end to end.
class OnlineMessagingService {
  static final instance = OnlineMessagingService._();
  OnlineMessagingService._();

  final _storage = const FlutterSecureStorage();
  Uri? _base;
  String? _device;
  String? _token;

  bool get isConnected => _base != null && _token != null;

  static Uri validateServer(String input) {
    final uri = Uri.parse(input.trim());
    final localDebug =
        kDebugMode &&
        uri.scheme == 'http' &&
        ['localhost', '127.0.0.1', '10.0.2.2'].contains(uri.host);
    if ((!localDebug && uri.scheme != 'https') ||
        uri.host.isEmpty ||
        uri.userInfo.isNotEmpty ||
        uri.hasQuery ||
        uri.hasFragment ||
        (uri.path.isNotEmpty && uri.path != '/')) {
      throw const FormatException('Use an HTTPS server address without a path');
    }
    return uri.replace(path: '');
  }

  Future<void> saveRegistrationKey(String address, String key) async {
    final base = validateServer(address);
    final storageKey =
        'mailbox_registration_${base64Url.encode(utf8.encode(base.toString()))}';
    await _storage.write(key: storageKey, value: key);
  }

  Future<void> connect(String address, String deviceId) async {
    final base = validateServer(address);
    final storageKey =
        'mailbox_token_${base64Url.encode(utf8.encode(base.toString()))}';
    var token = await _storage.read(key: storageKey);
    if (token == null) {
      final random = Random.secure();
      token = base64Url.encode(
        List<int>.generate(32, (_) => random.nextInt(256)),
      );
      await _storage.write(key: storageKey, value: token);
    }
    final publicKey = await KeyManagementService.instance.getPublicKey();
    final registrationKey = await _storage.read(
      key:
          'mailbox_registration_${base64Url.encode(utf8.encode(base.toString()))}',
    );
    await _request(base, deviceId, token, 'POST', '/v1/register', {
      'publicKey': publicKey,
    }, registrationKey: registrationKey);
    _base = base;
    _device = deviceId;
    _token = token;
  }

  void disconnect() {
    _base = null;
    _device = null;
    _token = null;
  }

  Future<Map<String, dynamic>> _call(
    String method,
    String path, [
    Object? body,
  ]) {
    if (!isConnected) throw StateError('Online server is disconnected');
    return _request(_base!, _device!, _token!, method, path, body);
  }

  Future<Map<String, dynamic>> _request(
    Uri base,
    String device,
    String token,
    String method,
    String path,
    Object? body, {
    String? registrationKey,
  }) async {
    final client = HttpClient()..connectionTimeout = const Duration(seconds: 8);
    try {
      final request = await client
          .openUrl(method, base.replace(path: path))
          .timeout(const Duration(seconds: 10));
      request.followRedirects = false;
      request.headers.set('X-Device-Id', device);
      request.headers.set(HttpHeaders.authorizationHeader, 'Bearer $token');
      if (registrationKey != null && path == '/v1/register') {
        request.headers.set('X-Registration-Key', registrationKey);
      }
      if (body != null) {
        request.headers.contentType = ContentType.json;
        request.write(jsonEncode(body));
      }
      final response = await request.close().timeout(
        const Duration(seconds: 10),
      );
      final bytes = await response
          .fold<List<int>>([], (buffer, chunk) {
            if (buffer.length + chunk.length > 8 * 1024 * 1024) {
              throw const FormatException('Server response too large');
            }
            return buffer..addAll(chunk);
          })
          .timeout(const Duration(seconds: 10));
      if (response.statusCode != 200) {
        throw HttpException('Mailbox returned HTTP ${response.statusCode}');
      }
      return jsonDecode(utf8.decode(bytes)) as Map<String, dynamic>;
    } finally {
      client.close(force: true);
    }
  }

  Future<String> publicKeyFor(String id) async =>
      (await _call('GET', '/v1/keys/${Uri.encodeComponent(id)}'))['publicKey']
          as String;

  Future<void> send(String kind, Map<String, dynamic> packet) async {
    await _call('POST', '/v1/messages', {'kind': kind, 'packet': packet});
  }

  Future<List<dynamic>> inbox() async =>
      (await _call('GET', '/v1/inbox'))['items'] as List<dynamic>;

  Future<void> acknowledge(String id) async {
    await _call('DELETE', '/v1/inbox/${Uri.encodeComponent(id)}');
  }
}
