package com.example.multihop_messenger

import android.os.SystemClock

class AutomaticConnectionManager {

    enum class PeerState {
        DISCOVERED,
        CONNECTING,
        CONNECTED,
        DISCONNECTED,
        FAILED
    }

    data class Peer(
        val address: String,
        var rssi: Int,
        var lastSeen: Long,
        var state: PeerState = PeerState.DISCOVERED,
        var lastAttempt: Long? = null,
        var failedAttempts: Int = 0
    )

    private val peers = mutableMapOf<String, Peer>()

    private val lock = Any()

    private val peerTimeoutMs = 60_000L
    private val baseRetryDelayMs = 5_000L
    private val maxRetryDelayMs = 60_000L

    fun onPeerDiscovered(address: String, rssi: Int) {
        synchronized(lock) {
            val now = SystemClock.elapsedRealtime()
            val peer = peers[address]

            if (peer == null) {
                peers[address] = Peer(
                    address = address,
                    rssi = rssi,
                    lastSeen = now
                )
            } else {
                peer.rssi = rssi
                peer.lastSeen = now
            }
        }
    }

    private fun canConnect(peer: Peer, now: Long): Boolean {
        if (peer.state == PeerState.CONNECTED ||
            peer.state == PeerState.CONNECTING
        ) {
            return false
        }

        if (now - peer.lastSeen > peerTimeoutMs) {
            return false
        }

        val lastAttempt = peer.lastAttempt ?: return true

        val retryDelay = (
            baseRetryDelayMs *
                (1L shl peer.failedAttempts.coerceIn(0, 4))
        ).coerceAtMost(maxRetryDelayMs)

        return now - lastAttempt >= retryDelay
    }

    fun getConnectionCandidates(): List<Peer> {
        synchronized(lock) {
            val now = SystemClock.elapsedRealtime()

            return peers.values
                .filter { canConnect(it, now) }
                .sortedByDescending { it.rssi }
                .map { it.copy() }
        }
    }

    fun markConnecting(address: String): Boolean {
        synchronized(lock) {
            val peer = peers[address] ?: return false
            val now = SystemClock.elapsedRealtime()

            if (!canConnect(peer, now)) {
                return false
            }

            peer.state = PeerState.CONNECTING
            peer.lastAttempt = now

            return true
        }
    }

    fun markConnected(address: String) {
        synchronized(lock) {
            val peer = peers[address] ?: return

            peer.state = PeerState.CONNECTED
            peer.failedAttempts = 0
        }
    }

    fun markFailed(address: String) {
        synchronized(lock) {
            val peer = peers[address] ?: return

            peer.state = PeerState.FAILED
            peer.failedAttempts =
                (peer.failedAttempts + 1).coerceAtMost(10)
            peer.lastAttempt = SystemClock.elapsedRealtime()
        }
    }

    fun markDisconnected(address: String) {
        synchronized(lock) {
            val peer = peers[address] ?: return

            peer.state = PeerState.DISCONNECTED
            peer.lastAttempt = SystemClock.elapsedRealtime()
        }
    }

    fun removeExpiredPeers() {
        synchronized(lock) {
            val now = SystemClock.elapsedRealtime()

            peers.entries.removeAll {
                val peer = it.value

                peer.state != PeerState.CONNECTED &&
                peer.state != PeerState.CONNECTING &&
                now - peer.lastSeen > peerTimeoutMs
            }
        }
    }

    fun getPeers(): List<Peer> {
        synchronized(lock) {
            return peers.values.map { it.copy() }
        }
    }

    fun clear() {
        synchronized(lock) {
            peers.clear()
        }
    }
}