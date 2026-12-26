package com.example.multihop_messenger

import android.util.Log
import android.Manifest
import android.bluetooth.BluetoothAdapter
import android.bluetooth.BluetoothManager
import android.bluetooth.BluetoothServerSocket
import android.bluetooth.BluetoothSocket
import android.content.Context
import android.content.pm.PackageManager
import android.os.Build
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.EventChannel
import io.flutter.plugin.common.MethodChannel
import java.io.BufferedReader
import java.io.BufferedWriter
import java.io.IOException
import java.io.InputStreamReader
import java.io.OutputStreamWriter
import java.util.UUID

import android.bluetooth.BluetoothDevice
import android.content.BroadcastReceiver
import android.content.Intent
import android.content.IntentFilter
import android.app.Activity
import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent

class MainActivity : FlutterActivity() {
    private fun notificationsAllowed(): Boolean =
        (Build.VERSION.SDK_INT < 33 ||
            checkSelfPermission(Manifest.permission.POST_NOTIFICATIONS) == PackageManager.PERMISSION_GRANTED) &&
            getSystemService(NotificationManager::class.java).areNotificationsEnabled()

    private fun showMessageNotification() {
        if (!notificationsAllowed()) return
        val manager = getSystemService(NotificationManager::class.java)
        val channelId = "incoming_messages"
        if (Build.VERSION.SDK_INT >= 26) {
            manager.createNotificationChannel(
                NotificationChannel(channelId, "Incoming messages", NotificationManager.IMPORTANCE_DEFAULT)
            )
        }
        val intent = Intent(this, MainActivity::class.java).apply {
            flags = Intent.FLAG_ACTIVITY_CLEAR_TOP or Intent.FLAG_ACTIVITY_SINGLE_TOP
        }
        val pending = PendingIntent.getActivity(
            this, 0, intent, PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
        )
        val builder = if (Build.VERSION.SDK_INT >= 26) Notification.Builder(this, channelId)
            else Notification.Builder(this)
        val notification = builder
            .setSmallIcon(android.R.drawable.stat_notify_chat)
            .setContentTitle("Mesh Messenger")
            .setContentText("New message")
            .setContentIntent(pending)
            .setAutoCancel(true)
            .build()
        try {
            manager.notify(2101, notification)
        } catch (_: SecurityException) {
            // Permission may have been revoked while the app was running.
        }
    }
    private val methodChannelName = "multihop/bluetooth"
    private val eventChannelName = "multihop/bluetooth_events"
    private val permissionRequestCode = 1001
    private val serviceName = "MultiHopMessenger"
    private val serviceUUID = UUID.fromString("8b32a43c-7a5f-4a52-9a5e-6b80cde41f21")

    private val bleListener: (String, String, String?) -> Unit = { type, value, address ->
        sendEvent(type, value, address)
        if (type == "peerConnected" || type == "peerDisconnected" || type == "transportChanged") refreshStatus()
    }

    private val discoveredDevices = mutableMapOf<String, Map<String, String>>()
    private var discoveryReceiverRegistered = false

    private data class PeerConnection(
        val socket: BluetoothSocket,
        val writer: BufferedWriter
    )

    private val lock = Any()
    private val peers = mutableMapOf<String, PeerConnection>()
    private val connectingAddresses = mutableSetOf<String>()
    private var serverSocket: BluetoothServerSocket? = null
    @Volatile private var serverRunning = false
    @Volatile private var eventSink: EventChannel.EventSink? = null
    @Volatile private var connectionStatus = "Disconnected"


    private val discoveryReceiver = object : BroadcastReceiver() {
        override fun onReceive(context: Context, intent: Intent) {
            when (intent.action) {
                BluetoothDevice.ACTION_FOUND -> {
                    if (!hasConnectPermission()) return

                    val device = if (Build.VERSION.SDK_INT >= 33) {
                        intent.getParcelableExtra(
                            BluetoothDevice.EXTRA_DEVICE,
                            BluetoothDevice::class.java
                        )
                    } else {
                        @Suppress("DEPRECATION")
                        intent.getParcelableExtra<BluetoothDevice>(
                            BluetoothDevice.EXTRA_DEVICE
                        )
                    } ?: return

                    val address = device.address
                    val name = device.name ?: "Unknown device"

                    val info = mapOf(
                        "name" to name,
                        "address" to address
                    )

                    discoveredDevices[address] = info

                    runOnUiThread {
                        eventSink?.success(
                            mapOf(
                                "type" to "deviceFound",
                                "value" to info
                            )
                        )
                    }
                }

                BluetoothAdapter.ACTION_DISCOVERY_FINISHED -> {
                    sendEvent("discoveryFinished", "Discovery finished")
                }
            }
        }
    }

