package com.zico.playdown.mobile.migration

import android.content.Context
import android.os.Build
import android.os.Handler
import android.os.Looper
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.util.concurrent.Executors

/**
 * The `pd/migration` channel (lib/features/migration/tauri_source.dart):
 * reads and removes what the Tauri app (1.0.x, same application id) left in
 * its data folder, for REL-1.
 *
 * Tauri's `app_data_dir()` on Android is `Context.getDataDir()` (tauri 2
 * PathPlugin.getDataDir), so its files are `<dataDir>/computers.json` and
 * `<dataDir>/prefs.json`. Flutter keeps its own store in `<dataDir>/files/`,
 * which this class never touches.
 *
 * The Tauri app was a WebView, so the Android WebView also left its data in
 * `<dataDir>`: `app_webview/` (old localStorage, caches) and two
 * `shared_prefs/` files. This app never opens a WebView; Dart asks to drop
 * them once the computers are moved. Only those exact names; `files/`,
 * `app_flutter/` and other `shared_prefs/` files are never touched.
 *
 *   read           -> null when neither file exists, else
 *                     {dir, computers: String?, prefs: String?, oversize: List<String>}
 *   drop {names}   -> List<String> deleted; only the Tauri names below
 *                     (`app_webview` as a whole tree, links not followed)
 *
 * The sealed tokens stay sealed here: Dart unseals them through `pd/platform`
 * (same Keystore alias `playdown-tokens`).
 */
class TauriMigrationChannel(context: Context, messenger: BinaryMessenger) : MethodChannel.MethodCallHandler {

    companion object {
        const val CHANNEL = "pd/migration"
        const val COMPUTERS = "computers.json"
        const val COMPUTERS_TMP = "computers.json.tmp"
        const val PREFS = "prefs.json"
        const val WEBVIEW_DIR = "app_webview"
        const val WEBVIEW_PREFS = "shared_prefs/WebViewChromiumPrefs.xml"
        const val WEBVIEW_VISITS = "shared_prefs/AwOriginVisitLoggerPrefs.xml"
        private val NAMES = setOf(COMPUTERS, COMPUTERS_TMP, PREFS, WEBVIEW_DIR, WEBVIEW_PREFS, WEBVIEW_VISITS)
        private const val MAX_BYTES = 1024L * 1024L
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
            "read" -> offMain(result) { read() }
            "drop" -> {
                val names = (call.argument<List<Any?>>("names") ?: emptyList()).filterIsInstance<String>()
                offMain(result) { drop(names) }
            }
            else -> result.notImplemented()
        }
    }

    private fun offMain(result: MethodChannel.Result, work: () -> Any?) {
        try {
            worker.execute {
                try {
                    val v = work()
                    main.post { result.success(v) }
                } catch (e: Exception) {
                    main.post { result.error("io", e.javaClass.simpleName, null) }
                }
            }
        } catch (e: Exception) {
            result.error("io", e.javaClass.simpleName, null) // executor shut down
        }
    }

    /** The folder Tauri resolved as `app_data_dir()`. */
    private fun dataDir(): File =
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.N) ctx.dataDir else File(ctx.applicationInfo.dataDir)

    private fun read(): Map<String, Any?>? {
        val dir = dataDir()
        val oversize = ArrayList<String>()
        fun load(name: String): String? {
            val f = File(dir, name)
            if (!f.isFile) return null
            if (f.length() > MAX_BYTES) {
                oversize.add(name)
                return null
            }
            return try {
                val bytes = f.readBytes()
                val dec = Charsets.UTF_8.newDecoder()
                dec.decode(java.nio.ByteBuffer.wrap(bytes)).toString()
            } catch (e: java.nio.charset.CharacterCodingException) {
                "" // there, but not text: Dart treats it as unreadable
            }
        }
        val computers = load(COMPUTERS)
        val prefs = load(PREFS)
        if (computers == null && prefs == null && oversize.isEmpty()) return null
        return mapOf(
            "dir" to dir.absolutePath,
            "computers" to computers,
            "prefs" to prefs,
            "oversize" to oversize,
        )
    }

    private fun drop(names: List<String>): List<String> {
        val dir = dataDir()
        val done = ArrayList<String>()
        for (n in names) {
            if (n !in NAMES) continue
            val f = File(dir, n)
            try {
                val gone = when {
                    isLink(f) -> f.delete() // the link only, never its target
                    f.isDirectory -> n == WEBVIEW_DIR && deleteTree(f)
                    else -> f.delete() // a plain file; false when nothing is there
                }
                if (gone) done.add(n)
            } catch (e: Exception) {
                // best effort: left in place
            }
        }
        return done
    }

    /** True when [f] itself is a symbolic link (works below API 26 too). */
    private fun isLink(f: File): Boolean {
        val parent = f.absoluteFile.parentFile?.canonicalFile ?: return false
        val inCanonicalParent = File(parent, f.name)
        return inCanonicalParent.canonicalFile != inCanonicalParent.absoluteFile
    }

    /** Deletes [f] and everything under it without following links. */
    private fun deleteTree(f: File): Boolean {
        if (f.isDirectory && !isLink(f)) {
            f.listFiles()?.forEach { deleteTree(it) }
        }
        return f.delete()
    }
}
