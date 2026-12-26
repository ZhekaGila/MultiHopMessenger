import 'package:flutter/material.dart';

/// The registration key is optional for local servers and required for the VPS setup.
class OnlineMailboxSettingsDialog extends StatefulWidget {
  const OnlineMailboxSettingsDialog({super.key, required this.initialAddress});

  final String initialAddress;

  @override
  State<OnlineMailboxSettingsDialog> createState() =>
      _OnlineMailboxSettingsDialogState();
}

class _OnlineMailboxSettingsDialogState
    extends State<OnlineMailboxSettingsDialog> {
  late final address = TextEditingController(text: widget.initialAddress);
  final registrationKey = TextEditingController();

  @override
  void dispose() {
    address.dispose();
    registrationKey.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Online mailbox'),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: address,
              keyboardType: TextInputType.url,
              decoration: const InputDecoration(
                labelText: 'HTTPS server address',
                hintText: 'https://messenger.example.org',
              ),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: registrationKey,
              obscureText: true,
              autocorrect: false,
              enableSuggestions: false,
              decoration: const InputDecoration(
                labelText: 'Registration key',
                helperText: 'Leave blank to keep the saved key',
              ),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context, (address: '', key: '')),
          child: const Text('Disable'),
        ),
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: () => Navigator.pop(context, (
            address: address.text.trim(),
            key: registrationKey.text.trim(),
          )),
          child: const Text('Connect'),
        ),
      ],
    );
  }
}
