import 'dart:io';

import 'package:csv/csv.dart';
import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';

import 'package:flutter/material.dart';

import '../database/database_helper.dart';
import '../models/network_log.dart';
import '../theme/mesh_theme.dart';

class NetworkLogsScreen extends StatefulWidget {
  const NetworkLogsScreen({super.key});

  @override
  State<NetworkLogsScreen> createState() => _NetworkLogsScreenState();
}

class _NetworkLogsScreenState extends State<NetworkLogsScreen> {
  List<NetworkLog> logs = [];
  String selectedFilter = 'ALL';
  bool isLoading = false;
  int totalCount = 0;

  final filters = [
    'ALL',
    'CONNECT',
    'DISCONNECT',
    'SEND',
    'SEND_FAILED',
    'RECEIVE',
    'FORWARD',
    'ACK',
    NetworkLogEventTypes.encryptionStarted,
    NetworkLogEventTypes.encryptionSuccess,
    NetworkLogEventTypes.encryptionFailed,
    NetworkLogEventTypes.decryptionStarted,
    NetworkLogEventTypes.decryptionSuccess,
    NetworkLogEventTypes.decryptionFailed,
    NetworkLogEventTypes.queueEnqueued,
    NetworkLogEventTypes.queueWaiting,
    NetworkLogEventTypes.queueRetry,
    NetworkLogEventTypes.queueSent,
    NetworkLogEventTypes.ackRejected,
    NetworkLogEventTypes.ackVerified,
    NetworkLogEventTypes.routingSent,
    NetworkLogEventTypes.routingFailed,
    NetworkLogEventTypes.storageCleanup,
    NetworkLogEventTypes.queueExpired,
  ];

  @override
  void initState() {
    super.initState();
    loadLogs();
  }

