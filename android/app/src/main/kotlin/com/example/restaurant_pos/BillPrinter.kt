package com.example.restaurant_pos

import android.Manifest
import android.app.Activity
import android.bluetooth.BluetoothManager
import android.content.Intent
import android.content.pm.PackageManager
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.provider.Settings
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodChannel
import java.util.UUID
import java.util.concurrent.atomic.AtomicBoolean
import kotlin.concurrent.thread

class BillPrinter(private val activity: Activity) {
    companion object {
        const val CONNECT = 7412
        private val busy = AtomicBoolean()
        private val serial = UUID.fromString("00001101-0000-1000-8000-00805f9b34fb")
    }

    private val prefs = activity.getSharedPreferences("bill_printer", 0)
    private val adapter get() = activity.getSystemService(BluetoothManager::class.java)?.adapter
    private var pending: MethodChannel.Result? = null
    private fun allowed() = Build.VERSION.SDK_INT < 31 ||
        activity.checkSelfPermission(Manifest.permission.BLUETOOTH_CONNECT) == PackageManager.PERMISSION_GRANTED

    fun register(messenger: BinaryMessenger) {
        MethodChannel(messenger, "restaurant_pos/bill").setMethodCallHandler { call, result ->
            try {
                when (call.method) {
                    "settings" -> {
                        activity.startActivity(Intent(Settings.ACTION_BLUETOOTH_SETTINGS))
                        result.success(null)
                    }
                    "devices" -> if (allowed()) devices(result) else if (pending == null) {
                        pending = result
                        activity.requestPermissions(arrayOf(Manifest.permission.BLUETOOTH_CONNECT), CONNECT)
                    } else result.error("busy", "Permission request in progress.", null)
                    "print" -> send(call.argument<String>("address")!!,
                        call.argument<ByteArray>("bytes")!!, call.argument<Int>("width")!!, result)
                    else -> result.notImplemented()
                }
            } catch (e: Exception) {
                pending = null
                result.error("bluetooth", "Check Bluetooth and Nearby devices permission.", null)
            }
        }
    }

    fun permissionResult() {
        val result = pending ?: return
        pending = null
        if (allowed()) devices(result)
        else result.error("permission", "Allow Nearby devices in app settings, then refresh.", null)
    }

    private fun devices(result: MethodChannel.Result) {
        try {
            val radio = adapter
            if (radio == null || !radio.isEnabled) {
                result.error("offline", "Bluetooth is unavailable or turned off.", null)
                return
            }
            val list = radio.bondedDevices.map { mapOf("name" to (it.name ?: "Printer"), "address" to it.address) }
            result.success(mapOf("devices" to list, "address" to prefs.getString("address", null),
                "width" to prefs.getInt("width", 384)))
        } catch (e: SecurityException) {
            result.error("permission", "Allow Nearby devices permission.", null)
        }
    }

    private fun send(address: String, bytes: ByteArray, width: Int, result: MethodChannel.Result) {
        if (!busy.compareAndSet(false, true)) {
            result.error("busy", "Another bill is printing.", null)
            return
        }
        thread(name = "ReceiptPrinter") {
            var started = false
            var error: String? = null
            try {
                val device = adapter!!.bondedDevices.first { it.address == address }
                device.createRfcommSocketToServiceRecord(serial).use { socket ->
                    val handler = Handler(Looper.getMainLooper())
                    val timeout = Runnable { runCatching { socket.close() } }
                    handler.postDelayed(timeout, 45000)
                    try {
                        socket.connect()
                        val out = socket.outputStream
                        started = true
                        for (i in bytes.indices step 512) {
                            out.write(bytes, i, minOf(512, bytes.size - i))
                            Thread.sleep(12)
                        }
                        out.flush()
                        Thread.sleep(400)
                    } finally {
                        handler.removeCallbacks(timeout)
                    }
                }
                prefs.edit().putString("address", address).putInt("width", width).apply()
            } catch (e: Exception) {
                error = if (started) "Connection interrupted. Check the paper before retrying."
                    else "Could not connect. Check printer power, pairing and Bluetooth Classic support."
            } finally {
                busy.set(false)
                activity.runOnUiThread {
                    if (error == null) result.success(null) else result.error("print", error, null)
                }
            }
        }
    }
}
