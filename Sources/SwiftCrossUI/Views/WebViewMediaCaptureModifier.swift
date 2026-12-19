import Foundation

/// A page's request for a camera, a microphone or both, made from a ``WebView``
/// through `navigator.mediaDevices.getUserMedia`.
///
/// Given to the handler of ``View/webViewMediaCapture(_:onOutcome:)``, which
/// answers it with a ``WebViewMediaCaptureDecision``.
///
/// 頁面在 ``WebView`` 中經由 `navigator.mediaDevices.getUserMedia` 對相機、麥克風或兩者提出的請求。交給
/// ``View/webViewMediaCapture(_:onOutcome:)`` 的 handler,由它以 ``WebViewMediaCaptureDecision`` 回答。
public struct WebViewMediaCaptureRequest: Hashable, Sendable {
    /// The kinds of capture device a page asks for. 頁面索取的擷取裝置種類。
    public struct Kinds: OptionSet, Hashable, Sendable {
        public let rawValue: Int

        public init(rawValue: Int) {
            self.rawValue = rawValue
        }

        /// A camera (`video` in `getUserMedia`). 相機(`getUserMedia` 的 `video`)。
        public static let camera = Kinds(rawValue: 1 << 0)
        /// A microphone (`audio` in `getUserMedia`). 麥克風(`getUserMedia` 的 `audio`)。
        public static let microphone = Kinds(rawValue: 1 << 1)
    }

    /// The web origin of the page that asks, for allow-listing.
    ///
    /// The contract, the same on every backend:
    ///
    /// - It is the origin as the web defines it (RFC 6454): scheme, host and
    ///   port, nothing else. `absoluteString` is `scheme://host` or
    ///   `scheme://host:port` -- `https://meet.jit.si`, `http://127.0.0.1:4310`.
    /// - Scheme and host are lowercase; an IPv6 host is in brackets.
    /// - The port is written only when it is not the scheme's default (80 for
    ///   `http`/`ws`, 443 for `https`/`wss`), so `https://meet.jit.si:443` and
    ///   `https://meet.jit.si` are one origin and compare equal. ``port`` gives the
    ///   number either way.
    /// - It never has user info, a path, a query or a fragment. A page at
    ///   `https://meet.jit.si@evil.example/room` is origin `https://evil.example`:
    ///   the part before `@` is user info, not the host, and is dropped.
    /// - A local file is `file://` (empty host).
    ///
    /// So compare whole URLs: `request.origin == URL(string: "https://meet.jit.si")`,
    /// not `absoluteString.hasPrefix(...)` or `contains(...)`.
    ///
    /// 提出請求的頁面的 web origin,用於白名單。各 backend 契約相同:即 web 定義的 origin(RFC 6454),只有 scheme、host、
    /// port;`absoluteString` 是 `scheme://host` 或 `scheme://host:port`。scheme 與 host 為小寫,IPv6 host 加方括號。
    /// port 只在不是該 scheme 預設值(`http`/`ws` 80,`https`/`wss` 443)時寫出，所以 `https://meet.jit.si:443` 與
    /// `https://meet.jit.si` 是同一個 origin 且相等;``port`` 一律給出數字。永遠沒有 user info、path、query、fragment:
    /// 位於 `https://meet.jit.si@evil.example/room` 的頁面，其 origin 是 `https://evil.example`——`@` 之前是 user info
    /// 而不是 host,會被丟棄。本機檔案是 `file://`(host 為空)。請比較整個 URL,不要用 `hasPrefix` 或 `contains`。
    public var origin: URL

    /// What the page asks for. 頁面索取的東西。
    public var kinds: Kinds

    /// The origin's port, the scheme's default when ``origin`` omits it; `nil`
    /// for a scheme with no default (`file`).
    /// origin 的 port;``origin`` 省略時為該 scheme 的預設值;沒有預設值的 scheme(`file`)為 `nil`。
    public var port: Int? {
        origin.port ?? Self.defaultPorts[origin.scheme ?? ""]
    }

