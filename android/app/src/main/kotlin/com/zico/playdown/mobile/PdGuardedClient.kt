package com.zico.playdown.mobile

import android.graphics.Bitmap
import android.net.http.SslError
import android.os.Build
import android.os.Message
import android.view.KeyEvent
import android.webkit.ClientCertRequest
import android.webkit.HttpAuthHandler
import android.webkit.RenderProcessGoneDetail
import android.webkit.SslErrorHandler
import android.webkit.WebResourceError
import android.webkit.WebResourceRequest
import android.webkit.WebResourceResponse
import android.webkit.WebView
import android.webkit.WebViewClient
import androidx.annotation.RequiresApi

/**
 * The WebView plugin's client ([to]) plus the one answer it does not give:
 * when Android ends the process that draws the pages (memory, a crash in it),
 * a client that says nothing takes the whole app down. Every callback the
 * plugin's client has is passed on.
 */
@RequiresApi(Build.VERSION_CODES.O)
class PdGuardedClient(private val to: WebViewClient, private val gone: (WebView) -> Unit) : WebViewClient() {
    override fun onRenderProcessGone(view: WebView, detail: RenderProcessGoneDetail?): Boolean {
        gone(view)
        return true
    }

    override fun onPageStarted(view: WebView?, url: String?, favicon: Bitmap?) = to.onPageStarted(view, url, favicon)
    override fun onPageFinished(view: WebView?, url: String?) = to.onPageFinished(view, url)
    override fun onReceivedHttpError(view: WebView?, request: WebResourceRequest?, response: WebResourceResponse?) =
        to.onReceivedHttpError(view, request, response)
    override fun onReceivedError(view: WebView?, request: WebResourceRequest?, error: WebResourceError?) =
        to.onReceivedError(view, request, error)
    override fun shouldOverrideUrlLoading(view: WebView?, request: WebResourceRequest?): Boolean =
        to.shouldOverrideUrlLoading(view, request)
    override fun doUpdateVisitedHistory(view: WebView?, url: String?, isReload: Boolean) =
        to.doUpdateVisitedHistory(view, url, isReload)
    override fun onReceivedHttpAuthRequest(view: WebView?, handler: HttpAuthHandler?, host: String?, realm: String?) =
        to.onReceivedHttpAuthRequest(view, handler, host, realm)
    override fun onFormResubmission(view: WebView?, dontResend: Message?, resend: Message?) =
        to.onFormResubmission(view, dontResend, resend)
    override fun onLoadResource(view: WebView?, url: String?) = to.onLoadResource(view, url)
    override fun onPageCommitVisible(view: WebView?, url: String?) = to.onPageCommitVisible(view, url)
    override fun onReceivedClientCertRequest(view: WebView?, request: ClientCertRequest?) =
        to.onReceivedClientCertRequest(view, request)
    override fun onReceivedLoginRequest(view: WebView?, realm: String?, account: String?, args: String?) =
        to.onReceivedLoginRequest(view, realm, account, args)
    override fun onReceivedSslError(view: WebView?, handler: SslErrorHandler?, error: SslError?) =
        to.onReceivedSslError(view, handler, error)
    override fun onScaleChanged(view: WebView?, oldScale: Float, newScale: Float) =
        to.onScaleChanged(view, oldScale, newScale)
    override fun onUnhandledKeyEvent(view: WebView?, event: KeyEvent?) = to.onUnhandledKeyEvent(view, event)
}
