package com.zico.playdown.mobile

import android.content.Context
import android.os.Build
import android.view.ViewGroup
import android.webkit.CookieManager
import android.webkit.WebStorage
import android.webkit.WebView
import android.webkit.WebViewDatabase
import androidx.core.content.ContextCompat
import androidx.webkit.ProxyConfig
import androidx.webkit.ProxyController
import androidx.webkit.WebStorageCompat
import androidx.webkit.WebViewFeature
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import io.flutter.plugins.webviewflutter.WebViewFlutterAndroidExternalApi

/**
 * The `pd/browser` channel (lib/features/browser/data/browser_platform.dart).
 *
 *   setProxy {port} -> Boolean   every WebView of the app loads through
 *                                127.0.0.1:port; false when this WebView
 *                                cannot (then Dart opens no page)
 *   clearData       -> Boolean   cookies, storage, cache, saved passwords;
 *                                true when the sign-ins of the password
 *                                dialog (HTTP auth) went too
 *   guard {id}      -> Boolean   the app outlives the end of WebView id's
 *                                render process; false before Android 8, which
 *                                has none
 *   gone {id}       to Dart      that happened: the WebView is of no use now
 *
 * The proxy asks for a password; Dart answers that in the page's own
 * onReceivedHttpAuthRequest, so user and password are not used here.
 */
class PdBrowserChannel(context: Context, private val engine: FlutterEngine) : MethodChannel.MethodCallHandler {

    companion object {
        const val CHANNEL = "pd/browser"
    }

    private val ctx: Context = context.applicationContext
    private val channel = MethodChannel(engine.dartExecutor.binaryMessenger, CHANNEL)

    init {
        channel.setMethodCallHandler(this)
    }

    fun dispose() {
        channel.setMethodCallHandler(null)
    }

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "setProxy" -> setProxy(call.argument<Int>("port") ?: 0, result)
            "clearData" -> clearData(result)
            "guard" -> guard(call.argument<Number>("id")?.toLong() ?: -1, result)
            else -> result.notImplemented()
        }
    }

    private fun guard(id: Long, result: MethodChannel.Result) {
        @Suppress("DEPRECATION") // the other one wants the plugin's own binding
        val web = WebViewFlutterAndroidExternalApi.getWebView(engine, id)
        if (web == null || Build.VERSION.SDK_INT < Build.VERSION_CODES.O) {
            result.success(false)
            return
        }
        web.webViewClient = PdGuardedClient(web.webViewClient) { view ->
            channel.invokeMethod("gone", mapOf("id" to id))
            // Once Dart has taken it off the screen.
            view.postDelayed({
                (view.parent as? ViewGroup)?.removeView(view)
                view.destroy()
            }, 1000)
        }
        result.success(true)
    }

    private fun setProxy(port: Int, result: MethodChannel.Result) {
        if (port <= 0 || !WebViewFeature.isFeatureSupported(WebViewFeature.PROXY_OVERRIDE)) {
            result.success(false)
            return
        }
        val config = ProxyConfig.Builder()
            // The only rule, and no "direct" after it: without the proxy a
            // page fails instead of going out over the phone's network.
            .addProxyRule("http://127.0.0.1:$port")
            // `localhost` too: it means the computer.
            .removeImplicitRules()
            .build()
        ProxyController.getInstance().setProxyOverride(config, ContextCompat.getMainExecutor(ctx)) { result.success(true) }
    }

    private fun clearData(result: MethodChannel.Result) {
        WebViewDatabase.getInstance(ctx).clearHttpAuthUsernamePassword()
        if (WebViewFeature.isFeatureSupported(WebViewFeature.DELETE_BROWSING_DATA)) {
            // Everything of every site, with the cookies also the HTTP auth
            // sign-ins the WebView keeps in memory, which nothing else clears
            // (clearHttpAuthUsernamePassword above is the saved ones only).
            WebStorageCompat.deleteBrowsingData(WebStorage.getInstance(), ContextCompat.getMainExecutor(ctx)) {
                result.success(true)
            }
            return
        }
        WebStorage.getInstance().deleteAllData()
        // The cache is one for the whole app.
        WebView(ctx).apply {
            clearCache(true)
            destroy()
        }
        CookieManager.getInstance().removeAllCookies {
            CookieManager.getInstance().flush()
            // The HTTP auth sign-ins in memory stay until the app ends.
            result.success(false)
        }
    }
}
