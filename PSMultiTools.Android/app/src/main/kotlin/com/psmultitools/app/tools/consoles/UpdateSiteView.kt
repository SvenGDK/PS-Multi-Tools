package com.psmultitools.app.tools.consoles

import android.annotation.SuppressLint
import android.content.Context
import android.graphics.Bitmap
import android.net.http.SslError
import android.os.Bundle
import android.view.ViewGroup
import android.webkit.RenderProcessGoneDetail
import android.webkit.SslErrorHandler
import android.webkit.WebChromeClient
import android.webkit.WebResourceError
import android.webkit.WebResourceRequest
import android.webkit.WebView
import android.webkit.WebViewClient
import androidx.activity.compose.BackHandler
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.FlowRow
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.RowScope
import androidx.compose.foundation.layout.WindowInsets
import androidx.compose.foundation.layout.WindowInsetsSides
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.imePadding
import androidx.compose.foundation.layout.only
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.safeDrawing
import androidx.compose.foundation.layout.windowInsetsPadding
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.MaterialTheme
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.key
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clipToBounds
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.viewinterop.AndroidView
import com.psmultitools.app.storage.FileActions
import com.psmultitools.app.theme.*
import com.psmultitools.app.ui.EmptyState
import com.psmultitools.app.ui.Hint
import com.psmultitools.app.ui.IconAction
import com.psmultitools.app.ui.JobBar
import com.psmultitools.app.ui.PrimaryButton
import com.psmultitools.app.ui.RowDivider
import com.psmultitools.app.ui.SecondaryButton
import com.psmultitools.app.ui.Text
import com.psmultitools.app.ui.atMost
import com.psmultitools.core.ps5.UpdateSite
import com.psmultitools.core.text.t

/** Why there is no page to see. [details] are the words of the browser engine. */
internal class SiteProblem(val title: String, val details: String = "")

/**
 * A visit of prosperopatches.com in the browser engine of the system. The user can close it and go on at the same place later.
 * @property onPackage Takes over the address of a package. False when it leads to something else.
 */
internal class SiteVisit(val address: String, private val onPackage: (String) -> Boolean) {
    private var history: Bundle? = null
    private var view: WebView? = null

    /** True when the engine has ended and [view] is of no use anymore. */
    private var isGone = false

    /** How much of the page is there, in percent. */
    var progress by mutableIntStateOf(0)
        private set

    var problem by mutableStateOf<SiteProblem?>(null)
        private set

    /** Changes when the engine has to start again. */
    var attempt by mutableIntStateOf(0)
        private set

    val current: String get() = view?.url ?: address

    /** The page before this one. False at the first page. */
    fun back(): Boolean = view?.takeIf { it.canGoBack() }?.goBack() != null

    fun reload() {
        problem = null
        val shown = view
        if (shown == null || isGone) attempt++ else shown.reload()
    }

    @SuppressLint("SetJavaScriptEnabled") // The site needs it for its download buttons and to check that a human is visiting. This view loads no other site.
    fun create(context: Context): WebView = WebView(context).apply {
        layoutParams = ViewGroup.LayoutParams(ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.MATCH_PARENT)
        settings.javaScriptEnabled = true
        settings.domStorageEnabled = true
        settings.allowFileAccess = false
        settings.allowContentAccess = false
        settings.setGeolocationEnabled(false)
        settings.builtInZoomControls = true
        settings.displayZoomControls = false
        webViewClient = Client()
        webChromeClient = object : WebChromeClient() {
            override fun onProgressChanged(view: WebView, newProgress: Int) {
                this@SiteVisit.progress = newProgress
            }
        }
        setDownloadListener { url, _, _, _, _ -> if (!onPackage(url) && isWebAddress(url)) FileActions.browse(url) }
        if (history?.let(::restoreState) == null) loadUrl(address)
        view = this
        isGone = false
    }

    fun release(old: WebView) {
        if (view === old) {
            if (!isGone) history = Bundle().also(old::saveState)
            view = null
        }
        old.stopLoading()
        old.destroy()
    }

    private fun isWebAddress(address: String): Boolean = address.startsWith("https://", ignoreCase = true) || address.startsWith("http://", ignoreCase = true)

