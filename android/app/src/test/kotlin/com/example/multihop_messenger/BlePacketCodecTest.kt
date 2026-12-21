package com.example.multihop_messenger

import org.junit.Assert.*
import org.junit.Test

class BlePacketCodecTest {

    @Test
    fun packetIsRestoredCorrectly() {

        val original = "Hello from MultiHop Messenger"
            .toByteArray()

        val fragments = BlePacketCodec.fragment(
            original,
            20
        )

        val assembler = BlePacketAssembler()

        var result: ByteArray? = null

        for (fragment in fragments) {
            result = assembler.accept("peer-A", fragment)
                ?: result
        }

        assertArrayEquals(original, result)
    }

    @Test
    fun outOfOrderFragmentsAreRestored() {

        val original = ByteArray(1000) {
            (it % 256).toByte()
        }

        val fragments = BlePacketCodec
            .fragment(original, 20)
            .reversed()

        val assembler = BlePacketAssembler()

        var result: ByteArray? = null

        for (fragment in fragments) {
            result = assembler.accept("peer-A", fragment)
                ?: result
        }

        assertArrayEquals(original, result)
    }

    @Test
    fun duplicateFragmentsAreIgnored() {

        val original = ByteArray(500) {
            it.toByte()
        }

        val fragments = BlePacketCodec.fragment(original)

        val assembler = BlePacketAssembler()

        assertNull(
            assembler.accept("peer-A", fragments.first())
        )

        assertNull(
            assembler.accept("peer-A", fragments.first())
        )

        var result: ByteArray? = null

        for (fragment in fragments.drop(1)) {
            result = assembler.accept("peer-A", fragment)
                ?: result
        }

        assertArrayEquals(original, result)
    }

    @Test
    fun invalidFragmentIsRejected() {

        val invalid = byteArrayOf(1, 2, 3)

        assertNull(BlePacketCodec.decode(invalid))
    }

    @Test
    fun expiredPacketIsRemoved() {

        var now = 0L

        val assembler = BlePacketAssembler { now }

        val fragments = BlePacketCodec.fragment(
            ByteArray(24)
        )

        assertNull(
            assembler.accept("peer-A", fragments[0])
        )

        now += 60_001L

        assembler.removeExpiredPackets()

        assertNull(
            assembler.accept("peer-A", fragments[1])
        )
    }

    @Test
    fun fragmentsFromDifferentPeersAreNotMixed() {

        val fragments = BlePacketCodec.fragment(
            ByteArray(24)
        )

        val assembler = BlePacketAssembler()

        assertNull(
            assembler.accept("peer-A", fragments[0])
        )

        assertNull(
            assembler.accept("peer-B", fragments[1])
        )
    }

    @Test
    fun unicodeMessageIsRestored() {

        val original =
            "Привет! Сәлем! Hello! 👋".toByteArray()

        val assembler = BlePacketAssembler()

        var result: ByteArray? = null

        for (fragment in BlePacketCodec.fragment(original)) {
            result = assembler.accept("peer-A", fragment)
                ?: result
        }

        assertArrayEquals(original, result)
    }
}