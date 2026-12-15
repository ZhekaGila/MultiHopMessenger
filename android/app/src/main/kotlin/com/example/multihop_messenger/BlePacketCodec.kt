package com.example.multihop_messenger

import java.nio.ByteBuffer
import java.nio.ByteOrder
import java.util.concurrent.atomic.AtomicInteger

object BlePacketCodec {

    const val HEADER_SIZE = 8
    const val MAX_PACKET_SIZE = 64 * 1024
    const val MAX_FRAGMENTS = 6000

    private val packetCounter = AtomicInteger(0)

    data class Fragment(
        val packetId: Int,
        val index: Int,
        val total: Int,
        val payload: ByteArray
    )

    fun fragment(
        data: ByteArray,
        maxWriteSize: Int = 20
    ): List<ByteArray> {

        require(data.isNotEmpty()) {
            "Packet cannot be empty"
        }

        require(data.size <= MAX_PACKET_SIZE) {
            "Packet is too large"
        }

        require(maxWriteSize in 20..512) {
            "Invalid write size"
        }

        val payloadSize = maxWriteSize - HEADER_SIZE

        val total =
            (data.size + payloadSize - 1) / payloadSize

        require(total <= MAX_FRAGMENTS) {
            "Too many fragments"
        }

        val packetId = packetCounter.incrementAndGet()

        return List(total) { index ->

            val start = index * payloadSize

            val end = minOf(
                start + payloadSize,
                data.size
            )

            val payload = data.copyOfRange(start, end)

            ByteBuffer
                .allocate(HEADER_SIZE + payload.size)
                .order(ByteOrder.BIG_ENDIAN)
                .putInt(packetId)
                .putShort(index.toShort())
                .putShort(total.toShort())
                .put(payload)
                .array()
        }
    }

    fun decode(data: ByteArray): Fragment? {

        if (data.size <= HEADER_SIZE ||
            data.size > 512
        ) {
            return null
        }

        val buffer = ByteBuffer
            .wrap(data)
            .order(ByteOrder.BIG_ENDIAN)

        val packetId = buffer.int

        val index = buffer.short.toInt() and 0xFFFF

        val total = buffer.short.toInt() and 0xFFFF

        if (total !in 1..MAX_FRAGMENTS ||
            index >= total
        ) {
            return null
        }

        val payload = ByteArray(buffer.remaining())

        buffer.get(payload)

        return Fragment(
            packetId = packetId,
            index = index,
            total = total,
            payload = payload
        )
    }
}