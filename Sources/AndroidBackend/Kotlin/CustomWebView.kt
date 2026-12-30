package dev.swiftcrossui.androidbackend

import android.app.Activity
import android.graphics.Bitmap
import android.webkit.ConsoleMessage
import android.webkit.PermissionRequest
import android.webkit.RenderProcessGoneDetail
import android.webkit.WebChromeClient
import android.webkit.WebResourceError
import android.webkit.WebResourceRequest
import android.webkit.WebSettings
import android.webkit.WebView
import android.webkit.WebViewClient

/// **Reports from `onPageStarted`, not from `shouldOverrideUrlLoading`, and the
/// difference is one whole navigation.**
///
/// `shouldOverrideUrlLoading` is asked only about navigations the PAGE starts --
/// a tapped link. The first load is started by `loadUrl` from the backend's own code, so
/// it is never asked about: P38 rendered example.com and printed
/// `Navigations reported: 0` on 2026-09-17, where AppKit and UIKit both printed
/// 1. Nothing failed; the page was there, and the count beside it was a page
/// behind reality.
///
/// `onPageStarted` fires for every navigation whoever starts it, which is what
/// WKWebView's `didCommit` does on the two Apple backends -- so the three
/// mean the same thing by one report.
///
/// **回報改由 `onPageStarted` 發出,而不是 `shouldOverrideUrlLoading`,而兩者之差正好是一次完整的
/// 導覽。**
///
/// `shouldOverrideUrlLoading` 只會針對**頁面自己**發起的導覽被詢問——例如被點擊的連結。第一次載入是
/// 由本 backend 自己的程式以 `loadUrl` 發起的,因此不會經過它:2026-09-17 的 P38 畫出了 example.com,
/// 旁邊卻寫著 `Navigations reported: 0`,而 AppKit 與 UIKit 兩者都寫 1。沒有任何東西失敗;頁面就在
/// 那裡,只是它旁邊的計數比現實少了一次。
///
/// `onPageStarted` 對每一次導覽都會觸發,不論由誰發起——那正是 WKWebView 的 `didCommit` 在兩個 Apple
/// backend 上所做的事,於是這三者以同一份回報說著同一件事。
class CustomWebView(activity: Activity) : WebView(activity) {
    var onNavigate: SwiftAction? = null

    /// Receives each camera/microphone request through `accept(request)` (the
    /// `Consumer` interface, so `SwiftCallback` needs no new event); the decision
    /// and the runtime permissions are Swift's (AndroidBackend+WebViewMediaCapture.swift).
    /// Null denies, which is what a `WebChromeClient` without this override does.
    ///
    /// 每個相機/麥克風請求經 `accept(request)` 交給它(`Consumer` 介面，所以 `SwiftCallback` 不必新增事件);決定與
    /// 執行期權限都在 Swift(AndroidBackend+WebViewMediaCapture.swift)。為 null 時拒絕——沒有這個 override 的
    /// `WebChromeClient` 就是這樣做的。
    var onPermissionRequest: SwiftCallback? = null

    var loadingUrl: String? = null
        private set

    /// What a WebPage hears: `invoke(WEB_PAGE, [this, kind, details...])`, all details strings. What the calls mean
    /// together is worked out in Swift (AndroidBackend+WebPages.swift). Null for a web view of a plain URL.
    /// WebPage 聽到的內容:`invoke(WEB_PAGE, [this, kind, details...])`,細節皆為字串。這些呼叫合起來的意義由 Swift 推斷
    /// (AndroidBackend+WebPages.swift)。只顯示 URL 的網頁視圖為 null。
    private var page: SwiftCallback? = null
    private var decidesNavigations = false
    var pageId = 0
        private set

    fun startPage(id: Int, callback: SwiftCallback?, decidesNavigations: Boolean) {
        pageId = id
        page = callback
        this.decidesNavigations = decidesNavigations
    }

    private fun report(kind: String, vararg details: String) {
        page?.invoke(SwiftCallback.WEB_PAGE, arrayOf<Any?>(this, kind, *details))
    }

    fun pageState(): Array<String> {
        val list = copyBackForwardList()
        val state = mutableListOf(url ?: "", title ?: "", list.currentIndex.toString())
        for (index in 0 until list.size) {
            val item = list.getItemAtIndex(index)
            state += listOf(item.title ?: "", item.url ?: "", item.originalUrl ?: "")
        }
        return state.toTypedArray()
    }

