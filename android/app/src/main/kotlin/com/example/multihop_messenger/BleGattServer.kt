package com.example.multihop_messenger

import android.Manifest
import android.bluetooth.BluetoothDevice
import android.bluetooth.BluetoothGatt
import android.bluetooth.BluetoothGattCharacteristic
import android.bluetooth.BluetoothGattServer
import android.bluetooth.BluetoothGattServerCallback
import android.bluetooth.BluetoothGattService
import android.bluetooth.BluetoothManager
import android.bluetooth.BluetoothProfile
import android.content.Context
import android.content.pm.PackageManager
import android.os.Build
import android.util.Log
import java.util.UUID
import android.bluetooth.BluetoothGattDescriptor
import android.bluetooth.BluetoothStatusCodes
import android.os.Handler
import android.os.Looper


class BleGattServer(
    private val context: Context
) {

    companion object {
        private const val TAG = "MESH_GATT_SERVER"

        val SERVICE_UUID =
            BleDiscoveryManager.SERVICE_UUID

        val MESSAGE_UUID = UUID.fromString(
            "8b32a43c-7a5f-4a52-9a5e-6b80cde41f23"
        )

        val NOTIFICATION_UUID = UUID.fromString(
            "8b32a43c-7a5f-4a52-9a5e-6b80cde41f24"
        )

        val CCCD_UUID = UUID.fromString(
            "00002902-0000-1000-8000-00805f9b34fb"
        )
    }

    private var gattServer: BluetoothGattServer? = null

    @Volatile
    private var serviceReady = false

    var onReady: (() -> Unit)? = null

    var onPeerConnected: ((String) -> Unit)? = null

    var onPeerDisconnected: ((String) -> Unit)? = null

    var onDataReceived: ((String, ByteArray) -> Unit)? = null

    private val packetAssembler = BlePacketAssembler()

    private val lock = Any()

    private val connectedPeers =
        mutableMapOf<String, BluetoothDevice>()

    private val subscribedPeers =
        mutableSetOf<String>()

    private val handler = Handler(Looper.getMainLooper())

    private val indicationQueues =
        linkedMapOf<String, GattWriteQueue>()

    private var activeIndicationAddress: String? = null

    private var indicationTimeout: Runnable? = null

    private val indicationTimeoutMs = 10_000L

    var onQueueDrained: ((String) -> Unit)? = null

    var onSendFailed: ((String, String) -> Unit)? = null

    var onServerFailure: ((String) -> Unit)? = null


    var onPeerReady: ((String) -> Unit)? = null

    fun isPeerReady(address: String): Boolean {
        return synchronized(lock) {
            address in subscribedPeers &&
                address in connectedPeers
        }
    }

    private fun hasPermission(): Boolean {
        return Build.VERSION.SDK_INT < 31 ||
            context.checkSelfPermission(
                Manifest.permission.BLUETOOTH_CONNECT
            ) == PackageManager.PERMISSION_GRANTED
    }

    fun sendPacket(
        address: String,
        data: ByteArray
    ): Boolean {

        if (!hasPermission()) return false

        val fragments = try {

            BlePacketCodec.fragment(data, 20)

        } catch (e: IllegalArgumentException) {

            Log.e(TAG, "Invalid packet", e)

            return false
        }

        synchronized(lock) {

            if (!serviceReady ||
                address !in connectedPeers ||
                address !in subscribedPeers
            ) {
                return false
            }

            val queue = indicationQueues.getOrPut(address) {
                GattWriteQueue()
            }

            if (!queue.enqueue(fragments)) {

                Log.e(TAG, "Indication queue is full: $address")

                return false
            }
        }

        Log.d(
            TAG,
            "Queued ${data.size} bytes, " +
                "${fragments.size} fragments for $address"
        )

        handler.post {
            sendNextIndication()
        }

        return true
    }

    private fun sendNextIndication() {

        synchronized(lock) {

            if (activeIndicationAddress != null) return

            if (!serviceReady || !hasPermission()) return

            val server = gattServer ?: return

            val address = indicationQueues.keys.firstOrNull {
                it in subscribedPeers &&
                    it in connectedPeers &&
                    indicationQueues[it]?.isEmpty() == false
            } ?: return

            val device = connectedPeers[address] ?: return

            val queue = indicationQueues[address] ?: return

            val characteristic = server
                .getService(SERVICE_UUID)
                ?.getCharacteristic(NOTIFICATION_UUID)

            if (characteristic == null) {

                queue.clear()

                onSendFailed?.invoke(
                    address,
                    "Indication characteristic not found"
                )

                return
            }

            val fragment = queue.next() ?: return

            activeIndicationAddress = address

            val started = try {

                if (Build.VERSION.SDK_INT >= 33) {

                    server.notifyCharacteristicChanged(
                        device,
                        characteristic,
                        true,
                        fragment
                    ) == BluetoothStatusCodes.SUCCESS

                } else {

                    @Suppress("DEPRECATION")
                    characteristic.value = fragment

                    @Suppress("DEPRECATION")
                    server.notifyCharacteristicChanged(
                        device,
                        characteristic,
                        true
                    )
                }

            } catch (e: Exception) {

                Log.e(TAG, "Indication error", e)

                false
            }

            if (!started) {

                activeIndicationAddress = null

                queue.clear()

                onSendFailed?.invoke(
                    address,
                    "Unable to start indication"
                )

                handler.post {
                    sendNextIndication()
                }

                return
            }

            val timeout = Runnable {

                val timedOut = synchronized(lock) {
                    activeIndicationAddress == address
                }

                if (timedOut) {

                    Log.e(TAG, "Indication timeout: $address")

                    stop()

                    onServerFailure?.invoke(
                        "Indication timeout: $address"
                    )
                }
            }

            indicationTimeout = timeout

            handler.postDelayed(
                timeout,
                indicationTimeoutMs
            )

            Log.d(
                TAG,
                "Sending indication: ${fragment.size} bytes to $address"
            )
        }
    }


    private val callback =
        object : BluetoothGattServerCallback() {

            override fun onServiceAdded(
                status: Int,
                service: BluetoothGattService
            ) {
                serviceReady =
                    status == BluetoothGatt.GATT_SUCCESS &&
                    service.uuid == SERVICE_UUID

                if (serviceReady) {
                    Log.d(TAG, "GATT service ready")
                    onReady?.invoke()
                } else {
                    Log.e(
                        TAG,
                        "Service registration failed: $status"
                    )
                }
            }

            override fun onConnectionStateChange(
                device: BluetoothDevice,
                status: Int,
                newState: Int
            ) {
                if (!hasPermission()) return

                val address = device.address

                if (
                    status == BluetoothGatt.GATT_SUCCESS &&
                    newState == BluetoothProfile.STATE_CONNECTED
                ) {
                    synchronized(lock) {
                        connectedPeers[address] = device
                    }
                    Log.d(TAG, "Peer connected: $address")
                    onPeerConnected?.invoke(address)
                } else if (
                    newState ==
                    BluetoothProfile.STATE_DISCONNECTED
                ) {
                    Log.d(TAG, "Peer disconnected: $address")
                    synchronized(lock) {
                        connectedPeers.remove(address)
                        subscribedPeers.remove(address)

                        indicationQueues.remove(address)?.clear()
                    }

                    handler.post {
                        sendNextIndication()
                    }
                    onPeerDisconnected?.invoke(address)
                    packetAssembler.clearPeer(address)
                }
            }

            override fun onNotificationSent(
                device: BluetoothDevice,
                status: Int
            ) {

                handler.post {

                    val address = device.address

                    synchronized(lock) {

                        if (activeIndicationAddress != address) {
                            return@post
                        }

                        indicationTimeout?.let {
                            handler.removeCallbacks(it)
                        }

                        indicationTimeout = null

                        activeIndicationAddress = null

                        val queue = indicationQueues[address]

                        if (queue != null) {

                            if (status != BluetoothGatt.GATT_SUCCESS) {

                                queue.clear()

                                onSendFailed?.invoke(
                                    address,
                                    "Indication failed: $status"
                                )

                            } else {

                                queue.complete()

                                Log.d(
                                    TAG,
                                    "Indication completed. Remaining: " +
                                        queue.size()
                                )

                                if (queue.isEmpty()) {

                                    indicationQueues.remove(address)

                                    onQueueDrained?.invoke(address)

                                } else {

                                    // Перемещаем очередь в конец,
                                    // чтобы другие устройства тоже
                                    // могли получить свои фрагменты.

                                    indicationQueues.remove(address)

                                    indicationQueues[address] = queue
                                }
                            }
                        }
                    }

                    sendNextIndication()
                }
            }

            override fun onDescriptorWriteRequest(
                device: BluetoothDevice,
                requestId: Int,
                descriptor: BluetoothGattDescriptor,
                preparedWrite: Boolean,
                responseNeeded: Boolean,
                offset: Int,
                value: ByteArray
            ) {
                if (!hasPermission()) return

                val address = device.address

                val enable = value.contentEquals(
                    BluetoothGattDescriptor.ENABLE_INDICATION_VALUE
                )

                val disable = value.contentEquals(
                    BluetoothGattDescriptor.DISABLE_NOTIFICATION_VALUE
                )

                val result = when {

                    descriptor.uuid != CCCD_UUID ||
                        descriptor.characteristic.uuid != NOTIFICATION_UUID ->
                        BluetoothGatt.GATT_REQUEST_NOT_SUPPORTED

                    preparedWrite ->
                        BluetoothGatt.GATT_REQUEST_NOT_SUPPORTED

                    offset != 0 ->
                        BluetoothGatt.GATT_INVALID_OFFSET

                    !enable && !disable ->
                        BluetoothGatt.GATT_REQUEST_NOT_SUPPORTED

                    else -> BluetoothGatt.GATT_SUCCESS
                }

                var becameReady = false

                if (result == BluetoothGatt.GATT_SUCCESS) {

                    synchronized(lock) {

                        if (enable && address in connectedPeers) {

                            becameReady = subscribedPeers.add(address)

                        } else {

                            subscribedPeers.remove(address)

                            indicationQueues.remove(address)?.clear()
                        }
                    }
                }

                if (responseNeeded) {
                    gattServer?.sendResponse(
                        device,
                        requestId,
                        result,
                        offset,
                        null
                    )
                }

                if (becameReady) {

                    Log.d(TAG, "Peer subscribed: $address")

                    onPeerReady?.invoke(address)
                }
            }

            override fun onDescriptorReadRequest(
                device: BluetoothDevice,
                requestId: Int,
                offset: Int,
                descriptor: BluetoothGattDescriptor
            ) {
                if (!hasPermission()) return

                if (descriptor.uuid != CCCD_UUID ||
                    descriptor.characteristic.uuid != NOTIFICATION_UUID
                ) {
                    gattServer?.sendResponse(
                        device,
                        requestId,
                        BluetoothGatt.GATT_REQUEST_NOT_SUPPORTED,
                        offset,
                        null
                    )
                    return
                }

                val subscribed = synchronized(lock) {
                    device.address in subscribedPeers
                }

                val value = if (subscribed) {
                    BluetoothGattDescriptor.ENABLE_INDICATION_VALUE
                } else {
                    BluetoothGattDescriptor.DISABLE_NOTIFICATION_VALUE
                }

                if (offset !in 0..value.size) {
                    gattServer?.sendResponse(
                        device,
                        requestId,
                        BluetoothGatt.GATT_INVALID_OFFSET,
                        offset,
                        null
                    )
                    return
                }

                gattServer?.sendResponse(
                    device,
                    requestId,
                    BluetoothGatt.GATT_SUCCESS,
                    offset,
                    value.copyOfRange(offset, value.size)
                )
            }

            override fun onCharacteristicWriteRequest(
                device: BluetoothDevice,
                requestId: Int,
                characteristic: BluetoothGattCharacteristic,
                preparedWrite: Boolean,
                responseNeeded: Boolean,
                offset: Int,
                value: ByteArray
            ) {
                if (!hasPermission()) return

                val result = when {
                    characteristic.uuid != MESSAGE_UUID ->
                        BluetoothGatt.GATT_REQUEST_NOT_SUPPORTED

                    preparedWrite ->
                        BluetoothGatt.GATT_REQUEST_NOT_SUPPORTED

                    offset != 0 ->
                        BluetoothGatt.GATT_INVALID_OFFSET

                    value.isEmpty() ->
                        BluetoothGatt.GATT_INVALID_ATTRIBUTE_LENGTH

                    else -> BluetoothGatt.GATT_SUCCESS
                }

                if (responseNeeded) {
                    gattServer?.sendResponse(
                        device,
                        requestId,
                        result,
                        offset,
                        null
                    )
                }

                if (result != BluetoothGatt.GATT_SUCCESS) {
                    return
                }

                Log.d(
                    TAG,
                    "Received ${value.size} bytes"
                )

                val packet = packetAssembler.accept(
                    device.address,
                    value
                )

                if (packet != null) {

                    Log.d(
                        TAG,
                        "Complete packet received: ${packet.size} bytes"
                    )

                    onDataReceived?.invoke(
                        device.address,
                        packet
                    )
                }
            }
        }

    fun start(): String {
        if (!hasPermission()) {
            return "Bluetooth permission required"
        }

        if (gattServer != null) {
            return if (serviceReady) {
                "GATT server already running"
            } else {
                "GATT server initializing"
            }
        }

        return try {
            val manager = context.getSystemService(
                Context.BLUETOOTH_SERVICE
            ) as BluetoothManager

            gattServer = manager.openGattServer(
                context,
                callback
            ) ?: return "Unable to open GATT server"

            val service = BluetoothGattService(
                SERVICE_UUID,
                BluetoothGattService.SERVICE_TYPE_PRIMARY
            )

            val characteristic =
                BluetoothGattCharacteristic(
                    MESSAGE_UUID,
                    BluetoothGattCharacteristic.PROPERTY_WRITE,
                    BluetoothGattCharacteristic.PERMISSION_WRITE
                )

            service.addCharacteristic(characteristic)

            val notificationCharacteristic =
                BluetoothGattCharacteristic(
                    NOTIFICATION_UUID,
                    BluetoothGattCharacteristic.PROPERTY_INDICATE,
                    0
                )

            val descriptor = BluetoothGattDescriptor(
                CCCD_UUID,
                BluetoothGattDescriptor.PERMISSION_READ or
                    BluetoothGattDescriptor.PERMISSION_WRITE
            )

            notificationCharacteristic.addDescriptor(descriptor)

            service.addCharacteristic(notificationCharacteristic)

            if (gattServer?.addService(service) != true) {
                stop()
                return "Unable to register GATT service"
            }

            "GATT server initialization requested"

        } catch (e: Exception) {
            Log.e(TAG, "Server error", e)
            stop()
            "GATT server error: ${e.message}"
        }
    }

    fun isReady(): Boolean {
        return serviceReady
    }

    fun stop() {

        val server = synchronized(lock) {

            serviceReady = false

            indicationTimeout?.let {
                handler.removeCallbacks(it)
            }

            indicationTimeout = null

            activeIndicationAddress = null

            indicationQueues.values.forEach {
                it.clear()
            }

            indicationQueues.clear()

            connectedPeers.clear()

            subscribedPeers.clear()

            packetAssembler.clear()

            val currentServer = gattServer

            gattServer = null

            currentServer
        }

        try {

            server?.close()

        } catch (e: Exception) {

            Log.e(TAG, "Server close error", e)
        }

        Log.d(TAG, "GATT server stopped")
    }
}