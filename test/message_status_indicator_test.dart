import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:multihop_messenger/widgets/message_status_indicator.dart';

void main() {
  const testColor = Colors.blue;

  final cases = <({String status, String label, IconData icon})>[
    (
      status: 'pending',
      label: 'Waiting to send',
      icon: Icons.schedule_outlined,
    ),
    (status: 'sent', label: 'Sent', icon: Icons.check),
    (
      status: 'forwarded',
      label: 'Forwarded to next device',
      icon: Icons.alt_route,
    ),
    (status: 'delivered', label: 'Delivered', icon: Icons.done_all),
    (status: 'read', label: 'Read by recipient', icon: Icons.done_all),
    (status: 'failed', label: 'Failed to send', icon: Icons.error_outline),
    (
      status: 'expired',
      label: 'Message expired',
      icon: Icons.timer_off_outlined,
    ),
  ];

  for (final item in cases) {
    testWidgets('displays correct indicator for ${item.status}', (
      tester,
    ) async {
      await tester.pumpWidget(
        const MaterialApp(home: Scaffold(body: SizedBox.shrink())),
      );

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: MessageStatusIndicator(
              status: item.status,
              baseColor: testColor,
            ),
          ),
        ),
      );

      expect(find.byTooltip(item.label), findsOneWidget);
      expect(find.byIcon(item.icon), findsOneWidget);
    });
  }

  testWidgets('read status has a distinct color', (tester) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: MessageStatusIndicator(status: 'read', baseColor: testColor),
        ),
      ),
    );

    final icon = tester.widget<Icon>(find.byIcon(Icons.done_all));

    expect(icon.color, const Color(0xFFB9F6CA));
  });

  testWidgets('unknown status displays fallback indicator', (tester) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: MessageStatusIndicator(status: 'unknown', baseColor: testColor),
        ),
      ),
    );

    expect(find.byTooltip('Unknown status: unknown'), findsOneWidget);
    expect(find.byIcon(Icons.help_outline), findsOneWidget);
  });
}
