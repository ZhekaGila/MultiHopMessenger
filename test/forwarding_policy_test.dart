import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:multihop_messenger/models/forwarding_policy.dart';
import 'package:multihop_messenger/models/message.dart';

void main() {
  test('epidemic permits forwarding to each encountered peer', () {
    expect(ForwardingPolicy.epidemic.grant(tokens: 1, destination: false), 1);
  });

  test('binary spray splits tokens and waits with one copy', () {
    const policy = ForwardingPolicy.binarySprayAndWait;
    expect(policy.grant(tokens: 8, destination: false), 4);
    expect(policy.grant(tokens: 4, destination: false), 2);
    expect(policy.grant(tokens: 3, destination: false), 1);
    expect(policy.grant(tokens: 1, destination: false), 0);
    expect(policy.grant(tokens: 1, destination: true), 1);
  });

  test('direct policy never sprays', () {
    expect(ForwardingPolicy.direct.grant(tokens: 1, destination: false), 0);
    expect(ForwardingPolicy.direct.grant(tokens: 1, destination: true), 1);
  });

  test('policy and granted tokens survive wire serialization', () {
    final message = Message(
      id: 'm',
      senderId: 'a',
      receiverId: 'c',
      text: '',
      encryptedPayload: '{"ciphertext":"x","nonce":"n","mac":"m"}',
      createdAt: DateTime.utc(2026, 12, 20),
      status: 'pending',
      hopCount: 0,
      forwardingPolicy: ForwardingPolicy.binarySprayAndWait,
      copyTokens: 4,
    );
    final restored = Message.fromWireJson(message.toWireJson());
    expect(restored.forwardingPolicy, ForwardingPolicy.binarySprayAndWait);
    expect(restored.copyTokens, 4);
    expect(Message.fromMap(message.toMap()).copyTokens, 4);
    final invalid = jsonDecode(message.toWireJson()) as Map<String, dynamic>;
    invalid['copyTokens'] = 100;
    expect(
      () => Message.fromWireJson(jsonEncode(invalid)),
      throwsFormatException,
    );
    invalid['copyTokens'] = 1;
    invalid['forwardingPolicy'] = 'unknown';
    expect(
      () => Message.fromWireJson(jsonEncode(invalid)),
      throwsFormatException,
    );
  });
}