    private fun startBleDiscovery(): String {
        val adapter = bluetoothAdapter ?: return "Bluetooth not supported"
        if (!hasConnectPermission() || !hasScanPermission() ||
            (Build.VERSION.SDK_INT >= 31 && checkSelfPermission(Manifest.permission.BLUETOOTH_ADVERTISE) != PackageManager.PERMISSION_GRANTED) ||
            (Build.VERSION.SDK_INT in 23..30 && checkSelfPermission(Manifest.permission.ACCESS_FINE_LOCATION) != PackageManager.PERMISSION_GRANTED)) {
            return "Bluetooth permissions required"
        }
        if (!adapter.isEnabled) return "Bluetooth is OFF"
        return try {
            val intent = Intent(this, MeshForegroundService::class.java)
            if (Build.VERSION.SDK_INT >= 26) startForegroundService(intent)
            else startService(intent)
            "BLE transport starting"
        } catch (e: Exception) {
            "Foreground service start failed: ${e.message}"
        }
    }

    private fun stopBleDiscovery(): String {
        stopService(Intent(this, MeshForegroundService::class.java))
        return "BLE transport stop requested"
    }

    private fun startDiscovery(): String {
        if (!hasScanPermission() || !hasConnectPermission()) {
            return "Bluetooth permissions required"
        }

        val adapter = bluetoothAdapter
            ?: return "Bluetooth not supported"

        if (!adapter.isEnabled) {
            return "Bluetooth is OFF"
        }

        if (!discoveryReceiverRegistered) {
            val filter = IntentFilter().apply {
                addAction(BluetoothDevice.ACTION_FOUND)
                addAction(BluetoothAdapter.ACTION_DISCOVERY_FINISHED)
            }

            if (Build.VERSION.SDK_INT >= 33) {
                registerReceiver(
                    discoveryReceiver,
                    filter,
                    Context.RECEIVER_EXPORTED
                )
            } else {
                registerReceiver(discoveryReceiver, filter)
            }

            discoveryReceiverRegistered = true
        }

        discoveredDevices.clear()

        if (adapter.isDiscovering) {
            adapter.cancelDiscovery()
        }

        return if (adapter.startDiscovery()) {
            "Discovery started"
        } else {
            "Failed to start discovery"
        }
    }

    private fun requestDiscoverable(): String {
        if (!hasConnectPermission()) {
            return "Bluetooth connect permission required"
        }

        val adapter = bluetoothAdapter
            ?: return "Bluetooth not supported"

        if (!adapter.isEnabled) {
            return "Bluetooth is OFF"
        }

        val intent = Intent(
            BluetoothAdapter.ACTION_REQUEST_DISCOVERABLE
        ).apply {
            putExtra(
                BluetoothAdapter.EXTRA_DISCOVERABLE_DURATION,
                300
            )
        }

        return try {
            startActivity(intent)
            "Discoverability request started"
        } catch (e: Exception) {
            "Discoverability request failed: ${e.message}"
        }
    }
        


    private fun stopDiscovery(): String {
        if (!hasScanPermission()) {
            return "Bluetooth scan permission required"
        }

        val adapter = bluetoothAdapter
            ?: return "Bluetooth not supported"

        if (adapter.isDiscovering) {
            adapter.cancelDiscovery()
        }

        return "Discovery stopped"
    }

    private val bluetoothAdapter: BluetoothAdapter?
        get() = (getSystemService(Context.BLUETOOTH_SERVICE) as BluetoothManager).adapter

    private fun hasConnectPermission() = Build.VERSION.SDK_INT < 31 ||
        checkSelfPermission(Manifest.permission.BLUETOOTH_CONNECT) == PackageManager.PERMISSION_GRANTED

    private fun hasScanPermission() = Build.VERSION.SDK_INT < 31 ||
        checkSelfPermission(Manifest.permission.BLUETOOTH_SCAN) == PackageManager.PERMISSION_GRANTED

