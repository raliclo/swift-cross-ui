@_spi(Backends) import SwiftCrossUI

#if canImport(WebKit)
    import AVFoundation
    import WebKit

    extension UIKitBackend: BackendFeatures.WebViewMediaCapture {
        public func updateWebViewMediaCapture(
            _ webView: Widget,
            environment: EnvironmentValues,
            policy: WebViewMediaCapturePolicy
        ) {
            let webView = webView as! WebViewWidget
            webView.mediaCapturePolicy = policy
        }
    }

    extension WebViewWidget: WKUIDelegate {
        /// WebKit asks here before a page gets a camera or microphone; the same
        /// delegate method as AppKitBackend's (see the measurements there). The
        /// app's Info.plist needs `NSCameraUsageDescription` and
        /// `NSMicrophoneUsageDescription`: `.grant` asks for camera and microphone
        /// access first (CaptureAccess), and iOS ends an app that asks without them.
        /// WebKit 在頁面取得相機或麥克風之前於此詢問；與 AppKitBackend 相同的 delegate 方法(量測見該處)。app 的
        /// Info.plist 需要 `NSCameraUsageDescription` 與 `NSMicrophoneUsageDescription`:`.grant` 會先索取相機與麥克風存取
        /// (CaptureAccess),而沒有它們就索取的 app 會被 iOS 終止。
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
        /// A configuration for SwiftCrossUI's web views. Inline media playback
        /// is on, so a camera preview plays in the page instead of taking the
        /// screen over (video calls need it), and WebKit's mock capture devices
        /// are used when `SCUI_WEBVIEW_MOCK_MEDIA_DEVICES=1` -- see AppKitBackend's
        /// twin for the SPI and why it is checked first.
        /// SwiftCrossUI 網頁視圖的設定。開啟 inline 媒體播放，讓相機預覽在頁面中播放而不是佔滿螢幕(視訊通話需要);
        /// `SCUI_WEBVIEW_MOCK_MEDIA_DEVICES=1` 時使用 WebKit 的 mock 擷取裝置——SPI 與先檢查的理由見 AppKitBackend 的同名函式。
        static func swiftCrossUI() -> WKWebViewConfiguration {
            let configuration = WKWebViewConfiguration()
            configuration.allowsInlineMediaPlayback = true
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
#endif