    public init(origin: URL, kinds: Kinds) {
        self.origin = origin
        self.kinds = kinds
    }

    static let defaultPorts = ["http": 80, "ws": 80, "https": 443, "wss": 443]
}

/// The answer to a ``WebViewMediaCaptureRequest``.
/// 對 ``WebViewMediaCaptureRequest`` 的回答。
public enum WebViewMediaCaptureDecision: Hashable, Sendable {
    /// The page gets the devices, once the operating system's own consent is
    /// in place: where the OS guards the camera and microphone the framework
    /// asks for that consent itself (Android: the `CAMERA` / `RECORD_AUDIO`
    /// runtime permissions; iOS and macOS: camera / microphone access), and
    /// denies the request if the user refuses. The app only declares them
    /// (manifest, Info.plist usage strings). The result arrives in `onOutcome`.
    ///
    /// 頁面取得裝置——在作業系統本身的同意到位之後:OS 把關相機與麥克風時，框架自己索取該同意(Android:`CAMERA` /
    /// `RECORD_AUDIO` 執行期權限;iOS 與 macOS:相機/麥克風存取),使用者拒絕時就拒絕請求。app 只負責宣告(manifest、
    /// Info.plist 用途字串)。結果經 `onOutcome` 送達。
    case grant
    /// The page's request fails with `NotAllowedError`.
    /// 頁面的請求以 `NotAllowedError` 失敗。
    case deny
    /// The user is asked, by the platform's own prompt where the web engine has
    /// one, otherwise by the framework:
    ///
    /// | Engine | Who asks |
    /// | --- | --- |
    /// | WKWebView (AppKit, UIKit, GtkBackend on macOS) | WebKit's own prompt (`WKPermissionDecision.prompt`) |
    /// | WebView2 (WinUI, GtkBackend on Windows) | WebView2's own prompt (`State` left at `Default`) |
    /// | WebKitGTK (GtkBackend on Linux and WSL) | the backend's alert -- WebKitGTK has no prompt; unhandled, it denies |
    /// | Android WebView | the backend's alert -- the WebView has no prompt; unhandled, it denies -- then, if allowed, the runtime permissions as for ``grant`` |
    ///
    /// The backend's alert names the origin and the devices, with Allow and
    /// Don't Allow. When the engine asks, its answer goes straight to the page
    /// and `onOutcome` reports ``WebViewMediaCaptureOutcome/askedByEngine``.
    /// This is the default, used when there is no handler.
    ///
    /// 詢問使用者：網頁引擎有自己的提示時用平台的提示，否則由框架詢問(見上表):WKWebView 用 WebKit 自己的提示;WebView2
    /// 用 WebView2 自己的提示(`State` 留在 `Default`);WebKitGTK 沒有提示(未處理即拒絕),由 backend 的 alert 詢問;Android
    /// WebView 沒有提示(未處理即拒絕),由 backend 的 alert 詢問，允許後再像 ``grant`` 一樣索取執行期權限。backend 的 alert
    /// 寫出 origin 與裝置，按鈕為 Allow 與 Don't Allow。由引擎詢問時，其答案直接交給頁面,`onOutcome` 回報
    /// ``WebViewMediaCaptureOutcome/askedByEngine``。沒有 handler 時即為此預設值。
    case prompt
}

