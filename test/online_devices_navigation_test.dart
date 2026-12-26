import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:multihop_messenger/main.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  testWidgets('open online settings from Devices and close it', (tester) async {
    SharedPreferences.setMockInitialValues({});
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    const bluetooth = MethodChannel('multihop/bluetooth');
    const events = MethodChannel('multihop/bluetooth_events');
    messenger.setMockMethodCallHandler(bluetooth, (call) async => <dynamic>[]);
    messenger.setMockMethodCallHandler(events, (call) async => null);
    addTearDown(() {
      messenger.setMockMethodCallHandler(bluetooth, null);
      messenger.setMockMethodCallHandler(events, null);
    });
    await tester.pumpWidget(const MultiHopApp());
    await tester.pumpAndSettle();
    await tester.tap(find.text('Devices'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Settings'));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byType(TextField).first,
      'http://invalid.example',
    );
    await tester.tap(find.text('Connect'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Connection failed'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump();
  });
}
