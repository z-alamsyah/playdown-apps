package com.zico.playdown.mobile

import android.Manifest
import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.os.Build
import android.os.Bundle

/**
 * System notifications for alerts (NOTIF-3): "needs you" and "finished",
 * posted and taken back by key. Port of the Tauri `Alerts.kt` (`post`,
 * `cancel`, `channels`), with framework APIs only (no androidx needed).
 *
 * - Key `"{computer}/{session}"`: the notification tag; the id is its hash.
 *   Same key = replace.
 * - Private on the lock screen unless "Details on the lock screen" is on:
 *   the public version says only "A session needs you".
 * - Allow / Deny buttons only when Dart passes a request id (simple request,
 *   full access, D-12); Android 12+ asks to unlock first.
 * - Never posted while the app is on screen (the in-app banner shows it).
 * - Grouping (W6D-3): alerts go in their own group [GROUP_ALERTS] with a
 *   silent summary, and the "Watching" notification in [GROUP_WATCHING].
 *   Android only auto-groups notifications that have no group: without
 *   this it bundled an alert with the "Watching" notification (`ranker_group`),
 *   and a tap on the collapsed bundle opened the app on its last screen.
 *   With one alert Android shows the alert alone (the summary is hidden);
 *   with several, each alert stays its own tappable row, and the summary
 *   (collapsed group) opens the newest "needs you" session.
 */
object PdAlerts {
    /** Same id as the Tauri app: the user's channel settings carry over. */
    const val CH_NEEDS_YOU = "alerts"
    const val CH_FINISHED = "finished"
    const val CH_SERVICE = "watching"

    /** Group of the alerts (+ their summary). */
    const val GROUP_ALERTS = "com.zico.playdown.mobile.ALERTS"

    /** Group of the "Watching" notification alone: never bundled with alerts. */
    const val GROUP_WATCHING = "com.zico.playdown.mobile.WATCHING"

    /** Tag + id of the alerts' group summary (not an alert: no [EXTRA_KIND]). */
    const val SUMMARY_TAG = "pd:alerts-summary"
    const val SUMMARY_ID = 0x5045

    const val ACTION_OPEN = "com.zico.playdown.mobile.OPEN"
    const val ACTION_ANSWER = "com.zico.playdown.mobile.ANSWER"

    /** An alert was swiped away: the summary is brought up to date. */
    const val ACTION_DISMISSED = "com.zico.playdown.mobile.DISMISSED"

    const val EXTRA_KEY = "pd_key"
    const val EXTRA_COMPUTER = "pd_computer"
    const val EXTRA_SESSION = "pd_session"
    const val EXTRA_WS = "pd_ws"
    const val EXTRA_ROOT = "pd_root"
    const val EXTRA_REQ = "pd_req"
    const val EXTRA_ACT = "pd_act"

    /** Notification extra: "needsYou" | "finished" (read back by [active]). */
    private const val EXTRA_KIND = "pd_kind"

    /** MainActivity is resumed (on screen). */
    @Volatile @JvmField var visible = false

    fun channels(ctx: Context) {
        if (Build.VERSION.SDK_INT < 26) return
        val nm = ctx.getSystemService(NotificationManager::class.java) ?: return
        nm.createNotificationChannel(
            NotificationChannel(CH_NEEDS_YOU, "Sessions that need you", NotificationManager.IMPORTANCE_HIGH)
                .apply { description = "A terminal or Claude chat is waiting for your answer." }
        )
        nm.createNotificationChannel(
            NotificationChannel(CH_FINISHED, "Finished sessions", NotificationManager.IMPORTANCE_DEFAULT)
                .apply { description = "A terminal or Claude chat that was working has finished." }
        )
        nm.createNotificationChannel(
            NotificationChannel(CH_SERVICE, "Staying connected", NotificationManager.IMPORTANCE_MIN)
                .apply {
                    description = "Shown while Playdown keeps watching your computers."
                    setShowBadge(false)
                    lockscreenVisibility = Notification.VISIBILITY_SECRET
                }
        )
    }

    fun canNotify(ctx: Context): Boolean {
        if (Build.VERSION.SDK_INT >= 33 &&
            ctx.checkSelfPermission(Manifest.permission.POST_NOTIFICATIONS) != PackageManager.PERMISSION_GRANTED
        ) return false
        return ctx.getSystemService(NotificationManager::class.java)?.areNotificationsEnabled() ?: false
    }

    fun idOf(key: String) = key.hashCode()

    /** A builder on [channel] (Android 7.x has no channels: priority instead). */
    @Suppress("DEPRECATION")
    fun builder(ctx: Context, channel: String, priority: Int): Notification.Builder =
        if (Build.VERSION.SDK_INT >= 26) Notification.Builder(ctx, channel)
        else Notification.Builder(ctx).setPriority(priority)

