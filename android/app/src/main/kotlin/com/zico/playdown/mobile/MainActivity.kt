package com.zico.playdown.mobile

import android.content.Context
import android.content.Intent
import android.os.Build
import android.os.Bundle
import android.view.View
import android.view.WindowInsets
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine

/**
 * The only activity (singleTop in the manifest).
 *
 * - Uses the process engine (PdEngine) so the Dart program keeps running in
 *   the background while the "Keep connected" service runs (D-7). Without the
 *   service the engine goes with the activity, as before.
 * - A tapped alert notification (action OPEN) is handed to Dart over
 *   `pd/alerts`: on a cold start Dart takes it when it starts, on a warm
 *   start (onNewIntent, or a new activity on the running engine) at once.
 * - A `playdown://pair` link (D-10) that arrives while the engine already ran
 *   is pushed as route information (the delegate only sends the first
 *   activity's route).
 * - Back from another app, the keyboard's height is checked again
 *   ([settleKeyboard]).
 * - `pd/platform` (W1-B) as before: per activity, for the permission dialog.
 */
class MainActivity : FlutterActivity() {
    private var platform: PdPlatformChannel? = null

    override fun onCreate(savedInstanceState: Bundle?) {
        // The engine already runs Dart: this activity attaches to it.
        val reattached = PdEngine.running
        PdEngine.hosts++
        super.onCreate(savedInstanceState)
        // A restored activity (process came back) or one opened from Recents
        // carries its old intent: never act on it twice.
        val fromHistory = ((intent?.flags ?: 0) and Intent.FLAG_ACTIVITY_LAUNCHED_FROM_HISTORY) != 0
        if (savedInstanceState == null && !fromHistory) handle(intent, reattached)
        findViewById<View>(android.R.id.content)?.setOnApplyWindowInsetsListener { v, insets ->
            lastInsets = insets
            v.onApplyWindowInsets(insets)
        }
    }

    /** What the system last gave the views (the Flutter view may have held it back). */
    private var lastInsets: WindowInsets? = null

    override fun onWindowFocusChanged(hasFocus: Boolean) {
        super.onWindowFocusChanged(hasFocus)
        if (!hasFocus) return
        // At once, and again once a keyboard animation has surely ended.
        for (wait in longArrayOf(150, 700)) window.decorView.postDelayed(::settleKeyboard, wait)
    }

    /**
     * Flutter holds insets back while the keyboard animates. When the keyboard
     * closes because the person left for another app, the end of that animation
     * can be missed, and the page stays lifted over a keyboard that is gone.
     * So: with no keyboard on screen, the Flutter view gets the real insets.
     */
    private fun settleKeyboard() {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.R || isDestroyed || !hasWindowFocus()) return
        val view = findViewById<View>(FLUTTER_VIEW_ID) ?: return
        view.requestApplyInsets()
        view.postDelayed({
            val now = lastInsets
            if (now != null && !now.isVisible(WindowInsets.Type.ime())) view.onApplyWindowInsets(now)
        }, 50)
    }

    override fun provideFlutterEngine(context: Context): FlutterEngine = PdEngine.obtain(context)

    /** Keep Dart alive for the background while the service runs. */
    override fun shouldDestroyEngineWithHost(): Boolean =
        !PdConnectionService.running && !isChangingConfigurations

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        platform?.dispose()
        platform = PdPlatformChannel(this, flutterEngine.dartExecutor.binaryMessenger)
    }

    override fun cleanUpFlutterEngine(flutterEngine: FlutterEngine) {
        platform?.dispose()
        platform = null
        super.cleanUpFlutterEngine(flutterEngine)
    }

    override fun onRequestPermissionsResult(requestCode: Int, permissions: Array<out String>, grantResults: IntArray) {
        if (platform?.onPermissionResult(requestCode, grantResults) == true) return
        super.onRequestPermissionsResult(requestCode, permissions, grantResults)
    }

    override fun onNewIntent(intent: Intent) {
        // The delegate pushes a deep link (playdown://pair) itself.
        super.onNewIntent(intent)
        setIntent(intent)
        handle(intent, reattached = false)
    }

    override fun onResume() {
        super.onResume()
        PdAlerts.visible = true
    }

    override fun onPause() {
        PdAlerts.visible = false
        super.onPause()
    }

    override fun onDestroy() {
        PdAlerts.visible = false
        super.onDestroy()
        PdEngine.hosts = (PdEngine.hosts - 1).coerceAtLeast(0)
        if (PdEngine.hosts == 0) PdEngine.releaseIfIdle()
    }

    /** [reattached]: a new activity on an engine that already ran Dart. */
    private fun handle(i: Intent?, reattached: Boolean) {
        if (i == null) return
        if (i.action == PdAlerts.ACTION_OPEN) {
            // The alert was opened (its own row, or the group summary that
            // points at it): take it back, which also updates the summary (W6D-3).
            PdAlerts.cancel(applicationContext, i.getStringExtra(PdAlerts.EXTRA_KEY).orEmpty())
            val computer = i.getStringExtra(PdAlerts.EXTRA_COMPUTER).orEmpty()
            PdEngine.alerts?.open(
                computer,
                i.getStringExtra(PdAlerts.EXTRA_SESSION).orEmpty(),
                i.getStringExtra(PdAlerts.EXTRA_WS).orEmpty(),
                i.getStringExtra(PdAlerts.EXTRA_ROOT).orEmpty(),
            )
            // Handled: a later re-delivery of this intent does nothing.
            i.action = Intent.ACTION_MAIN
            i.removeExtra(PdAlerts.EXTRA_COMPUTER)
            return
        }
        if (reattached && i.action == Intent.ACTION_VIEW) {
            val data = i.data ?: return
            if (shouldHandleDeeplinking()) flutterEngine?.navigationChannel?.pushRouteInformation(data.toString())
        }
    }
}
