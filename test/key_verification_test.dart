import 'package:flutter_test/flutter_test.dart';
import 'package:multihop_messenger/services/key_verification_service.dart';

void main() {
  final service = KeyVerificationService.instance;

  final fingerprint = List.filled(16, 'A1B2').join(' ');

  test('Identical fingerprints match', () {
    expect(service.fingerprintsMatch(fingerprint, fingerprint), isTrue);
  });

  test('Fingerprint comparison ignores letter case', () {
    expect(
      service.fingerprintsMatch(fingerprint, fingerprint.toLowerCase()),
      isTrue,
    );
  });

  test('Fingerprint comparison ignores whitespace', () {
    expect(
      service.fingerprintsMatch(fingerprint, fingerprint.replaceAll(' ', '')),
      isTrue,
    );
  });

  test('Different fingerprints do not match', () {
    final different = List.filled(16, 'C3D4').join(' ');

    expect(service.fingerprintsMatch(fingerprint, different), isFalse);
  });

  test('Empty fingerprints are rejected', () {
    expect(service.fingerprintsMatch('', ''), isFalse);
  });

  test('Short fingerprints are rejected', () {
    expect(service.fingerprintsMatch('A1B2', 'A1B2'), isFalse);
  });

  test('Non-hexadecimal fingerprints are rejected', () {
    final invalid = List.filled(64, 'Z').join();

    expect(service.fingerprintsMatch(invalid, invalid), isFalse);
  });

  test('Single character substitution is detected', () {
    final modified = 'F${fingerprint.substring(1)}';

    expect(service.fingerprintsMatch(fingerprint, modified), isFalse);
  });
}
