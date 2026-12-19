import AVFoundation
import AppKit
@_spi(Backends) import SwiftCrossUI
import WebKit

// BackendFeatures.WebViewMediaCapture is part of FullAppBackend, which the class
// declaration names, so this extension carries no conformance of its own
// (naming it twice is `error: redundant conformance`).
// BackendFeatures.WebViewMediaCapture 屬於 FullAppBackend,而類別宣告已寫出 FullAppBackend,所以本 extension
// 不再寫 conformance(寫兩次是 `error: redundant conformance`)。
extension AppKitBackend {
    public func updateWebViewMediaCapture(
        _ webView: Widget,
        environment: EnvironmentValues,
        policy: WebViewMediaCapturePolicy
    ) {
        let webView = webView as! CustomWKWebView
        webView.strongNavigationDelegate.mediaCapturePolicy = policy
    }
}

extension CustomWKNavigationDelegate: WKUIDelegate {
    /// WebKit asks here before a page gets a camera or microphone. Not asked at
    /// all when the machine has no matching device: measured 2026-12-19 on a Mac
    /// without either, getUserMedia failed with OverconstrainedError and this
    /// method never ran; with mock devices (`SCUI_WEBVIEW_MOCK_MEDIA_DEVICES=1`) it
    /// ran with `.cameraAndMicrophone` from origin `file://`, and `.grant` gave
    /// the page one video and one audio track, `.deny` NotAllowedError.
    /// WebKit also holds a request while the page is hidden (the window fully
    /// covered): measured 2026-12-19, with the window's `occlusionState` lacking
    /// `.visible` the page's `document.visibilityState` was hidden, getUserMedia
    /// never settled and this method never ran; brought to the front, it was asked and passed.
    ///
    /// WebKit 在頁面取得相機或麥克風之前於此詢問。機器沒有相符裝置時根本不會問:2026-12-19 在兩者皆無的 Mac 上實測，
    /// getUserMedia 以 OverconstrainedError 失敗，本方法從未執行；使用 mock 裝置(`SCUI_WEBVIEW_MOCK_MEDIA_DEVICES=1`)
    /// 時它以 `.cameraAndMicrophone`、origin `file://` 執行,`.grant` 讓頁面得到一條影像與一條音訊軌,`.deny` 得到
    /// NotAllowedError。
    /// 頁面隱藏時(視窗被完全遮住)WebKit 也會扣住請求:2026-12-19 實測，視窗 `occlusionState` 不含 `.visible` 時
    /// `document.visibilityState` 為 hidden,getUserMedia 一直不完成、本方法不執行；視窗移到最前面後才被詢問並通過。
    func webView(
        _ webView: WKWebView,
        requestMediaCapturePermissionFor origin: WKSecurityOrigin,
        initiatedByFrame frame: WKFrameInfo,
        type: WKMediaCaptureType,
        decisionHandler: @escaping @MainActor @Sendable (WKPermissionDecision) -> Void
    ) {
        answerWebKitMediaCapture(
            WebViewMediaCaptureRequest(origin: origin.swiftCrossUIOrigin, kinds: type.kinds),
            policy: mediaCapturePolicy,
            decisionHandler: decisionHandler
        )
    }
}

extension WKWebViewConfiguration {
    /// A configuration for SwiftCrossUI's web views: WebKit's mock capture
    /// devices when `SCUI_WEBVIEW_MOCK_MEDIA_DEVICES=1`
    /// (``BackendFeatures/WebViewMediaCapture``), otherwise the default.
    ///
    /// The mock devices are a WKPreferences SPI (`_setMockCaptureDevicesEnabled:`,
    /// the switch WebKit's own tests use), reached through key-value coding,
    /// which finds an underscore-prefixed setter; it is checked with
    /// `responds(to:)` first, so a WebKit without it keeps real devices instead of
    /// raising. Only the test aid touches it.
    ///
    /// SwiftCrossUI 網頁視圖的設定：`SCUI_WEBVIEW_MOCK_MEDIA_DEVICES=1` 時使用 WebKit 的 mock 擷取裝置，否則為預設。
    /// mock 裝置是 WKPreferences 的 SPI(`_setMockCaptureDevicesEnabled:`,WebKit 自己的測試用的開關),經 key-value
    /// coding 設定(它會找到底線開頭的 setter);先以 `responds(to:)` 確認，沒有它的 WebKit 維持真實裝置而不丟例外。
    /// 只有測試輔助會碰到它。
    static func swiftCrossUI() -> WKWebViewConfiguration {
        let configuration = WKWebViewConfiguration()
        if WebViewMediaCaptureRequest.usesMockDevices {
            let preferences = configuration.preferences
            if preferences.responds(to: NSSelectorFromString("_setMockCaptureDevicesEnabled:")) {
                preferences.setValue(true, forKey: "mockCaptureDevicesEnabled")
            } else {
                logger.warning("WKPreferences has no mock capture devices; using real ones")
            }
        }
        return configuration
    }
}