  Future<void> loadLogs() async {
    setState(() => isLoading = true);

    try {
      final results = await DatabaseHelper.instance.getNetworkLogs(
        eventType: selectedFilter == 'ALL' ? null : selectedFilter,
      );

      final count = await DatabaseHelper.instance.getNetworkLogCount();

      if (!mounted) return;

      setState(() {
        logs = results;
        totalCount = count;
      });
    } catch (error) {
      if (!mounted) return;

      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text('Failed to load logs: $error')));
    } finally {
      if (mounted) {
        setState(() => isLoading = false);
      }
    }
  }

  Future<void> exportLogs() async {
    try {
      final allLogs = await DatabaseHelper.instance.getAllNetworkLogs();

      if (allLogs.isEmpty) {
        if (!mounted) return;

        ScaffoldMessenger.of(context)
            .showSnackBar(const SnackBar(content: Text('No logs to export')));
        return;
      }

      final rows = <List<dynamic>>[
        [
          'id',
          'timestamp',
          'event_type',
          'message_id',
          'device_id',
          'peer_id',
          'hop_count',
          'details',
        ],
        ...allLogs.map(
          (log) => [
            log.id,
            log.timestamp.toUtc().toIso8601String(),
            log.eventType,
            log.messageId,
            log.deviceId,
            log.peerId,
            log.hopCount,
            log.details,
          ],
        ),
      ];

      final csvContent = Csv().encode(rows);

      final directory = await getTemporaryDirectory();
      final timestamp = DateTime.now().millisecondsSinceEpoch;
      final file = File('${directory.path}/network_logs_$timestamp.csv');

      await file.writeAsString(csvContent, flush: true);

      if (!mounted) return;

      await SharePlus.instance.share(
        ShareParams(
          files: [XFile(file.path, mimeType: 'text/csv')],
          text: 'MultiHop Messenger Network Logs',
          title: 'Export Network Logs',
        ),
      );
    } on MissingPluginException catch (error) {
      debugPrint('CSV export plugin unavailable: $error');

      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Sharing unavailable. Restart the application.'),
        ),
      );
    } catch (error) {
      debugPrint('CSV export failed: $error');

      if (!mounted) return;

      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text('Export failed: $error')));
    }
  }

  Future<void> clearLogs() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Clear network logs?'),
        content: const Text(
          'All network logs will be permanently deleted. '
          'Chat messages will not be affected.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Clear'),
          ),
        ],
      ),
    );

    if (confirmed != true || !mounted) return;

    try {
      await DatabaseHelper.instance.clearNetworkLogs();
      if (!mounted) return;
      await loadLogs();
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text('Failed to clear logs: $error')));
    }
  }

  IconData eventIcon(String type) {
    switch (type) {
      case 'CONNECT':
        return Icons.bluetooth_connected;
      case 'DISCONNECT':
        return Icons.bluetooth_disabled;
      case 'SEND':
        return Icons.arrow_upward;
      case 'SEND_FAILED':
        return Icons.error_outline;
      case 'RECEIVE':
        return Icons.arrow_downward;
      case 'FORWARD':
        return Icons.alt_route;
      case 'ACK':
        return Icons.check_circle_outline;
      case NetworkLogEventTypes.encryptionStarted:
        return Icons.lock_outline;
      case NetworkLogEventTypes.encryptionSuccess:
        return Icons.lock;
      case NetworkLogEventTypes.encryptionFailed:
        return Icons.error_outline;
      case NetworkLogEventTypes.decryptionStarted:
        return Icons.lock_open_outlined;
      case NetworkLogEventTypes.decryptionSuccess:
        return Icons.lock_open;
      case NetworkLogEventTypes.decryptionFailed:
        return Icons.gpp_bad;
      case NetworkLogEventTypes.queueEnqueued:
        return Icons.playlist_add;
      case NetworkLogEventTypes.queueWaiting:
        return Icons.hourglass_empty;
      case NetworkLogEventTypes.queueRetry:
        return Icons.replay;
      case NetworkLogEventTypes.queueExpired:
        return Icons.timer_off_outlined;
      default:
        return Icons.info_outline;
    }
  }

  Color eventColor(String type) {
    switch (type) {
      case 'CONNECT':
      case 'ACK':
        return meshBlue;
      case 'SEND':
        return meshBlue;
      case 'RECEIVE':
        return const Color(0xFF3478A8);
      case 'FORWARD':
        return const Color(0xFF8A5D00);
      case 'SEND_FAILED':
      case 'DISCONNECT':
        return const Color(0xFFB3261E);
      case NetworkLogEventTypes.encryptionSuccess:
      case NetworkLogEventTypes.decryptionSuccess:
        return const Color(0xFF2E7D32);
      case NetworkLogEventTypes.encryptionFailed:
      case NetworkLogEventTypes.decryptionFailed:
        return const Color(0xFFB3261E);
      case NetworkLogEventTypes.encryptionStarted:
      case NetworkLogEventTypes.decryptionStarted:
      case NetworkLogEventTypes.queueEnqueued:
        return meshBlue;
      case NetworkLogEventTypes.queueWaiting:
      case NetworkLogEventTypes.queueRetry:
        return const Color(0xFF8A5D00);
      case NetworkLogEventTypes.queueExpired:
        return meshTextMuted;
      default:
        return meshTextMuted;
    }
  }

  void showLogDetails(NetworkLog log) {
    showDialog<void>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(log.eventType),
        content: SingleChildScrollView(
          child: SelectableText(
            'Time: ${log.timestamp.toLocal()}\n'
            'Device: ${log.deviceId}\n'
            'Peer: ${log.peerId ?? "-"}\n'
            'Message: ${log.messageId ?? "-"}\n'
            'Hop count: ${log.hopCount ?? "-"}\n'
            'Details: ${log.details ?? "-"}',
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Close'),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(18, 16, 18, 12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      'Network activity',
                      style: Theme.of(context).textTheme.titleLarge
                          ?.copyWith(fontWeight: FontWeight.w600),
                    ),
                  ),
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 6,
                    ),
                    decoration: BoxDecoration(
                      color: meshBlueSoft,
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: Text(
                      '$totalCount events',
                      style: const TextStyle(
                        color: meshBlue,
                        fontSize: 11,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 5),
              const Text(
                'Saved connection and message events.',
                style: TextStyle(color: meshTextMuted, fontSize: 12),
              ),
              const SizedBox(height: 16),
              Row(
                children: [
                  Expanded(
                    child: DropdownButtonFormField<String>(
                      initialValue: selectedFilter,
                      isExpanded: true,
                      decoration: const InputDecoration(
                        labelText: 'Event filter',
                        isDense: true,
                      ),
                      items: filters.map((type) {
                        return DropdownMenuItem(value: type, child: Text(type));
                      }).toList(),
                      onChanged: (value) {
                        if (value == null) return;
                        selectedFilter = value;
                        loadLogs();
                      },
                    ),
                  ),
                  IconButton(
                    tooltip: 'Refresh',
                    onPressed: isLoading ? null : loadLogs,
                    icon: const Icon(Icons.refresh),
                    color: meshBlue,
                  ),
                  IconButton(
                    tooltip: 'Export CSV',
                    onPressed: isLoading ? null : exportLogs,
                    icon: const Icon(Icons.file_download_outlined),
                    color: meshBlue,
                  ),
                  IconButton(
                    tooltip: 'Clear logs',
                    onPressed: isLoading ? null : clearLogs,
                    icon: const Icon(Icons.delete_outline),
                    color: const Color(0xFFB3261E),
                  ),
                ],
              ),
            ],
          ),
        ),
        if (isLoading) const LinearProgressIndicator(),
        Expanded(
          child: RefreshIndicator(
            onRefresh: loadLogs,
            child: logs.isEmpty
                ? ListView(
                    children: [
                      const SizedBox(height: 80),
                      const Center(
                        child: Text(
                          'No events yet',
                          style: TextStyle(color: meshTextMuted),
                        ),
                      ),
                    ],
                  )
                : ListView.builder(
                    itemCount: logs.length,
                    itemBuilder: (context, index) {
                      final log = logs[index];

                      final color = eventColor(log.eventType);

                      return Card(
                        margin: const EdgeInsets.fromLTRB(14, 4, 14, 5),
                        clipBehavior: Clip.antiAlias,
                        child: ListTile(
                          leading: Container(
                            width: 40,
                            height: 40,
                            decoration: BoxDecoration(
                              color: color.withValues(alpha: 0.1),
                              borderRadius: BorderRadius.circular(10),
                            ),
                            child: Icon(eventIcon(log.eventType), color: color),
                          ),
                          title: Text(
                            log.eventType,
                            style: const TextStyle(
                              fontSize: 13,
                              fontWeight: FontWeight.w700,
                              letterSpacing: 0.3,
                            ),
                          ),
                          subtitle: Text(
                            '${log.timestamp.toLocal()}\n'
                            '${log.details ?? ""}',
                            maxLines: 3,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              color: meshTextMuted,
                              fontSize: 11,
                            ),
                          ),
                          isThreeLine: true,
                          trailing: log.hopCount == null
                              ? null
                              : Text(
                                  'HOP\n${log.hopCount}',
                                  textAlign: TextAlign.center,
                                  style: const TextStyle(
                                    color: meshBlue,
                                    fontSize: 10,
                                    fontWeight: FontWeight.w800,
                                  ),
                                ),
                          onTap: () => showLogDetails(log),
                        ),
                      );
                    },
                  ),
          ),
        ),
      ],
    );
  }
}
