package dev.swiftcrossui.androidbackend

import android.app.Activity
import android.graphics.Bitmap
import android.webkit.PermissionRequest
import android.webkit.WebChromeClient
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

    init {
        webViewClient =
            object : WebViewClient() {
                override fun onPageStarted(webView: WebView, url: String, favicon: Bitmap?) {
                    loadingUrl = url
                    onNavigate?.call()
                }
            }

        // WebChromeClient is a class, not an interface, so SwiftCallback cannot be
        // it; this subclass only forwards.
        // WebChromeClient 是類別而非介面,SwiftCallback 無法扮演它；這個子類別只負責轉交。
        webChromeClient =
            object : WebChromeClient() {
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
