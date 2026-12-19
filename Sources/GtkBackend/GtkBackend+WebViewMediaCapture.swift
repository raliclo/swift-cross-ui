import CGtk
import Foundation
import Gtk
import GtkCHelpers
@_spi(Backends) import SwiftCrossUI

#if os(macOS)
    import AVFoundation
    import WebKit
#endif

// Camera and microphone requests from a web view's page, on each engine GtkBackend
// hosts (GtkBackend+WebView.swift):
//
//   - macOS: WKWebView's `requestMediaCapturePermissionFor` (GtkBackend+WebViewMac.swift),
//     answered as AppKitBackend answers it (the helpers at the end of this file are
//     AppKitBackend's): `.grant` asks for camera/microphone access first, `.prompt`
//     is WebKit's own prompt.
//   - Linux and WSL: WebKitGTK's `permission-request` (gtk_webkit.c). WebKitGTK has
//     no prompt of its own -- an unhandled request is denied -- so `.prompt` shows
//     this backend's alert, naming the origin and the devices. There is no OS
//     permission in front of the devices to ask for.
//   - Windows: WebView2's `PermissionRequested` (gtk_webview2.c); `.prompt` leaves
//     the state at DEFAULT, which is WebView2's own prompt.
//
// GtkBackend 承載的每種引擎上，網頁視圖中頁面的相機與麥克風請求(GtkBackend+WebView.swift):
//   - macOS:WKWebView 的 `requestMediaCapturePermissionFor`(GtkBackend+WebViewMac.swift),回答方式與 AppKitBackend
//     相同(本檔最後的輔助函式即 AppKitBackend 的):`.grant` 先索取相機/麥克風存取,`.prompt` 即 WebKit 自己的提示。
//   - Linux 與 WSL:WebKitGTK 的 `permission-request`(gtk_webkit.c)。WebKitGTK 沒有自己的提示——未處理的請求會被拒絕
//     ——所以 `.prompt` 顯示本 backend 的 alert,寫出 origin 與裝置。裝置前面沒有需要索取的 OS 權限。
//   - Windows:WebView2 的 `PermissionRequested`(gtk_webview2.c);`.prompt` 把狀態留在 DEFAULT,即 WebView2 自己的提示。
extension GtkBackend: BackendFeatures.WebViewMediaCapture {
    public func updateWebViewMediaCapture(
        _ webView: Widget,
        environment: EnvironmentValues,
        policy: WebViewMediaCapturePolicy
    ) {
        #if os(macOS)
            if let host = webView as? GtkWebViewHost {
                host.engine.mediaCapturePolicy = policy
                return
            }
        #endif
        if let host = webView as? WebViewHost {
            host.mediaCapturePolicy = policy
            host.mediaCapturePrompt = { [weak self] request, respond in
                guard let self else {
                    respond(false)
                    return
                }
                let alert = self.createAlert()
                self.updateAlert(
                    alert,
                    title: request.promptTitle,
                    actionLabels: WebViewMediaCaptureRequest.promptActions,
                    environment: environment
                )
                self.showAlert(alert, window: nil) { index in
                    respond(index == 0)
                }
            }
        }
        // The placeholder label (a Windows build without WebView2.h) has no engine,
        // so no page can ask for anything.
        // 佔位 label(沒有 WebView2.h 的 Windows 建置)沒有引擎，所以沒有頁面能索取任何東西。
    }
}

extension WebViewHost {
    /// Answers one request from the C side with an SCUI_WEBVIEW_PERMISSION_* value
    /// (include/gtk_helpers.h), and reports its outcome.
    /// 以 SCUI_WEBVIEW_PERMISSION_* 之一回答 C 端的一個請求，並回報結果。
    func answer(_ request: OpaquePointer, pageURI: String, kinds: Int32) -> Int32 {
        var requested: WebViewMediaCaptureRequest.Kinds = []
        if kinds & SCUI_WEBVIEW_MEDIA_CAMERA != 0 {
            requested.insert(.camera)
        }
        if kinds & SCUI_WEBVIEW_MEDIA_MICROPHONE != 0 {
            requested.insert(.microphone)
        }
        let mediaRequest = WebViewMediaCaptureRequest(
            origin: WebViewMediaCaptureRequest.origin(of: pageURI),
            kinds: requested
        )
        let policy = mediaCapturePolicy
        #if !os(Windows)
            let prompt = mediaCapturePrompt
            // By address: the request is answered from the alert's handler, later, on the
            // same thread. 以位址傳遞：請求稍後在同一執行緒上由 alert 的 handler 回答。
            let address = UInt(bitPattern: request)
        #endif
        // GTK's thread, which is the main thread. GTK 的執行緒，即主執行緒。
        return MainActor.assumeIsolated {
            switch policy.decide(mediaRequest) {
                case .grant:
                    policy.report(mediaRequest, .granted(requested))
                    return SCUI_WEBVIEW_PERMISSION_ALLOW
                case .deny:
                    policy.report(mediaRequest, .denied)
                    return SCUI_WEBVIEW_PERMISSION_DENY
                case .prompt:
                    #if os(Windows)
                        policy.report(mediaRequest, .askedByEngine)
                        return SCUI_WEBVIEW_PERMISSION_DEFAULT
                    #else
                        guard let prompt else {
                            policy.report(mediaRequest, .denied)
                            return SCUI_WEBVIEW_PERMISSION_DENY
                        }
                        prompt(mediaRequest) { allow in
                            guard let request = OpaquePointer(bitPattern: address) else { return }
                            scui_webview_permission_finish(request, allow ? 1 : 0)
                            MainActor.assumeIsolated {
                                policy.report(mediaRequest, allow ? .granted(requested) : .denied)
                            }
                        }
                        return SCUI_WEBVIEW_PERMISSION_LATER
                    #endif
            }
        }
    }
}

#if os(macOS)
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
#endif
