package com.zico.playdown.mobile

import android.annotation.SuppressLint
import android.content.Context
import android.os.Handler
import android.os.Looper
import com.zico.playdown.mobile.migration.TauriMigrationChannel
import io.flutter.embedding.engine.FlutterEngine

/**
 * One Flutter engine per process, shared by every MainActivity (D-7).
 *
 * FlutterActivity normally destroys its engine with the activity. With
 * "Keep connected" the Dart side (LinkHub, alert tracker) must outlive the
 * screen: MainActivity hands this engine to Flutter
 * (`provideFlutterEngine`) and keeps it while the foreground service runs
 * (`shouldDestroyEngineWithHost`). A new MainActivity (tap on a
 * notification, the launcher) attaches to the same running Dart program.
 *
 * Channels that must work without a screen are bound here, to the engine:
 * `pd/alerts` (PdAlertsChannel) and `pd/migration` (W7-A
 * TauriMigrationChannel, read once by main() at start), and `pd/browser`
 * (PdBrowserChannel: the WebViews' proxy), `pd/files` (PdFilesChannel:
 * downloads, which go on without a screen), `pd/housekeeping`
 * (PdHousekeepingChannel). `pd/platform` stays
 * per activity (it asks for permissions on the activity).
 *
 * The engine goes when nothing needs it: no activity attached and the
 * service stopped ([releaseIfIdle]).
 */
object PdEngine {
    private val main = Handler(Looper.getMainLooper())
    private var engine: FlutterEngine? = null

    /** The engine-bound alerts channel; null while there is no engine. */
    // Holds the application context only (no activity): not a leak.
    @SuppressLint("StaticFieldLeak")
    var alerts: PdAlertsChannel? = null
        private set

    /** MainActivity instances alive (created, not destroyed). */
    var hosts = 0

    /** The engine runs Dart (main() started at least once). */
    val running: Boolean
        get() = engine?.dartExecutor?.isExecutingDart == true

    /** The process engine, created (not started) on first use. */
    fun obtain(context: Context): FlutterEngine {
        engine?.let { return it }
        val ctx = context.applicationContext
        // Plugins register themselves (GeneratedPluginRegistrant) in the
        // constructor. Dart is started by the first activity's delegate, with
        // its initial route (deep link) as usual.
        val e = FlutterEngine(ctx)
        val ch = PdAlertsChannel(ctx, e.dartExecutor.binaryMessenger)
        // REL-1: the Tauri app's files in the data folder (W7-A).
        val migration = TauriMigrationChannel(ctx, e.dartExecutor.binaryMessenger)
        val browser = PdBrowserChannel(ctx, e.dartExecutor.binaryMessenger)
        val files = PdFilesChannel(ctx, e.dartExecutor.binaryMessenger)
        val housekeeping = PdHousekeepingChannel(ctx, e.dartExecutor.binaryMessenger)
        e.addEngineLifecycleListener(object : FlutterEngine.EngineLifecycleListener {
            override fun onPreEngineRestart() {
                // Hot restart (debug): Dart sets its handlers again on start.
            }

            override fun onEngineWillDestroy() {
                if (engine === e) {
                    ch.dispose()
                    migration.dispose()
                    browser.dispose()
                    files.dispose()
                    housekeeping.dispose()
                    alerts = null
                    engine = null
                }
            }
        })
        engine = e
        alerts = ch
        return e
    }

    /**
     * Destroys the engine when no screen shows it and the service is off
     * (posted, so a Dart call that stopped the service can return first).
     */
    fun releaseIfIdle() {
        main.postDelayed({
            val e = engine ?: return@postDelayed
            if (hosts == 0 && !PdConnectionService.running) e.destroy()
        }, 1500)
    }
}
