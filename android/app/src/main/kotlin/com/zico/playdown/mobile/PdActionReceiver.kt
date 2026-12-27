package com.zico.playdown.mobile

import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.os.Handler
import android.os.Looper

/**
 * Allow / Deny on a "needs you" notification (D-12; port of the Tauri
 * `ActionReceiver.kt`). The connection lives in Dart: this hands the press to
 * it over `pd/alerts` and takes the notification away once the answer went
 * out. Not exported (manifest): only our own PendingIntents reach it.
 *
 * When no Dart program runs (the process was restarted for this broadcast)
 * nothing can answer: the notification stays, and a tap on it opens the app.
 */
class PdActionReceiver : BroadcastReceiver() {

    companion object {
        /** BroadcastReceiver.goAsync allows about 10 s. */
        private const val WAIT_MS = 9000L
    }

    override fun onReceive(context: Context, intent: Intent) {
        val key = intent.getStringExtra(PdAlerts.EXTRA_KEY) ?: return
        if (intent.action == PdAlerts.ACTION_DISMISSED) {
            // An alert was swiped away: bring the group summary up to date (W6D-3).
            PdAlerts.syncSummary(context.applicationContext, removed = setOf(key))
            return
        }
        val computer = intent.getStringExtra(PdAlerts.EXTRA_COMPUTER) ?: return
        val session = intent.getStringExtra(PdAlerts.EXTRA_SESSION) ?: return
        val req = intent.getStringExtra(PdAlerts.EXTRA_REQ) ?: return
        val act = intent.getStringExtra(PdAlerts.EXTRA_ACT) ?: return
        if (act != "allow" && act != "deny") return
        val ch = PdEngine.alerts
        if (ch == null || !PdEngine.running) return

        val ctx = context.applicationContext
        val pending = goAsync()
        val main = Handler(Looper.getMainLooper())
        var finished = false
        val finish = { sent: Boolean ->
            if (!finished) {
                finished = true
                if (sent) PdAlerts.cancel(ctx, key)
                pending.finish()
            }
        }
        main.postDelayed({ finish(false) }, WAIT_MS)
        ch.action(key, computer, session, req, act) { sent -> main.post { finish(sent) } }
    }
}
