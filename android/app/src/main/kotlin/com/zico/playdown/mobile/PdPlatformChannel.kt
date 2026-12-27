package com.zico.playdown.mobile

import android.Manifest
import android.app.Activity
import android.app.NotificationManager
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.graphics.Rect
import android.net.Uri
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.os.PowerManager
import android.provider.Settings
import android.security.keystore.KeyGenParameterSpec
import android.security.keystore.KeyProperties
import android.util.Base64
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.security.KeyStore
import java.util.concurrent.Executors
import javax.crypto.AEADBadTagException
import javax.crypto.Cipher
import javax.crypto.KeyGenerator
import javax.crypto.SecretKey
import javax.crypto.spec.GCMParameterSpec

/**
 * The `pd/platform` channel (lib/platform/platform.dart): tokens at rest,
 * device name, notification permission. Same key alias and sealed format as
 * the Tauri app (Alerts.kt), so a later migration can read its file.
 */
class PdPlatformChannel(private val activity: Activity, messenger: BinaryMessenger) :
    MethodChannel.MethodCallHandler {

    companion object {
        const val CHANNEL = "pd/platform"
        const val NOTIFY_REQUEST = 71
        private const val KEY_ALIAS = "playdown-tokens"
        private const val PREFS = "pd_platform"
        private const val ASKED_NOTIFY = "asked_notify"
        private const val GCM_IV = 12
        private const val GCM_TAG_BITS = 128
    }

    private val channel = MethodChannel(messenger, CHANNEL)
    private val ctx: Context = activity.applicationContext
    private val main = Handler(Looper.getMainLooper())
    private val worker = Executors.newSingleThreadExecutor()

    /** The pending requestNotify, with whether the system showed a rationale before asking. */
    private var pendingNotify: MethodChannel.Result? = null
    private var rationaleBefore = false

    init {
        channel.setMethodCallHandler(this)
    }

    fun dispose() {
        channel.setMethodCallHandler(null)
        pendingNotify?.success("denied")
        pendingNotify = null
        worker.shutdown()
    }

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "seal" -> offMain(result) { seal(call.argument<String>("v") ?: "") }
            "unseal" -> offMain(result) { unseal(call.argument<String>("v") ?: "") }
            "deviceName" -> result.success(deviceName())
            "platformName" -> result.success("Android ${Build.VERSION.RELEASE}")
            "canNotify" -> result.success(canNotify())
            "requestNotify" -> requestNotify(result)
            "batteryUnrestricted" -> result.success(
                (activity.getSystemService(Context.POWER_SERVICE) as PowerManager)
                    .isIgnoringBatteryOptimizations(activity.packageName),
            )
            "openBatterySettings" -> {
                activity.startActivity(Intent(Settings.ACTION_IGNORE_BATTERY_OPTIMIZATION_SETTINGS))
                result.success(true)
            }
            "openNotificationSettings" -> {
                openNotificationSettings()
                result.success(null)
            }
            "gestureExclusion" -> {
                gestureExclusion(call.arguments as? List<*>)
                result.success(null)
            }
            else -> result.notImplemented()
        }
    }

    /** [l, t, r, b] in px of the window where a drag is ours, not the back gesture; null = none. */
    private fun gestureExclusion(rect: List<*>?) {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.Q) return
        val v = rect?.map { (it as Number).toInt() }
        activity.window.decorView.systemGestureExclusionRects =
            if (v?.size == 4) listOf(Rect(v[0], v[1], v[2], v[3])) else emptyList()
    }

    /** Keystore work off the UI thread; the answer back on it. */
    private fun offMain(result: MethodChannel.Result, work: () -> String?) {
        worker.execute {
            try {
                val v = work()
                main.post { result.success(v) }
            } catch (e: Unavailable) {
                main.post { result.error("unavailable", e.message, null) }
            }
        }
    }

    private class Unavailable(msg: String) : Exception(msg)

    // ---- tokens at rest: AES-256-GCM with a key that stays inside the Keystore ----

    private fun keyStore(): KeyStore = KeyStore.getInstance("AndroidKeyStore").apply { load(null) }

    private fun existingKey(): SecretKey? = keyStore().getKey(KEY_ALIAS, null) as? SecretKey

    private fun newKey(): SecretKey {
        val g = KeyGenerator.getInstance(KeyProperties.KEY_ALGORITHM_AES, "AndroidKeyStore")
        g.init(
            KeyGenParameterSpec.Builder(KEY_ALIAS, KeyProperties.PURPOSE_ENCRYPT or KeyProperties.PURPOSE_DECRYPT)
                .setBlockModes(KeyProperties.BLOCK_MODE_GCM)
                .setEncryptionPaddings(KeyProperties.ENCRYPTION_PADDING_NONE)
                .setKeySize(256)
                .build()
        )
        return g.generateKey()
    }

    /** base64(iv ‖ ciphertext+tag). Throws [Unavailable] when the Keystore cannot be used. */
    private fun seal(plain: String): String = try {
        val c = Cipher.getInstance("AES/GCM/NoPadding")
        c.init(Cipher.ENCRYPT_MODE, existingKey() ?: newKey())
        val out = c.iv + c.doFinal(plain.toByteArray(Charsets.UTF_8))
        Base64.encodeToString(out, Base64.NO_WRAP)
    } catch (e: Exception) {
        throw Unavailable(e.javaClass.simpleName)
    }

    /**
     * The plain value; null when it can never be unsealed (no key: restored to
     * another device or the Keystore was reset; or the data is not ours).
     * Throws [Unavailable] when the Keystore cannot be used right now.
     */
    private fun unseal(boxed: String): String? {
        val raw = try {
            Base64.decode(boxed, Base64.NO_WRAP)
        } catch (e: IllegalArgumentException) {
            return null
        }
        if (raw.size <= GCM_IV) return null
        val key = try {
            existingKey()
        } catch (e: Exception) {
            throw Unavailable(e.javaClass.simpleName)
        } ?: return null
        return try {
            val c = Cipher.getInstance("AES/GCM/NoPadding")
            c.init(Cipher.DECRYPT_MODE, key, GCMParameterSpec(GCM_TAG_BITS, raw, 0, GCM_IV))
            String(c.doFinal(raw, GCM_IV, raw.size - GCM_IV), Charsets.UTF_8)
        } catch (e: AEADBadTagException) {
            null // not sealed with this key
        } catch (e: Exception) {
            throw Unavailable(e.javaClass.simpleName)
        }
    }

    // ---- device ----

    /** The model, as the Tauri app read it from the user agent ("Pixel 8"). */
    private fun deviceName(): String {
        val model = Build.MODEL?.trim().orEmpty()
        if (model.isNotEmpty()) return model
        val tablet = ctx.resources.configuration.smallestScreenWidthDp >= 600
        return if (tablet) "Android tablet" else "Android phone"
    }

    // ---- notifications ----

    private fun granted(): Boolean =
        Build.VERSION.SDK_INT < 33 ||
            ctx.checkSelfPermission(Manifest.permission.POST_NOTIFICATIONS) == PackageManager.PERMISSION_GRANTED

    private fun canNotify(): Boolean {
        if (!granted()) return false
        return ctx.getSystemService(NotificationManager::class.java)?.areNotificationsEnabled() ?: false
    }

    private fun requestNotify(result: MethodChannel.Result) {
        if (canNotify()) return result.success("granted")
        if (Build.VERSION.SDK_INT < 33 || granted()) {
            // No runtime dialog here (before Android 13), or the permission is
            // given but notifications are switched off: only the settings page
            // can turn them on.
            return result.success("permanentlyDenied")
        }
        if (pendingNotify != null) return result.success("denied") // one dialog at a time
        rationaleBefore = activity.shouldShowRequestPermissionRationale(Manifest.permission.POST_NOTIFICATIONS)
        pendingNotify = result
        activity.requestPermissions(arrayOf(Manifest.permission.POST_NOTIFICATIONS), NOTIFY_REQUEST)
    }

    /** From MainActivity.onRequestPermissionsResult. True when it was ours. */
    fun onPermissionResult(requestCode: Int, grantResults: IntArray): Boolean {
        if (requestCode != NOTIFY_REQUEST) return false
        val r = pendingNotify ?: return true
        pendingNotify = null
        val prefs = ctx.getSharedPreferences(PREFS, Context.MODE_PRIVATE)
        val askedBefore = prefs.getBoolean(ASKED_NOTIFY, false)
        prefs.edit().putBoolean(ASKED_NOTIFY, true).apply()
        if (grantResults.isNotEmpty() && grantResults[0] == PackageManager.PERMISSION_GRANTED) {
            r.success(if (canNotify()) "granted" else "permanentlyDenied")
            return true
        }
        val rationaleAfter = activity.shouldShowRequestPermissionRationale(Manifest.permission.POST_NOTIFICATIONS)
        // The system stops showing the dialog after the second refusal: then
        // the rationale flag goes from true to false, or stays false on a
        // request that was asked before (the dialog did not show at all).
        val permanent = !rationaleAfter && (rationaleBefore || askedBefore)
        r.success(if (permanent) "permanentlyDenied" else "denied")
        return true
    }

    private fun openNotificationSettings() {
        val i = if (Build.VERSION.SDK_INT >= 26) {
            Intent(Settings.ACTION_APP_NOTIFICATION_SETTINGS).putExtra(Settings.EXTRA_APP_PACKAGE, ctx.packageName)
        } else {
            Intent(Settings.ACTION_APPLICATION_DETAILS_SETTINGS).setData(Uri.fromParts("package", ctx.packageName, null))
        }
        try {
            activity.startActivity(i)
        } catch (e: Exception) {
            runCatching {
                activity.startActivity(
                    Intent(Settings.ACTION_APPLICATION_DETAILS_SETTINGS).setData(Uri.fromParts("package", ctx.packageName, null))
                )
            }
        }
    }
}
