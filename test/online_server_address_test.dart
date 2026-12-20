import 'package:flutter_test/flutter_test.dart';
import 'package:multihop_messenger/services/online_messaging_service.dart';

void main() {
  test('mailbox address requires HTTPS and no credentials or path', () {
    expect(
      OnlineMessagingService.validateServer('https://example.org/').toString(),
      'https://example.org',
    );
    for (final address in [
      'http://example.org',
      'https://user@example.org',
      'https://example.org/api',
      'https://example.org?token=secret',
    ]) {
      expect(
        () => OnlineMessagingService.validateServer(address),
        throwsFormatException,
      );
    }
  });
}
