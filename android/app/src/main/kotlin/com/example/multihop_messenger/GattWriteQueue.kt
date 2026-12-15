package com.example.multihop_messenger

import java.util.ArrayDeque

class GattWriteQueue {

    companion object {
        private const val MAX_QUEUE_BYTES = 256 * 1024
        private const val MAX_QUEUE_FRAGMENTS = 12000
    }

    private val queue = ArrayDeque<ByteArray>()

    private var inFlight: ByteArray? = null

    private var queuedBytes = 0

    @Synchronized
    fun enqueue(fragments: List<ByteArray>): Boolean {

        if (fragments.isEmpty()) return false

        if (fragments.any { it.isEmpty() || it.size > 512 }) {
            return false
        }

        val additionalBytes = fragments.sumOf {
            it.size.toLong()
        }

        if (queuedBytes + additionalBytes > MAX_QUEUE_BYTES) {
            return false
        }

        val totalFragments =
            queue.size + fragments.size +
                if (inFlight != null) 1 else 0

        if (totalFragments > MAX_QUEUE_FRAGMENTS) {
            return false
        }

        fragments.forEach {
            queue.addLast(it.copyOf())
            queuedBytes += it.size
        }

        return true
    }

    @Synchronized
    fun next(): ByteArray? {

        if (inFlight != null) return null

        val fragment = queue.pollFirst()
            ?: return null

        inFlight = fragment

        return fragment.copyOf()
    }

    @Synchronized
    fun complete(): Boolean {

        val fragment = inFlight ?: return false

        queuedBytes -= fragment.size

        inFlight = null

        return true
    }

    @Synchronized
    fun isBusy(): Boolean {
        return inFlight != null
    }

    @Synchronized
    fun isEmpty(): Boolean {
        return queue.isEmpty() && inFlight == null
    }

    @Synchronized
    fun size(): Int {
        return queue.size +
            if (inFlight != null) 1 else 0
    }

    @Synchronized
    fun clear() {
        queue.clear()
        inFlight = null
        queuedBytes = 0
    }
}