    private fun requestBluetoothPermission() {
        if (Build.VERSION.SDK_INT >= 31) {
            requestPermissions(
                arrayOf(Manifest.permission.BLUETOOTH_CONNECT, Manifest.permission.BLUETOOTH_SCAN, Manifest.permission.BLUETOOTH_ADVERTISE),
                permissionRequestCode
            )
        } else if (Build.VERSION.SDK_INT >= 23) {
            requestPermissions(arrayOf(Manifest.permission.ACCESS_FINE_LOCATION), permissionRequestCode)
        }
    }

    private fun sendEvent(type: String, value: String, address: String? = null) {
        runOnUiThread {
            val event = mutableMapOf<String, String>("type" to type, "value" to value)
            if (address != null) event["address"] = address
            eventSink?.success(event)
        }
    }

    private fun refreshStatus() {
        runOnUiThread {
            val count = synchronized(lock) { peers.size } + MeshForegroundService.connectedAddresses().size
            connectionStatus = if (count > 0) "Connected ($count)" else if (serverRunning || MeshForegroundService.isTransportRunning()) "Waiting for connection..." else "Disconnected"
            sendEvent("status", connectionStatus)
            sendEvent("peersChanged", count.toString())
        }
    }

    private fun closeServerSocket() {
        serverRunning = false
        val socket = synchronized(lock) {
            val old = serverSocket
            serverSocket = null
            old
        }
        try { socket?.close() } catch (_: IOException) { }
    }

    private fun closePeer(address: String, expected: BluetoothSocket? = null) {
        val peer = synchronized(lock) {
            val current = peers[address]
            if (current == null || (expected != null && current.socket !== expected)) null
            else peers.remove(address)
        } ?: return
        try { peer.socket.close() } catch (_: IOException) { }
        sendEvent("peerDisconnected", address, address)
        refreshStatus()
    }

    private fun registerPeer(socket: BluetoothSocket) {
        if (!hasConnectPermission()) {
            try { socket.close() } catch (_: IOException) { }
            return
        }
        val address = socket.remoteDevice.address
        val writer = try {
            BufferedWriter(OutputStreamWriter(socket.outputStream, Charsets.UTF_8))
        } catch (_: IOException) {
            try { socket.close() } catch (_: IOException) { }
            return
        }
        val inserted = synchronized(lock) {
            if (peers.containsKey(address)) false
            else {
                peers[address] = PeerConnection(socket, writer)
                true
            }
        }
        if (!inserted) {
            try { socket.close() } catch (_: IOException) { }
            return
        }
        sendEvent("peerConnected", address, address)
        refreshStatus()
        Thread {
            try {
                val reader = BufferedReader(InputStreamReader(socket.inputStream, Charsets.UTF_8))
                while (true) {
                    val line = reader.readLine() ?: break
                    sendEvent("message", line, address)
                }
            } catch (_: IOException) {
                // Remote device disconnected.
            } finally {
                closePeer(address, socket)
            }
        }.start()
    }

    private fun startBluetoothServer(): String {
        if (!hasConnectPermission()) return "Bluetooth permission required"
        val adapter = bluetoothAdapter ?: return "Bluetooth not supported"
        if (!adapter.isEnabled) return "Bluetooth is OFF"
        if (serverRunning) return "Server is already running"
        return try {
            val listener = adapter.listenUsingInsecureRfcommWithServiceRecord(serviceName, serviceUUID)
            Log.d("MESH_BT", "Insecure RFCOMM server started")
            synchronized(lock) { serverSocket = listener }
            serverRunning = true
            refreshStatus()
            Thread {
                try {
                    while (serverRunning) {
                        val incoming = listener.accept()
                        Log.d("MESH_BT", "Incoming connection: ${incoming.remoteDevice.address}")
                        if (serverRunning) registerPeer(incoming)
                        else try { incoming.close() } catch (_: IOException) { }
                    }
                } catch (e: IOException) {
                    if (serverRunning) sendEvent("error", "Server error: ${e.message}")
                } finally {
                    // Do not close a newer listener from an older server thread.
                    synchronized(lock) {
                        if (serverSocket === listener) {
                            serverSocket = null
                            serverRunning = false
                        }
                    }
                    try { listener.close() } catch (_: IOException) { }
                    refreshStatus()
                }
            }.start()
            "Waiting for connection..."
        } catch (e: Exception) {
            sendEvent("error", "Server error: ${e.message}")
            "Server error: ${e.message}"
        }
    }

