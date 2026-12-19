import Foundation
@_spi(Backends) import SwiftCrossUI
import WebView2Core
import WinSDK
import WinUI
import WindowsFoundation

extension WinUIBackend: BackendFeatures.WebViewMediaCapture {
    public func updateWebViewMediaCapture(
        _ webView: Widget,
        environment: EnvironmentValues,
        policy: WebViewMediaCapturePolicy
    ) {
        let webView = webView as! WebViewWidget
        webView.mediaCapturePolicy = policy
    }
}

extension WebViewWidget {
    /// Subscribes to `CoreWebView2.PermissionRequested` once the core exists
    /// (from `beginEnsureCore`'s completion; `coreWebView2` is nil before).
    ///
    /// WebView2 raises the event once per kind, so a page asking for camera and
    /// microphone together reaches the handler twice, `.camera` then
    /// `.microphone`, each answered on its own. Other kinds (geolocation,
    /// notifications, ...) keep WebView2's default. `.prompt` leaves `State` at
    /// `Default`, which is WebView2's own prompt; `.grant` is `Allow`, and Windows'
    /// own privacy setting ("Let desktop apps access your camera") still applies.
    ///
    /// core 存在後(在 `beginEnsureCore` 完成時;在那之前 `coreWebView2` 是 nil)訂閱
    /// `CoreWebView2.PermissionRequested`。WebView2 每種各發一次，所以同時索取相機與麥克風的頁面會讓 handler
    /// 被呼叫兩次(先 `.camera` 後 `.microphone`),各自回答。其他種類(定位、通知……)維持 WebView2 的預設。
    /// `.prompt` 把 `State` 留在 `Default`,即 WebView2 自己的提示;`.grant` 是 `Allow`,而 Windows 本身的隱私設定
    /// (「允許桌面 app 存取相機」)仍然適用。
    func listenForMediaCapture() {
        guard permissionRegistration == nil else { return }
        guard let core = control.coreWebView2 else {
            logger.warning("WebView2: no CoreWebView2 after the core started; camera and microphone requests keep WebView2's default")
            return
        }
        permissionRegistration = core.permissionRequested.addHandler { [weak self] _, args in
            guard let self, let args else { return }
            self.answer(args)
        }
    }

    private func answer(_ args: CoreWebView2PermissionRequestedEventArgs) {
        let kind = args.permissionKind
        let kinds: WebViewMediaCaptureRequest.Kinds =
            kind == .camera ? .camera : kind == .microphone ? .microphone : []
        guard !kinds.isEmpty else { return }
        let request = WebViewMediaCaptureRequest(
            origin: WebViewMediaCaptureRequest.origin(of: args.uri),
            kinds: kinds
        )
        // WebView2 raises its events on the UI thread. `.grant` reports the kind as
        // granted; Windows' privacy setting, if it blocks desktop apps, still makes the
        // page fail, and WebView2 does not tell the app. WebView2 在 UI 執行緒上發出事件。`.grant` 回報該種類已授予;
        // 若 Windows 隱私設定封鎖桌面 app,頁面仍會失敗，而 WebView2 不會告訴 app。
        let policy = mediaCapturePolicy
        // The event args stay outside the main-actor closures: they are not Sendable.
        // 事件參數不進入 main actor 閉包：它們不是 Sendable。
        let decision = MainActor.assumeIsolated { policy.decide(request) }
        let outcome: WebViewMediaCaptureOutcome
        switch decision {
            case .grant:
                args.state = .allow
                outcome = .granted(kinds)
            case .deny:
                args.state = .deny
                outcome = .denied
            case .prompt:
                outcome = .askedByEngine
        }
        MainActor.assumeIsolated { policy.report(request, outcome) }
    }

    /// The test aid of ``BackendFeatures/WebViewMediaCapture``: with
    /// `SCUI_WEBVIEW_MOCK_MEDIA_DEVICES=1`, Chromium's fake camera and microphone
    /// through `WEBVIEW2_ADDITIONAL_BROWSER_ARGUMENTS`, which WebView2 reads when
    /// the core is created -- so this runs before `EnsureCoreWebView2Async`. Set
    /// with `SetEnvironmentVariableW`, the process environment WebView2 reads.
    ///
    /// ``BackendFeatures/WebViewMediaCapture`` 的測試輔助:`SCUI_WEBVIEW_MOCK_MEDIA_DEVICES=1` 時經由
    /// `WEBVIEW2_ADDITIONAL_BROWSER_ARGUMENTS` 使用 Chromium 的假相機與麥克風;WebView2 在建立 core 時讀取它，所以本函式在
    /// `EnsureCoreWebView2Async` 之前執行。以 `SetEnvironmentVariableW` 設定，那正是 WebView2 讀取的行程環境。
    func useMockMediaDevicesIfAsked() {
        guard WebViewMediaCaptureRequest.usesMockDevices else { return }
        let name = "WEBVIEW2_ADDITIONAL_BROWSER_ARGUMENTS"
        let fake = "--use-fake-device-for-media-stream"
        let existing = ProcessInfo.processInfo.environment[name] ?? ""
        guard !existing.contains(fake) else { return }
        let value = existing.isEmpty ? fake : "\(existing) \(fake)"
        name.withCString(encodedAs: UTF16.self) { wideName in
            value.withCString(encodedAs: UTF16.self) { wideValue in
                _ = SetEnvironmentVariableW(wideName, wideValue)
            }
        }
        logWebViewDiagnostic("WebView2: \(name)=\(value)")
    }
}
