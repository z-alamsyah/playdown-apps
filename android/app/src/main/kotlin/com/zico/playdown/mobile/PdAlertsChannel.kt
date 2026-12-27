package com.zico.playdown.mobile

import android.content.Context
import android.os.Handler
import android.os.Looper
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel

/**
 * The `pd/alerts` channel (lib/features/alerts/platform/alerts_channel.dart),
 * bound to the process engine (PdEngine), so it works while no activity is
 * attached (app in the background with "Keep connected").
 *
 * Dart → Android:
 *   postAlert {key, kind: needsYou|finished, title, text, publicTitle,
 *              publicText, lockVisible, computer, ws, session, root, req}
 *                         -> "posted" | "visible" | "off" | "bad"
 *   cancelAlert {key}     -> null
 *   cancelAllAlerts       -> null      (the "Watching" notification stays)
 *   activeAlerts          -> List<{key, kind}> alerts showing now
 *   canPostAlerts         -> bool      (permission + app notifications on)
 *   appVisible            -> bool      (MainActivity resumed)
 *   service {on, text, count?} -> bool (false = Android refused the start)
 *   serviceRunning        -> bool
 *   takeOpen              -> {id, computer, session, ws, root} | null
 *                            (the newest notification tap not yet delivered)
 *
 * Android → Dart (invokeMethod on the same channel):
 *   open   {id, computer, session, ws, root}   Dart answers true when handled
 *   action {key, computer, session, req, act: allow|deny}
 *                                              Dart answers true when sent
 */
class PdAlertsChannel(private val ctx: Context, messenger: BinaryMessenger) : MethodChannel.MethodCallHandler {

    companion object {
        const val CHANNEL = "pd/alerts"
    }

    private val channel = MethodChannel(messenger, CHANNEL)
    private val main = Handler(Looper.getMainLooper())
    private var pendingOpen: Map<String, Any?>? = null
    private var seq = 0L
    private var disposed = false

    init {
        channel.setMethodCallHandler(this)
    }

    fun dispose() {
        disposed = true
        channel.setMethodCallHandler(null)
    }

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "postAlert" -> {
                val a = call.arguments as? Map<*, *>
                if (a == null) result.success("bad") else result.success(PdAlerts.post(ctx, a))
            }
            "cancelAlert" -> {
                PdAlerts.cancel(ctx, call.argument<String>("key").orEmpty())
                result.success(null)
            }
            "cancelAllAlerts" -> {
                PdAlerts.cancelAll(ctx)
                result.success(null)
            }
            "activeAlerts" -> result.success(PdAlerts.active(ctx))
            "canPostAlerts" -> result.success(PdAlerts.canNotify(ctx))
            "appVisible" -> result.success(PdAlerts.visible)
            "service" -> {
                val on = call.argument<Boolean>("on") ?: false
                if (on) {
                    result.success(PdConnectionService.start(ctx, call.argument<String>("text").orEmpty()))
                } else {
                    PdConnectionService.stop(ctx)
                    result.success(true)
                }
            }
            "serviceRunning" -> result.success(PdConnectionService.running)
            "takeOpen" -> {
                result.success(pendingOpen)
                pendingOpen = null
            }
            else -> result.notImplemented()
        }
    }

    /**
     * A tapped notification. Kept until Dart takes it: told at once when Dart
     * listens (warm start), else read with `takeOpen` when Dart starts (cold
     * start). Only the newest tap counts.
     */
    fun open(computer: String, session: String, ws: String, root: String) {
        if (disposed || computer.isEmpty()) return
        val req = mapOf(
            "id" to "${System.currentTimeMillis()}-${++seq}",
            "computer" to computer,
            "session" to session,
            "ws" to ws,
            "root" to root,
        )
        pendingOpen = req
        channel.invokeMethod("open", req, object : MethodChannel.Result {
            override fun success(r: Any?) {
                if (r == true && pendingOpen === req) pendingOpen = null
            }

            override fun error(code: String, msg: String?, details: Any?) {}

            override fun notImplemented() {
                // Dart is not listening yet: it takes it on start.
            }
        })
    }

    /** Allow / Deny on a notification; [done] gets whether the answer was sent. */
    fun action(key: String, computer: String, session: String, req: String, act: String, done: (Boolean) -> Unit) {
        if (disposed) return done(false)
        val args = mapOf("key" to key, "computer" to computer, "session" to session, "req" to req, "act" to act)
        main.post {
            channel.invokeMethod("action", args, object : MethodChannel.Result {
                override fun success(r: Any?) = done(r == true)
                override fun error(code: String, msg: String?, details: Any?) = done(false)
                override fun notImplemented() = done(false)
            })
        }
    }
}