    private inner class Client : WebViewClient() {
        /** Shows only the site itself. A tap on another link opens the browser, and pages cannot start other apps. */
        override fun shouldOverrideUrlLoading(view: WebView, request: WebResourceRequest): Boolean {
            val address = request.url.toString()
            if (!isWebAddress(address)) return true
            if (!request.isForMainFrame) return false
            if (onPackage(address)) return true
            if (isSite(request.url.host.orEmpty())) return false
            if (request.hasGesture()) FileActions.browse(address)
            return true
        }

        override fun onPageStarted(view: WebView, url: String, favicon: Bitmap?) {
            problem = null
        }

        override fun onPageFinished(view: WebView, url: String) = view.evaluateJavascript(UpdateSite.LAYOUT_SCRIPT, null)

        override fun onReceivedError(view: WebView, request: WebResourceRequest, error: WebResourceError) {
            if (request.isForMainFrame) problem = SiteProblem(t("The server cannot be reached. Check the internet connection."), error.description.toString())
        }

        override fun onReceivedSslError(view: WebView, handler: SslErrorHandler, error: SslError) {
            handler.cancel()
            if (error.url == view.url || view.url == null) problem = SiteProblem(t("The certificate is not trusted"))
        }

        /** Without this answer the system would end the whole app, for example when the page needs too much memory. */
        override fun onRenderProcessGone(view: WebView, detail: RenderProcessGoneDetail): Boolean {
            isGone = true
            problem = SiteProblem(t("Web pages cannot be shown here. Use your browser."))
            return true
        }

        private fun isSite(host: String): Boolean = host.equals(HOST, ignoreCase = true) || host.endsWith(".$HOST", ignoreCase = true)
    }

    companion object {
        const val HOST = "prosperopatches.com"
    }
}

/**
 * The site over the whole page of the tool.
 * @param message What to do on the site, or what the last tap has done.
 * @param buttons They stand below the site.
 */
@Composable
internal fun UpdateSiteView(visit: SiteVisit, title: String, message: String, onClose: () -> Unit, buttons: @Composable RowScope.() -> Unit) {
    BackHandler { if (!visit.back()) onClose() }
    // The engine is an app of its own that can be missing, or gone for a moment during its update.
    val hasEngine = remember(visit.attempt) { WebView.getCurrentWebViewPackage() != null }
    val problem = if (hasEngine) visit.problem else SiteProblem(t("Web pages cannot be shown here. Use your browser."))
    Column(Modifier.fillMaxSize().windowInsetsPadding(WindowInsets.safeDrawing.only(WindowInsetsSides.Top)).imePadding()) {
        Row(Modifier.fillMaxWidth().heightIn(min = 52.dp).padding(horizontal = 4.dp), Arrangement.spacedBy(2.dp), Alignment.CenterVertically) {
            IconAction(AppIcons.X, t("Close"), tint = palette.fg, onClick = onClose)
            Column(Modifier.weight(1f)) {
                Text(title, Modifier.semantics { heading() }, style = MaterialTheme.typography.titleMedium.atMost(24.dp), color = palette.fg, maxLines = 1, overflow = TextOverflow.Ellipsis)
                if (title != SiteVisit.HOST) Hint(SiteVisit.HOST, maxLines = 1)
            }
            IconAction(AppIcons.RefreshCw, t("Reload the page"), tint = palette.fg) { visit.reload() }
            IconAction(AppIcons.ExternalLink, t("Open in browser"), tint = palette.fg) { FileActions.browse(visit.current) }
        }
        // The engine reports 10 percent until the server answers. The bar moves meanwhile, so everybody sees that something happens.
        Box(Modifier.fillMaxWidth().height(4.dp)) { if (problem == null && visit.progress < 100) JobBar((visit.progress / 100.0).takeIf { it > 0.1 }) }
        Box(Modifier.weight(1f).fillMaxWidth()) {
            if (hasEngine) key(visit, visit.attempt) { AndroidView(visit::create, Modifier.fillMaxSize().clipToBounds(), onRelease = visit::release) }
            if (problem != null) {
                Box(Modifier.fillMaxSize().background(palette.solid).verticalScroll(rememberScrollState()), Alignment.Center) {
                    EmptyState(AppIcons.Globe, problem.title, problem.details) {
                        FlowRow(horizontalArrangement = Arrangement.spacedBy(8.dp, Alignment.CenterHorizontally), verticalArrangement = Arrangement.spacedBy(8.dp)) {
                            PrimaryButton(t("Try again"), AppIcons.RefreshCw) { visit.reload() }
                            SecondaryButton(t("Open in browser"), AppIcons.ExternalLink) { FileActions.browse(visit.current) }
                        }
                    }
                }
            }
        }
        // Many pages have the same color as the bar.
        RowDivider()
        BottomBar(message, buttons)
    }
}
