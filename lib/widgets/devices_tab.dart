part of '../main.dart';

extension _DevicesTabBuilder on _HomeScreenState {
  Widget buildDevicesTab() {
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
      children: [
        Card(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 14, 8, 14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'This device',
                  style: TextStyle(fontWeight: FontWeight.w600),
                ),
                const SizedBox(height: 8),
                Row(
                  children: [
                    Expanded(
                      child: SelectableText(
                        localDeviceId.isEmpty ? 'Loading…' : localDeviceId,
                        style: const TextStyle(
                          color: meshTextMuted,
                          fontSize: 12,
                        ),
                      ),
                    ),
                    IconButton(
                      tooltip: 'Copy UUID',
                      onPressed: localDeviceId.isEmpty
                          ? null
                          : () => copyId(localDeviceId),
                      icon: const Icon(Icons.copy),
                    ),
                  ],
                ),
                const Divider(height: 16),
                Row(
                  children: [
                    Icon(
                      connectedAddresses.isEmpty
                          ? Icons.bluetooth_disabled
                          : Icons.bluetooth_connected,
                      color: connectedAddresses.isEmpty
                          ? meshTextMuted
                          : meshBlue,
                      size: 19,
                    ),
                    const SizedBox(width: 8),
                    Expanded(child: Text(connectionStatus)),
                    TextButton(
                      onPressed: refreshConnectionStatus,
                      child: const Text('Refresh'),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
        if (status != 'Waiting for action...') ...[
          const SizedBox(height: 10),
          Text(
            status,
            style: const TextStyle(color: meshTextMuted, fontSize: 12),
          ),
        ],
        const SizedBox(height: 12),
        Card(
          child: ListTile(
            leading: const Icon(Icons.notifications_outlined),
            title: const Text('Message notifications'),
            subtitle: const Text('Enable Android notifications'),
            trailing: TextButton(
              onPressed: enableMessageNotifications,
              child: const Text('Enable'),
            ),
          ),
        ),
        Card(
          child: ListTile(
            leading: const Icon(Icons.cloud_outlined),
            title: const Text('Online mailbox'),
            subtitle: Text(onlineStatus),
            trailing: TextButton(
              onPressed: showOnlineSettings,
              child: const Text('Settings'),
            ),
          ),
        ),
        if (online.isConnected)
          OutlinedButton.icon(
            onPressed: showOnlinePeerDialog,
            icon: const Icon(Icons.person_add),
            label: const Text('New online chat'),
          ),
        const SizedBox(height: 16),
        Card(
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
            child: DropdownButtonFormField<ForwardingPolicy>(
              key: ValueKey(selectedPolicy),
              initialValue: selectedPolicy,
              decoration: const InputDecoration(
                labelText: 'Forwarding strategy',
              ),
              items: const [
                DropdownMenuItem(
                  value: ForwardingPolicy.direct,
                  child: Text('Direct route'),
                ),
                DropdownMenuItem(
                  value: ForwardingPolicy.epidemic,
                  child: Text('Epidemic'),
                ),
                DropdownMenuItem(
                  value: ForwardingPolicy.binarySprayAndWait,
                  child: Text('Binary Spray-and-Wait (8 copies)'),
                ),
              ],
              onChanged: (value) {
                if (value != null) unawaited(selectForwardingPolicy(value));
              },
            ),
          ),
        ),
        const SizedBox(height: 20),
        _deviceSectionTitle('Bluetooth'),
        const SizedBox(height: 8),
        Card(
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: Column(
              children: [
                Row(
                  children: [
                    Expanded(
                      child: OutlinedButton.icon(
                        onPressed: () => callKotlin('checkBluetooth'),
                        icon: const Icon(Icons.bluetooth, size: 18),
                        label: const Text('Check'),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: OutlinedButton.icon(
                        onPressed: () =>
                            callKotlin('requestBluetoothPermission'),
                        icon: const Icon(Icons.security, size: 18),
                        label: const Text('Permissions'),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                Row(
                  children: [
                    Expanded(
                      child: FilledButton(
                        onPressed: () => callKotlin('startServer'),
                        style: FilledButton.styleFrom(
                          backgroundColor: meshBlue,
                          foregroundColor: Colors.white,
                        ),
                        child: const Text('Start server'),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: OutlinedButton(
                        onPressed: () => callKotlin('stopServer'),
                        child: const Text('Stop server'),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 20),

        const SizedBox(height: 20),

        _deviceSectionTitle('Automatic BLE mesh'),

        const SizedBox(height: 8),

        Card(
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: Column(
              children: [
                Row(
                  children: [
                    Expanded(
                      child: FilledButton(
                        onPressed: () => startAutomaticDiscovery(),
                        child: const Text('Start BLE'),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: OutlinedButton(
                        onPressed: stopAutomaticDiscovery,
                        child: const Text('Stop BLE'),
                      ),
                    ),
                  ],
                ),
                const Divider(),
                Text('Discovered peers: ${nearbyMeshPeers.length}'),
                for (final entry in nearbyMeshPeers.entries)
                  ListTile(
                    leading: const Icon(Icons.bluetooth),
                    title: Text(entry.key),
                    subtitle: Text('RSSI: ${entry.value} dBm'),
                    trailing: Icon(
                      connectedAddresses.contains(entry.key)
                          ? Icons.bluetooth_connected
                          : Icons.bluetooth_searching,
                    ),
                  ),
              ],
            ),
          ),
        ),
        _deviceSectionTitle(
          'Nearby devices',
          detail: '${discoveredDevices.length}',
        ),
        const SizedBox(height: 8),
        Card(
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: Column(
              children: [
                Row(
                  children: [
                    Expanded(
                      child: FilledButton.icon(
                        onPressed: isScanning ? null : scanNearbyDevices,
                        style: FilledButton.styleFrom(
                          backgroundColor: meshBlue,
                          foregroundColor: Colors.white,
                        ),
                        icon: Icon(
                          isScanning ? Icons.sync : Icons.bluetooth_searching,
                        ),
                        label: Text(isScanning ? 'Scanning…' : 'Scan nearby'),
                      ),
                    ),
                    const SizedBox(width: 8),
                    IconButton(
                      tooltip: 'Make device discoverable',
                      onPressed: () => callKotlin('requestDiscoverable'),
                      icon: const Icon(Icons.visibility_outlined),
                      color: meshBlue,
                    ),
                  ],
                ),
                if (discoveredDevices.isEmpty)
                  const Padding(
                    padding: EdgeInsets.symmetric(vertical: 12),
                    child: Text(
                      'Scan to look for nearby devices.',
                      style: TextStyle(color: meshTextMuted, fontSize: 12),
                    ),
                  )
                else ...[
                  const Divider(height: 16),
                  for (final device in discoveredDevices)
                    _deviceListTile(
                      icon: Icons.smartphone,
                      title: device.name,
                      subtitle: device.address,
                      action: IconButton(
                        tooltip: 'Connect',
                        onPressed: () => connectToDevice(device.address),
                        icon: const Icon(Icons.link),
                        color: meshBlue,
                      ),
                    ),
                ],
              ],
            ),
          ),
        ),
        const SizedBox(height: 20),
        _deviceSectionTitle(
          'Paired devices',
          detail: '${pairedDevices.length}',
        ),
        const SizedBox(height: 8),
        Card(
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: Column(
              children: [
                SizedBox(
                  width: double.infinity,
                  child: OutlinedButton.icon(
                    onPressed: loadPairedDevices,
                    icon: const Icon(Icons.refresh, size: 18),
                    label: const Text('Show paired devices'),
                  ),
                ),
                if (pairedDevices.isEmpty)
                  const Padding(
                    padding: EdgeInsets.symmetric(vertical: 12),
                    child: Text(
                      'Pair devices in Android settings first.',
                      style: TextStyle(color: meshTextMuted, fontSize: 12),
                    ),
                  )
                else ...[
                  const Divider(height: 16),
                  for (final device in pairedDevices)
                    _deviceListTile(
                      icon: Icons.bluetooth,
                      title: device.name,
                      subtitle: device.address,
                      action: IconButton(
                        tooltip: 'Connect',
                        onPressed: () => connectToDevice(device.address),
                        icon: const Icon(Icons.link),
                        color: meshBlue,
                      ),
                    ),
                ],
              ],
            ),
          ),
        ),
        const SizedBox(height: 20),
        _deviceSectionTitle(
          'Connected devices',
          detail: '${connectedAddresses.length}',
        ),
        const SizedBox(height: 8),
        Card(
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: connectedAddresses.isEmpty
                ? const Padding(
                    padding: EdgeInsets.symmetric(vertical: 14),
                    child: Center(
                      child: Text(
                        'No active connections.',
                        style: TextStyle(color: meshTextMuted, fontSize: 12),
                      ),
                    ),
                  )
                : Column(
                    children: [
                      for (final address in connectedAddresses)
                        _deviceListTile(
                          icon: Icons.bluetooth_connected,
                          title: peerIdsByAddress[address] == null
                              ? 'Identifying device…'
                              : 'Device ${peerIdsByAddress[address]!.substring(0, 8)}',
                          subtitle: address,
                          action: IconButton(
                            tooltip: 'Disconnect',
                            onPressed: () => disconnectFromDevice(address),
                            icon: const Icon(Icons.link_off),
                            color: const Color(0xFFB3261E),
                          ),
                        ),
                      const Divider(height: 16),
                      SizedBox(
                        width: double.infinity,
                        child: TextButton.icon(
                          onPressed: () async {
                            await callKotlin('disconnect');
                            await loadConnectedDevices();
                            if (!mounted) return;
                            clearPeerIds();
                          },
                          icon: const Icon(Icons.link_off),
                          label: const Text('Disconnect all'),
                          style: TextButton.styleFrom(
                            foregroundColor: const Color(0xFFB3261E),
                          ),
                        ),
                      ),
                    ],
                  ),
          ),
        ),
      ],
    );
  }

  Widget _deviceSectionTitle(String title, {String? detail}) {
    return Row(
      children: [
        Expanded(
          child: Text(
            title,
            style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600),
          ),
        ),
        if (detail != null)
          Text(
            detail,
            style: const TextStyle(color: meshTextMuted, fontSize: 12),
          ),
      ],
    );
  }

  Widget _deviceListTile({
    required IconData icon,
    required String title,
    required String subtitle,
    required Widget action,
  }) {
    return ListTile(
      contentPadding: const EdgeInsets.symmetric(horizontal: 2),
      leading: Icon(icon, color: meshBlue),
      title: Text(title, style: const TextStyle(fontWeight: FontWeight.w500)),
      subtitle: Text(
        subtitle,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: const TextStyle(color: meshTextMuted, fontSize: 11),
      ),
      trailing: action,
    );
  }
}
