import 'package:cryptography/cryptography.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:multihop_messenger/models/receipt.dart';

void main() {
  final hmac = Hmac.sha256();
  final key = SecretKey(List<int>.filled(32, 19));
  final createdAt = DateTime.utc(2026, 12, 6, 11, 0);

  Receipt makeReceipt({
    String messageId = 'message-1',
    String type = 'delivery_ack',
    String senderId = 'device-B',
    String receiverId = 'device-A',
    DateTime? timestamp,
    int hopCount = 1,
  }) {
    return Receipt(
      messageId: messageId,
      type: type,
      senderId: senderId,
      receiverId: receiverId,
      createdAt: timestamp ?? createdAt,
      hopCount: hopCount,
    );
  }

  test(
    'receipt HMAC metadata stays unchanged when a relay changes hopCount',
    () async {
      final original = makeReceipt();
      final originalMac = await hmac.calculateMac(
        original.authenticatedData(),
        secretKey: key,
      );
      final forwarded = makeReceipt(hopCount: 3);
      final forwardedMac = await hmac.calculateMac(
        forwarded.authenticatedData(),
        secretKey: key,
      );

      expect(forwardedMac.bytes, originalMac.bytes);
    },
  );

  test(
    'changing each authenticated receipt field changes its MAC input',
    () async {
      final original = makeReceipt();
      final originalMac = await hmac.calculateMac(
        original.authenticatedData(),
        secretKey: key,
      );
      final modifiedReceipts = [
        makeReceipt(messageId: 'message-2'),
        makeReceipt(type: 'read_ack'),
        makeReceipt(senderId: 'device-C'),
        makeReceipt(receiverId: 'device-C'),
        makeReceipt(timestamp: createdAt.add(const Duration(seconds: 1))),
      ];

      for (final modified in modifiedReceipts) {
        final modifiedMac = await hmac.calculateMac(
          modified.authenticatedData(),
          secretKey: key,
        );
        expect(modifiedMac.bytes, isNot(originalMac.bytes));
      }
    },
  );

  test('legacy unsigned receipts are not treated as authenticated', () {
    expect(makeReceipt().isAuthenticated, isFalse);
  });
}