/// What became of a request, reported once per request to `onOutcome` of
/// ``View/webViewMediaCapture(_:onOutcome:)`` after the engine has its answer.
/// 請求的結果；在引擎得到答案之後，每個請求向 ``View/webViewMediaCapture(_:onOutcome:)`` 的 `onOutcome` 回報一次。
public enum WebViewMediaCaptureOutcome: Hashable, Sendable {
    /// The page was given these kinds -- all it asked for, or (Android) those
    /// whose runtime permission the user allowed.
    /// 頁面得到這些種類——它索取的全部，或(Android)使用者允許了執行期權限的那些。
    case granted(WebViewMediaCaptureRequest.Kinds)
    /// The request was denied: by the handler, by the user in the framework's
    /// alert, or by the user refusing the operating system's permission.
    /// 請求被拒絕：由 handler、由使用者在框架的 alert 中，或由使用者拒絕作業系統的權限。
    case denied
    /// ``WebViewMediaCaptureDecision/prompt`` handed the question to the
    /// engine's own prompt (WebKit, WebView2), whose answer goes to the page and
    /// is not reported to the app.
    /// `.prompt` 把問題交給引擎自己的提示(WebKit、WebView2),其答案交給頁面，不回報給 app。
    case askedByEngine
}

/// Decides a web view's camera and microphone requests; see
/// ``View/webViewMediaCapture(_:onOutcome:)``.
/// 決定網頁視圖的相機與麥克風請求；見 ``View/webViewMediaCapture(_:onOutcome:)``。
public typealias WebViewMediaCaptureHandler =
    @MainActor @Sendable (WebViewMediaCaptureRequest) -> WebViewMediaCaptureDecision

/// Receives what became of each request; see ``View/webViewMediaCapture(_:onOutcome:)``.
/// 接收每個請求的結果；見 ``View/webViewMediaCapture(_:onOutcome:)``。
public typealias WebViewMediaCaptureOutcomeHandler =
    @MainActor @Sendable (WebViewMediaCaptureRequest, WebViewMediaCaptureOutcome) -> Void

extension EnvironmentValues {
    /// How ``WebView``s decide camera and microphone requests from their pages;
    /// `nil` (the default) is ``WebViewMediaCaptureDecision/prompt``. Set with
    /// ``View/webViewMediaCapture(_:onOutcome:)``.
    /// ``WebView`` 如何決定頁面的相機與麥克風請求;`nil`(預設)即 `.prompt`。
    @Entry public var webViewMediaCapture: WebViewMediaCaptureHandler?

    /// Where ``WebView``s report what became of each request.
    /// ``WebView`` 回報每個請求結果之處。
    @Entry public var webViewMediaCaptureOutcome: WebViewMediaCaptureOutcomeHandler?
}

extension View {
    /// Decides camera and microphone requests (`getUserMedia`) from pages in the
    /// web views inside this view, and optionally hears what became of each.
    ///
    /// ```swift
    /// WebView($url)
    ///     .webViewMediaCapture { request in
    ///         request.origin == URL(string: "https://meet.jit.si") ? .grant : .deny
    ///     } onOutcome: { request, outcome in
    ///         print(request.origin, outcome)
    ///     }
    /// ```
    ///
    /// Without this modifier every request is ``WebViewMediaCaptureDecision/prompt``.
    /// The handler runs on the main actor, once per request, before anything is
    /// shown; `onOutcome` runs once per request, after the engine has its answer.
    ///
    /// WebView2 raises one request per kind, so there a page asking for camera
    /// and microphone together is two requests, `.camera` and `.microphone`;
    /// the other engines make one request holding both kinds.
    ///
    /// 決定本 view 內網頁視圖中頁面的相機與麥克風請求(`getUserMedia`),並可選擇接收每個請求的結果。沒有本 modifier 時
    /// 每個請求都是 `.prompt`。handler 在 main actor 上執行，每個請求一次、在顯示任何東西之前;`onOutcome` 每個請求一次、
    /// 在引擎得到答案之後。WebView2 每種各發一個請求，所以同時索取相機與麥克風在那裡是兩個請求;其他引擎是一個含兩種的請求。
    public func webViewMediaCapture(
        _ handler: @escaping WebViewMediaCaptureHandler,
        onOutcome: WebViewMediaCaptureOutcomeHandler? = nil
    ) -> some View {
        environment(\.webViewMediaCapture, handler)
            .environment(\.webViewMediaCaptureOutcome, onOutcome)
    }
}

