package com.zico.playdown.mobile

import android.app.Notification
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.Service
import android.content.Context
import android.content.Intent
import android.content.pm.ServiceInfo
import android.os.Build
import android.os.IBinder

/**
 * Keeps the app process (and with it the Flutter engine, the Dart LinkHub and
 * the alert tracker) alive while computers are kept connected in the
 * background (D-7, NOTIF-4). It does nothing else: the connections live in
 * Dart. Port of the Tauri `ConnectionService.kt`.
 *
 * - Silent `watching` channel, minimum importance, secret on the lock screen;
 *   text from Dart ("Watching 2 computers"); tap opens the app. In its own
 *   group (PdAlerts.GROUP_WATCHING) so Android does not auto-group it with
 *   the alerts (W6D-3).
 * - `specialUse` foreground service type on Android 14+ (manifest property
 *   PROPERTY_SPECIAL_USE_FGS_SUBTYPE).
 * - START_NOT_STICKY: if Android ends the process, the service does not come
 *   back without the app (no boot receiver either: "open Playdown once").
 */
class PdConnectionService : Service() {

    companion object {
        const val NOTE_ID = 0x5044

        /** The service is in the foreground now. */
        @Volatile @JvmField var running = false

        /** The text shown now (updated in place while running). */
        @Volatile private var text = "Watching your computers"

        /** What Dart asked for last (a stop can arrive before the start ran). */
        @Volatile private var wanted = false

        /** startForegroundService was called and onStartCommand has not run yet. */
        @Volatile private var starting = false

        /**
         * Starts the service, or updates its text in place when it already
         * runs. False when Android refused (Android 12+ does not start a
         * foreground service while the app is in the background).
         */
        fun start(ctx: Context, newText: String): Boolean {
            if (newText.isNotEmpty()) text = newText
            wanted = true
            if (starting) return true // onStartCommand shows the newest text
            if (running) {
                PdAlerts.channels(ctx)
                ctx.getSystemService(NotificationManager::class.java)?.notify(NOTE_ID, note(ctx, text))
                return true
            }
            PdAlerts.channels(ctx)
            val i = Intent(ctx, PdConnectionService::class.java)
            return try {
                starting = true
                if (Build.VERSION.SDK_INT >= 26) ctx.startForegroundService(i) else ctx.startService(i)
                true
            } catch (e: Exception) {
                starting = false
                wanted = false
                // ForegroundServiceStartNotAllowedException (an IllegalStateException)
                // or a SecurityException: asked again the next time the app is in front.
                false
            }
        }

        fun stop(ctx: Context) {
            wanted = false
            // A service started with startForegroundService must reach
            // startForeground before it stops (else Android ends the app):
            // onStartCommand stops it right after.
            if (starting) return
            ctx.stopService(Intent(ctx, PdConnectionService::class.java))
        }

        fun note(ctx: Context, t: String): Notification {
            // Like the launcher icon: bring the app's task to the front as it is.
            val launch = Intent(ctx, MainActivity::class.java)
                .setAction(Intent.ACTION_MAIN)
                .addCategory(Intent.CATEGORY_LAUNCHER)
                .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_RESET_TASK_IF_NEEDED)
            val open = PendingIntent.getActivity(
                ctx, NOTE_ID, launch, PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT
            )
            @Suppress("DEPRECATION")
            val b = PdAlerts.builder(ctx, PdAlerts.CH_SERVICE, Notification.PRIORITY_MIN)
                .setSmallIcon(R.drawable.ic_stat_playdown)
                .setContentTitle("Playdown")
                .setContentText(t)
                .setContentIntent(open)
                // Own group: Android never bundles it with the alerts (W6D-3).
                .setGroup(PdAlerts.GROUP_WATCHING)
                .setOngoing(true)
                .setShowWhen(false)
                .setOnlyAlertOnce(true)
                .setCategory(Notification.CATEGORY_SERVICE)
                .setVisibility(Notification.VISIBILITY_SECRET)
            if (Build.VERSION.SDK_INT >= 31) b.setForegroundServiceBehavior(Notification.FOREGROUND_SERVICE_IMMEDIATE)
            if (Build.VERSION.SDK_INT < 26) {
                @Suppress("DEPRECATION")
                b.setSound(null).setVibrate(null)
            }
            return b.build()
        }
    }

    override fun onBind(intent: Intent?): IBinder? = null

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        starting = false
        val n = note(this, text)
        try {
            if (Build.VERSION.SDK_INT >= 34) {
                startForeground(NOTE_ID, n, ServiceInfo.FOREGROUND_SERVICE_TYPE_SPECIAL_USE)
            } else {
                startForeground(NOTE_ID, n)
            }
            running = true
            if (!wanted) {
                // Stopped while it was starting.
                stopForegroundCompat()
                stopSelf()
            }
        } catch (e: Exception) {
            // Refused after all (background start on Android 12+): no service.
            running = false
            stopSelf()
        }
        // If Android ends us, do not come back with no app and no Dart to run.
        return START_NOT_STICKY
    }

    private fun stopForegroundCompat() {
        stopForeground(STOP_FOREGROUND_REMOVE)
        running = false
    }

    override fun onDestroy() {
        running = false
        starting = false
        super.onDestroy()
        // Nothing keeps the engine for the background any more: let it go
        // when no screen uses it either.
        PdEngine.releaseIfIdle()
    }
}
