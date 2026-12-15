package com.example.multihop_messenger

class BlePacketAssembler(
    private val clock: () -> Long = {
        System.nanoTime() / 1_000_000L
    }
) {

    companion object {
        private const val PACKET_TIMEOUT_MS = 60_000L
        private const val MAX_PENDING_PACKETS = 64
        private const val MAX_PACKETS_PER_PEER = 8
    }

    private data class PacketKey(
        val address: String,
        val packetId: Int
    )

    private data class PendingPacket(
        val total: Int,
        val createdAt: Long,
        val fragments: MutableMap<Int, ByteArray> =
            mutableMapOf(),
        var receivedBytes: Int = 0
    )

    private val pendingPackets =
        mutableMapOf<PacketKey, PendingPacket>()

    @Synchronized
    fun accept(
        address: String,
        data: ByteArray
    ): ByteArray? {

        removeExpiredPackets()

        val fragment = BlePacketCodec.decode(data)
            ?: return null

        val key = PacketKey(
            address,
            fragment.packetId
        )

        val packet = pendingPackets[key] ?: run {

            if (pendingPackets.size >=
                MAX_PENDING_PACKETS
            ) {
                return null
            }

            val peerPackets = pendingPackets.keys.count {
                it.address == address
            }

            if (peerPackets >= MAX_PACKETS_PER_PEER) {
                return null
            }

            PendingPacket(
                total = fragment.total,
                createdAt = clock()
            ).also {
                pendingPackets[key] = it
            }
        }

        if (packet.total != fragment.total) {
            pendingPackets.remove(key)
            return null
        }

        val existing = packet.fragments[fragment.index]

        if (existing != null) {

            if (!existing.contentEquals(fragment.payload)) {
                pendingPackets.remove(key)
            }

            return null
        }

        val newSize =
            packet.receivedBytes + fragment.payload.size

        if (newSize > BlePacketCodec.MAX_PACKET_SIZE) {
            pendingPackets.remove(key)
            return null
        }

        packet.fragments[fragment.index] =
            fragment.payload

        packet.receivedBytes = newSize

        if (packet.fragments.size != packet.total) {
            return null
        }

        val result = ByteArray(packet.receivedBytes)

        var offset = 0

        for (index in 0 until packet.total) {

            val payload = packet.fragments[index]
                ?: return null

            payload.copyInto(
                result,
                destinationOffset = offset
            )

            offset += payload.size
        }

        pendingPackets.remove(key)

        return result
    }

    @Synchronized
    fun removeExpiredPackets() {

        val now = clock()

        pendingPackets.entries.removeAll {
            now - it.value.createdAt >= PACKET_TIMEOUT_MS
        }
    }

    @Synchronized
    fun clearPeer(address: String) {

        pendingPackets.entries.removeAll {
            it.key.address == address
        }
    }

    @Synchronized
    fun clear() {
        pendingPackets.clear()
    }
}