    /**
     * Posts the alert described by [a] (the `postAlert` arguments, see
     * PdAlertsChannel). Returns "posted", "visible" (the app is on screen:
     * nothing posted), "off" (notifications are off) or "bad" (missing key).
     */
    fun post(ctx: Context, a: Map<*, *>): String {
        fun s(k: String) = (a[k] as? String).orEmpty()
        val key = s("key")
        if (key.isEmpty()) return "bad"
        if (visible) return "visible"
        if (!canNotify(ctx)) return "off"
        channels(ctx)

        val finished = s("kind") == "finished"
        val channel = if (finished) CH_FINISHED else CH_NEEDS_YOU
        @Suppress("DEPRECATION")
        val priority = if (finished) Notification.PRIORITY_DEFAULT else Notification.PRIORITY_HIGH
        val computer = s("computer")
        val session = s("session")
        val ws = s("ws")
        val root = s("root")
        val req = s("req")
        val title = s("title")
        val text = s("text")

        val open = Intent(ctx, MainActivity::class.java)
            .setAction(ACTION_OPEN)
            .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_SINGLE_TOP)
            .putExtra(EXTRA_KEY, key)
            .putExtra(EXTRA_COMPUTER, computer)
            .putExtra(EXTRA_SESSION, session)
            .putExtra(EXTRA_WS, ws)
            .putExtra(EXTRA_ROOT, root)
        val tap = PendingIntent.getActivity(
            ctx, idOf(key), open, PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT
        )

        val publicVersion = builder(ctx, channel, priority)
            .setSmallIcon(R.drawable.ic_stat_playdown)
            .setContentTitle(s("publicTitle").ifEmpty { "Playdown" })
            .setContentText(s("publicText"))
            .build()

        // Swiped away: the summary drops this alert (or goes when it was the last).
        val dismissed = PendingIntent.getBroadcast(
            ctx, idOf("$key#dismissed"),
            Intent(ctx, PdActionReceiver::class.java).setAction(ACTION_DISMISSED).putExtra(EXTRA_KEY, key),
            PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT
        )

        val lockVisible = a["lockVisible"] == true
        val now = System.currentTimeMillis()
        val b = builder(ctx, channel, priority)
            .setSmallIcon(R.drawable.ic_stat_playdown)
            .setContentTitle(title)
            .setContentText(text)
            .setStyle(Notification.BigTextStyle().bigText(text))
            .setContentIntent(tap)
            .setDeleteIntent(dismissed)
            .setGroup(GROUP_ALERTS)
            .setAutoCancel(true)
            // The same alert again stays silent; another request of a session
            // that waits already is heard.
            .setOnlyAlertOnce(a["again"] != true)
            .setShowWhen(true)
            .setWhen(now)
            .setCategory(if (finished) Notification.CATEGORY_STATUS else Notification.CATEGORY_MESSAGE)
            .setVisibility(if (lockVisible) Notification.VISIBILITY_PUBLIC else Notification.VISIBILITY_PRIVATE)
            .setPublicVersion(publicVersion)
            .addExtras(Bundle().apply { putString(EXTRA_KIND, if (finished) "finished" else "needsYou") })

