part of '../main.dart';

class BluetoothDeviceInfo {
  final String name;
  final String address;

  BluetoothDeviceInfo({required this.name, required this.address});

  factory BluetoothDeviceInfo.fromMap(Map<dynamic, dynamic> map) {
    return BluetoothDeviceInfo(
      name: map['name']?.toString() ?? 'Unknown device',
      address: map['address']?.toString() ?? '',
    );
  }
}

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  final RoutingService routingService = RoutingService.instance;
  final NetworkLogger networkLogger = NetworkLogger.instance;
  final Map<String, int> nearbyMeshPeers = {};

  final bluetoothService = BluetoothService.instance;

  final messageController = TextEditingController();
  final scrollController = ScrollController();

  StreamSubscription<dynamic>? eventSubscription;

  String status = 'Waiting for action...';
  String connectionStatus = 'Disconnected';

  List<BluetoothDeviceInfo> pairedDevices = [];
  List<BluetoothDeviceInfo> discoveredDevices = [];

  List<String> connectedAddresses = [];

  bool isScanning = false;

  bool sending = false;

  int selectedTab = 0;

  List<String> conversationPeerIds = [];

  Map<String, Message?> lastMessagesByPeer = {};

  int conversationLoadVersion = 0;

  String? selectedPeerId;

  List<Message> conversationMessages = [];

  final Map<String, int> unreadMessagesByPeer = {};

  bool loadingMessages = false;

  bool loadingConversations = false;

  String localDeviceId = '';

  final Map<String, String> contactNames = {};
  final Set<String> savedContacts = {};
  final Set<String> hiddenContacts = {};
  final Set<String> hiddenMessages = {};

  String peerName(String id) =>
      contactNames[id] ?? 'Device ${id.length > 8 ? id.substring(0, 8) : id}';

  Future<void> loadContacts() async {
    final prefs = await SharedPreferences.getInstance();
    if (!mounted) return;
    Map<String, String> names = {};
    try {
      final decoded = jsonDecode(prefs.getString('contact_names') ?? '{}');
      if (decoded is Map<String, dynamic>) {
        names = {
          for (final entry in decoded.entries)
            if (entry.value is String) entry.key: entry.value as String,
        };
      }
    } on FormatException {
      // Keep the default names if preferences are malformed.
    }
    setState(() {
      contactNames.addAll(names);
      savedContacts.addAll(prefs.getStringList('saved_contacts') ?? []);
      hiddenContacts.addAll(prefs.getStringList('hidden_contacts') ?? []);
      hiddenMessages.addAll(prefs.getStringList('hidden_messages') ?? []);
    });
  }

  Future<void> persistContacts() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('contact_names', jsonEncode(contactNames));
    await prefs.setStringList('saved_contacts', savedContacts.toList());
    await prefs.setStringList('hidden_contacts', hiddenContacts.toList());
    await prefs.setStringList('hidden_messages', hiddenMessages.toList());
  }

  Future<void> copyId(String id) async {
    await Clipboard.setData(ClipboardData(text: id));
    if (mounted) {
      ScaffoldMessenger.of(context)
          .showSnackBar(const SnackBar(content: Text('UUID copied')));
    }
  }

  static const notificationChannel = MethodChannel('multihop/bluetooth');

  Future<void> enableMessageNotifications() async {
    try {
      final allowed = await notificationChannel.invokeMethod<bool>(
        'requestMessageNotifications',
      );
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            allowed == true
                ? 'Notifications are enabled'
                : 'Check the system permission prompt or notification settings',
          ),
        ),
      );
    } on MissingPluginException {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Notifications are unavailable on this platform'),
          ),
        );
      }
    }
  }

  Future<void> notifyForBackgroundMessage() async {
    if (WidgetsBinding.instance.lifecycleState == AppLifecycleState.resumed) {
      return;
    }
    try {
      await notificationChannel.invokeMethod<void>('showMessageNotification');
    } on MissingPluginException {
      // Android provides the notification implementation.
    } on PlatformException catch (error) {
      debugPrint('Notification unavailable: ${error.code}');
    }
  }

  String conversationConnectionLabel(String id) {
    if (findAddressByDeviceId(id) != null || findNextHopAddress(id) != null) {
      return 'Bluetooth mode';
    }
    return online.isConnected
        ? 'Server connected · peer status unknown'
        : 'Offline';
  }

  Future<void> hideMessageLocally(String id) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Delete for this device?'),
        content: const Text(
          'The message will be hidden from your history on this device.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Delete'),
          ),
        ],
      ),
    );
    if (!mounted || confirmed != true) return;
    setState(() => hiddenMessages.add(id));
    await persistContacts();
    await loadConversations();
  }

  Future<void> expandMessageComposer() async {
    await showDialog<void>(
      context: context,
      builder: (ctx) => Dialog.fullscreen(
        child: Scaffold(
          appBar: AppBar(
            title: const Text('Message draft'),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(ctx),
                child: const Text('Done'),
              ),
            ],
          ),
          body: SafeArea(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: TextField(
                controller: messageController,
                autofocus: true,
                expands: true,
                maxLines: null,
                minLines: null,
                textAlignVertical: TextAlignVertical.top,
                decoration: const InputDecoration(
                  hintText: 'Message',
                  border: OutlineInputBorder(),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Future<void> manageContact(String id) async {
    final action = await showModalBottomSheet<String>(
      context: context,
      builder: (ctx) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(title: Text(peerName(id)), subtitle: Text(id)),
            ListTile(
              leading: const Icon(Icons.copy),
              title: const Text('Copy UUID'),
              onTap: () => Navigator.pop(ctx, 'copy'),
            ),
            ListTile(
              leading: const Icon(Icons.edit_outlined),
              title: const Text('Rename'),
              onTap: () => Navigator.pop(ctx, 'rename'),
            ),
            ListTile(
              leading: Icon(
                savedContacts.contains(id)
                    ? Icons.bookmark_remove_outlined
                    : Icons.bookmark_add_outlined,
              ),
              title: Text(
                savedContacts.contains(id) ? 'Unsave contact' : 'Save contact',
              ),
              onTap: () => Navigator.pop(ctx, 'save'),
            ),
            ListTile(
              leading: const Icon(Icons.delete_outline),
              title: const Text('Remove from chats'),
              onTap: () => Navigator.pop(ctx, 'delete'),
            ),
          ],
        ),
      ),
    );
    if (!mounted || action == null) return;
    if (action == 'copy') {
      await copyId(id);
      return;
    }
    if (action == 'rename') {
      final name = await showDialog<String>(
        context: context,
        builder: (ctx) => OnlineTextInputDialog(
          title: 'Rename contact',
          initialText: contactNames[id] ?? '',
          decoration: const InputDecoration(labelText: 'Name'),
          actionLabel: 'Save',
        ),
      );
      if (!mounted || name == null) return;
      setState(() {
        if (name.isEmpty) {
          contactNames.remove(id);
        } else {
          contactNames[id] = name;
        }
        savedContacts.add(id);
        hiddenContacts.remove(id);
      });
    } else if (action == 'save') {
      setState(() {
        if (!savedContacts.remove(id)) savedContacts.add(id);
        hiddenContacts.remove(id);
      });
    } else if (action == 'delete') {
      final confirmed = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('Remove from chats?'),
          content: const Text(
            'The local chat will be hidden. Message history is retained.',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('Remove'),
            ),
          ],
        ),
      );
      if (!mounted || confirmed != true) return;
      setState(() {
        savedContacts.remove(id);
        contactNames.remove(id);
        hiddenContacts.add(id);
      });
      if (selectedPeerId == id) closeConversation();
    }
    await persistContacts();
  }

  final Map<String, String> peerIdsByAddress = {};

  final Map<String, String> publicKeysByDeviceId = {};

  ForwardingPolicy selectedPolicy = ForwardingPolicy.direct;
  DateTime? lastCleanupAt;

  Future<void> loadForwardingPolicy() async {
    final prefs = await SharedPreferences.getInstance();
    if (!mounted) return;
    setState(
      () => selectedPolicy = ForwardingPolicy.parse(
        prefs.getString('forwarding_policy'),
      ),
    );
  }

  Future<void> selectForwardingPolicy(ForwardingPolicy policy) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('forwarding_policy', policy.name);
    if (mounted) setState(() => selectedPolicy = policy);
  }

  static const onlineUrlPreference = 'online_mailbox_url';
  final online = OnlineMessagingService.instance;
  String? onlineUrl;
  bool onlineSyncing = false;
  DateTime? lastOnlineConnectAttempt;
  String onlineStatus = 'Disabled';

  Future<void> loadOnlineSettings() async {
    final prefs = await SharedPreferences.getInstance();
    if (!mounted) return;
    setState(() => onlineUrl = prefs.getString(onlineUrlPreference));
    if (onlineUrl != null) unawaited(syncOnline());
  }

  Future<void> showOnlineSettings() async {
    final result = await showDialog<String>(
      context: context,
      builder: (ctx) => OnlineTextInputDialog(
        title: 'Online mailbox',
        initialText: onlineUrl ?? '',
        decoration: const InputDecoration(
          labelText: 'HTTPS server address',
          hintText: 'https://messenger.example.org',
        ),
        actionLabel: 'Connect',
        allowDisable: true,
      ),
    );
    if (result == null || !mounted) return;
    final prefs = await SharedPreferences.getInstance();
    if (result.isEmpty) {
      online.disconnect();
      await prefs.remove(onlineUrlPreference);
      if (mounted) {
        setState(() {
          onlineUrl = null;
          onlineStatus = 'Disabled';
        });
      }
      return;
    }
    try {
      final url = OnlineMessagingService.validateServer(result).toString();
      await prefs.setString(onlineUrlPreference, url);
      online.disconnect();
      lastOnlineConnectAttempt = null;
      if (mounted) {
        setState(() {
          onlineUrl = url;
          onlineStatus = 'Connecting';
        });
      }
      await syncOnline();
    } catch (error) {
      if (mounted) setState(() => onlineStatus = 'Connection failed: $error');
    }
  }

  Future<void> showOnlinePeerDialog() async {
    final id = await showDialog<String>(
      context: context,
      builder: (ctx) => const OnlineTextInputDialog(
        title: 'New online chat',
        decoration: InputDecoration(labelText: 'Peer device UUID'),
        actionLabel: 'Find',
      ),
    );
    if (id == null || id.isEmpty || !mounted) return;
    try {
      final key = await online.publicKeyFor(id);
      if (!await rememberPeerPublicKey(id, key)) {
        throw StateError('Conflicting or invalid key');
      }
      await openConversation(id);
      if (mounted) await showPeerSecurityDialog(id);
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text('Peer lookup failed: $error')));
      }
    }
  }

  Future<void> syncOnline() async {
    final url = onlineUrl;
    if (!mounted || localDeviceId.isEmpty || url == null || onlineSyncing) {
      return;
    }
    onlineSyncing = true;
    try {
      if (!online.isConnected) {
        final now = DateTime.now().toUtc();
        if (lastOnlineConnectAttempt != null &&
            now.difference(lastOnlineConnectAttempt!) <
                const Duration(seconds: 15)) {
          return;
        }
        lastOnlineConnectAttempt = now;
        await online.connect(url, localDeviceId);
      }
      if (!mounted || onlineUrl != url) {
        online.disconnect();
        return;
      }
      if (onlineStatus != 'Connected') {
        setState(() => onlineStatus = 'Connected');
      }
      final db = DatabaseHelper.instance;
      for (final item in await online.inbox()) {
        try {
          final id = item['id'] as String;
          final envelope = item['envelope'] as Map<String, dynamic>;
          final packet = envelope['packet'] as Map<String, dynamic>;
          var processed = false;
          if (envelope['kind'] == 'chat') {
            final message = Message.fromWireJson(jsonEncode(packet));
            if (message.receiverId != localDeviceId ||
                !message.expiresAt.isAfter(DateTime.now().toUtc())) {
              processed = true;
            } else {
              processed = await saveReceivedJsonMessage(message, '');
            }
          } else if (envelope['kind'] == 'receipt') {
            final receipt = Receipt.fromJson(packet);
            if (receipt.receiverId == localDeviceId &&
                await ReceiptAuthenticationService.instance.verify(
                  receipt: receipt,
                  localDeviceId: localDeviceId,
                )) {
              final updated = await db.processFinalReceipt(
                receipt,
                localDeviceId,
              );
              if (updated != null) {
                processed = true;
                if (mounted) {
                  final index = conversationMessages.indexWhere(
                    (m) => m.id == updated.id,
                  );
                  if (index >= 0) {
                    setState(() => conversationMessages[index] = updated);
                  }
                }
              }
            }
          }
          if (processed) await online.acknowledge(id);
        } catch (error) {
          debugPrint('Online inbox item deferred: ${error.runtimeType}');
        }
      }
      for (final message in await db.getOnlinePendingMessages(
        localDeviceId,
        DateTime.now().toUtc(),
      )) {
        // Keep research forwarding experiments isolated from the online transport.
        if (message.forwardingPolicy != ForwardingPolicy.direct ||
            !message.isEndToEndEncrypted) {
          continue;
        }
        try {
          await online.send('chat', message.toJson());
          await db.recordOnlineUpload(message.id);
          await markPacketSent(message.id, message.receiverId);
        } catch (error) {
          debugPrint('Online send deferred: ${error.runtimeType}');
        }
      }
      for (final receipt in await db.getPendingReceipts()) {
        if (receipt.senderId != localDeviceId) continue;
        final message = await db.getMessageById(receipt.messageId);
        if (message == null ||
            message.forwardingPolicy != ForwardingPolicy.direct) {
          continue;
        }
        try {
          final packet = receipt.toJson()..['hop_count'] = 1;
          await online.send('receipt', packet);
          await db.updateReceiptStatus(receipt.id, 'delivered');
        } catch (error) {
          debugPrint('Online receipt deferred: ${error.runtimeType}');
        }
      }
    } catch (error) {
      if (mounted) setState(() => onlineStatus = 'Offline; retrying');
      debugPrint('Online sync failed: ${error.runtimeType}');
    } finally {
      onlineSyncing = false;
    }
  }

  Timer? receiptRetryTimer;

  Timer? messageRetryTimer;

  Timer? helloRetryTimer;

  final Set<String> helloInProgress = {};

  bool forwardingReceipts = false;

  bool retryingMessages = false;

  final Set<String> forwardingMessageIds = {};

  final Set<String> migratingMessageIds = {};

  final Map<String, RouteEntry> reachablePeers = {};

  static const int maxHopCount = 5;

  final endToEndEncryptionService = EndToEndEncryptionService.instance;

  bool get isConnected => connectedAddresses.isNotEmpty;

  @override
  void initState() {
    super.initState();

    unawaited(loadForwardingPolicy());
    unawaited(loadContacts());
    unawaited(loadOnlineSettings());
    eventSubscription = bluetoothService.listenToEvents(
      handleBluetoothEvent,
      onError: (Object error) {
        if (!mounted) return;
        setState(() {
          status = 'Event error: $error';
        });
      },
    );

    initializeDeviceIdentity();
    loadConnectedDevices();

    helloRetryTimer = Timer.periodic(const Duration(seconds: 5), (_) {
      unawaited(retryPendingHello());
    });
    receiptRetryTimer = Timer.periodic(const Duration(seconds: 5), (_) {
      unawaited(forwardPendingReceipts());
    });
    messageRetryTimer = Timer.periodic(const Duration(seconds: 5), (_) {
      unawaited(retryPendingMessages());
      unawaited(syncOnline());
    });
  }

  Future<void> stopAutomaticDiscovery() async {
    await callKotlin('stopBleDiscovery');

    if (!mounted) return;

    setState(() {
      nearbyMeshPeers.clear();
    });

    await loadConnectedDevices();
  }

  Future<void> startAutomaticDiscovery({bool requestPermission = true}) async {
    try {
      final result = await bluetoothService.startBleDiscovery();

      debugPrint('[BLE] Transport result: $result');

      if (!mounted) return;

      setState(() {
        status = result ?? 'Unknown BLE status';
      });

      if (result == 'Bluetooth permissions required' && requestPermission) {
        await bluetoothService.invokeString('requestBluetoothPermission');
      }
    } catch (e, stackTrace) {
      debugPrint('[BLE] Transport error: $e');
      debugPrintStack(stackTrace: stackTrace);
    }
  }

  Future<bool> sendPacketToDevice(String address, String packet) async {
    if (!connectedAddresses.contains(address)) {
      debugPrint('Device not connected: $address');

      networkLogger.log(
        eventType: 'SEND_FAILED',
        deviceId: localDeviceId,
        peerId: peerIdsByAddress[address],
        details: 'Device not connected: $address',
      );

      return false;
    }

    try {
      final sent = await bluetoothService.sendPacket(address, packet);

      networkLogger.log(
        eventType: sent ? 'SEND' : 'SEND_FAILED',
        deviceId: localDeviceId,
        peerId: peerIdsByAddress[address],
        details: 'Bluetooth packet to $address',
      );

      return sent;
    } on PlatformException catch (e) {
      debugPrint('Bluetooth send error: ${e.message}');

      networkLogger.log(
        eventType: 'SEND_FAILED',
        deviceId: localDeviceId,
        peerId: peerIdsByAddress[address],
        details: 'Bluetooth error: ${e.message}',
      );

      return false;
    }
  }

  Future<void> sendPeers(String address) async {
    if (!connectedAddresses.contains(address) || localDeviceId.isEmpty) {
      return;
    }

    final packet = routingService.createPeersPacket(
      localDeviceId: localDeviceId,
      targetAddress: address,
      peerIdsByAddress: peerIdsByAddress,
      connectedAddresses: connectedAddresses,
    );

    final peers = packet['peers'];

    final success = await sendPacketToDevice(address, jsonEncode(packet));

    if (success) {
      debugPrint('PEERS sent to $address: $peers');
    } else {
      debugPrint('PEERS failed for $address');
    }
  }

  Future<void> retryPendingHello() async {
    if (!mounted || localDeviceId.isEmpty) return;

    for (final address in List<String>.from(connectedAddresses)) {
      if (!mounted) return;

      final peerId = peerIdsByAddress[address];

      if (peerId != null && publicKeysByDeviceId.containsKey(peerId)) {
        continue;
      }

      if (!helloInProgress.add(address)) continue;

      try {
        debugPrint('[HELLO] Retrying for $address');

        await sendHello(address);
      } finally {
        helloInProgress.remove(address);
      }
    }
  }

  Future<void> sendRoutes(String address) async {
    if (!connectedAddresses.contains(address) || localDeviceId.isEmpty) {
      return;
    }

    final packet = routingService.createRoutesPacket(
      localDeviceId: localDeviceId,
      targetAddress: address,
      peerIdsByAddress: peerIdsByAddress,
      knownRoutes: reachablePeers,
      connectedAddresses: connectedAddresses,
      maxHopCount: maxHopCount,
    );

    final success = await sendPacketToDevice(address, jsonEncode(packet));

    if (success) {
      debugPrint('ROUTES sent to $address: ${packet['routes']}');
    } else {
      debugPrint('ROUTES failed for $address');
    }
  }

  Future<void> broadcastRoutes() async {
    for (final address in List<String>.from(connectedAddresses)) {
      if (peerIdsByAddress[address] == null) {
        continue;
      }

      await sendRoutes(address);
    }
  }

  Future<void> sendHello(String address) async {
    if (!connectedAddresses.contains(address)) {
      debugPrint('[HELLO] Skipped: peer not connected');
      return;
    }

    if (localDeviceId.isEmpty) {
      debugPrint('[HELLO] Skipped: local ID not initialized');
      return;
    }

    final helloPacket = routingService.createHelloPacket(localDeviceId);

    try {
      final publicKey = await KeyManagementService.instance.getPublicKey();

      helloPacket['publicKey'] = publicKey;
    } catch (e) {
      debugPrint('[HELLO] Public key error: $e');
      return;
    }

    if (!mounted || !connectedAddresses.contains(address)) {
      return;
    }

    debugPrint('[HELLO] Sending to $address');

    final success = await sendPacketToDevice(address, jsonEncode(helloPacket));

    debugPrint('[HELLO] Send result: $success');
  }

  Future<bool> rememberPeerPublicKey(String deviceId, dynamic publicKey) async {
    if (deviceId.isEmpty ||
        deviceId == localDeviceId ||
        publicKey is! String ||
        publicKey.length != 44) {
      return false;
    }

    try {
      final keyBytes = base64Decode(publicKey);

      if (keyBytes.length != 32 || keyBytes.every((byte) => byte == 0)) {
        debugPrint('Invalid public key from $deviceId');
        return false;
      }

      final normalizedKey = base64Encode(keyBytes);

      final accepted = await DatabaseHelper.instance.saveDevicePublicKey(
        deviceId,
        normalizedKey,
      );

      if (!accepted) {
        debugPrint('Public key conflict for $deviceId');

        return false;
      }

      if (!mounted) return false;

      final isNew = !publicKeysByDeviceId.containsKey(deviceId);

      publicKeysByDeviceId[deviceId] = normalizedKey;

      if (kDebugMode) {
        final fingerprint = await KeyVerificationService.instance
            .getPeerFingerprint(deviceId);

        final verified = await KeyVerificationService.instance.isPeerVerified(
          deviceId,
        );

        debugPrint('PEER DEVICE ID: $deviceId');
        debugPrint('PEER FINGERPRINT: $fingerprint');
        debugPrint('PEER VERIFIED: $verified');
      }

      if (isNew) {
        debugPrint('Public key saved for $deviceId');

        debugPrint('Known public keys: ${publicKeysByDeviceId.length}');
      }

      return true;
    } catch (e) {
      debugPrint('Public key validation error: $e');
      return false;
    }
  }

  Future<void> sendPublicKeys(String address) async {
    if (!mounted ||
        localDeviceId.isEmpty ||
        !connectedAddresses.contains(address) ||
        peerIdsByAddress[address] == null) {
      return;
    }

    try {
      final localPublicKey = await KeyManagementService.instance.getPublicKey();

      if (!mounted || !connectedAddresses.contains(address)) {
        return;
      }

      final keys = <String, String>{
        ...publicKeysByDeviceId,
        localDeviceId: localPublicKey,
      };

      final packet = {
        'type': 'public_keys',
        'deviceId': localDeviceId,
        'keys': keys,
      };

      final success = await sendPacketToDevice(address, jsonEncode(packet));

      if (success) {
        debugPrint('Public keys sent to $address: ${keys.length}');
      }
    } catch (e) {
      debugPrint('Public keys sending error: $e');
    }
  }

  Future<void> broadcastPublicKeys({String? excludeAddress}) async {
    final addresses = List<String>.from(connectedAddresses);

    for (final address in addresses) {
      if (!mounted) return;

      if (address == excludeAddress) {
        continue;
      }

      if (peerIdsByAddress[address] == null) {
        continue;
      }

      await sendPublicKeys(address);
    }
  }

  Future<void> handleIncomingPublicKeys(
    Map<String, dynamic> data,
    String senderAddress,
  ) async {
    if (!mounted ||
        localDeviceId.isEmpty ||
        !connectedAddresses.contains(senderAddress)) {
      return;
    }

    final peerId = peerIdsByAddress[senderAddress];

    if (peerId == null || data['deviceId'] != peerId) {
      debugPrint('Public keys rejected: unknown peer');
      return;
    }

    final receivedKeys = data['keys'];

    if (receivedKeys is! Map<String, dynamic>) {
      return;
    }

    if (receivedKeys.length > 1000) {
      debugPrint('Public keys packet is too large');
      return;
    }

    bool keysChanged = false;

    for (final entry in receivedKeys.entries) {
      if (!mounted) return;

      final deviceId = entry.key;

      if (deviceId == localDeviceId) {
        continue;
      }

      final alreadyKnown = publicKeysByDeviceId.containsKey(deviceId);

      final accepted = await rememberPeerPublicKey(deviceId, entry.value);

      if (accepted && !alreadyKnown) {
        keysChanged = true;
      }
    }

    if (keysChanged && mounted) {
      debugPrint(
        'Public keys updated: '
        '${publicKeysByDeviceId.length}',
      );

      await broadcastPublicKeys(excludeAddress: senderAddress);
    }
  }

  Future<void> sendAck(String messageId, String senderAddress) async {
    final peerId = peerIdsByAddress[senderAddress];
    if (!connectedAddresses.contains(senderAddress) ||
        localDeviceId.isEmpty ||
        peerId == null) {
      return;
    }

    late final Map<String, dynamic> ackPacket;
    try {
      ackPacket = await ReceiptAuthenticationService.instance.createHopAck(
        messageId: messageId,
        senderId: localDeviceId,
        receiverId: peerId,
      );
    } catch (error) {
      debugPrint('ACK not sent: peer key is not verified ($error)');
      return;
    }

    final success = await sendPacketToDevice(
      senderAddress,
      jsonEncode(ackPacket),
    );

    if (success) {
      debugPrint('ACK sent for message: $messageId to $senderAddress');
    } else {
      debugPrint('ACK send failed for $messageId');
    }
  }

  Future<String> receiptHopMac(
    Map<String, dynamic> packet,
    String sender,
    String receiver,
    String peerId,
  ) async {
    final key = publicKeysByDeviceId[peerId];
    if (key == null) throw StateError('Missing peer key');
    final secret = await KeyManagementService.instance
        .deriveControlAuthenticationKey(
          remotePublicKey: key,
          purpose: 'receipt-hop-v2',
          senderId: sender,
          receiverId: receiver,
        );
    return base64Encode(
      (await Hmac.sha256().calculateMac(
        utf8.encode(jsonEncode(packet)),
        secretKey: secret,
      )).bytes,
    );
  }

  Future<bool> sendReceiptHop(
    String address,
    String peerId,
    Map<String, dynamic> packet,
  ) async {
    final body = <String, dynamic>{
      ...packet,
      'hop_sender': localDeviceId,
      'hop_receiver': peerId,
    };
    final mac = await receiptHopMac(body, localDeviceId, peerId, peerId);
    if (peerIdsByAddress[address] != peerId) return false;
    return sendPacketToDevice(address, jsonEncode({...body, 'hop_mac': mac}));
  }

  Future<bool> verifyReceiptHop(
    Map<String, dynamic> data,
    String address,
  ) async {
    final peerId = peerIdsByAddress[address];
    if (peerId == null ||
        !connectedAddresses.contains(address) ||
        data['hop_sender'] != peerId ||
        data['hop_receiver'] != localDeviceId ||
        data['hop_mac'] is! String) {
      return false;
    }
    final supplied = data['hop_mac'] as String;
    final body = Map<String, dynamic>.from(data)..remove('hop_mac');
    final expected = await receiptHopMac(body, peerId, localDeviceId, peerId);
    if (supplied.length != expected.length) return false;
    var diff = 0;
    for (var i = 0; i < expected.length; i++) {
      diff |= supplied.codeUnitAt(i) ^ expected.codeUnitAt(i);
    }
    return diff == 0 &&
        peerIdsByAddress[address] == peerId &&
        connectedAddresses.contains(address);
  }

  Future<void> sendReceiptAck(String receiptId, String senderAddress) async {
    final peerId = peerIdsByAddress[senderAddress];
    if (peerId == null || localDeviceId.isEmpty) return;
    await sendReceiptHop(senderAddress, peerId, {
      'type': 'receipt_ack',
      'receipt_id': receiptId,
    });
  }

  Future<void> handleReceiptAck(
    Map<String, dynamic> data,
    String senderAddress,
  ) async {
    final peerId = peerIdsByAddress[senderAddress];
    final receiptId = data['receipt_id'];
    if (peerId == null || receiptId is! String || receiptId.isEmpty) return;
    if (!await verifyReceiptHop(data, senderAddress)) return;
    if (await DatabaseHelper.instance.confirmReceiptAttempt(
      receiptId,
      peerId,
    )) {
      debugPrint('[RECEIPT] $receiptId confirmed by $peerId');
    }
  }

  Future<void> handleAck(
    String messageId,
    String senderDeviceId,
    String senderAddress,
  ) async {
    final expectedDeviceId = peerIdsByAddress[senderAddress];

    if (!connectedAddresses.contains(senderAddress) ||
        expectedDeviceId == null ||
        expectedDeviceId != senderDeviceId) {
      debugPrint('ACK rejected: unexpected sender');
      return;
    }

    final message = await DatabaseHelper.instance.getMessageById(messageId);

    if (message == null) {
      debugPrint('ACK ignored: unknown message $messageId');
      return;
    }

    if (message.status == 'delivered' || message.status == 'read') {
      return;
    }

    if (message.forwardingPolicy == ForwardingPolicy.binarySprayAndWait &&
        message.receiverId != senderDeviceId) {
      return;
    }
    if (message.forwardingPolicy != ForwardingPolicy.direct &&
        message.forwardingPolicy != ForwardingPolicy.binarySprayAndWait) {
      final knownTransfer = await DatabaseHelper.instance.acknowledgeTransfer(
        messageId,
        senderDeviceId,
      );
      if (!knownTransfer) return;
    }

    // A hop ACK only confirms that this adjacent device received the packet.
    // Only an authenticated end-to-end receipt may mark it delivered.
    const newStatus = 'forwarded';

    await DatabaseHelper.instance.updateMessageStatus(messageId, newStatus);

    final updatedMessage = await DatabaseHelper.instance.getMessageById(
      messageId,
    );

    if (updatedMessage == null) {
      return;
    }

    final actualStatus = updatedMessage.status;

    networkLogger.log(
      eventType: 'ACK',
      deviceId: localDeviceId,
      messageId: messageId,
      peerId: senderDeviceId,
      hopCount: message.hopCount,
      details: 'Next hop acknowledged message',
    );

    debugPrint('Message $messageId: $actualStatus');

    if (!mounted) return;

    final index = conversationMessages.indexWhere(
      (item) => item.id == messageId,
    );

    if (index != -1) {
      const statusRanks = Message.statusRanks;

      final currentRank = statusRanks[conversationMessages[index].status];

      final actualRank = statusRanks[actualStatus];

      if (currentRank != null &&
          actualRank != null &&
          actualRank > currentRank) {
        setState(() {
          conversationMessages[index] = conversationMessages[index].copyWith(
            status: actualStatus,
          );
        });
      }
    }
  }

  Future<String> decryptIncomingMessage(Message message) async {
    if (message.receiverId != localDeviceId) {
      throw StateError('Cannot decrypt a message for another device');
    }

    final payload = message.encryptedPayload;

    if (payload == null || payload.isEmpty) {
      throw const FormatException('Missing encrypted payload');
    }

    final decoded = jsonDecode(payload);

    if (decoded is! Map<String, dynamic>) {
      throw const FormatException('Invalid encrypted message');
    }

    final encrypted = <String, String>{};

    for (final entry in decoded.entries) {
      final value = entry.value;

      if (value is! String) {
        throw const FormatException('Invalid encrypted payload field');
      }

      encrypted[entry.key] = value;
    }

    if (message.isEndToEndEncrypted) {
      return endToEndEncryptionService.decryptFromPeer(
        encrypted: encrypted,
        senderId: message.senderId,
        localDeviceId: localDeviceId,
        messageId: message.id,
        createdAt: message.createdAt,
      );
    }

    throw StateError('Unsupported or insecure encryption version');
  }

  Future<bool> saveReceivedJsonMessage(
    Message message,
    String senderAddress,
  ) async {
    try {
      final decryptedText = await decryptIncomingMessage(message);

      final existing = await DatabaseHelper.instance.getMessageById(message.id);
      if (existing != null) {
        if (existing.senderId != message.senderId ||
            existing.receiverId != message.receiverId ||
            existing.encryptedPayload != message.encryptedPayload) {
          return false;
        }
        await sendAck(message.id, senderAddress);
        return true;
      }

      final isChatVisible =
          selectedTab == 0 && selectedPeerId == message.senderId;

      var savedMessage = message.copyWith(
        text: decryptedText,
        status: 'received',
        isRead: false,
      );

      final unsignedDeliveryReceipt = Receipt(
        messageId: savedMessage.id,
        type: 'delivery_ack',
        senderId: savedMessage.receiverId,
        receiverId: savedMessage.senderId,
        createdAt: DateTime.now().toUtc(),
      );
      final deliveryReceipt =
          await DatabaseHelper.instance.getReceiptById(
            unsignedDeliveryReceipt.id,
          ) ??
          await ReceiptAuthenticationService.instance.authenticate(
            receipt: unsignedDeliveryReceipt,
            localDeviceId: localDeviceId,
          );

      final inserted = await DatabaseHelper.instance.insertMessageWithReceipt(
        savedMessage,
        deliveryReceipt,
      );

      debugPrint('Delivery receipt persisted: ${deliveryReceipt.id}');

      await sendAck(message.id, senderAddress);

      if (isChatVisible) {
        await markChatAsRead(savedMessage.senderId);
        savedMessage = savedMessage.copyWith(isRead: true);
      }

      unawaited(forwardPendingReceipts());

      if (!inserted) {
        debugPrint('Duplicate message ignored: ${message.id}');
        return true;
      }

      if (!mounted) return true;

      final senderId = savedMessage.senderId;

      if (hiddenContacts.remove(senderId)) {
        unawaited(persistContacts());
      }
      unawaited(notifyForBackgroundMessage());

      final isConversationSelected = selectedPeerId == senderId;

      final isConversationOpen = selectedTab == 0 && isConversationSelected;

      setState(() {
        if (isConversationSelected) {
          if (!conversationMessages.any((item) => item.id == savedMessage.id)) {
            conversationMessages.add(savedMessage);
          }
        }
      });

      if (isConversationOpen) {
        scrollToBottom();
      }

      await loadConversations();
      return true;
    } catch (e) {
      if (mounted) {
        setState(() {
          status = 'Receive error: $e';
        });
      }
      return false;
    }
  }

  // A successful socket write is not proof of delivery. Keep the message
  // retryable until the authenticated hop acknowledgement arrives.
  Future<void> markPacketSent(String messageId, String peerId) async {
    await DatabaseHelper.instance.updateMessageStatus(messageId, 'sent');
    final stored = await DatabaseHelper.instance.getMessageById(messageId);
    if (mounted && stored != null) {
      final index = conversationMessages.indexWhere((m) => m.id == messageId);
      if (index >= 0) {
        setState(() {
          conversationMessages[index] = conversationMessages[index].copyWith(
            status: stored.status,
          );
        });
      }
    }
    await networkLogger.log(
      eventType: NetworkLogEventTypes.queueSent,
      deviceId: localDeviceId,
      messageId: messageId,
      peerId: peerId,
      details: 'Transport accepted; awaiting acknowledgement',
    );
  }

  Future<void> forwardResearchMessage(
    Message message,
    String address,
    String peerId,
  ) async {
    if (peerId == localDeviceId || peerId == message.senderId) return;
    final hops = message.senderId == localDeviceId
        ? message.hopCount
        : message.hopCount + 1;
    if (hops > maxHopCount) return;
    final database = DatabaseHelper.instance;
    // Hop acknowledgements require a verified adjacent peer.
    if (await database.getVerifiedDevicePublicKey(peerId) == null) return;
    if (!forwardingMessageIds.add(message.id)) return;
    try {
      final grant = await database.reserveTransfer(
        message,
        peerId,
        DateTime.now().toUtc(),
      );
      if (grant == null) return;
      final packet = message
          .copyWith(hopCount: hops, copyTokens: grant)
          .toWireJson();
      final sent = await sendPacketToDevice(address, packet);
      if (sent) {
        await markPacketSent(message.id, peerId);
      }
      await networkLogger.log(
        eventType: sent
            ? NetworkLogEventTypes.routingSent
            : NetworkLogEventTypes.routingFailed,
        deviceId: localDeviceId,
        messageId: message.id,
        peerId: peerId,
        hopCount: hops,
        details: '${message.forwardingPolicy.name}, grant=$grant',
      );
    } finally {
      forwardingMessageIds.remove(message.id);
    }
  }

  final Map<String, DateTime> sprayAttempts = {};

  Future<String> sprayMac(
    Map<String, dynamic> packet,
    String sender,
    String receiver,
    String peerId,
  ) async {
    final key = publicKeysByDeviceId[peerId];
    if (key == null) throw StateError('Missing peer key');
    final secret = await KeyManagementService.instance
        .deriveControlAuthenticationKey(
          remotePublicKey: key,
          purpose: 'spray-v1',
          senderId: sender,
          receiverId: receiver,
        );
    final mac = await Hmac.sha256().calculateMac(
      utf8.encode(jsonEncode(packet)),
      secretKey: secret,
    );
    return base64Encode(mac.bytes);
  }

  Future<bool> sendSprayPacket(
    String address,
    String peerId,
    Map<String, dynamic> packet,
  ) async {
    final mac = await sprayMac(packet, localDeviceId, peerId, peerId);
    if (peerIdsByAddress[address] != peerId) return false;
    return sendPacketToDevice(address, jsonEncode({...packet, 'authMac': mac}));
  }

  Future<void> handleSprayPacket(
    Map<String, dynamic> data,
    String address,
  ) async {
    final peerId = peerIdsByAddress[address];
    if (peerId == null ||
        !connectedAddresses.contains(address) ||
        data['senderDeviceId'] != peerId ||
        data['receiverDeviceId'] != localDeviceId) {
      return;
    }
    final supplied = data['authMac'];
    if (supplied is! String) return;
    final packet = Map<String, dynamic>.from(data)..remove('authMac');
    final expected = await sprayMac(packet, peerId, localDeviceId, peerId);
    if (supplied.length != expected.length) return;
    var diff = 0;
    for (var i = 0; i < expected.length; i++) {
      diff |= supplied.codeUnitAt(i) ^ expected.codeUnitAt(i);
    }
    if (diff != 0 || peerIdsByAddress[address] != peerId) return;
    final database = DatabaseHelper.instance;
    if (packet['type'] == SprayTransfer.packetType) {
      final transfer = SprayTransfer.fromWireJson(jsonEncode(packet));
      final result = await database.acceptSprayTransfer(
        transfer: transfer,
        localDeviceId: localDeviceId,
        connectedPeerId: peerId,
        now: DateTime.now().toUtc(),
      );
      if (result == SprayReceiveResult.rejected) return;
      await sendSprayPacket(
        address,
        peerId,
        SprayTransferAck.forAcceptedTransfer(transfer).toJson(),
      );
      debugPrint('[SPRAY] ${transfer.transferId}: $result');
      unawaited(retryPendingMessages());
    } else {
      final ack = SprayTransferAck.fromWireJson(jsonEncode(packet));
      final reservation = await database.reserveSprayTransfer(
        messageId: ack.messageId,
        peerDeviceId: peerId,
        localDeviceId: localDeviceId,
        now: DateTime.now().toUtc(),
        existingOnly: true,
      );
      if (reservation == null ||
          !ack.matchesReservation(
            reservation: reservation,
            localDeviceId: localDeviceId,
            connectedPeerId: peerId,
          )) {
        return;
      }
      await database.confirmSprayTransfer(
        messageId: ack.messageId,
        peerDeviceId: peerId,
        transferId: ack.transferId,
        now: DateTime.now().toUtc(),
      );
      debugPrint('[SPRAY] Confirmed ${ack.transferId}');
    }
  }

  Future<void> forwardMessagesToPeer(String address) async {
    final peerId = peerIdsByAddress[address];
    if (peerId == null || !connectedAddresses.contains(address)) return;
    final database = DatabaseHelper.instance;
    final now = DateTime.now().toUtc();
    sprayAttempts.removeWhere(
      (_, time) => now.difference(time) > const Duration(minutes: 5),
    );
    final messages = await database.getRetryableMessages(now);
    for (final message in messages) {
      if (!mounted ||
          peerIdsByAddress[address] != peerId ||
          !connectedAddresses.contains(address)) {
        break;
      }
      if (!message.isEndToEndEncrypted ||
          message.receiverId == localDeviceId ||
          message.hopCount >= maxHopCount) {
        continue;
      }
      final direct = message.receiverId == peerId;
      if (!direct &&
          (!message.hasAuthenticatedMetadata ||
              message.senderId == peerId ||
              !publicKeysByDeviceId.containsKey(peerId))) {
        continue;
      }
      if (!direct && findAddressByDeviceId(message.receiverId) != null) {
        continue;
      }
      final isSpray =
          message.forwardingPolicy == ForwardingPolicy.binarySprayAndWait;
      if (!isSpray && message.forwardingPolicy != ForwardingPolicy.direct) {
        await forwardResearchMessage(message, address, peerId);
        continue;
      }
      if (!isSpray &&
          !direct &&
          findNextHopAddress(message.receiverId) != address) {
        continue;
      }
      final attemptKey = '${message.id}:$peerId';
      final previous = sprayAttempts[attemptKey];
      if (previous != null &&
          now.difference(previous) < const Duration(seconds: 15)) {
        continue;
      }
      if (!forwardingMessageIds.add(message.id)) continue;
      try {
        if (direct || !isSpray) {
          if (!message.isRetryDue(now) ||
              (isSpray && message.copiesRemaining < 1)) {
            continue;
          }
          if (!await database.recordMessageAttempt(message.id, now)) continue;
          sprayAttempts[attemptKey] = now;
          final hops = message.senderId == localDeviceId
              ? message.hopCount
              : message.hopCount + 1;
          final sent = await sendPacketToDevice(
            address,
            message.copyWith(hopCount: hops).toWireJson(),
          );
          if (sent) await markPacketSent(message.id, peerId);
        } else {
          final reservation = await database.reserveSprayTransfer(
            messageId: message.id,
            peerDeviceId: peerId,
            localDeviceId: localDeviceId,
            now: now,
          );
          if (reservation == null) continue;
          final transfer = SprayTransfer.fromReservation(
            reservation: reservation,
            localDeviceId: localDeviceId,
            message: message,
          );
          sprayAttempts[attemptKey] = now;
          await sendSprayPacket(address, peerId, transfer.toJson());
          debugPrint('[SPRAY] Sent ${transfer.transferId} to $peerId');
        }
      } catch (error) {
        debugPrint('[SPRAY] Forward error: $error');
      } finally {
        forwardingMessageIds.remove(message.id);
      }
    }
  }

  Future<void> migrateLegacyOutgoingMessages({String? onlyPeerId}) async {
    if (localDeviceId.isEmpty) return;

    final database = DatabaseHelper.instance;
    final messages = await database.getLegacyOutgoingMessages(localDeviceId);

    for (final message in messages) {
      if (onlyPeerId != null && message.receiverId != onlyPeerId) continue;
      if (!migratingMessageIds.add(message.id)) continue;
      if (message.text.trim().isEmpty) {
        await database.markMessageFailed(message.id);
        migratingMessageIds.remove(message.id);
        continue;
      }

      try {
        final encrypted = await endToEndEncryptionService.encryptForPeer(
          plaintext: message.text,
          localDeviceId: localDeviceId,
          receiverId: message.receiverId,
          messageId: message.id,
          createdAt: message.createdAt,
        );
        await database.updateEncryptedPayload(
          message.id,
          jsonEncode(encrypted),
        );
        debugPrint('Migrated queued message to E2EE: ${message.id}');
      } on StateError {
        // Leave queued messages intact until the peer key is verified.
      } finally {
        migratingMessageIds.remove(message.id);
      }
    }
  }

  Future<void> retryPendingMessages() async {
    if (!mounted || retryingMessages || localDeviceId.isEmpty) return;

    retryingMessages = true;
    try {
      final expiredCount = await DatabaseHelper.instance.expireOverdueMessages(
        DateTime.now().toUtc(),
      );
      if (expiredCount > 0) {
        await networkLogger.log(
          eventType: NetworkLogEventTypes.queueExpired,
          deviceId: localDeviceId,
          details: '$expiredCount overdue message(s) expired',
        );
      }
      final now = DateTime.now().toUtc();
      if (lastCleanupAt == null ||
          now.difference(lastCleanupAt!) >= const Duration(hours: 1)) {
        final removed = await DatabaseHelper.instance.cleanExpiredData(
          localDeviceId,
          now,
        );
        lastCleanupAt = now;
        await networkLogger.log(
          eventType: NetworkLogEventTypes.storageCleanup,
          deviceId: localDeviceId,
          details: '$removed expired relay copies removed',
        );
      }
      await migrateLegacyOutgoingMessages();
      for (final address in List<String>.from(connectedAddresses)) {
        if (!mounted) break;
        if (peerIdsByAddress[address] == null) continue;
        await forwardMessagesToPeer(address);
      }
      await loadConversations();
    } catch (error) {
      debugPrint('Message retry error: $error');
    } finally {
      retryingMessages = false;
    }
  }

  Future<void> forwardReceiptsToPeer(String address) async {
    final peerId = peerIdsByAddress[address];
    if (peerId == null ||
        !connectedAddresses.contains(address) ||
        !publicKeysByDeviceId.containsKey(peerId)) {
      return;
    }
    final database = DatabaseHelper.instance;
    final receipts = await database.getPendingReceipts();
    for (final receipt in receipts) {
      if (!mounted ||
          peerIdsByAddress[address] != peerId ||
          !connectedAddresses.contains(address)) {
        break;
      }
      if (!receipt.isAuthenticated ||
          receipt.receiverId == localDeviceId ||
          receipt.senderId == peerId ||
          receipt.hopCount >= maxHopCount) {
        continue;
      }
      final direct = receipt.receiverId == peerId;
      if (!direct &&
          (receipt.hopCount >= maxHopCount - 1 ||
              findAddressByDeviceId(receipt.receiverId) != null)) {
        continue;
      }
      if (!await database.reserveReceiptAttempt(receipt, peerId)) continue;
      final packet = receipt.toJson();
      packet['hop_count'] = receipt.hopCount + 1;
      try {
        await sendReceiptHop(address, peerId, packet);
        debugPrint('[RECEIPT] Attempt ${receipt.id} to $peerId');
      } catch (error) {
        debugPrint('[RECEIPT] Send error: $error');
      }
    }
  }

  Future<void> forwardPendingReceipts() async {
    if (!mounted ||
        forwardingReceipts ||
        localDeviceId.isEmpty ||
        connectedAddresses.isEmpty) {
      return;
    }

    forwardingReceipts = true;

    try {
      final addresses = List<String>.from(connectedAddresses);

      for (final address in addresses) {
        if (!mounted) {
          break;
        }

        if (peerIdsByAddress[address] == null) {
          continue;
        }

        await forwardReceiptsToPeer(address);
      }
    } catch (e) {
      debugPrint('Receipt forwarding error: $e');
    } finally {
      forwardingReceipts = false;
    }
  }

  Future<void> handleIncomingPacket(String raw, String senderAddress) async {
    try {
      final data = jsonDecode(raw);

      if (data is! Map<String, dynamic>) {
        return;
      }

      final packetType = data['type'];

      if (packetType == 'public_keys') {
        await handleIncomingPublicKeys(data, senderAddress);

        return;
      }

      if (packetType == 'delivery_ack' || packetType == 'read_ack') {
        await handleIncomingReceipt(data, senderAddress);
        return;
      }

      if (packetType == 'receipt_ack') {
        await handleReceiptAck(data, senderAddress);
        return;
      }

      networkLogger.log(
        eventType: 'RECEIVE',
        deviceId: localDeviceId,
        peerId: peerIdsByAddress[senderAddress],
        messageId: data['messageId']?.toString(),
        hopCount: (data['hopCount'] as num?)?.toInt(),
        details: 'Packet type: $packetType; from: $senderAddress',
      );

      if (packetType == 'routes') {
        final updatedRoutes = routingService.processRoutePacket(
          senderAddress: senderAddress,
          senderDeviceId: data['deviceId'] is String
              ? data['deviceId'] as String
              : null,
          receivedRoutes: data['routes'],
          localDeviceId: localDeviceId,
          peerIdsByAddress: peerIdsByAddress,
          knownRoutes: reachablePeers,
          connectedAddresses: connectedAddresses,
          maxHopCount: maxHopCount,
        );

        if (updatedRoutes == null) {
          debugPrint('Invalid ROUTES packet');
          return;
        }

        bool routesChanged = updatedRoutes.length != reachablePeers.length;

        if (!routesChanged) {
          for (final entry in updatedRoutes.entries) {
            final oldRoute = reachablePeers[entry.key];
            final newRoute = entry.value;

            if (oldRoute == null ||
                oldRoute.nextHopAddress != newRoute.nextHopAddress ||
                oldRoute.hopCount != newRoute.hopCount) {
              routesChanged = true;
              break;
            }
          }
        }

        if (!routesChanged || !mounted) {
          return;
        }

        setState(() {
          reachablePeers
            ..clear()
            ..addAll(updatedRoutes);
        });

        debugPrint('Routing table updated:');

        for (final route in reachablePeers.values) {
          debugPrint(
            '${route.destinationId} -> '
            '${route.nextHopAddress} '
            '(${route.hopCount} hops)',
          );
        }

        broadcastRoutes();

        for (final address in List<String>.from(connectedAddresses)) {
          if (peerIdsByAddress[address] != null) {
            forwardMessagesToPeer(address);
          }
        }

        unawaited(forwardPendingReceipts());

        return;
      }

      if (!mounted ||
          localDeviceId.isEmpty ||
          !connectedAddresses.contains(senderAddress)) {
        return;
      }

      final isNewPeer = peerIdsByAddress[senderAddress] == null;

      if (packetType == 'hello') {
        final receivedDeviceId = data['deviceId'];

        debugPrint('[HELLO] Received from $senderAddress');
        debugPrint('[HELLO] Peer ID: $receivedDeviceId');
        debugPrint(
          '[HELLO] Public key present: ${data.containsKey('publicKey')}',
        );

        if (receivedDeviceId is String &&
            receivedDeviceId.isNotEmpty &&
            receivedDeviceId != localDeviceId) {
          setState(() {
            peerIdsByAddress[senderAddress] = receivedDeviceId;
            status = 'Peer UUID received from $senderAddress';
          });
          if (data.containsKey('publicKey')) {
            final accepted = await rememberPeerPublicKey(
              receivedDeviceId,
              data['publicKey'],
            );

            if (!mounted ||
                !connectedAddresses.contains(senderAddress) ||
                peerIdsByAddress[senderAddress] != receivedDeviceId) {
              return;
            }

            if (!accepted) {
              peerIdsByAddress.remove(senderAddress);
              debugPrint('HELLO public key rejected: $receivedDeviceId');
              return;
            }
          }

          if (isNewPeer) {
            await sendHello(senderAddress);
          }

          forwardMessagesToPeer(senderAddress);

          broadcastRoutes();

          unawaited(forwardPendingReceipts());

          unawaited(broadcastPublicKeys());
        }

        return;
      }

      if (packetType == SprayTransfer.packetType ||
          packetType == SprayTransferAck.packetType) {
        await handleSprayPacket(data, senderAddress);
        return;
      }

      if (packetType == 'ack') {
        final messageId = data['messageId'];
        final senderDeviceId = data['deviceId'];
        final peerId = peerIdsByAddress[senderAddress];

        if (messageId is String && senderDeviceId is String && peerId != null) {
          final authenticated = await ReceiptAuthenticationService.instance
              .verifyHopAck(
                packet: data,
                localDeviceId: localDeviceId,
                peerId: peerId,
              );
          await networkLogger.log(
            eventType: authenticated
                ? NetworkLogEventTypes.ackVerified
                : NetworkLogEventTypes.ackRejected,
            deviceId: localDeviceId,
            messageId: messageId,
            peerId: peerId,
            details: authenticated
                ? 'Hop acknowledgement verified'
                : 'Hop acknowledgement authentication failed',
          );
          if (authenticated) {
            await handleAck(messageId, senderDeviceId, senderAddress);
          } else {
            debugPrint('ACK rejected: authentication failed');
          }
        }

        return;
      }

      if (packetType == 'chat') {
        final message = Message.fromWireJson(raw);
        final now = DateTime.now().toUtc();
        if (!message.expiresAt.isAfter(now) ||
            message.createdAt.toUtc().isAfter(
              now.add(const Duration(minutes: 5)),
            ) ||
            message.hopCount < 0 ||
            message.hopCount > maxHopCount) {
          debugPrint('Expired or invalid chat packet rejected');
          return;
        }

        if (message.receiverId == localDeviceId) {
          if (message.hopCount >= 0 &&
              message.hopCount <= maxHopCount &&
              message.expiresAt.isAfter(DateTime.now().toUtc())) {
            await saveReceivedJsonMessage(message, senderAddress);
          }
        } else {
          if (message.forwardingPolicy == ForwardingPolicy.binarySprayAndWait ||
              !message.hasAuthenticatedMetadata ||
              message.senderId == localDeviceId ||
              message.hopCount >= maxHopCount) {
            return;
          }
          final peerId = peerIdsByAddress[senderAddress];
          if (peerId == null ||
              await DatabaseHelper.instance.getVerifiedDevicePublicKey(
                    peerId,
                  ) ==
                  null) {
            return;
          }
          final db = DatabaseHelper.instance;
          final existing = await db.getMessageById(message.id);
          if (existing != null) {
            if (existing.senderId != message.senderId ||
                existing.receiverId != message.receiverId ||
                existing.encryptedPayload != message.encryptedPayload ||
                existing.forwardingPolicy != message.forwardingPolicy) {
              return;
            }
          } else {
            final inserted = await db.insertMessage(
              message.copyWith(text: '', status: 'pending', isRead: true),
            );
            if (!inserted) return;
          }
          await sendAck(message.id, senderAddress);
          unawaited(retryPendingMessages());
        }

        return;
      }
    } catch (e) {
      if (!mounted) return;
      setState(() {
        status = 'Invalid packet: $e';
      });
    }
  }

  Future<void> handleIncomingReceipt(
    Map<String, dynamic> data,
    String senderAddress,
  ) async {
    try {
      final peerId = peerIdsByAddress[senderAddress];

      if (localDeviceId.isEmpty ||
          !connectedAddresses.contains(senderAddress) ||
          peerId == null ||
          peerId.isEmpty) {
        debugPrint('Receipt rejected: unknown peer');
        return;
      }

      if (!await verifyReceiptHop(data, senderAddress)) return;
      final receipt = Receipt.fromJson(data);
      final now = DateTime.now().toUtc();
      if (receipt.createdAt.isBefore(now.subtract(const Duration(hours: 48))) ||
          receipt.createdAt.isAfter(now.add(const Duration(minutes: 5)))) {
        return;
      }

      if (receipt.type != 'delivery_ack' && receipt.type != 'read_ack') {
        debugPrint('Receipt rejected: invalid type');
        return;
      }

      if (!receipt.isAuthenticated) {
        debugPrint('Receipt rejected: missing or unsupported authentication');
        return;
      }

      if (data['id'] != receipt.id ||
          receipt.messageId.isEmpty ||
          receipt.senderId.isEmpty ||
          receipt.receiverId.isEmpty ||
          receipt.senderId == receipt.receiverId) {
        debugPrint('Receipt rejected: invalid fields');
        return;
      }

      if (receipt.hopCount < 1 || receipt.hopCount > maxHopCount) {
        debugPrint('Receipt rejected: invalid hop count');
        return;
      }

      if (receipt.senderId == localDeviceId) {
        debugPrint('Receipt rejected: routing loop');
        return;
      }

      if (receipt.receiverId == localDeviceId) {
        final authenticated = await ReceiptAuthenticationService.instance
            .verify(receipt: receipt, localDeviceId: localDeviceId);
        if (!authenticated) {
          debugPrint('Receipt rejected: authentication failed');
          return;
        }

        final updatedMessage = await DatabaseHelper.instance
            .processFinalReceipt(receipt, localDeviceId);

        if (updatedMessage == null) {
          debugPrint('Final receipt rejected: ${receipt.id}');
          return;
        }

        if (mounted) {
          final index = conversationMessages.indexWhere(
            (item) => item.id == updatedMessage.id,
          );

          if (index != -1) {
            const statusRanks = Message.statusRanks;

            final currentRank =
                statusRanks[conversationMessages[index].status] ?? -1;

            final updatedRank = statusRanks[updatedMessage.status] ?? -1;

            if (updatedRank > currentRank) {
              setState(() {
                conversationMessages[index] = conversationMessages[index]
                    .copyWith(status: updatedMessage.status);
              });
            }
          }
        }

        debugPrint(
          'Final receipt processed: ${receipt.id}, '
          'message status: ${updatedMessage.status}',
        );

        await sendReceiptAck(receipt.id, senderAddress);

        return;
      }

      final inserted = await DatabaseHelper.instance.insertReceipt(receipt);

      if (inserted) {
        debugPrint('Relay receipt saved: ${receipt.id}');
      } else {
        debugPrint('Duplicate receipt: ${receipt.id}');
      }

      await sendReceiptAck(receipt.id, senderAddress);

      unawaited(forwardPendingReceipts());
    } catch (e) {
      debugPrint('Receipt processing error: $e');
    }
  }

  void handleBluetoothEvent(dynamic event) {
    if (!mounted || event is! Map) return;

    final type = event['type']?.toString();
    final value = event['value']?.toString() ?? '';

    if (type == 'bluetoothPermissionResult') {
      if (value == 'true') {
        unawaited(startAutomaticDiscovery(requestPermission: false));
      } else {
        setState(() {
          status = 'Bluetooth permissions denied';
        });
      }

      return;
    }

    if (type == 'blePeerDiscovered') {
      final address = event['address']?.toString() ?? '';
      final rssi = int.tryParse(value);

      if (address.isEmpty || rssi == null || !mounted) {
        return;
      }

      setState(() {
        nearbyMeshPeers[address] = rssi;
      });

      debugPrint('[BLE] Nearby mesh peer: $address, RSSI: $rssi');

      return;
    }

    if (type == 'error') {
      debugPrint('[BLUETOOTH ERROR] $value');

      setState(() {
        status = value;
      });

      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(value)));

      return;
    }

    if (type == 'deviceFound') {
      final rawDevice = event['value'];

      if (rawDevice is Map) {
        final device = BluetoothDeviceInfo.fromMap(rawDevice);

        if (device.address.isNotEmpty) {
          setState(() {
            discoveredDevices.removeWhere(
              (existing) => existing.address == device.address,
            );

            discoveredDevices.add(device);
          });
        }
      }

      return;
    }

    if (type == 'discoveryFinished') {
      setState(() {
        isScanning = false;
        status = 'Discovery finished';
      });

      return;
    }

    if (type == 'peerConnected') {
      final address = event['address']?.toString() ?? '';

      if (address.isEmpty) return;

      setState(() {
        if (!connectedAddresses.contains(address)) {
          connectedAddresses.add(address);
        }

        connectionStatus = 'Connected (${connectedAddresses.length})';
      });

      debugPrint('[HELLO] Peer connected: $address');

      networkLogger.log(
        eventType: 'CONNECT',
        deviceId: localDeviceId,
        peerId: peerIdsByAddress[address],
        details: 'Bluetooth connected: $address',
      );

      if (localDeviceId.isNotEmpty) {
        unawaited(sendHello(address));
      }

      return;
    }

    if (type == 'peerDisconnected') {
      final address = event['address']?.toString() ?? '';
      final disconnectedPeerId = peerIdsByAddress[address];

      if (address.isNotEmpty) {
        setState(() {
          peerIdsByAddress.remove(address);

          reachablePeers.removeWhere(
            (deviceId, route) => route.nextHopAddress == address,
          );

          connectedAddresses.remove(address);
          helloInProgress.remove(address);
          nearbyMeshPeers.remove(address);

          connectionStatus = connectedAddresses.isEmpty
              ? 'Disconnected'
              : 'Connected (${connectedAddresses.length})';
        });
      }

      networkLogger.log(
        eventType: 'DISCONNECT',
        deviceId: localDeviceId,
        peerId: disconnectedPeerId,
        details: 'Bluetooth disconnected: $address',
      );

      loadConnectedDevices().then((_) {
        if (mounted) {
          broadcastRoutes();
        }
      });

      return;
    }

    if (type == 'peersChanged') {
      loadConnectedDevices();
      return;
    }

    if (type == 'status') {
      setState(() {
        connectionStatus = value;
      });
    } else if (type == 'message') {
      final senderAddress = event['address']?.toString() ?? '';

      if (senderAddress.isNotEmpty) {
        handleIncomingPacket(value, senderAddress);
      }
    }
  }

  void clearPeerIds() {
    if (!mounted) return;

    setState(() {
      peerIdsByAddress.clear();
    });
  }

  void scrollToBottom() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!scrollController.hasClients) return;

      scrollController.animateTo(
        scrollController.position.maxScrollExtent,
        duration: const Duration(milliseconds: 250),
        curve: Curves.easeOut,
      );
    });
  }

  Future<void> callKotlin(String method) async {
    try {
      final result = await bluetoothService.invokeString(method);

      if (!mounted) return;

      setState(() {
        status = result ?? 'No response';
      });
    } on PlatformException catch (e) {
      if (!mounted) return;

      setState(() {
        status = 'Error: ${e.message}';
      });
    }
  }

  Future<void> scanNearbyDevices() async {
    if (isScanning) return;

    setState(() {
      discoveredDevices.clear();
      isScanning = true;
      status = 'Scanning nearby devices...';
    });

    try {
      final result = await bluetoothService.startDiscovery();

      if (!mounted) return;

      setState(() {
        status = result ?? 'Unknown discovery status';

        if (result != 'Discovery started') {
          isScanning = false;
        }
      });
    } on PlatformException catch (e) {
      if (!mounted) return;

      setState(() {
        isScanning = false;
        status = 'Discovery error: ${e.message}';
      });
    }
  }

  Future<void> loadPairedDevices() async {
    try {
      final result = await bluetoothService.getPairedDevices();

      if (!mounted) return;

      setState(() {
        pairedDevices = (result ?? [])
            .map(
              (item) => BluetoothDeviceInfo.fromMap(
                Map<dynamic, dynamic>.from(item as Map),
              ),
            )
            .toList();

        status = 'Found ${pairedDevices.length} paired devices';
      });
    } on PlatformException catch (e) {
      if (!mounted) return;

      setState(() {
        status = 'Error: ${e.message}';
      });
    }
  }

  Future<void> loadConnectedDevices() async {
    try {
      final result = await bluetoothService.getConnectedDevices();

      if (!mounted) return;

      setState(() {
        connectedAddresses = (result ?? [])
            .map((item) => Map<dynamic, dynamic>.from(item as Map))
            .map((item) => item['address']?.toString() ?? '')
            .where((address) => address.isNotEmpty)
            .toList();

        connectionStatus = connectedAddresses.isEmpty
            ? 'Disconnected'
            : 'Connected (${connectedAddresses.length})';
      });
    } on PlatformException catch (e) {
      if (!mounted) return;

      setState(() {
        status = 'Connection list error: ${e.message}';
      });
    }
  }

  Future<void> connectToDevice(String address) async {
    try {
      final result = await bluetoothService.connectToDevice(address);

      if (!mounted) return;

      setState(() {
        status = result ?? 'No response';
      });
    } on PlatformException catch (e) {
      if (!mounted) return;

      setState(() {
        status = 'Error: ${e.message}';
      });
    }
  }

  Future<void> disconnectFromDevice(String address) async {
    try {
      final result = await bluetoothService.disconnectDevice(address);

      if (!mounted) return;

      setState(() {
        status = result ?? 'Device disconnected';
      });

      await loadConnectedDevices();
    } on PlatformException catch (e) {
      if (!mounted) return;

      setState(() {
        status = 'Disconnect error: ${e.message}';
      });
    }
  }

  Future<void> refreshConnectionStatus() async {
    try {
      final result = await bluetoothService.getConnectionStatus();

      if (!mounted) return;

      setState(() {
        connectionStatus = result ?? 'Unknown';
      });
    } on PlatformException catch (e) {
      if (!mounted) return;

      setState(() {
        connectionStatus = 'Error: ${e.message}';
      });
    }
  }

  String? findAddressByDeviceId(String deviceId) {
    return routingService.findDirectAddress(
      deviceId: deviceId,
      peerIdsByAddress: peerIdsByAddress,
      connectedAddresses: connectedAddresses,
    );
  }

  String? findNextHopAddress(String destinationId) {
    final directAddress = findAddressByDeviceId(destinationId);

    if (directAddress != null) {
      return directAddress;
    }

    final route = reachablePeers[destinationId];

    if (route == null) {
      return null;
    }

    if (!connectedAddresses.contains(route.nextHopAddress)) {
      return null;
    }

    return route.nextHopAddress;
  }

  Future<void> loadConversations() async {
    if (!mounted || localDeviceId.isEmpty) return;

    final loadVersion = ++conversationLoadVersion;

    if (conversationPeerIds.isEmpty) {
      setState(() {
        loadingConversations = true;
      });
    }

    try {
      final historyPeerIds = await DatabaseHelper.instance
          .getConversationPeerIds(localDeviceId);
      final peerIds = <String>{
        ...historyPeerIds,
        ...savedContacts,
      }.where((id) => !hiddenContacts.contains(id)).toList();

      final lastMessages = <String, Message?>{};

      for (final peerId in peerIds) {
        lastMessages[peerId] = await DatabaseHelper.instance
            .getLastConversationMessage(localDeviceId, peerId);
        if (hiddenMessages.contains(lastMessages[peerId]?.id)) {
          final history = await DatabaseHelper.instance.getConversation(
            localDeviceId,
            peerId,
          );
          final visible = history.where((m) => !hiddenMessages.contains(m.id));
          lastMessages[peerId] = visible.isEmpty ? null : visible.last;
        }
      }

      final unreadCounts = await DatabaseHelper.instance.getUnreadCounts(
        localDeviceId,
      );

      if (!mounted || loadVersion != conversationLoadVersion) {
        return;
      }

      setState(() {
        conversationPeerIds = peerIds;
        lastMessagesByPeer = lastMessages;

        unreadMessagesByPeer
          ..clear()
          ..addAll(unreadCounts);

        loadingConversations = false;
      });
    } catch (e) {
      if (!mounted || loadVersion != conversationLoadVersion) {
        return;
      }

      setState(() {
        loadingConversations = false;
        status = 'Failed to load conversations: $e';
      });
    }
  }

  Future<void> startAutomaticServer() async {
    try {
      final bluetoothStatus = await bluetoothService.invokeString(
        'checkBluetooth',
      );

      if (bluetoothStatus != 'Bluetooth is ON') {
        debugPrint('[AUTO] Server not started: $bluetoothStatus');
        return;
      }

      final result = await bluetoothService.invokeString('startServer');

      debugPrint('[AUTO] Server result: $result');

      if (!mounted) return;

      setState(() {
        status = result ?? 'Unknown server status';
      });
    } catch (e) {
      debugPrint('[AUTO] Server error: $e');
    }
  }

  Future<void> initializeDeviceIdentity() async {
    try {
      final id = await DeviceIdentity.getOrCreateDeviceId();

      final savedPublicKeys = await DatabaseHelper.instance
          .getAllDevicePublicKeys();

      if (!mounted) return;

      savedPublicKeys.remove(id);

      publicKeysByDeviceId.addAll(savedPublicKeys);

      debugPrint('Loaded public keys: ${publicKeysByDeviceId.length}');

      setState(() {
        localDeviceId = id;
      });

      if (kDebugMode) {
        final fingerprint = await KeyManagementService.instance
            .getLocalFingerprint(id);

        debugPrint('LOCAL DEVICE ID: $id');
        debugPrint('LOCAL FINGERPRINT: $fingerprint');
      }

      await DatabaseHelper.instance.migrateLegacySenderId(id);
      await loadConversations();
      await startAutomaticServer();
      await startAutomaticDiscovery();

      if (kDebugMode) {
        await debugVerifyPeer();
      }

      if (isConnected) {
        for (final address in connectedAddresses) {
          await sendHello(address);
        }
      }
    } catch (e) {
      if (!mounted) return;
      setState(() {
        status = 'Device identity error: $e';
      });
    }
  }

  Future<void> showPeerSecurityDialog(String peerId) async {
    if (localDeviceId.isEmpty || peerId.isEmpty) return;

    try {
      final verification = KeyVerificationService.instance;
      final localFingerprint = await KeyManagementService.instance
          .getLocalFingerprint(localDeviceId);
      final peerFingerprint = await verification.getPeerFingerprint(peerId);
      final isVerified = await verification.isPeerVerified(peerId);

      if (!mounted) return;

      await showDialog<void>(
        context: context,
        builder: (dialogContext) => AlertDialog(
          title: const Text('End-to-end encryption'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  isVerified ? 'This peer key is verified on this device.' : 'Verify the peer key before sending encrypted messages.',
                ),
                const SizedBox(height: 16),
                const Text(
                  'This device fingerprint',
                  style: TextStyle(fontWeight: FontWeight.w600),
                ),
                const SizedBox(height: 4),
                SelectableText(localFingerprint),
                const SizedBox(height: 12),
                const Text(
                  'Peer fingerprint',
                  style: TextStyle(fontWeight: FontWeight.w600),
                ),
                const SizedBox(height: 4),
                SelectableText(peerFingerprint ?? 'Not received yet'),
                const SizedBox(height: 12),
                const Text(
                  'Compare the peer fingerprint above with the “This device” '
                  'fingerprint shown on the peer’s phone, using an in-person '
                  'or otherwise trusted channel. Confirm separately on both '
                  'phones.',
                  style: TextStyle(fontSize: 12),
                ),
              ],
            ),
          ),
          actions: [
            if (isVerified)
              TextButton(
                onPressed: () async {
                  await verification.revokeVerification(peerId);
                  if (dialogContext.mounted) Navigator.pop(dialogContext);
                  if (mounted) {
                    ScaffoldMessenger.of(context).showSnackBar(
                      const SnackBar(content: Text('Peer key trust removed')),
                    );
                  }
                },
                child: const Text('Remove trust'),
              )
            else if (peerFingerprint != null)
              FilledButton(
                onPressed: () async {
                  final trusted = await verification.verifyPeer(
                    deviceId: peerId,
                    trustedFingerprint: peerFingerprint,
                  );
                  if (dialogContext.mounted) Navigator.pop(dialogContext);
                  if (!mounted) return;
                  ScaffoldMessenger.of(context).showSnackBar(
                    SnackBar(
                      content: Text(
                        trusted
                            ? 'Peer key verified'
                            : 'Peer key verification failed',
                      ),
                    ),
                  );
                  if (trusted) {
                    setState(() {
                      status = 'E2EE key verified for $peerId';
                    });
                    await migrateLegacyOutgoingMessages(onlyPeerId: peerId);
                    final nextHop = findNextHopAddress(peerId);
                    if (nextHop != null) {
                      await forwardMessagesToPeer(nextHop);
                    }
                  }
                },
                child: const Text('I compared the fingerprints'),
              ),
            TextButton(
              onPressed: () => Navigator.pop(dialogContext),
              child: const Text('Close'),
            ),
          ],
        ),
      );
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Could not load peer security details: $error')),
      );
    }
  }

  Future<void> debugVerifyPeer() async {
    if (!kDebugMode) return;

    const deviceId = String.fromEnvironment('VERIFY_PEER_ID');

    const trustedFingerprint = String.fromEnvironment(
      'VERIFY_PEER_FINGERPRINT',
    );

    if (deviceId.isEmpty || trustedFingerprint.isEmpty) {
      return;
    }

    if (deviceId == localDeviceId) {
      debugPrint('Cannot verify own device');
      return;
    }

    try {
      final service = KeyVerificationService.instance;

      final verified = await service.verifyPeer(
        deviceId: deviceId,
        trustedFingerprint: trustedFingerprint,
      );

      debugPrint('VERIFICATION RESULT: $verified');

      debugPrint('VERIFICATION DEVICE: $deviceId');

      final savedStatus = await service.isPeerVerified(deviceId);

      debugPrint('SAVED VERIFICATION STATUS: $savedStatus');
    } catch (e) {
      debugPrint('Verification error: $e');
    }
  }

  Future<void> markChatAsRead(String peerId) async {
    if (!mounted || localDeviceId.isEmpty) return;

    try {
      final database = DatabaseHelper.instance;
      final unreadMessages = await database.getUnreadMessages(
        localDeviceId,
        peerId,
      );

      final readReceipts = <Receipt>[];
      for (final message in unreadMessages) {
        final receipt = Receipt(
          messageId: message.id,
          type: 'read_ack',
          senderId: localDeviceId,
          receiverId: peerId,
          createdAt: DateTime.now().toUtc(),
        );
        try {
          readReceipts.add(
            await ReceiptAuthenticationService.instance.authenticate(
              receipt: receipt,
              localDeviceId: localDeviceId,
            ),
          );
        } catch (error) {
          debugPrint('Could not authenticate read receipt: $error');
        }
      }

      await database.markMessagesAsRead(
        localDeviceId,
        peerId,
        unreadMessages.map((message) => message.id).toList(),
        readReceipts,
      );

      unawaited(forwardPendingReceipts());

      if (!mounted) return;

      setState(() {
        unreadMessagesByPeer.remove(peerId);

        if (selectedPeerId == peerId) {
          conversationMessages = conversationMessages.map((message) {
            if (message.senderId == peerId &&
                message.receiverId == localDeviceId) {
              return message.copyWith(isRead: true);
            }

            return message;
          }).toList();
        }
      });

      await loadConversations();
    } catch (e) {
      debugPrint('Failed to mark chat as read: $e');
    }
  }

  Future<void> openConversation(String peerId) async {
    if (hiddenContacts.contains(peerId)) {
      setState(() => hiddenContacts.remove(peerId));
      unawaited(persistContacts());
    }
    messageController.clear();

    setState(() {
      selectedTab = 0;
      selectedPeerId = peerId;
      conversationMessages = [];
      loadingMessages = true;
    });

    try {
      final savedMessages = await DatabaseHelper.instance.getConversation(
        localDeviceId,
        peerId,
      );

      if (!mounted || selectedPeerId != peerId) return;

      setState(() {
        final messagesById = <String, Message>{
          for (final message in savedMessages) message.id: message,
          for (final message in conversationMessages) message.id: message,
        };

        conversationMessages =
            messagesById.values
                .where((m) => !hiddenMessages.contains(m.id))
                .toList()
              ..sort((a, b) => a.createdAt.compareTo(b.createdAt));

        loadingMessages = false;
      });

      scrollToBottom();

      if (selectedTab == 0) {
        await markChatAsRead(peerId);
      }
    } catch (e) {
      if (!mounted || selectedPeerId != peerId) return;

      setState(() {
        loadingMessages = false;
        status = 'Failed to load conversation: $e';
      });
    }
  }

  Future<String> encryptOutgoingMessage({
    required String text,
    required String receiverId,
    required String messageId,
    required DateTime createdAt,
  }) async {
    final encrypted = await endToEndEncryptionService.encryptForPeer(
      plaintext: text,
      localDeviceId: localDeviceId,
      receiverId: receiverId,
      messageId: messageId,
      createdAt: createdAt,
    );
    return jsonEncode(encrypted);
  }

  Future<void> sendConversationMessage() async {
    debugPrint('[CHAT] Send button pressed');
    debugPrint('[CHAT] Selected peer: $selectedPeerId');
    debugPrint('[CHAT] Text length: ${messageController.text.length}');
    debugPrint('[CHAT] Sending: $sending');
    debugPrint('[CHAT] Local ID: $localDeviceId');
    debugPrint('[CHAT] Connected addresses: $connectedAddresses');
    debugPrint('[CHAT] Known peers: $peerIdsByAddress');

    final peerId = selectedPeerId;
    final text = messageController.text.trim();

    if (peerId == null || text.isEmpty || sending || localDeviceId.isEmpty) {
      return;
    }

    setState(() {
      sending = true;
    });

    try {
      final draftMessage = Message.create(
        senderId: localDeviceId,
        receiverId: peerId,
        text: text,
        forwardingPolicy: selectedPolicy,
      );

      final encryptedPayload = await encryptOutgoingMessage(
        text: text,
        receiverId: peerId,
        messageId: draftMessage.id,
        createdAt: draftMessage.createdAt,
      );

      final message = draftMessage.copyWith(encryptedPayload: encryptedPayload);

      final inserted = await DatabaseHelper.instance.insertMessage(message);

      if (!inserted) {
        throw StateError('Failed to save outgoing message');
      }

      await networkLogger.log(
        eventType: NetworkLogEventTypes.queueEnqueued,
        deviceId: localDeviceId,
        messageId: message.id,
        peerId: peerId,
        details: 'Outgoing message persisted locally',
      );

      if (!mounted) return;

      setState(() {
        if (selectedPeerId == peerId) {
          conversationMessages.add(message);
          if (messageController.text.trim() == text) messageController.clear();
        }

        status = 'Message saved';
      });

      if (message.forwardingPolicy == ForwardingPolicy.direct) {
        unawaited(syncOnline());
      }
      await retryPendingMessages();
      if (!mounted) return;
      setState(() {
        status = 'Message queued for opportunistic delivery';
      });

      await loadConversations();
    } catch (e, stackTrace) {
      debugPrint('[CHAT] Send error: $e');
      debugPrintStack(stackTrace: stackTrace);

      if (!mounted) return;

      setState(() {
        status = 'Send error: $e';
      });

      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text('Send error: $e')));
    } finally {
      if (mounted) {
        setState(() {
          sending = false;
        });
      }
    }
  }

  void closeConversation() {
    if (!mounted) return;

    setState(() {
      selectedPeerId = null;
      conversationMessages = [];
    });

    loadConversations();
  }

  void openDevicesTab() {
    if (!mounted) return;
    setState(() {
      selectedTab = 1;
    });
  }

  @override
  void dispose() {
    helloRetryTimer?.cancel();
    receiptRetryTimer?.cancel();
    messageRetryTimer?.cancel();
    eventSubscription?.cancel();
    messageController.dispose();
    scrollController.dispose();
    online.disconnect();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        titleSpacing: 20,
        title: Text(
          selectedTab == 0
              ? selectedPeerId == null
                    ? 'Chats'
                    : 'Conversation'
              : selectedTab == 1
              ? 'Devices'
              : 'Logs',
        ),
        actions: [
          if (selectedTab == 0 && selectedPeerId == null)
            Padding(
              padding: const EdgeInsets.only(right: 16),
              child: IconButton.filledTonal(
                icon: const Icon(Icons.add),
                tooltip: 'New chat',
                onPressed: showNewChatDialog,
                style: IconButton.styleFrom(
                  foregroundColor: Colors.white,
                  backgroundColor: meshBlue,
                ),
              ),
            ),
        ],
      ),
      bottomNavigationBar: NavigationBar(
        selectedIndex: selectedTab,
        onDestinationSelected: (index) {
          setState(() {
            selectedTab = index;
          });

          if (index == 0) {
            final peerId = selectedPeerId;

            if (peerId != null) {
              markChatAsRead(peerId);
            } else {
              loadConversations();
            }
          }
        },
        destinations: const [
          NavigationDestination(
            icon: Icon(Icons.chat_bubble_outline),
            selectedIcon: Icon(Icons.chat_bubble),
            label: 'Chats',
          ),
          NavigationDestination(icon: Icon(Icons.bluetooth), label: 'Devices'),
          NavigationDestination(
            icon: Icon(Icons.list_alt),
            selectedIcon: Icon(Icons.list_alt_outlined),
            label: 'Logs',
          ),
        ],
      ),
      body: selectedTab == 0
          ? (selectedPeerId == null ? buildChatsTab() : buildConversationTab())
          : selectedTab == 1
          ? buildDevicesTab()
          : const NetworkLogsScreen(),
    );
  }
}