@_spi(Backends)
extension WebViewMediaCaptureRequest {
    /// ``origin`` from its parts, normalised as its contract says.
    /// 由各部分組出 ``origin``,依其契約正規化。
    public static func origin(scheme: String, host: String, port: Int?) -> URL {
        let scheme = scheme.lowercased()
        var host = host.lowercased()
        if host.contains(":"), !host.hasPrefix("[") {
            host = "[\(host)]"
        }
        let port = port.flatMap { $0 == 0 || $0 == defaultPorts[scheme] ? nil : $0 }
        let text = port.map { "\(scheme)://\(host):\($0)" } ?? "\(scheme)://\(host)"
        return URL(string: text) ?? URL(string: "\(scheme)://")!
    }

    /// ``origin`` of a page URL: scheme, host and port only, so user info, path,
    /// query and fragment are dropped. ``origin``:只取 scheme、host、port,丟棄 user info、path、query、fragment。
    public static func origin(of url: URL) -> URL {
        let components = URLComponents(url: url, resolvingAgainstBaseURL: false)
        return origin(
            scheme: components?.scheme ?? url.scheme ?? "",
            host: components?.host ?? "",
            port: components?.port
        )
    }

    /// The same, from a URL string. 同上，參數為 URL 字串。
    public static func origin(of urlString: String) -> URL {
        URL(string: urlString).map { origin(of: $0) } ?? URL(string: "about:")!
    }

    /// The question the framework's own prompt asks, for engines with no prompt
    /// of their own (Android's WebView, WebKitGTK).
    /// 框架自己的提示要問的問題，給沒有自己提示的引擎(Android 的 WebView、WebKitGTK)。
    public var promptTitle: String {
        let what: String
        switch (kinds.contains(.camera), kinds.contains(.microphone)) {
            case (true, true): what = "your camera and microphone"
            case (true, false): what = "your camera"
            case (false, true): what = "your microphone"
            case (false, false): what = "a capture device"
        }
        return "\u{201C}\(origin.absoluteString)\u{201D} wants to use \(what)."
    }

    /// The prompt's buttons; index 0 grants. 提示的按鈕；索引 0 為允許。
    public static let promptActions = ["Allow", "Don\u{2019}t Allow"]

    /// Whether `SCUI_WEBVIEW_MOCK_MEDIA_DEVICES=1`; see
    /// ``BackendFeatures/WebViewMediaCapture``.
    /// 是否 `SCUI_WEBVIEW_MOCK_MEDIA_DEVICES=1`;見 ``BackendFeatures/WebViewMediaCapture``。
    public static var usesMockDevices: Bool {
        ProcessInfo.processInfo.environment["SCUI_WEBVIEW_MOCK_MEDIA_DEVICES"] == "1"
    }
}

/// A handler and an outcome handler, as a backend receives them through
/// ``BackendFeatures/WebViewMediaCapture``. Public, not SPI, because that protocol is public.
/// backend 經 ``BackendFeatures/WebViewMediaCapture`` 收到的 handler 與結果 handler。因該協定是 public,所以它也是 public 而非 SPI。
public struct WebViewMediaCapturePolicy: Sendable {
    public var handler: WebViewMediaCaptureHandler?
    public var onOutcome: WebViewMediaCaptureOutcomeHandler?

    public init(
        handler: WebViewMediaCaptureHandler?,
        onOutcome: WebViewMediaCaptureOutcomeHandler?
    ) {
        self.handler = handler
        self.onOutcome = onOutcome
    }

    /// The handler's decision; `.prompt` without one. handler 的決定；沒有時為 `.prompt`。
    @MainActor
    public func decide(_ request: WebViewMediaCaptureRequest) -> WebViewMediaCaptureDecision {
        handler?(request) ?? .prompt
    }

    /// Reports an outcome. 回報結果。
    @MainActor
    public func report(_ request: WebViewMediaCaptureRequest, _ outcome: WebViewMediaCaptureOutcome) {
        onOutcome?(request, outcome)
    }
}