    fun reloadPage(fromOrigin: Boolean) {
        // Put back when the load ends. 載入結束時還原。
        if (fromOrigin) settings.cacheMode = WebSettings.LOAD_NO_CACHE
        reload()
    }

    fun evaluatePage(script: String, token: String) {
        evaluateJavascript(script) { value -> report("value", token, value ?: "null") }
    }

    init {
        webViewClient =
            object : WebViewClient() {
                override fun onPageStarted(webView: WebView, url: String, favicon: Bitmap?) {
                    loadingUrl = url
                    onNavigate?.call()
                    report("started", url)
                }

                // The WebView cannot wait for an answer: when the app decides, the navigation is dropped here and Swift
                // makes it again once it is allowed. WebView 無法等待回答：由 app 決定時，導覽在此放棄，獲准後由 Swift 再進行。
                override fun shouldOverrideUrlLoading(webView: WebView, request: WebResourceRequest): Boolean {
                    if (page == null || !request.isForMainFrame) return false
                    val url = request.url.toString()
                    if (request.isRedirect && !decidesNavigations) report("redirected", url)
                    if (!decidesNavigations) return false
                    report("asked", url, request.hasGesture().toString(), request.isRedirect.toString())
                    return true
                }

                override fun doUpdateVisitedHistory(webView: WebView, url: String, isReload: Boolean) {
                    report("visited", url)
                }

                override fun onPageCommitVisible(webView: WebView, url: String) {
                    report("visible", url)
                }

                override fun onPageFinished(webView: WebView, url: String) {
                    settings.cacheMode = WebSettings.LOAD_DEFAULT
                    report("finished", url)
                }

                override fun onReceivedError(
                    webView: WebView,
                    request: WebResourceRequest,
                    error: WebResourceError,
                ) {
                    if (request.isForMainFrame) {
                        report("failed", request.url.toString(), "${error.description} (${error.errorCode})")
                    }
                }

                // False, the default, ends the app with the page's process. 預設的 false 會讓 app 隨頁面的行程一起結束。
                override fun onRenderProcessGone(webView: WebView, detail: RenderProcessGoneDetail): Boolean {
                    if (page == null) return false
                    report("gone")
                    return true
                }
            }

        // WebChromeClient is a class, not an interface, so SwiftCallback cannot be
        // it; this subclass only forwards.
        // WebChromeClient 是類別而非介面,SwiftCallback 無法扮演它；這個子類別只負責轉交。
        webChromeClient =
            object : WebChromeClient() {
                override fun onProgressChanged(webView: WebView, newProgress: Int) {
                    report("progress", newProgress.toString())
                }

                // A script's value, sent by the wrapper in AndroidBackend+WebPages.swift; true keeps it out of logcat.
                // 腳本的值，由 AndroidBackend+WebPages.swift 的包裝送出；回傳 true 讓它不進入 logcat。
                override fun onConsoleMessage(message: ConsoleMessage): Boolean {
                    if (page == null || !message.message().startsWith("__scui_")) return super.onConsoleMessage(message)
                    report("said", message.message())
                    return true
                }

                override fun onReceivedTitle(webView: WebView, title: String?) {
                    report("title")
                }

                override fun onPermissionRequest(request: PermissionRequest) {
                    val callback = this@CustomWebView.onPermissionRequest
                    if (callback == null) {
                        request.deny()
                    } else {
                        callback.accept(request)
                    }
                }
            }

        settings.javaScriptEnabled = true
        // A page the app wrote to its own files (P135) is a file:// URL, which
        // API 30+ refuses unless allowed. Only the top-level load: file access FROM
        // file URLs stays off. Autoplay without a gesture lets a camera preview
        // start (a video call shows its own preview), and DOM storage is what web
        // apps such as Jitsi Meet keep their settings in.
        // app 寫進自己檔案區的頁面(P135)是 file:// URL,API 30 起除非允許否則拒絕。只開放頂層載入:從 file URL
        // 存取檔案仍然關閉。不需手勢的自動播放讓相機預覽能開始(視訊通話會顯示自己的預覽),DOM storage 是 Jitsi Meet
        // 這類網頁 app 保存設定之處。
        settings.allowFileAccess = true
        settings.mediaPlaybackRequiresUserGesture = false
        settings.domStorageEnabled = true
    }

    override fun loadUrl(url: String) {
        loadingUrl = url
        super.loadUrl(url)
    }
}
