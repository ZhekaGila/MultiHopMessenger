import 'package:flutter_test/flutter_test.dart';
import 'package:multihop_messenger/models/message.dart';

void main() {
  test('message status advances from queued to read', () {
    final ranks = Message.statusRanks;
    expect(ranks['pending']! < ranks['sent']!, isTrue);
    expect(ranks['sent']! < ranks['forwarded']!, isTrue);
    expect(ranks['forwarded']! < ranks['delivered']!, isTrue);
    expect(ranks['delivered']! < ranks['read']!, isTrue);
    expect(ranks.containsKey('failed'), isFalse);
    expect(ranks.containsKey('expired'), isFalse);
  });
}