        if (!finished && req.isNotEmpty()) {
            for ((label, act) in listOf("Allow" to "allow", "Deny" to "deny")) {
                val i = Intent(ctx, PdActionReceiver::class.java)
                    .setAction("$ACTION_ANSWER.$act")
                    .putExtra(EXTRA_KEY, key)
                    .putExtra(EXTRA_COMPUTER, computer)
                    .putExtra(EXTRA_SESSION, session)
                    .putExtra(EXTRA_REQ, req)
                    .putExtra(EXTRA_ACT, act)
                val pi = PendingIntent.getBroadcast(
                    ctx, idOf("$key#$act"), i, PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT
                )
                val ab = Notification.Action.Builder(null as android.graphics.drawable.Icon?, label, pi)
                // A locked phone must be unlocked before a button can approve a command.
                if (Build.VERSION.SDK_INT >= 31) ab.setAuthenticationRequired(true)
                b.addAction(ab.build())
            }
        }
        val nm = ctx.getSystemService(NotificationManager::class.java) ?: return "off"
        nm.notify(key, idOf(key), b.build())
        // notify() is applied later by Android: pass the new alert along.
        syncSummary(
            ctx,
            added = Shown(key, !finished, title, text, now, tap, lockVisible),
        )
        return "posted"
    }

    fun cancel(ctx: Context, key: String) {
        if (key.isEmpty()) return
        ctx.getSystemService(NotificationManager::class.java)?.cancel(key, idOf(key))
        // cancel() is applied later by Android: leave this key out explicitly.
        syncSummary(ctx, removed = setOf(key))
    }

    /**
     * The alerts showing now (not the "Watching" notification, not the
     * summary), as `{key, kind}` with kind "needsYou" | "finished".
     */
    fun active(ctx: Context): List<Map<String, String>> =
        shown(ctx).map { mapOf("key" to it.key, "kind" to if (it.needsYou) "needsYou" else "finished") }

    /** Takes back every alert (the "Watching" notification stays). */
    fun cancelAll(ctx: Context) {
        val nm = ctx.getSystemService(NotificationManager::class.java) ?: return
        for (a in shown(ctx)) nm.cancel(a.key, idOf(a.key))
        nm.cancel(SUMMARY_TAG, SUMMARY_ID)
    }

    /** An alert in the shade, as far as the summary needs it. */
    class Shown(
        val key: String,
        val needsYou: Boolean,
        val title: String,
        val text: String,
        val time: Long,
        val tap: PendingIntent?,
        val lockVisible: Boolean,
    )

    /** The alerts showing now, newest first. */
    private fun shown(ctx: Context): List<Shown> {
        val nm = ctx.getSystemService(NotificationManager::class.java) ?: return emptyList()
        return try {
            nm.activeNotifications
                .filter { sbn -> sbn.tag != null && sbn.id == idOf(sbn.tag) }
                .mapNotNull { sbn ->
                    val n = sbn.notification
                    val kind = n.extras?.getString(EXTRA_KIND) ?: return@mapNotNull null
                    Shown(
                        key = sbn.tag,
                        needsYou = kind == "needsYou",
                        title = n.extras?.getCharSequence(Notification.EXTRA_TITLE)?.toString().orEmpty(),
                        text = n.extras?.getCharSequence(Notification.EXTRA_TEXT)?.toString().orEmpty(),
                        time = n.`when`,
                        tap = n.contentIntent,
                        lockVisible = n.visibility == Notification.VISIBILITY_PUBLIC,
                    )
                }
                .distinctBy { it.key }
                .sortedByDescending { it.time }
        } catch (e: Exception) {
            emptyList()
        }
    }

    /** The summary's one-line text, e.g. "2 need you · 1 finished", "1 needs you · 2 finished". */
    fun summaryText(needsYou: Int, finished: Int): String = when {
        needsYou > 0 && finished > 0 -> "$needsYou ${if (needsYou == 1) "needs" else "need"} you · $finished finished"
        needsYou == 1 -> "1 session needs you"
        needsYou > 1 -> "$needsYou sessions need you"
        finished == 1 -> "1 session finished"
        else -> "$finished sessions finished"
    }

    /**
     * Posts, updates or removes the group summary of the alerts (W6D-3).
     * [added] is an alert just posted and [removed] keys just cancelled
     * (Android applies notify/cancel later, so the active list may not show
     * them yet). Silent (the alert itself sounds); its tap opens the newest
     * "needs you" session (else the newest alert).
     */
    fun syncSummary(ctx: Context, added: Shown? = null, removed: Set<String> = emptySet()) {
        val nm = ctx.getSystemService(NotificationManager::class.java) ?: return
        val list = (shown(ctx).filter { it.key !in removed && it.key != added?.key } + listOfNotNull(added))
            .sortedByDescending { it.time }
        if (list.isEmpty()) {
            nm.cancel(SUMMARY_TAG, SUMMARY_ID)
            return
        }
        val needs = list.count { it.needsYou }
        val channel = if (needs > 0) CH_NEEDS_YOU else CH_FINISHED
        @Suppress("DEPRECATION")
        val priority = if (needs > 0) Notification.PRIORITY_HIGH else Notification.PRIORITY_DEFAULT
        val headline = summaryText(needs, list.size - needs)
        val newest = list.firstOrNull { it.needsYou } ?: list.first()

        val publicVersion = builder(ctx, channel, priority)
            .setSmallIcon(R.drawable.ic_stat_playdown)
            .setContentTitle("Playdown")
            .setContentText(headline)
            .build()
        val inbox = Notification.InboxStyle().setSummaryText(headline)
        for (s in list.take(6)) inbox.addLine(if (s.text.isEmpty()) s.title else "${s.title} · ${s.text}")
        val b = builder(ctx, channel, priority)
            .setSmallIcon(R.drawable.ic_stat_playdown)
            .setContentTitle(newest.title.ifEmpty { "Playdown" })
            .setContentText(headline)
            .setStyle(inbox)
            .setGroup(GROUP_ALERTS)
            .setGroupSummary(true)
            .setOnlyAlertOnce(true)
            .setShowWhen(true)
            .setWhen(newest.time)
            .setCategory(if (needs > 0) Notification.CATEGORY_MESSAGE else Notification.CATEGORY_STATUS)
            .setVisibility(
                if (list.all { it.lockVisible }) Notification.VISIBILITY_PUBLIC else Notification.VISIBILITY_PRIVATE
            )
            .setPublicVersion(publicVersion)
        if (newest.tap != null) b.setContentIntent(newest.tap)
        if (Build.VERSION.SDK_INT >= 26) b.setGroupAlertBehavior(Notification.GROUP_ALERT_CHILDREN)
        nm.notify(SUMMARY_TAG, SUMMARY_ID, b.build())
    }
}