    private fun getPairedDevices(): List<Map<String, String>> {
        if (!hasConnectPermission()) throw SecurityException("Bluetooth permission required")
        val adapter = bluetoothAdapter ?: throw IllegalStateException("Bluetooth not supported")
        if (!adapter.isEnabled) throw IllegalStateException("Bluetooth is OFF")
        return adapter.bondedDevices.map { device ->
            mapOf("name" to (device.name ?: "Unknown device"), "address" to device.address)
        }.sortedBy { it["name"] }
    }

    private fun connectToDevice(address: String): String {
        if (!hasConnectPermission()) return "Bluetooth permission required"
        val adapter = bluetoothAdapter ?: return "Bluetooth not supported"
        if (!adapter.isEnabled) return "Bluetooth is OFF"
        if (!BluetoothAdapter.checkBluetoothAddress(address)) return "Invalid Bluetooth address"
        synchronized(lock) {
            if (peers.containsKey(address)) return "Already connected"
            if (!connectingAddresses.add(address)) return "Already connecting"
        }
        Thread {
            var socket: BluetoothSocket? = null
            try {
                val device = adapter.getRemoteDevice(address)
                Log.d("MESH_BT", "Connecting to $address")
                Log.d("MESH_BT", "Bond state: ${device.bondState}")

                socket = device.createInsecureRfcommSocketToServiceRecord(serviceUUID)

                Log.d("MESH_BT", "Socket created")

                if (hasScanPermission()) adapter.cancelDiscovery()

                Log.d("MESH_BT", "Connecting socket...")

                socket.connect()

                Log.d("MESH_BT", "Socket connected successfully")

                registerPeer(socket)
                socket = null // Ownership transferred to registerPeer.
            } catch (e: Exception) {
                Log.e("MESH_BT", "Connection failed: $address", e)

                sendEvent("error", "Connection failed ($address): ${e.message}", address)
            } finally {
                try { socket?.close() } catch (_: IOException) { }
                synchronized(lock) { connectingAddresses.remove(address) }
            }
        }.start()
        return "Connecting..."
    }

    private fun sendMessageToDevice(address: String, message: String): String {
        if (message.isBlank()) return "Message is empty"
        if (message.contains('\n') || message.contains('\r')) return "Multiline messages are not supported yet"
        val peer = synchronized(lock) { peers[address] } ?: return "Not connected: $address"
        return try {
            synchronized(peer.writer) {
                peer.writer.write(message)
                peer.writer.newLine()
                peer.writer.flush()
            }
            "Message sent"
        } catch (e: IOException) {
            closePeer(address, peer.socket)
            "Send failed: ${e.message}"
        }
    }

    private fun sendToPeer(address: String, message: String, result: MethodChannel.Result) {
        if (address.startsWith("ble:")) {
            if (message.isBlank()) {
                result.success("Message is empty")
                return
            }
            val accepted = MeshForegroundService.sendPacket(address, message.toByteArray(Charsets.UTF_8))
            // Existing Dart contract: accepted for transport, not delivered to recipient.
            result.success(if (accepted) "Message sent" else "Send failed: BLE peer unavailable or queue full")
        } else {
            Thread {
                val response = sendMessageToDevice(address, message)
                runOnUiThread { result.success(response) }
            }.start()
        }
    }

    private fun getConnectedAddresses(): List<String> =
        synchronized(lock) { peers.keys.toList() } + MeshForegroundService.connectedAddresses()

    private fun getConnectedDevices(): List<Map<String, String>> =
        getConnectedAddresses().map { mapOf("address" to it) }

    private fun disconnect(): String {
        stopBleDiscovery()
        closeServerSocket()
        val addresses = synchronized(lock) { peers.keys.toList() }
        addresses.forEach { closePeer(it) }
        refreshStatus()
        return "Disconnected"
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        EventChannel(flutterEngine.dartExecutor.binaryMessenger, eventChannelName)
            .setStreamHandler(object : EventChannel.StreamHandler {
                override fun onListen(arguments: Any?, events: EventChannel.EventSink?) {
                    eventSink = events
                    MeshForegroundService.listener = bleListener
                    MeshForegroundService.connectedAddresses().forEach { sendEvent("peerConnected", it, it) }
                    refreshStatus()
                }
                override fun onCancel(arguments: Any?) {
                    eventSink = null
                    if (MeshForegroundService.listener === bleListener) MeshForegroundService.listener = null
                }
            })

        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, methodChannelName)
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "requestMessageNotifications" -> {
                        if (Build.VERSION.SDK_INT >= 33 && !notificationsAllowed()) {
                            requestPermissions(arrayOf(Manifest.permission.POST_NOTIFICATIONS), 1002)
                        }
                        result.success(notificationsAllowed())
                    }
                    "showMessageNotification" -> {
                        showMessageNotification()
                        result.success(null)
                    }

