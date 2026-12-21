package com.example.multihop_messenger

import org.junit.Assert.*
import org.junit.Test

class GattWriteQueueTest {

    @Test
    fun fragmentsAreSentInOrder() {

        val queue = GattWriteQueue()

        val first = byteArrayOf(1, 2, 3)
        val second = byteArrayOf(4, 5, 6)

        assertTrue(
            queue.enqueue(listOf(first, second))
        )

        assertArrayEquals(first, queue.next())

        assertTrue(queue.complete())

        assertArrayEquals(second, queue.next())

        assertTrue(queue.complete())

        assertTrue(queue.isEmpty())
    }

    @Test
    fun cannotSendTwoFragmentsSimultaneously() {

        val queue = GattWriteQueue()

        queue.enqueue(
            listOf(byteArrayOf(1), byteArrayOf(2))
        )

        assertNotNull(queue.next())

        assertNull(queue.next())

        assertTrue(queue.isBusy())

        queue.complete()

        assertNotNull(queue.next())
    }

    @Test
    fun clearRemovesAllFragments() {

        val queue = GattWriteQueue()

        queue.enqueue(
            listOf(byteArrayOf(1), byteArrayOf(2))
        )

        queue.next()

        queue.clear()

        assertTrue(queue.isEmpty())

        assertFalse(queue.isBusy())

        assertEquals(0, queue.size())
    }

    @Test
    fun oversizedQueueIsRejected() {

        val queue = GattWriteQueue()

        val fragments = List(1000) {
            ByteArray(512)
        }

        assertFalse(queue.enqueue(fragments))

        assertTrue(queue.isEmpty())
    }

    @Test
    fun emptyQueueCannotBeCompleted() {

        val queue = GattWriteQueue()

        assertFalse(queue.complete())

        assertNull(queue.next())
    }

    @Test
    fun newPacketsAreAppendedToQueue() {

        val queue = GattWriteQueue()

        queue.enqueue(listOf(byteArrayOf(1)))

        assertArrayEquals(
            byteArrayOf(1),
            queue.next()
        )

        queue.enqueue(listOf(byteArrayOf(2)))

        queue.complete()

        assertArrayEquals(
            byteArrayOf(2),
            queue.next()
        )
    }
}