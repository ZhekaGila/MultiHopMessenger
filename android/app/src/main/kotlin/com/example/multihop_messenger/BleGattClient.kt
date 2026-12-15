package com.example.multihop_messenger

import android.Manifest
import android.bluetooth.BluetoothAdapter
import android.bluetooth.BluetoothDevice
import android.bluetooth.BluetoothGatt
import android.bluetooth.BluetoothGattCallback
import android.bluetooth.BluetoothGattCharacteristic
import android.bluetooth.BluetoothProfile
import android.content.Context
import android.content.pm.PackageManager
import android.os.Build
import android.util.Log

import android.bluetooth.BluetoothGattDescriptor
import android.bluetooth.BluetoothStatusCodes
import android.os.Handler
import android.os.Looper

class BleGattClient(
    private val context: Context,
    private val adapter: BluetoothAdapter
) {

    private val handler = Handler(Looper.getMainLooper())

    private val writeTimeoutMs = 10_000L

    var onQueueDrained: ((String) -> Unit)? = null

    var onDataReceived: ((String, ByteArray) -> Unit)? = null

    companion object {
        private const val TAG = "MESH_GATT_CLIENT"
    }

    private data class Connection(
        val gatt: BluetoothGatt,
        var characteristic: BluetoothGattCharacteristic? = null,
        var notificationCharacteristic: BluetoothGattCharacteristic? = null,
        var ready: Boolean = false,
        val writeQueue: GattWriteQueue = GattWriteQueue(),
        var writeTimeout: Runnable? = null,
        var subscriptionTimeout: Runnable? = null,
        val packetAssembler: BlePacketAssembler = BlePacketAssembler()
    )

    private val connections =
        mutableMapOf<String, Connection>()

    private val lock = Any()

    var onPeerReady: ((String) -> Unit)? = null

    var onPeerDisconnected: ((String) -> Unit)? = null

    var onConnectionFailed: ((String, String) -> Unit)? = null

    private fun hasPermission(): Boolean {
        return Build.VERSION.SDK_INT < 31 ||
            context.checkSelfPermission(
                Manifest.permission.BLUETOOTH_CONNECT
            ) == PackageManager.PERMISSION_GRANTED
    }

    private fun fail(
        gatt: BluetoothGatt,
        reason: String
    ) {
        val address = gatt.device.address

        val removed = synchronized(lock) {
            if (connections[address]?.gatt === gatt) {
                connections.remove(address)?.let {
                    clearWriteState(it)
                }
                true
            } else {
                false
            }
        }

        if (!removed) return

        Log.e(TAG, "$address: $reason")

        try {
            gatt.close()
        } catch (e: Exception) {
            Log.e(TAG, "Close error", e)
        }

        onConnectionFailed?.invoke(address, reason)
    }

    private fun clearWriteState(connection: Connection) {

        connection.writeTimeout?.let {
            handler.removeCallbacks(it)
        }

        connection.subscriptionTimeout?.let {
            handler.removeCallbacks(it)
        }

        connection.subscriptionTimeout = null

        connection.packetAssembler.clear()

        connection.writeTimeout = null

        connection.writeQueue.clear()

        connection.ready = false
    }


    private fun handleIncomingFragment(
        gatt: BluetoothGatt,
        characteristic: BluetoothGattCharacteristic,
        value: ByteArray
    ) {
        if (characteristic.uuid !=
            BleGattServer.NOTIFICATION_UUID
        ) {
            return
        }

        handler.post {

            val address = gatt.device.address

            val packet = synchronized(lock) {

                val connection = connections[address]
                    ?: return@post

                if (connection.gatt !== gatt) {
                    return@post
                }

                connection.packetAssembler.accept(
                    address,
                    value
                )
            }

            if (packet != null) {

                Log.d(
                    TAG,
                    "Complete packet received: ${packet.size} bytes"
                )

                onDataReceived?.invoke(address, packet)
            }
        }
    }

    private val callback = object : BluetoothGattCallback() {



        override fun onDescriptorWrite(
            gatt: BluetoothGatt,
            descriptor: BluetoothGattDescriptor,
            status: Int
        ) {
            handler.post {

                val address = gatt.device.address

                val ready = synchronized(lock) {

                    val connection = connections[address]
                        ?: return@post

                    if (connection.gatt !== gatt) {
                        return@post
                    }

                    if (descriptor.uuid != BleGattServer.CCCD_UUID ||
                        descriptor.characteristic.uuid !=
                            BleGattServer.NOTIFICATION_UUID
                    ) {
                        return@post
                    }

                    connection.subscriptionTimeout?.let {
                        handler.removeCallbacks(it)
                    }

                    connection.subscriptionTimeout = null

                    if (status != BluetoothGatt.GATT_SUCCESS) {

                        fail(gatt, "Subscription failed: $status")

                        return@post
                    }

                    if (connection.ready) {
                        false
                    } else {
                        connection.ready = true
                        true
                    }
                }

                if (ready) {

                    Log.d(TAG, "Bidirectional peer ready: $address")

                    onPeerReady?.invoke(address)
                }
            }
        }

        override fun onCharacteristicChanged(
            gatt: BluetoothGatt,
            characteristic: BluetoothGattCharacteristic,
            value: ByteArray
        ) {
            handleIncomingFragment(
                gatt,
                characteristic,
                value.copyOf()
            )
        }

        @Suppress("DEPRECATION")
        override fun onCharacteristicChanged(
            gatt: BluetoothGatt,
            characteristic: BluetoothGattCharacteristic
        ) {
            val value = characteristic.value ?: return

            handleIncomingFragment(
                gatt,
                characteristic,
                value.copyOf()
            )
        }

        override fun onConnectionStateChange(
            gatt: BluetoothGatt,
            status: Int,
            newState: Int
        ) {
            val address = gatt.device.address

            val active = synchronized(lock) {
                connections[address]?.gatt === gatt
            }

            if (!active) return

            if (status != BluetoothGatt.GATT_SUCCESS) {
                fail(gatt, "Connection error: $status")
                return
            }

            when (newState) {

                BluetoothProfile.STATE_CONNECTED -> {
                    Log.d(TAG, "Connected: $address")

                    try {
                        if (!gatt.discoverServices()) {
                            fail(
                                gatt,
                                "Service discovery rejected"
                            )
                        }
                    } catch (e: Exception) {
                        fail(
                            gatt,
                            "Discovery error: ${e.message}"
                        )
                    }
                }

                BluetoothProfile.STATE_DISCONNECTED -> {
                    val removed = synchronized(lock) {
                        if (connections[address]?.gatt === gatt) {
                            connections.remove(address)?.let {
                                clearWriteState(it)
                            }
                            true
                        } else {
                            false
                        }
                    }

                    if (!removed) return

                    gatt.close()

                    Log.d(TAG, "Disconnected: $address")

                    onPeerDisconnected?.invoke(address)
                }
            }
        }

        override fun onCharacteristicWrite(
            gatt: BluetoothGatt,
            characteristic: BluetoothGattCharacteristic,
            status: Int
        ) {

            handler.post {

                val address = gatt.device.address

                synchronized(lock) {

                    val connection = connections[address]

                    if (connection == null ||
                        connection.gatt !== gatt
                    ) {
                        return@post
                    }

                    if (characteristic.uuid !=
                        BleGattServer.MESSAGE_UUID
                    ) {
                        return@post
                    }

                    if (!connection.writeQueue.isBusy()) {
                        return@post
                    }

                    connection.writeTimeout?.let {
                        handler.removeCallbacks(it)
                    }

                    connection.writeTimeout = null

                    if (status != BluetoothGatt.GATT_SUCCESS) {

                        fail(gatt, "GATT write failed: $status")

                        return@post
                    }

                    connection.writeQueue.complete()

                    Log.d(
                        TAG,
                        "Write completed. Remaining: " +
                            connection.writeQueue.size()
                    )

                    if (connection.writeQueue.isEmpty()) {

                        onQueueDrained?.invoke(address)

                    } else {

                        writeNext(address)
                    }
                }
            }
        }



        override fun onServicesDiscovered(
            gatt: BluetoothGatt,
            status: Int
        ) {
            handler.post {

                val address = gatt.device.address

                synchronized(lock) {

                    val connection = connections[address]
                        ?: return@post

                    if (connection.gatt !== gatt) {
                        return@post
                    }

                    if (status != BluetoothGatt.GATT_SUCCESS) {
                        fail(gatt, "Service discovery failed: $status")
                        return@post
                    }

                    val service = gatt.getService(
                        BleGattServer.SERVICE_UUID
                    )

                    val characteristic = service?.getCharacteristic(
                        BleGattServer.MESSAGE_UUID
                    )

                    val notification = service?.getCharacteristic(
                        BleGattServer.NOTIFICATION_UUID
                    )

                    val descriptor = notification?.getDescriptor(
                        BleGattServer.CCCD_UUID
                    )

                    if (characteristic == null ||
                        notification == null ||
                        descriptor == null
                    ) {
                        fail(gatt, "Required GATT attributes not found")
                        return@post
                    }

                    if (
                        characteristic.properties and
                        BluetoothGattCharacteristic.PROPERTY_WRITE == 0
                    ) {
                        fail(gatt, "Characteristic is not writable")
                        return@post
                    }

                    if (
                        notification.properties and
                        BluetoothGattCharacteristic.PROPERTY_INDICATE == 0
                    ) {
                        fail(gatt, "Indications are not supported")
                        return@post
                    }

                    connection.characteristic = characteristic
                    connection.notificationCharacteristic = notification

                    val started = try {

                        if (!gatt.setCharacteristicNotification(
                                notification,
                                true
                            )
                        ) {
                            false
                        } else if (Build.VERSION.SDK_INT >= 33) {

                            gatt.writeDescriptor(
                                descriptor,
                                BluetoothGattDescriptor.ENABLE_INDICATION_VALUE
                            ) == BluetoothStatusCodes.SUCCESS

                        } else {

                            @Suppress("DEPRECATION")
                            descriptor.value =
                                BluetoothGattDescriptor.ENABLE_INDICATION_VALUE

                            @Suppress("DEPRECATION")
                            gatt.writeDescriptor(descriptor)
                        }

                    } catch (e: Exception) {

                        Log.e(TAG, "Subscription error", e)

                        false
                    }

                    if (!started) {
                        fail(gatt, "Unable to subscribe")
                        return@post
                    }

                    val timeout = Runnable {

                        synchronized(lock) {

                            val active = connections[address]

                            if (active?.gatt === gatt &&
                                !active.ready
                            ) {
                                fail(gatt, "Subscription timeout")
                            }
                        }
                    }

                    connection.subscriptionTimeout = timeout

                    handler.postDelayed(timeout, 10_000L)

                    Log.d(TAG, "Subscription requested: $address")
                }
            }
        }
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

            val connection = connections[address]
                ?: return false

            if (!connection.ready) return false

            if (!connection.writeQueue.enqueue(fragments)) {

                Log.e(TAG, "Write queue is full: $address")

                return false
            }
        }

        Log.d(
            TAG,
            "Queued ${data.size} bytes, " +
                "${fragments.size} fragments for $address"
        )

        handler.post {
            writeNext(address)
        }

        return true
    }

    private fun writeNext(address: String) {

        synchronized(lock) {

            val connection = connections[address]
                ?: return

            if (!connection.ready) return

            val characteristic = connection.characteristic
                ?: return

            val fragment = connection.writeQueue.next()
                ?: return

            val gatt = connection.gatt

            val started = try {

                if (Build.VERSION.SDK_INT >= 33) {

                    gatt.writeCharacteristic(
                        characteristic,
                        fragment,
                        BluetoothGattCharacteristic.WRITE_TYPE_DEFAULT
                    ) == BluetoothStatusCodes.SUCCESS

                } else {

                    @Suppress("DEPRECATION")
                    characteristic.writeType =
                        BluetoothGattCharacteristic.WRITE_TYPE_DEFAULT

                    @Suppress("DEPRECATION")
                    characteristic.value = fragment

                    @Suppress("DEPRECATION")
                    gatt.writeCharacteristic(characteristic)
                }

            } catch (e: Exception) {

                Log.e(TAG, "Write error", e)

                false
            }

            if (!started) {

                fail(gatt, "Unable to start GATT write")

                return
            }

            val timeout = Runnable {

                synchronized(lock) {

                    val active = connections[address]

                    if (
                        active?.gatt === gatt &&
                        active.writeQueue.isBusy()
                    ) {
                        fail(gatt, "GATT write timeout")
                    }
                }
            }

            connection.writeTimeout = timeout

            handler.postDelayed(
                timeout,
                writeTimeoutMs
            )

            Log.d(
                TAG,
                "Writing ${fragment.size} bytes to $address"
            )
        }
    }

    fun connect(address: String): String {
        if (!hasPermission()) {
            return "Bluetooth permission required"
        }

        if (!BluetoothAdapter.checkBluetoothAddress(address)) {
            return "Invalid BLE address"
        }

        return synchronized(lock) {

            if (connections.containsKey(address)) {
                return@synchronized "Connection already exists"
            }

            try {
                val device = adapter.getRemoteDevice(address)

                val gatt = device.connectGatt(
                    context,
                    false,
                    callback,
                    BluetoothDevice.TRANSPORT_LE
                ) ?: return@synchronized "Unable to create GATT"

                connections[address] = Connection(gatt)

                Log.d(TAG, "Connecting to $address")

                "GATT connection requested"

            } catch (e: Exception) {
                Log.e(TAG, "Connect error", e)

                "GATT connection error: ${e.message}"
            }
        }
    }

    fun isReady(address: String): Boolean {
        return synchronized(lock) {
            connections[address]?.ready == true
        }
    }

    fun getReadyPeers(): List<String> {
        return synchronized(lock) {
            connections
                .filterValues { it.ready }
                .keys
                .toList()
        }
    }

    fun disconnect(address: String) {
        val connection = synchronized(lock) {
            connections.remove(address)
        } ?: return

        clearWriteState(connection)

        try {
            connection.gatt.disconnect()
        } catch (e: Exception) {
            Log.e(TAG, "Disconnect error", e)
        } finally {
            connection.gatt.close()
        }

        onPeerDisconnected?.invoke(address)
    }

    fun disconnectAll() {
        val addresses = synchronized(lock) {
            connections.keys.toList()
        }

        addresses.forEach {
            disconnect(it)
        }
    }
}