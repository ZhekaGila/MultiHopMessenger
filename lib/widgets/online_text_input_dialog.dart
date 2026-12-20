import 'package:flutter/material.dart';

/// Owns its controller until the dialog has finished its exit transition.
class OnlineTextInputDialog extends StatefulWidget {
  const OnlineTextInputDialog({
    super.key,
    required this.title,
    required this.decoration,
    required this.actionLabel,
    this.initialText = '',
    this.allowDisable = false,
  });

  final String title;
  final InputDecoration decoration;
  final String actionLabel;
  final String initialText;
  final bool allowDisable;

  @override
  State<OnlineTextInputDialog> createState() => _OnlineTextInputDialogState();
}

class _OnlineTextInputDialogState extends State<OnlineTextInputDialog> {
  late final TextEditingController controller;

  @override
  void initState() {
    super.initState();
    controller = TextEditingController(text: widget.initialText);
  }

  @override
  void dispose() {
    controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text(widget.title),
      content: TextField(controller: controller, decoration: widget.decoration),
      actions: [
        if (widget.allowDisable)
          TextButton(
            onPressed: () => Navigator.pop(context, ''),
            child: const Text('Disable'),
          ),
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: () => Navigator.pop(context, controller.text.trim()),
          child: Text(widget.actionLabel),
        ),
      ],
    );
  }
}
