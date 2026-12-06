part of '../main.dart';

extension _ConversationTabBuilder on _HomeScreenState {
  Widget buildConversationTab() {
    final peerId = selectedPeerId;
    if (peerId == null) return buildChatsTab();

    final directConnection = findAddressByDeviceId(peerId) != null;
    final routeAvailable = findNextHopAddress(peerId) != null;
    final statusLabel = directConnection
        ? 'Connected'
        : routeAvailable
        ? 'Route available'
        : 'Offline';
    final statusColor = directConnection || routeAvailable
        ? meshBlue
        : meshTextMuted;

    if (loadingMessages) {
      return const Center(child: CircularProgressIndicator());
    }

    return Column(
      children: [
        Container(
          margin: const EdgeInsets.fromLTRB(12, 4, 12, 8),
          padding: const EdgeInsets.fromLTRB(4, 6, 12, 6),
          decoration: BoxDecoration(
            color: meshSurface,
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: const Color(0xFFE9E5ED)),
          ),
          child: Row(
            children: [
              IconButton(
                onPressed: closeConversation,
                icon: const Icon(Icons.arrow_back),
                color: meshTextMuted,
                tooltip: 'Back to chats',
              ),
              CircleAvatar(
                backgroundColor: meshBlueSoft,
                foregroundColor: meshBlue,
                child: Text(peerId.substring(0, 1).toUpperCase()),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Device ${peerId.substring(0, 8)}',
                      style: const TextStyle(fontWeight: FontWeight.w600),
                    ),
                    const SizedBox(height: 3),
                    Text(
                      statusLabel,
                      style: TextStyle(color: statusColor, fontSize: 12),
                    ),
                  ],
                ),
              ),
              IconButton(
                tooltip: 'End-to-end encryption and key verification',
                onPressed: () => showPeerSecurityDialog(peerId),
                icon: const Icon(Icons.security_outlined),
                color: meshBlue,
              ),
            ],
          ),
        ),
        if (!routeAvailable)
          Container(
            width: double.infinity,
            margin: const EdgeInsets.fromLTRB(12, 0, 12, 4),
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: meshSurfaceRaised,
              borderRadius: BorderRadius.circular(12),
            ),
            child: const Row(
              children: [
                Icon(Icons.cloud_off, color: meshTextMuted, size: 20),
                SizedBox(width: 10),
                Expanded(
                  child: Text(
                    'No route available. Messages will be queued '
                    'until a connection becomes available.',
                    style: TextStyle(color: meshTextMuted, fontSize: 12),
                  ),
                ),
              ],
            ),
          ),
        Expanded(
          child: conversationMessages.isEmpty
              ? const Center(
                  child: Text(
                    'No messages yet',
                    style: TextStyle(color: meshTextMuted),
                  ),
                )
              : ListView.builder(
                  controller: scrollController,
                  padding: const EdgeInsets.fromLTRB(14, 12, 14, 16),
                  itemCount: conversationMessages.length,
                  itemBuilder: (context, index) {
                    final message = conversationMessages[index];
                    final isMine = message.senderId == localDeviceId;
                    final timestamp = message.createdAt.toLocal();
                    final time =
                        '${timestamp.hour.toString().padLeft(2, '0')}:${timestamp.minute.toString().padLeft(2, '0')}';

                    return Align(
                      alignment: isMine
                          ? Alignment.centerRight
                          : Alignment.centerLeft,
                      child: Container(
                        constraints: BoxConstraints(
                          maxWidth: MediaQuery.sizeOf(context).width * 0.78,
                        ),
                        margin: const EdgeInsets.only(bottom: 8),
                        padding: const EdgeInsets.fromLTRB(13, 10, 13, 7),
                        decoration: BoxDecoration(
                          color: isMine ? meshBlue : meshSurface,
                          borderRadius: BorderRadius.circular(16),
                          border: isMine
                              ? null
                              : Border.all(color: const Color(0xFFE9E5ED)),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.end,
                          children: [
                            Align(
                              alignment: Alignment.centerLeft,
                              child: Text(
                                message.text,
                                style: TextStyle(
                                  color: isMine ? Colors.white : meshText,
                                  height: 1.35,
                                ),
                              ),
                            ),
                            const SizedBox(height: 4),
                            Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Text(
                                  time,
                                  style: TextStyle(
                                    color: isMine
                                        ? meshBlueSoft
                                        : meshTextMuted,
                                    fontSize: 10,
                                  ),
                                ),
                                if (isMine) ...[
                                  const SizedBox(width: 5),
                                  Tooltip(
                                    message: message.status,
                                    child: Icon(
                                      message.status == 'failed' ||
                                              message.status == 'expired'
                                          ? Icons.error_outline
                                          : message.status == 'delivered' ||
                                                message.status == 'read'
                                          ? Icons.done_all
                                          : message.status == 'forwarded'
                                          ? Icons.check
                                          : message.status == 'sent'
                                          ? Icons.check
                                          : Icons.access_time,
                                      size: 14,
                                      color:
                                          message.status == 'failed' ||
                                              message.status == 'expired'
                                          ? Colors.redAccent
                                          : meshBlueSoft,
                                    ),
                                  ),
                                ],
                              ],
                            ),
                          ],
                        ),
                      ),
                    );
                  },
                ),
        ),
        SafeArea(
          top: false,
          child: Container(
            margin: const EdgeInsets.fromLTRB(12, 6, 12, 10),
            padding: const EdgeInsets.fromLTRB(12, 3, 4, 3),
            decoration: BoxDecoration(
              color: meshSurface,
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: const Color(0xFFE5E0E9)),
            ),
            child: Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: messageController,
                    enabled: !sending,
                    textInputAction: TextInputAction.send,
                    onSubmitted: (_) => sendConversationMessage(),
                    decoration: InputDecoration(
                      hintText: routeAvailable
                          ? 'Message'
                          : 'Message (offline)',
                      filled: false,
                      border: InputBorder.none,
                      enabledBorder: InputBorder.none,
                      focusedBorder: InputBorder.none,
                      disabledBorder: InputBorder.none,
                      contentPadding: const EdgeInsets.symmetric(
                        horizontal: 4,
                        vertical: 10,
                      ),
                    ),
                  ),
                ),
                IconButton.filled(
                  onPressed: sending ? null : sendConversationMessage,
                  style: IconButton.styleFrom(
                    backgroundColor: meshBlue,
                    foregroundColor: Colors.white,
                    disabledBackgroundColor: meshSurfaceRaised,
                    disabledForegroundColor: meshTextMuted,
                  ),
                  icon: sending
                      ? const SizedBox(
                          width: 18,
                          height: 18,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Icon(Icons.send),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}
