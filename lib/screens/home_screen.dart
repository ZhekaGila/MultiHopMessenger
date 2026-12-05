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
  final MessageService messageService = MessageService.instance;
  final NetworkLogger networkLogger = NetworkLogger.instance;
  final EncryptionService encryptionService = EncryptionService.instance;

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

  final Map<String, String> peerIdsByAddress = {};

  final Map<String, String> publicKeysByDeviceId = {};

  final Map<String, Set<String>> receiptAckExpectedPeers = {};

  Timer? receiptRetryTimer;

  bool forwardingReceipts = false;

  final Map<String, RouteEntry> reachablePeers = {};

  static const int maxHopCount = 5;

  final endToEndEncryptionService = EndToEndEncryptionService.instance;

  static const bool enableE2ee = bool.fromEnvironment(
    'ENABLE_E2EE',
    defaultValue: false,
  );

  bool get isConnected => connectedAddresses.isNotEmpty;

  @override
  void initState() {
    super.initState();

    initializeDeviceIdentity();

    loadConnectedDevices();

    eventSubscription = bluetoothService.listenToEvents(
      handleBluetoothEvent,
      onError: (Object error) {
        if (!mounted) return;
        setState(() {
          status = 'Event error: $error';
        });
      },
    );

    receiptRetryTimer = Timer.periodic(const Duration(seconds: 5), (_) {
      unawaited(forwardPendingReceipts());
    });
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
    if (!connectedAddresses.contains(address) || localDeviceId.isEmpty) {
      return;
    }

    final helloPacket = routingService.createHelloPacket(localDeviceId);

    try {
      final publicKey = await KeyManagementService.instance.getPublicKey();

      helloPacket['publicKey'] = publicKey;
    } catch (e) {
      debugPrint('HELLO public key error: $e');
    }

    final success = await sendPacketToDevice(address, jsonEncode(helloPacket));

    if (!success) {
      debugPrint('HELLO failed for $address');
    }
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
    if (!connectedAddresses.contains(senderAddress) || localDeviceId.isEmpty) {
      return;
    }

    final ackPacket = messageService.createAckPacket(
      messageId: messageId,
      deviceId: localDeviceId,
    );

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

  Future<void> sendReceiptAck(String receiptId, String senderAddress) async {
    final packet = {
      'type': 'receipt_ack',
      'receipt_id': receiptId,
      'sender_id': localDeviceId,
    };

    final success = await sendPacketToDevice(senderAddress, jsonEncode(packet));

    debugPrint(
      'Receipt ACK $receiptId: '
      '${success ? "sent" : "failed"}',
    );
  }

  Future<void> handleReceiptAck(
    Map<String, dynamic> data,
    String senderAddress,
  ) async {
    try {
      final receiptId = data['receipt_id'];
      final senderId = data['sender_id'];

      if (receiptId is! String ||
          senderId is! String ||
          receiptId.isEmpty ||
          senderId.isEmpty) {
        return;
      }

      if (!connectedAddresses.contains(senderAddress) ||
          peerIdsByAddress[senderAddress] != senderId) {
        debugPrint('Receipt ACK rejected: unknown peer');
        return;
      }

      final expectedPeers = receiptAckExpectedPeers[receiptId];

      if (expectedPeers == null || !expectedPeers.contains(senderId)) {
        debugPrint('Receipt ACK rejected: unexpected sender');
        return;
      }

      await DatabaseHelper.instance.updateReceiptStatus(receiptId, 'forwarded');

      receiptAckExpectedPeers.remove(receiptId);

      debugPrint('Receipt $receiptId acknowledged by $senderId');
    } catch (e) {
      debugPrint('Receipt ACK processing error: $e');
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

    final isFinalRecipient = message.receiverId == senderDeviceId;

    final newStatus = isFinalRecipient ? 'delivered' : 'forwarded';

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
      details: isFinalRecipient
          ? 'Final recipient acknowledged message'
          : 'Relay acknowledged message',
    );

    debugPrint('Message $messageId: $actualStatus');

    if (!mounted) return;

    final index = conversationMessages.indexWhere(
      (item) => item.id == messageId,
    );

    if (index != -1) {
      const statusRanks = {
        'pending': 0,
        'forwarded': 1,
        'delivered': 2,
        'read': 3,
      };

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

    if (message.usesLegacyEncryption && !enableE2ee) {
      return encryptionService.decrypt(encrypted, encryptionService.demoKey);
    }

    throw StateError('Unsupported or insecure encryption version');
  }

  Future<void> saveReceivedJsonMessage(
    Message message,
    String senderAddress,
  ) async {
    try {
      final decryptedText = await decryptIncomingMessage(message);

      final isChatVisible =
          selectedTab == 0 && selectedPeerId == message.senderId;

      final savedMessage = message.copyWith(
        text: decryptedText,
        status: 'received',
        isRead: isChatVisible,
      );

      final deliveryReceipt = Receipt(
        messageId: savedMessage.id,
        type: 'delivery_ack',
        senderId: savedMessage.receiverId,
        receiverId: savedMessage.senderId,
        createdAt: DateTime.now().toUtc(),
      );

      final inserted = await DatabaseHelper.instance.insertMessageWithReceipt(
        savedMessage,
        deliveryReceipt,
      );

      debugPrint('Delivery receipt persisted: ${deliveryReceipt.id}');

      await sendAck(message.id, senderAddress);

      unawaited(forwardPendingReceipts());

      if (!inserted) {
        debugPrint('Duplicate message ignored: ${message.id}');
        return;
      }

      if (!mounted) return;

      final senderId = savedMessage.senderId;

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
    } catch (e) {
      if (!mounted) return;

      setState(() {
        status = 'Receive error: $e';
      });
    }
  }

  Future<void> forwardMessagesToPeer(String address) async {
    if (!connectedAddresses.contains(address)) {
      return;
    }

    final peerId = peerIdsByAddress[address];

    if (peerId == null || peerId.isEmpty) {
      return;
    }

    final pendingMessages = await DatabaseHelper.instance.getPendingMessages();

    for (final message in pendingMessages) {
      if (!connectedAddresses.contains(address)) {
        break;
      }

      if (message.receiverId == localDeviceId) {
        continue;
      }

      final payload = message.encryptedPayload;

      if (payload == null || payload.isEmpty) {
        debugPrint('Skipping unencrypted message: ${message.id}');
        continue;
      }

      final isOriginalSender = message.senderId == localDeviceId;

      if (enableE2ee && isOriginalSender && !message.isEndToEndEncrypted) {
        debugPrint('Skipping legacy outgoing message: ${message.id}');
        continue;
      }

      final nextHopCount = isOriginalSender
          ? message.hopCount
          : message.hopCount + 1;

      if (nextHopCount > maxHopCount) {
        debugPrint('Hop limit reached: ${message.id}');
        continue;
      }

      final nextHopAddress = findNextHopAddress(message.receiverId);

      if (nextHopAddress != address) {
        continue;
      }

      final forwardedMessage = message.copyWith(hopCount: nextHopCount);

      final success = await sendPacketToDevice(
        address,
        forwardedMessage.toWireJson(),
      );

      if (success) {
        networkLogger.log(
          eventType: isOriginalSender ? 'SEND' : 'FORWARD',
          deviceId: localDeviceId,
          messageId: message.id,
          peerId: peerId,
          hopCount: forwardedMessage.hopCount,
          details: 'Stored message transmitted to $address',
        );

        debugPrint('Stored message ${message.id} transmitted to $peerId');
      } else {
        debugPrint('Failed to transmit stored message ${message.id}');

        break;
      }
    }
  }

  Future<void> forwardReceiptsToPeer(String address) async {
    if (!connectedAddresses.contains(address)) {
      return;
    }

    final peerId = peerIdsByAddress[address];

    if (peerId == null || peerId.isEmpty) {
      return;
    }

    final pendingReceipts = await DatabaseHelper.instance.getPendingReceipts();

    for (final receipt in pendingReceipts) {
      if (!connectedAddresses.contains(address)) {
        break;
      }

      if (receipt.receiverId == localDeviceId) {
        continue;
      }

      final nextHopAddress = findNextHopAddress(receipt.receiverId);

      if (nextHopAddress != address) {
        continue;
      }

      final nextHopCount = receipt.hopCount + 1;

      if (nextHopCount > maxHopCount) {
        debugPrint('Receipt hop limit reached: ${receipt.id}');
        continue;
      }

      final packet = receipt.toJson();

      packet['hop_count'] = nextHopCount;

      receiptAckExpectedPeers
          .putIfAbsent(receipt.id, () => <String>{})
          .add(peerId);

      final success = await sendPacketToDevice(address, jsonEncode(packet));

      if (success) {
        debugPrint('Receipt ${receipt.id} transmitted to $peerId');
      } else {
        debugPrint('Failed to transmit receipt ${receipt.id}');

        break;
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
        handleIncomingReceipt(data, senderAddress);
        return;
      }

      if (packetType == 'receipt_ack') {
        handleReceiptAck(data, senderAddress);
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

      if (packetType == 'hello') {
        final receivedDeviceId = data['deviceId'];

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
              debugPrint('HELLO public key rejected: $receivedDeviceId');
            }
          }

          forwardMessagesToPeer(senderAddress);

          broadcastRoutes();

          unawaited(forwardPendingReceipts());

          unawaited(broadcastPublicKeys());
        }

        return;
      }

      if (packetType == 'ack') {
        final messageId = data['messageId'];
        final senderDeviceId = data['deviceId'];

        if (messageId is String && senderDeviceId is String) {
          handleAck(messageId, senderDeviceId, senderAddress);
        }

        return;
      }

      if (packetType == 'chat') {
        final message = Message.fromWireJson(raw);

        if (message.receiverId == localDeviceId) {
          saveReceivedJsonMessage(message, senderAddress);
        } else {
          saveRelayMessage(message, senderAddress);
        }

        return;
      }
    } catch (e) {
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

      final receipt = Receipt.fromJson(data);

      if (receipt.type != 'delivery_ack' && receipt.type != 'read_ack') {
        debugPrint('Receipt rejected: invalid type');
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
            const statusRanks = {
              'pending': 0,
              'forwarded': 1,
              'delivered': 2,
              'read': 3,
            };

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

      if (address.isNotEmpty) {
        loadConnectedDevices().then((_) {
          if (mounted && connectedAddresses.contains(address)) {
            sendHello(address);
          }
        });
      }

      networkLogger.log(
        eventType: 'CONNECT',
        deviceId: localDeviceId,
        peerId: peerIdsByAddress[address],
        details: 'Bluetooth connected: $address',
      );

      return;
    }

    if (type == 'peerDisconnected') {
      final address = event['address']?.toString() ?? '';

      if (address.isNotEmpty) {
        setState(() {
          peerIdsByAddress.remove(address);

          reachablePeers.removeWhere(
            (deviceId, route) => route.nextHopAddress == address,
          );
        });
      }

      networkLogger.log(
        eventType: 'DISCONNECT',
        deviceId: localDeviceId,
        peerId: peerIdsByAddress[address],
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
      final peerIds = await DatabaseHelper.instance.getConversationPeerIds(
        localDeviceId,
      );

      final lastMessages = <String, Message?>{};

      for (final peerId in peerIds) {
        lastMessages[peerId] = await DatabaseHelper.instance
            .getLastConversationMessage(localDeviceId, peerId);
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

  Future<void> saveRelayMessage(Message message, String senderAddress) async {
    try {
      if (message.hopCount >= maxHopCount) {
        debugPrint('Hop limit reached: ${message.id}');
        return;
      }

      final payload = message.encryptedPayload;

      if (payload == null || payload.isEmpty) {
        debugPrint('Invalid relay payload: ${message.id}');
        return;
      }

      if (message.senderId == localDeviceId) {
        debugPrint('Routing loop detected: ${message.id}');
        return;
      }

      final relayMessage = message.copyWith(text: '', status: 'pending');

      final inserted = await DatabaseHelper.instance.insertMessage(
        relayMessage,
      );

      await sendAck(message.id, senderAddress);

      if (!inserted) {
        debugPrint('Duplicate relay message: ${message.id}');
        return;
      }

      debugPrint('Relay message saved: ${message.id}');

      final nextHopAddress = findNextHopAddress(message.receiverId);

      if (nextHopAddress == null) {
        debugPrint('No route available. Message stored.');
        return;
      }

      if (nextHopAddress == senderAddress) {
        debugPrint('Skipping sender to prevent routing loop');
        return;
      }

      final forwardedMessage = relayMessage.copyWith(
        hopCount: relayMessage.hopCount + 1,
      );

      final success = await sendPacketToDevice(
        nextHopAddress,
        forwardedMessage.toWireJson(),
      );

      if (success) {
        networkLogger.log(
          eventType: 'FORWARD',
          deviceId: localDeviceId,
          messageId: message.id,
          peerId: peerIdsByAddress[nextHopAddress],
          hopCount: forwardedMessage.hopCount,
          details: 'Forwarded to $nextHopAddress',
        );

        debugPrint('Message ${message.id} forwarded to $nextHopAddress');
      } else {
        debugPrint('Forwarding failed: ${message.id}');
      }
    } catch (e) {
      debugPrint('Relay error: $e');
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
      await DatabaseHelper.instance.markConversationAsRead(
        localDeviceId,
        peerId,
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

        conversationMessages = messagesById.values.toList()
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
    if (enableE2ee) {
      final encrypted = await endToEndEncryptionService.encryptForPeer(
        plaintext: text,
        localDeviceId: localDeviceId,
        receiverId: receiverId,
        messageId: messageId,
        createdAt: createdAt,
      );

      return jsonEncode(encrypted);
    }

    final encrypted = await encryptionService.encrypt(
      text,
      encryptionService.demoKey,
    );

    return jsonEncode(encrypted);
  }

  Future<void> sendConversationMessage() async {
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

      if (!mounted) return;

      setState(() {
        if (selectedPeerId == peerId) {
          conversationMessages.add(message);
          messageController.clear();
        }

        status = 'Message saved';
      });

      final nextHopAddress = findNextHopAddress(peerId);

      if (nextHopAddress == null) {
        setState(() {
          status = 'No route available. Message queued.';
        });

        await loadConversations();
        return;
      }

      final isDirectConnection = findAddressByDeviceId(peerId) != null;

      final success = await sendPacketToDevice(
        nextHopAddress,
        message.toWireJson(),
      );

      if (!mounted) return;

      setState(() {
        if (success) {
          status = isDirectConnection
              ? 'Message sent. Waiting for ACK.'
              : 'Message sent to relay. Waiting for ACK.';
        } else {
          status = 'Send failed. Message queued.';
        }
      });

      await loadConversations();
    } catch (e) {
      if (!mounted) return;

      setState(() {
        status = 'Send error: $e';
      });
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
    receiptRetryTimer?.cancel();
    eventSubscription?.cancel();
    messageController.dispose();
    scrollController.dispose();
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