/// Carries out the policy's decision for one WebKit request and reports its
/// outcome. `.prompt` is WebKit's own prompt, whose answer goes to the page only.
/// 為一個 WebKit 請求執行 policy 的決定並回報結果。`.prompt` 即 WebKit 自己的提示，其答案只交給頁面。
@MainActor
func answerWebKitMediaCapture(
    _ request: WebViewMediaCaptureRequest,
    policy: WebViewMediaCapturePolicy,
    decisionHandler: @escaping @MainActor @Sendable (WKPermissionDecision) -> Void
) {
    switch policy.decide(request) {
        case .deny:
            decisionHandler(.deny)
            policy.report(request, .denied)
        case .prompt:
            decisionHandler(.prompt)
            policy.report(request, .askedByEngine)
        case .grant:
            CaptureAccess.request(request.kinds) { allowed in
                decisionHandler(allowed ? .grant : .deny)
                policy.report(request, allowed ? .granted(request.kinds) : .denied)
            }
    }
}

extension WKSecurityOrigin {
    /// ``WebViewMediaCaptureRequest/origin``; WebKit gives port 0 for the scheme's default.
    /// WebKit 以 port 0 表示該 scheme 的預設埠。
    var swiftCrossUIOrigin: URL {
        WebViewMediaCaptureRequest.origin(scheme: `protocol`, host: host, port: port)
    }
}

extension WKMediaCaptureType {
    var kinds: WebViewMediaCaptureRequest.Kinds {
        switch self {
            case .camera: .camera
            case .microphone: .microphone
            case .cameraAndMicrophone: [.camera, .microphone]
            @unknown default: []
        }
    }
}

/// The operating system's camera and microphone access, asked for before a
/// page is granted (``WebViewMediaCaptureDecision/grant``), so that a refusal
/// becomes a denied request the app hears about rather than a page that fails
/// on its own. Skipped with mock devices (`SCUI_WEBVIEW_MOCK_MEDIA_DEVICES=1`),
/// which no access check guards -- WebKit skips it for them as well.
///
/// 授予頁面之前(`.grant`)先索取作業系統的相機與麥克風存取，讓拒絕成為 app 聽得到的「請求被拒絕」,而不是頁面自己失敗。
/// 使用 mock 裝置(`SCUI_WEBVIEW_MOCK_MEDIA_DEVICES=1`)時略過，那些裝置不受存取檢查約束——WebKit 對它們也略過。
enum CaptureAccess {
    /// Calls `completion(true)` once every kind in `kinds` is allowed, or
    /// `completion(false)` as soon as one is refused.
    /// 每一種都獲准時呼叫 `completion(true)`,任一種被拒時立刻呼叫 `completion(false)`。
    @MainActor
    static func request(
        _ kinds: WebViewMediaCaptureRequest.Kinds,
        completion: @escaping @MainActor @Sendable (Bool) -> Void
    ) {
        guard !WebViewMediaCaptureRequest.usesMockDevices else {
            completion(true)
            return
        }
        var types: [AVMediaType] = []
        if kinds.contains(.camera) {
            types.append(.video)
        }
        if kinds.contains(.microphone) {
            types.append(.audio)
        }
        next(types, completion)
    }

    @MainActor
    private static func next(
        _ types: [AVMediaType],
        _ completion: @escaping @MainActor @Sendable (Bool) -> Void
    ) {
        guard let type = types.first else {
            completion(true)
            return
        }
        let rest = Array(types.dropFirst())
        switch AVCaptureDevice.authorizationStatus(for: type) {
            case .authorized:
                next(rest, completion)
            case .notDetermined:
                AVCaptureDevice.requestAccess(for: type) { allowed in
                    DispatchQueue.main.async {
                        if allowed {
                            next(rest, completion)
                        } else {
                            completion(false)
                        }
                    }
                }
            default:
                completion(false)
        }
    }
}
