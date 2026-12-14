import 'package:flutter/material.dart';

class MessageStatusIndicator extends StatelessWidget {
  const MessageStatusIndicator({
    super.key,
    required this.status,
    required this.baseColor,
    this.size = 14,
  });

  final String status;
  final Color baseColor;
  final double size;

  @override
  Widget build(BuildContext context) {
    final presentation = switch (status) {
      'pending' => (
        icon: Icons.schedule_outlined,
        label: 'Waiting to send',
        color: baseColor,
      ),
      'sent' => (icon: Icons.check, label: 'Sent', color: baseColor),
      'forwarded' => (
        icon: Icons.alt_route,
        label: 'Forwarded to next device',
        color: baseColor,
      ),
      'delivered' => (
        icon: Icons.done_all,
        label: 'Delivered',
        color: baseColor,
      ),
      'read' => (
        icon: Icons.done_all,
        label: 'Read by recipient',
        color: const Color(0xFFB9F6CA),
      ),
      'failed' => (
        icon: Icons.error_outline,
        label: 'Failed to send',
        color: Colors.redAccent,
      ),
      'expired' => (
        icon: Icons.timer_off_outlined,
        label: 'Message expired',
        color: Colors.orangeAccent,
      ),
      _ => (
        icon: Icons.help_outline,
        label: 'Unknown status: $status',
        color: baseColor,
      ),
    };

    return Tooltip(
      message: presentation.label,
      child: Semantics(
        label: presentation.label,
        child: Icon(presentation.icon, size: size, color: presentation.color),
      ),
    );
  }
}
