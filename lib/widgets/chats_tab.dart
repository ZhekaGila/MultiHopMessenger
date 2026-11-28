part of '../main.dart';

extension _ChatsTabBuilder on _HomeScreenState {
  Widget buildChatsTab() {
    if (loadingConversations) {
      return const Center(child: CircularProgressIndicator());
    }

    if (conversationPeerIds.isEmpty) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(32),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Text(
                'No chats yet',
                style: TextStyle(fontSize: 17, fontWeight: FontWeight.w700),
              ),
              const SizedBox(height: 6),
              const Text(
                'Connect a device to start a conversation.',
                textAlign: TextAlign.center,
                style: TextStyle(color: meshTextMuted),
              ),
              const SizedBox(height: 16),
              FilledButton.icon(
                onPressed: openDevicesTab,
                icon: const Icon(Icons.bluetooth),
                label: const Text('Open devices'),
                style: FilledButton.styleFrom(
                  backgroundColor: meshPurple,
                  foregroundColor: Colors.white,
                ),
              ),
            ],
          ),
        ),
      );
    }

    return ListView.separated(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
      itemCount: conversationPeerIds.length,
      separatorBuilder: (context, index) => const SizedBox(height: 8),
      itemBuilder: (context, index) {
        final peerId = conversationPeerIds[index];
        final directConnection = findAddressByDeviceId(peerId) != null;
        final routeAvailable = findNextHopAddress(peerId) != null;
        final unreadCount = unreadMessagesByPeer[peerId] ?? 0;
        final reachability = directConnection
            ? 'Connected'
            : routeAvailable
            ? 'Route available'
            : 'Offline';
        final reachabilityColor = directConnection || routeAvailable
            ? meshPurple
            : meshTextMuted;

        return FutureBuilder<Message?>(
          future: DatabaseHelper.instance.getLastConversationMessage(
            localDeviceId,
            peerId,
          ),
          builder: (context, snapshot) {
            final lastMessage = snapshot.data;
            final latestMessage = lastMessage == null
                ? 'No messages yet'
                : lastMessage.senderId == localDeviceId
                ? 'You: ${lastMessage.text}'
                : lastMessage.text;
            final time = lastMessage == null
                ? ''
                : _formatChatTime(lastMessage.createdAt);

            return Card(
              margin: EdgeInsets.zero,
              clipBehavior: Clip.antiAlias,
              child: ListTile(
                contentPadding: const EdgeInsets.symmetric(
                  horizontal: 14,
                  vertical: 5,
                ),
                onTap: () => openConversation(peerId),
                leading: CircleAvatar(
                  backgroundColor: meshPurpleSoft,
                  foregroundColor: meshPurple,
                  child: Text(peerId.substring(0, 1).toUpperCase()),
                ),
                title: Text(
                  'Device ${peerId.substring(0, 8)}',
                  style: const TextStyle(fontWeight: FontWeight.w600),
                ),
                subtitle: Padding(
                  padding: const EdgeInsets.only(top: 4),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        latestMessage,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: unreadCount > 0 ? meshText : meshTextMuted,
                          fontWeight: unreadCount > 0
                              ? FontWeight.w600
                              : FontWeight.normal,
                        ),
                      ),
                      const SizedBox(height: 5),
                      Text(
                        reachability,
                        style: TextStyle(
                          color: reachabilityColor,
                          fontSize: 11,
                        ),
                      ),
                    ],
                  ),
                ),
                trailing: unreadCount > 0
                    ? Container(
                        constraints: const BoxConstraints(minWidth: 22),
                        height: 22,
                        padding: const EdgeInsets.symmetric(horizontal: 6),
                        alignment: Alignment.center,
                        decoration: BoxDecoration(
                          color: meshPurple,
                          borderRadius: BorderRadius.circular(11),
                        ),
                        child: Text(
                          unreadCount > 99 ? '99+' : '$unreadCount',
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 11,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      )
                    : time.isNotEmpty
                    ? Text(
                        time,
                        style: const TextStyle(
                          color: meshTextMuted,
                          fontSize: 11,
                        ),
                      )
                    : const Icon(Icons.chevron_right, color: meshTextMuted),
              ),
            );
          },
        );
      },
    );
  }

  String _formatChatTime(DateTime value) {
    final localTime = value.toLocal();
    return '${localTime.hour.toString().padLeft(2, '0')}:${localTime.minute.toString().padLeft(2, '0')}';
  }
}
