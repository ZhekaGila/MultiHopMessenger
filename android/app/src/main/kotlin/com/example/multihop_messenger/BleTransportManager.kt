package com.example.multihop_messenger

import android.bluetooth.BluetoothAdapter
import android.content.Context
import android.os.Handler
import android.os.Looper
import android.util.Log

class BleTransportManager(
    context: Context,
    adapter: BluetoothAdapter
) {

    companion object {
        private const val TAG = "MESH_TRANSPORT"
        private const val CONNECTION_INTERVAL = 3000L
        private const val MAX_OUTGOING_CONNECTIONS = 3
        private const val CONNECTION_TIMEOUT = 30_000L
    }

    private val handler = Handler(Looper.getMainLooper())

    private val discoveryManager =
        BleDiscoveryManager(context, adapter)

    private val connectionManager =
        AutomaticConnectionManager()

    private val gattServer =
        BleGattServer(context)

    private val gattClient =
        BleGattClient(context, adapter)

    @Volatile
    private var running = false

    private val readyPeers = mutableSetOf<String>()

    private val connectionTimeouts =
        mutableMapOf<String, Runnable>()

    var onPeerConnected: ((String) -> Unit)? = null

    var onPeerDisconnected: ((String) -> Unit)? = null

    var onDataReceived: ((String, ByteArray) -> Unit)? = null

    var onError: ((String) -> Unit)? = null

    var onPeerDiscovered: ((String, Int) -> Unit)? = null

    private val connectionTask = object : Runnable {

        override fun run() {

            if (!running) return

            processConnectionCandidates()

            handler.postDelayed(
                this,
                CONNECTION_INTERVAL
            )
        }
    }

    init {
        configureCallbacks()
    }

    private fun configureCallbacks() {

        discoveryManager.onPeerDiscovered = { address, rssi ->

            handler.post {

                if (running) {

                    connectionManager.onPeerDiscovered(
                        address,
                        rssi
                    )

                    onPeerDiscovered?.invoke(address, rssi)
                    Log.d(
                        TAG,
                        "Discovered: $address, RSSI: $rssi"
                    )
                }
            }
        }

        gattServer.onReady = {

            handler.post {

                if (running) {

                    val advertising =
                        discoveryManager.startAdvertising()

                    val scanning =
                        discoveryManager.startScanning()

                    Log.d(TAG, advertising)
                    Log.d(TAG, scanning)
                }
            }
        }

        gattServer.onPeerReady = { address ->

            handler.post {

                if (running) {
                    registerReadyPeer(address)
                }
            }
        }

        gattClient.onPeerReady = { address ->

            handler.post {

                if (running) {

                    cancelConnectionTimeout(address)

                    connectionManager.markConnected(address)

                    registerReadyPeer(address)
                }
            }
        }

        gattClient.onConnectionFailed = { address, reason ->

            handler.post {

                if (running) {

                    cancelConnectionTimeout(address)

                    connectionManager.markFailed(address)

                    handlePeerDisconnected(address)

                    Log.e(TAG, "$address: $reason")
                }
            }
        }

        gattServer.onPeerDisconnected = { address ->

            handler.post {

                if (running) {
                    handlePeerDisconnected(address)
                }
            }
        }

        gattClient.onPeerDisconnected = { address ->

            handler.post {

                if (running) {

                    cancelConnectionTimeout(address)

                    connectionManager.markDisconnected(address)

                    handlePeerDisconnected(address)
                }
            }
        }

        gattServer.onDataReceived = { address, data ->

            handler.post {

                if (running) {
                    onDataReceived?.invoke(address, data)
                }
            }
        }

        gattClient.onDataReceived = { address, data ->

            handler.post {

                if (running) {
                    onDataReceived?.invoke(address, data)
                }
            }
        }

        gattServer.onSendFailed = { address, reason ->

            handler.post {

                if (running) {
                    onError?.invoke("$address: $reason")
                }
            }
        }

        gattServer.onServerFailure = { reason ->

            handler.post {

                if (running) {

                    stop()

                    onError?.invoke(reason)
                }
            }
        }
    }



    private fun registerReadyPeer(address: String) {

        if (readyPeers.add(address)) {

            Log.d(TAG, "Peer ready: $address")

            onPeerConnected?.invoke(address)
        }
    }

    private fun handlePeerDisconnected(address: String) {

        if (gattClient.isReady(address) ||
            gattServer.isPeerReady(address)
        ) {
            return
        }

        if (readyPeers.remove(address)) {

            Log.d(TAG, "Peer disconnected: $address")

            onPeerDisconnected?.invoke(address)
        }
    }

    private fun processConnectionCandidates() {

        if (!running) return

        connectionManager.removeExpiredPeers()

        val activeConnections =
            connectionManager.getPeers().count {

                it.state ==
                    AutomaticConnectionManager.PeerState.CONNECTING ||

                it.state ==
                    AutomaticConnectionManager.PeerState.CONNECTED
            }

        val availableSlots =
            MAX_OUTGOING_CONNECTIONS - activeConnections

        if (availableSlots <= 0) return

        val candidates =
            connectionManager.getConnectionCandidates()
                .filterNot {

                    gattClient.isReady(it.address) ||
                        gattServer.isPeerReady(it.address)
                }
                .take(availableSlots)

        for (peer in candidates) {

            val address = peer.address

            if (!connectionManager.markConnecting(address)) {
                continue
            }

            Log.d(TAG, "Auto connecting: $address")

            val result = gattClient.connect(address)

            Log.d(TAG, "Connection result: $result")

            if (result == "GATT connection requested") {

                scheduleConnectionTimeout(address)

            } else {

                connectionManager.markFailed(address)
            }
        }
    }


    private fun scheduleConnectionTimeout(address: String) {

        cancelConnectionTimeout(address)

        val timeout = Runnable {

            connectionTimeouts.remove(address)

            if (running && !gattClient.isReady(address)) {

                Log.e(TAG, "Connection timeout: $address")

                gattClient.disconnect(address)

                connectionManager.markFailed(address)
            }
        }

        connectionTimeouts[address] = timeout

        handler.postDelayed(
            timeout,
            CONNECTION_TIMEOUT
        )
    }

    private fun cancelConnectionTimeout(address: String) {

        connectionTimeouts.remove(address)?.let {

            handler.removeCallbacks(it)
        }
    }

    fun sendPacket(
        address: String,
        data: ByteArray
    ): Boolean {

        if (!running) return false

        if (gattClient.isReady(address)) {

            return gattClient.sendPacket(
                address,
                data
            )
        }

        if (gattServer.isPeerReady(address)) {

            return gattServer.sendPacket(
                address,
                data
            )
        }

        return false
    }

    fun getConnectedPeers(): List<String> {

        return readyPeers.toList()
    }


    fun start(): String {

        if (running) {
            return "BLE transport already running"
        }

        running = true

        val result = gattServer.start()

        if (result != "GATT server initialization requested" &&
            result != "GATT server already running"
        ) {

            running = false

            return result
        }

        handler.postDelayed(
            connectionTask,
            CONNECTION_INTERVAL
        )

        Log.d(TAG, "BLE transport starting")

        return "BLE transport starting"
    }


    fun stop() {

        running = false

        handler.removeCallbacks(connectionTask)

        connectionTimeouts.values.forEach {

            handler.removeCallbacks(it)
        }

        connectionTimeouts.clear()

        discoveryManager.stopAll()

        gattClient.disconnectAll()

        gattServer.stop()

        connectionManager.clear()

        val disconnectedPeers = readyPeers.toList()

        readyPeers.clear()

        disconnectedPeers.forEach { address ->

            onPeerDisconnected?.invoke(address)
        }

        Log.d(TAG, "BLE transport stopped")
    }


    fun isRunning(): Boolean {
        return running
    }

}