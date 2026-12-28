package com.zico.playdown.mobile

import android.app.ActivityManager
import android.content.Context
import android.net.TrafficStats
import android.os.Build
import android.os.Debug
import android.os.Handler
import android.os.Looper
import android.os.Process
import android.os.SystemClock
import android.webkit.WebView
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.util.concurrent.Executors

/**
 * The `pd/housekeeping` channel (lib/features/housekeeping/device.dart).
 *
 *   ram           -> Long     the device's memory in bytes
 *   used          -> Long     memory of this process (PSS) in bytes; web pages
 *                             run in processes of their own and are not in it
 *   free          -> Long     free bytes where the app keeps its data
 *   usage         -> Map      what the app has used so far (Settings, Resource usage):
 *                             cpu (ms, since the process began), up (ms since then),
 *                             mem (bytes, as `used`), rx / tx (bytes since the device
 *                             started; not there when Android does not count them)
 *   clearWebCache -> Boolean  the WebViews' cache; cookies and storage stay
 */
class PdHousekeepingChannel(context: Context, messenger: BinaryMessenger) : MethodChannel.MethodCallHandler {

    companion object {
        const val CHANNEL = "pd/housekeeping"
    }

    private val ctx: Context = context.applicationContext
    private val channel = MethodChannel(messenger, CHANNEL)
    private val main = Handler(Looper.getMainLooper())
    private val worker = Executors.newSingleThreadExecutor()

    init {
        channel.setMethodCallHandler(this)
    }

    fun dispose() {
        channel.setMethodCallHandler(null)
        worker.shutdown()
    }

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "ram" -> result.success(ram())
            // Counting the pages takes some milliseconds.
            "used" -> worker.execute {
                val n = Debug.getPss() * 1024
                main.post { result.success(n) }
            }
            "usage" -> worker.execute {
                val m = usage()
                main.post { result.success(m) }
            }
            "free" -> worker.execute {
                val n = ctx.filesDir.usableSpace
                main.post { result.success(n) }
            }
            "clearWebCache" -> {
                // The cache is one for the whole app.
                WebView(ctx).apply {
                    clearCache(true)
                    destroy()
                }
                result.success(true)
            }
            else -> result.notImplemented()
        }
    }

    private fun usage(): Map<String, Long> {
        val m = HashMap<String, Long>()
        m["cpu"] = Process.getElapsedCpuTime()
        m["up"] = SystemClock.elapsedRealtime() - Process.getStartElapsedRealtime()
        m["mem"] = Debug.getPss() * 1024
        val rx = TrafficStats.getUidRxBytes(Process.myUid())
        val tx = TrafficStats.getUidTxBytes(Process.myUid())
        if (rx >= 0 && tx >= 0) {
            m["rx"] = rx
            m["tx"] = tx
        }
        return m
    }

    private fun ram(): Long {
        val info = ActivityManager.MemoryInfo()
        (ctx.getSystemService(Context.ACTIVITY_SERVICE) as ActivityManager).getMemoryInfo(info)
        return if (Build.VERSION.SDK_INT >= 34) info.advertisedMem else info.totalMem
    }
}
