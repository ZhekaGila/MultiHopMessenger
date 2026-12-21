package com.example.multihop_messenger

import android.app.Notification
import android.bluetooth.BluetoothManager
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.Service
import android.content.Intent
import android.content.pm.ServiceInfo
import android.os.Build
import android.os.IBinder
import android.util.Log

/** Owns BLE transport independently of Activity. All access is on the main thread. */
class MeshForegroundService : Service() {
    companion object {
        private const val CHANNEL_ID = "mesh_connection"
        private const val NOTIFICATION_ID = 4801
        private const val TAG = "MESH_FGS"
        private var active: MeshForegroundService? = null
        var listener: ((String, String, String?) -> Unit)? = null
        fun connectedAddresses(): List<String> = active?.transport?.getConnectedPeers()?.map { "ble:$it" } ?: emptyList()
        fun state(): Map<String, Any> = mapOf(
            "serviceActive" to (active != null),
            "transportRunning" to isTransportRunning(),
            "connectedPeers" to connectedAddresses()
        )
        fun isTransportRunning(): Boolean = active?.transport?.isRunning() == true
        fun sendPacket(address: String, data: ByteArray): Boolean =
            active?.transport?.sendPacket(address.removePrefix("ble:"), data) == true
    }

    private var transport: BleTransportManager? = null

    private fun emit(type: String, value: String, address: String? = null) {
        listener?.invoke(type, value, address)
    }

    private fun startTransport() {
        if (transport?.isRunning() == true) return
        val adapter = getSystemService(BluetoothManager::class.java)?.adapter
            ?: error("Bluetooth not supported")
        check(adapter.isEnabled) { "Bluetooth is OFF" }
        val manager = BleTransportManager(applicationContext, adapter)
        transport = manager
        manager.onPeerConnected = { emit("peerConnected", "ble:$it", "ble:$it") }
        manager.onPeerDisconnected = { emit("peerDisconnected", "ble:$it", "ble:$it") }
        manager.onPeerDiscovered = { address, rssi -> emit("blePeerDiscovered", rssi.toString(), "ble:$address") }
        manager.onDataReceived = { address, data -> emit("message", data.toString(Charsets.UTF_8), "ble:$address") }
        manager.onError = { reason ->
            emit("error", reason)
            if (!manager.isRunning()) stopSelf()
        }
        val result = manager.start()
        check(manager.isRunning()) { result }
        emit("transportChanged", result)
        Log.i(TAG, result)
    }

    override fun onBind(intent: Intent?): IBinder? = null

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        try {
            val notification = buildNotification()
            if (Build.VERSION.SDK_INT >= 29) {
                startForeground(NOTIFICATION_ID, notification,
                    ServiceInfo.FOREGROUND_SERVICE_TYPE_CONNECTED_DEVICE)
            } else {
                startForeground(NOTIFICATION_ID, notification)
            }
            active = this
            startTransport()
            Log.i(TAG, "Foreground service started")
        } catch (e: Exception) {
            Log.e(TAG, "Foreground promotion failed", e)
            emit("error", "Foreground BLE start failed: ${e.message}")
            stopSelf(startId)
        }
        return START_NOT_STICKY
    }

    private fun buildNotification(): Notification {
        if (Build.VERSION.SDK_INT >= 26) {
            getSystemService(NotificationManager::class.java).createNotificationChannel(
                NotificationChannel(CHANNEL_ID, "Mesh connection", NotificationManager.IMPORTANCE_LOW)
            )
        }
        val openApp = Intent(this, MainActivity::class.java).apply {
            addFlags(Intent.FLAG_ACTIVITY_SINGLE_TOP or Intent.FLAG_ACTIVITY_CLEAR_TOP)
        }
        val pending = PendingIntent.getActivity(this, 0, openApp,
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE)
        @Suppress("DEPRECATION")
        val builder = if (Build.VERSION.SDK_INT >= 26) Notification.Builder(this, CHANNEL_ID)
            else Notification.Builder(this)
        return builder.setSmallIcon(android.R.drawable.stat_notify_sync)
            .setContentTitle("MultiHop Messenger")
            .setContentText("BLE mesh transport enabled")
            .setContentIntent(pending)
            .setOngoing(true)
            .setOnlyAlertOnce(true)
            .build()
    }

    override fun onDestroy() {
        try {
            transport?.stop()
        } catch (e: Exception) {
            Log.e(TAG, "Transport cleanup failed", e)
        } finally {
            transport = null
            if (active === this) active = null
            emit("transportChanged", "BLE transport stopped")
        }
        if (Build.VERSION.SDK_INT >= 24) stopForeground(STOP_FOREGROUND_REMOVE)
        else {
            @Suppress("DEPRECATION")
            stopForeground(true)
        }
        Log.i(TAG, "Foreground service stopped")
        super.onDestroy()
    }
}
