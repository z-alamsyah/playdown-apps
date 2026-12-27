package com.zico.playdown.mobile

import android.app.DownloadManager
import android.content.ContentValues
import android.content.Context
import android.content.Intent
import android.net.Uri
import android.os.Build
import android.os.Environment
import android.os.Handler
import android.os.HandlerThread
import android.os.Looper
import android.provider.MediaStore
import android.system.ErrnoException
import android.system.OsConstants
import android.webkit.MimeTypeMap
import androidx.annotation.RequiresApi
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.io.OutputStream

/**
 * The `pd/files` channel (lib/features/downloads/data/file_saver.dart):
 * files the person asked to keep, in Download/Playdown.
 *
 * Through MediaStore, which needs no permission: the app sees and changes
 * only what it made itself. A file is "pending" (hidden from other apps)
 * until it is whole; one left behind by a killed app is cleared away by
 * Android after a week.
 */
class PdFilesChannel(context: Context, messenger: BinaryMessenger) : MethodChannel.MethodCallHandler {

    companion object {
        const val CHANNEL = "pd/files"
        const val PLACE = "Download/Playdown"
        private const val APK = "application/vnd.android.package-archive"
    }

    private class Unfinished(val uri: Uri, val out: OutputStream)

    private val ctx: Context = context.applicationContext
    private val channel = MethodChannel(messenger, CHANNEL)
    private val main = Handler(Looper.getMainLooper())

    /** Everything that touches a file, in order. */
    private val thread = HandlerThread("pd-files").apply { start() }
    private val files = Handler(thread.looper)
    private val open = HashMap<Int, Unfinished>()
    private var ids = 0

    init {
        channel.setMethodCallHandler(this)
    }

    fun dispose() {
        channel.setMethodCallHandler(null)
        files.post { open.keys.toList().forEach(::discard) }
        thread.quitSafely()
    }

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        val id = call.argument<Int>("id") ?: 0
        val uri = call.argument<String>("uri")?.let(Uri::parse)
        when (call.method) {
            "create" ->
                if (Build.VERSION.SDK_INT < Build.VERSION_CODES.Q) {
                    result.error("unsupported", "needs Android 10", null)
                } else {
                    work(result) { create(call.argument<String>("name") ?: "file") }
                }
            "write" -> work(result) {
                open.getValue(id).out.write(call.argument<ByteArray>("bytes")!!)
                null
            }
            "finish" -> work(result) { finish(id) }
            "discard" -> work(result) {
                discard(id)
                null
            }
            "open" -> result.success(uri != null && view(uri))
            "share" -> result.success(uri != null && share(uri))
            else -> result.notImplemented()
        }
    }

    private fun work(result: MethodChannel.Result, what: () -> Any?) {
        files.post {
            try {
                val answer = what()
                main.post { result.success(answer) }
            } catch (e: Exception) {
                val full = generateSequence<Throwable>(e) { it.cause }
                    .any { it is ErrnoException && it.errno == OsConstants.ENOSPC }
                main.post { result.error(if (full) "full" else "failed", e.javaClass.simpleName, null) }
            }
        }
    }

    @RequiresApi(Build.VERSION_CODES.Q)
    private fun create(name: String): Int {
        val ext = name.substringAfterLast('.', "").lowercase()
        val values = ContentValues().apply {
            put(MediaStore.MediaColumns.DISPLAY_NAME, name)
            // Unknown: as it is. Another type would add an ending to the name.
            put(MediaStore.MediaColumns.MIME_TYPE, MimeTypeMap.getSingleton().getMimeTypeFromExtension(ext) ?: "application/octet-stream")
            put(MediaStore.MediaColumns.RELATIVE_PATH, "${Environment.DIRECTORY_DOWNLOADS}/Playdown")
            put(MediaStore.MediaColumns.IS_PENDING, 1)
        }
        val uri = checkNotNull(ctx.contentResolver.insert(MediaStore.Downloads.EXTERNAL_CONTENT_URI, values))
        val out = checkNotNull(ctx.contentResolver.openOutputStream(uri))
        ids += 1
        open[ids] = Unfinished(uri, out)
        return ids
    }

    private fun finish(id: Int): Map<String, String> {
        val file = open.getValue(id)
        file.out.close()
        ctx.contentResolver.update(file.uri, ContentValues().apply { put(MediaStore.MediaColumns.IS_PENDING, 0) }, null, null)
        open.remove(id)
        // "a (1).txt" when there was one already.
        val name = ctx.contentResolver.query(file.uri, arrayOf(MediaStore.MediaColumns.DISPLAY_NAME), null, null, null)
            ?.use { if (it.moveToFirst()) it.getString(0) else null }
        return mapOf("uri" to file.uri.toString(), "name" to (name ?: "file"), "place" to PLACE)
    }

    private fun discard(id: Int) {
        val file = open.remove(id) ?: return
        runCatching { file.out.close() }
        runCatching { ctx.contentResolver.delete(file.uri, null, null) }
    }

    /**
     * An app to install is shown in the system's Downloads instead: from
     * there Android asks the person itself, and this app needs no permission
     * to install others.
     */
    private fun view(uri: Uri): Boolean {
        val type = ctx.contentResolver.getType(uri)
        if (type == APK) return start(Intent(DownloadManager.ACTION_VIEW_DOWNLOADS))
        // No type (Makefile, .env), or TypeScript taken for a video: the person
        // picks among all apps.
        val shown = if (type == null || type == "application/octet-stream" || type.startsWith("video/mp2t")) "*/*" else type
        return start(Intent(Intent.ACTION_VIEW).setDataAndType(uri, shown).addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION))
    }

    private fun share(uri: Uri): Boolean {
        val send = Intent(Intent.ACTION_SEND)
            .setType(ctx.contentResolver.getType(uri) ?: "application/octet-stream")
            .putExtra(Intent.EXTRA_STREAM, uri)
            .addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
        send.clipData = android.content.ClipData.newRawUri(null, uri)
        return start(Intent.createChooser(send, null).addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION))
    }

    private fun start(intent: Intent): Boolean = try {
        ctx.startActivity(intent.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK))
        true
    } catch (_: Exception) {
        false // no app for it
    }
}
