package com.example.multihop_messenger

import android.Manifest
import android.bluetooth.BluetoothAdapter
import android.bluetooth.le.AdvertiseCallback
import android.bluetooth.le.AdvertiseData
import android.bluetooth.le.AdvertiseSettings
import android.bluetooth.le.BluetoothLeAdvertiser
import android.content.Context
import android.content.pm.PackageManager
import android.os.Build
import android.os.ParcelUuid
import android.util.Log
import java.util.UUID

import android.bluetooth.le.BluetoothLeScanner
import android.bluetooth.le.ScanCallback
import android.bluetooth.le.ScanFilter
import android.bluetooth.le.ScanResult
import android.bluetooth.le.ScanSettings
import android.os.SystemClock

class BleDiscoveryManager(
    private val context: Context,
    private val adapter: BluetoothAdapter
) {
    companion object {
        private const val TAG = "MESH_BLE"

        val SERVICE_UUID = UUID.fromString(
            "8b32a43c-7a5f-4a52-9a5e-6b80cde41f22"
        )
    }

    private var advertiser: BluetoothLeAdvertiser? = null

    private var advertising = false
    private var starting = false

    private var scanner: BluetoothLeScanner? = null
    private var scanning = false

    private val discoveredPeers = mutableMapOf<String, Long>()

    var onPeerDiscovered: ((String, Int) -> Unit)? = null

    private val rediscoveryIntervalMs = 10_000L


    private fun hasScanPermission(): Boolean {
        return if (Build.VERSION.SDK_INT >= 31) {
            context.checkSelfPermission(
                Manifest.permission.BLUETOOTH_SCAN
            ) == PackageManager.PERMISSION_GRANTED &&
            context.checkSelfPermission(
                Manifest.permission.BLUETOOTH_CONNECT
            ) == PackageManager.PERMISSION_GRANTED
        } else {
            context.checkSelfPermission(
                Manifest.permission.ACCESS_FINE_LOCATION
            ) == PackageManager.PERMISSION_GRANTED
        }
    }

    private val scanCallback = object : ScanCallback() {

        override fun onScanResult(
            callbackType: Int,
            result: ScanResult
        ) {
            if (!scanning || !hasScanPermission()) return

            val address = result.device.address
            val rssi = result.rssi

            val now = SystemClock.elapsedRealtime()
            val lastSeen = discoveredPeers[address]

            if (
                lastSeen != null &&
                now - lastSeen < rediscoveryIntervalMs
            ) {
                return
            }

            discoveredPeers.entries.removeAll {
                now - it.value > 60_000L
            }

            discoveredPeers[address] = now

            Log.d(
                TAG,
                "Mesh peer discovered: $address, RSSI: $rssi"
            )

            onPeerDiscovered?.invoke(address, rssi)
        }

        override fun onScanFailed(errorCode: Int) {
            scanning = false

            Log.e(
                TAG,
                "BLE scanning failed: $errorCode"
            )
        }
    }

    fun startScanning(): String {
        if (!hasScanPermission()) {
            return "BLE scan permission required"
        }

        if (scanning) {
            return "BLE scanning already active"
        }

        return try {
            scanner = adapter.bluetoothLeScanner
                ?: return "BLE scanner unavailable"

            val filter = ScanFilter.Builder()
                .setServiceUuid(ParcelUuid(SERVICE_UUID))
                .build()

            val settings = ScanSettings.Builder()
                .setScanMode(
                    ScanSettings.SCAN_MODE_LOW_LATENCY
                )
                .build()

            discoveredPeers.clear()
            scanning = true

            scanner?.startScan(
                listOf(filter),
                settings,
                scanCallback
            )

            Log.d(TAG, "BLE scanning requested")

            "BLE scanning requested"

        } catch (e: Exception) {
            scanning = false

            Log.e(TAG, "Scanning error", e)

            "BLE scanning error: ${e.message}"
        }
    }

    fun stopScanning(): String {
        return try {
            scanner?.stopScan(scanCallback)

            scanning = false
            scanner = null

            discoveredPeers.clear()

            Log.d(TAG, "BLE scanning stopped")

            "BLE scanning stopped"

        } catch (e: Exception) {
            Log.e(TAG, "Stop scanning error", e)

            "BLE scanning error: ${e.message}"
        }
    }

    fun stopAll() {
        stopScanning()
        stopAdvertising()
    }

    private val advertiseCallback = object : AdvertiseCallback() {

        override fun onStartSuccess(
            settingsInEffect: AdvertiseSettings
        ) {
            starting = false
            advertising = true

            Log.d(TAG, "BLE advertising started")
        }

        override fun onStartFailure(errorCode: Int) {
            starting = false
            advertising = false

            Log.e(
                TAG,
                "BLE advertising failed: $errorCode"
            )
        }
    }

    private fun hasAdvertisePermission(): Boolean {
        return Build.VERSION.SDK_INT < 31 ||
            context.checkSelfPermission(
                Manifest.permission.BLUETOOTH_ADVERTISE
            ) == PackageManager.PERMISSION_GRANTED
    }

    fun startAdvertising(): String {
        if (!hasAdvertisePermission()) {
            return "BLE advertise permission required"
        }

        if (advertising || starting) {
            return "BLE advertising already requested"
        }

        return try {
            advertiser = adapter.bluetoothLeAdvertiser
                ?: return "BLE advertising unavailable"

            val settings = AdvertiseSettings.Builder()
                .setAdvertiseMode(
                    AdvertiseSettings.ADVERTISE_MODE_LOW_LATENCY
                )
                .setTxPowerLevel(
                    AdvertiseSettings.ADVERTISE_TX_POWER_MEDIUM
                )
                .setConnectable(true)
                .setTimeout(0)
                .build()

            val data = AdvertiseData.Builder()
                .addServiceUuid(ParcelUuid(SERVICE_UUID))
                .setIncludeDeviceName(false)
                .setIncludeTxPowerLevel(false)
                .build()

            starting = true

            advertiser?.startAdvertising(
                settings,
                data,
                advertiseCallback
            )

            "BLE advertising requested"

        } catch (e: Exception) {
            starting = false
            advertising = false

            Log.e(TAG, "Advertising error", e)

            "BLE advertising error: ${e.message}"
        }
    }

    fun stopAdvertising(): String {
        return try {
            advertiser?.stopAdvertising(advertiseCallback)

            advertising = false
            starting = false
            advertiser = null

            Log.d(TAG, "BLE advertising stopped")

            "BLE advertising stopped"

        } catch (e: Exception) {
            Log.e(TAG, "Stop advertising error", e)

            "BLE advertising error: ${e.message}"
        }
    }
}