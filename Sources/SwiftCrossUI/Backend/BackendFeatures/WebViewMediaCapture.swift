extension BackendFeatures {
    /// Backend methods for camera and microphone requests made by a page in a
    /// web view (`navigator.mediaDevices.getUserMedia`).
    ///
    /// These are used by ``View/webViewMediaCapture(_:onOutcome:)`` and ``WebView``.
    ///
    /// Every time a page asks for a camera or a microphone, the backend builds a
    /// ``WebViewMediaCaptureRequest`` (the page's origin, normalised as
    /// ``WebViewMediaCaptureRequest/origin`` documents, and the kinds of device),
    /// asks the policy last given to
    /// ``updateWebViewMediaCapture(_:environment:policy:)`` for a
    /// ``WebViewMediaCaptureDecision``, carries it out as that type documents --
    /// including the operating system's permission for `.grant` and the
    /// framework's own alert for `.prompt` where the engine has no prompt -- and
    /// reports one ``WebViewMediaCaptureOutcome`` per request.
    ///
    /// GtkBackend, WinUIBackend, AppKitBackend, UIKitBackend and AndroidBackend
    /// implement this protocol (`CLAUDE.md`: no feature is left unsupported on a
    /// shipped backend). A backend outside that set that does not conform has its
    /// web views behave as the engine does by default, and the modifier warns once.
    ///
    /// **A test aid.** When the environment variable
    /// `SCUI_WEBVIEW_MOCK_MEDIA_DEVICES` is `1`, each backend gives its web engine
    /// fake capture devices (WebKit's mock capture devices,
    /// `--use-fake-device-for-media-stream` for WebView2), so a machine without a
    /// camera or microphone -- a CI runner, a simulator -- still reaches the
    /// permission request. The request, the handler and the decision are the real
    /// ones; only the devices are fake, and on Apple platforms the camera and
    /// microphone access check is skipped, as WebKit itself skips it for mock
    /// devices. P135 sets it.
    ///
    /// 網頁視圖中的頁面索取相機與麥克風(`navigator.mediaDevices.getUserMedia`)時所用的 backend 方法，
    /// 供 ``View/webViewMediaCapture(_:onOutcome:)`` 與 ``WebView`` 使用。
    ///
    /// 頁面每次索取相機或麥克風，backend 都建立一個 ``WebViewMediaCaptureRequest``(依 ``WebViewMediaCaptureRequest/origin``
    /// 的契約正規化的 origin,以及裝置種類),向最近一次交給 ``updateWebViewMediaCapture(_:environment:policy:)`` 的 policy
    /// 取得 ``WebViewMediaCaptureDecision``,照該型別的文件執行(包括 `.grant` 時的作業系統權限，以及引擎沒有提示時 `.prompt`
    /// 的框架 alert),並為每個請求回報一個 ``WebViewMediaCaptureOutcome``。
    ///
    /// GtkBackend、WinUIBackend、AppKitBackend、UIKitBackend 與 AndroidBackend 都實作本協定(`CLAUDE.md`:已發布的
    /// backend 上沒有任何功能可以維持不支援)。該集合以外、未 conform 的 backend,其網頁視圖照引擎的預設行為，
    /// modifier 警告一次。
    ///
    /// **測試輔助。** 環境變數 `SCUI_WEBVIEW_MOCK_MEDIA_DEVICES` 為 `1` 時，各 backend 讓網頁引擎使用假的擷取裝置
    /// (WebKit 的 mock capture devices、WebView2 的 `--use-fake-device-for-media-stream`),讓沒有相機或麥克風的機器
    /// (CI runner、模擬器)仍能走到權限請求。請求、handler 與決定都是真的，只有裝置是假的;Apple 平台上略過相機/麥克風
    /// 存取檢查，與 WebKit 自己對 mock 裝置的做法相同。P135 會設定它。
    @MainActor
    public protocol WebViewMediaCapture: Core {
        /// Sets how a web view decides its camera and microphone requests and
        /// where it reports their outcomes.
        ///
        /// Called on every update of a ``WebView``, after
        /// ``WebViews/updateWebView(_:environment:onNavigate:)``. Requests that
        /// arrive later use the policy given last.
        ///
        /// - Parameters:
        ///   - webView: The web view, made by ``WebViews/createWebView()``.
        ///   - environment: The current environment; a backend that shows its own
        ///     prompt uses it for that alert.
        ///   - policy: The handler (`nil` means ``WebViewMediaCaptureDecision/prompt``)
        ///     and the outcome handler.
        ///
        /// 設定網頁視圖如何決定相機與麥克風請求、以及在哪裡回報結果。每次 ``WebView`` 更新時、在 `updateWebView`
        /// 之後呼叫；之後到達的請求使用最後一次給的 policy。
        func updateWebViewMediaCapture(
            _ webView: Widget,
            environment: EnvironmentValues,
            policy: WebViewMediaCapturePolicy
        )
    }
}