                    "getMeshServiceState" -> result.success(MeshForegroundService.state())
                    "getMeshConnectedPeers" -> result.success(MeshForegroundService.connectedAddresses())
                    "startMeshService", "startBleDiscovery" -> {
                        result.success(startBleDiscovery())
                    }   

                    "stopMeshService", "stopBleDiscovery" -> {
                        result.success(stopBleDiscovery())
                    }

                    "startDiscovery" -> {
                        result.success(startDiscovery())
                    }
                    "requestDiscoverable" -> {
                        result.success(requestDiscoverable())
                    }
                    "stopDiscovery" -> {
                        result.success(stopDiscovery())
                    }
                    "getDiscoveredDevices" -> {
                        result.success(discoveredDevices.values.toList())
                    }
                    "checkBluetooth" -> {
                        val adapter = bluetoothAdapter
                        result.success(when {
                            adapter == null -> "Bluetooth not supported"
                            !hasConnectPermission() -> "Bluetooth permission required"
                            adapter.isEnabled -> "Bluetooth is ON"
                            else -> "Bluetooth is OFF"
                        })
                    }
                    "requestBluetoothPermission" -> {
                        requestBluetoothPermission()
                        result.success("Permission request started")
                    }
                    "startServer" -> result.success(startBluetoothServer())
                    "stopServer" -> {
                        closeServerSocket()
                        refreshStatus()
                        result.success("Server stopped")
                    }
                    "getPairedDevices" -> try {
                        result.success(getPairedDevices())
                    } catch (e: Exception) {
                        result.error("BLUETOOTH_ERROR", e.message, null)
                    }
                    "connectToDevice" -> {
                        val address = call.argument<String>("address")
                        if (address.isNullOrBlank()) result.error("INVALID_ADDRESS", "Device address is missing", null)
                        else result.success(connectToDevice(address))
                    }
                    "getConnectionStatus" -> result.success(connectionStatus)
                    "getConnectedDevices" -> result.success(getConnectedDevices())
                    "sendMessage" -> {
                        val message = call.argument<String>("message") ?: ""
                        val addresses = getConnectedAddresses()
                        when (addresses.size) {
                            0 -> result.success("Not connected")
                            1 -> sendToPeer(addresses.first(), message, result)
                            else -> result.success("Multiple devices connected; use sendMessageToDevice")
                        }
                    }
                    "sendMessageToDevice" -> {
                        val address = call.argument<String>("address")
                        val message = call.argument<String>("message") ?: ""
                        if (address.isNullOrBlank()) result.error("INVALID_ADDRESS", "Device address is missing", null)
                        else sendToPeer(address, message, result)
                    }
                    "disconnectDevice" -> {
                        val address = call.argument<String>("address")
                        if (address.isNullOrBlank()) result.error("INVALID_ADDRESS", "Device address is missing", null)
                        else {
                            if (address.startsWith("ble:")) {
                                result.success("Stop BLE discovery to disconnect automatic BLE peers")
                            } else {
                                closePeer(address)
                                result.success("Disconnected: $address")
                            }
                        }
                    }
                    "disconnect" -> result.success(disconnect())
                    else -> result.notImplemented()
                }
            }
    }

    override fun onRequestPermissionsResult(
        requestCode: Int,
        permissions: Array<out String>,
        grantResults: IntArray
    ) {
        super.onRequestPermissionsResult(
            requestCode,
            permissions,
            grantResults
        )

        if (requestCode == permissionRequestCode) {

            val granted = grantResults.isNotEmpty() &&
                grantResults.all {
                    it == PackageManager.PERMISSION_GRANTED
                }

            sendEvent(
                "bluetoothPermissionResult",
                granted.toString()
            )
        }
    }

    override fun onDestroy() {
        if (MeshForegroundService.listener === bleListener) MeshForegroundService.listener = null
        eventSink = null
        closeServerSocket()
        synchronized(lock) { peers.keys.toList() }.forEach { closePeer(it) }
        if (discoveryReceiverRegistered) {
            unregisterReceiver(discoveryReceiver)
            discoveryReceiverRegistered = false
        }
        super.onDestroy()
    }
}
