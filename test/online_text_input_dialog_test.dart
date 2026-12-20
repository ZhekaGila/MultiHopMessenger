import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:multihop_messenger/widgets/online_text_input_dialog.dart';

void main() {
  testWidgets('input survives the dialog exit transition', (tester) async {
    String? result;
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => Scaffold(
            body: TextButton(
              onPressed: () async {
                result = await showDialog<String>(
                  context: context,
                  builder: (_) => const OnlineTextInputDialog(
                    title: 'Online mailbox',
                    decoration: InputDecoration(labelText: 'Address'),
                    actionLabel: 'Connect',
                    allowDisable: true,
                  ),
                );
              },
              child: const Text('Settings'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Settings'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'https://example.org');
    await tester.tap(find.text('Connect'));
    await tester.pump();
    await tester.pumpAndSettle();
    expect(result, 'https://example.org');
    expect(tester.takeException(), isNull);
  });
}
