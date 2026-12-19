@_spi(Backends) import SwiftCrossUI

/// DummyBackend has no web engine; it keeps each widget's handler so a test can
/// play the page and ask, through ``requestMediaCapture(in:_:)``.
/// DummyBackend 沒有網頁引擎；它保留每個 widget 的 handler,讓測試能扮演頁面，經 ``requestMediaCapture(in:_:)`` 提出請求。
extension DummyBackend: BackendFeatures.WebViewMediaCapture {
    nonisolated(unsafe) private static var mediaCaptureHandlers:
        [ObjectIdentifier: WebViewMediaCapturePolicy] = [:]

    public func updateWebViewMediaCapture(
        _ webView: Widget,
        environment: EnvironmentValues,
        policy: WebViewMediaCapturePolicy
    ) {
        Self.mediaCaptureHandlers[ObjectIdentifier(webView)] = policy
    }

    /// What the widget's handler decides for `request`; `.prompt` without one.
    /// widget 的 handler 對 `request` 的決定；沒有 handler 時為 `.prompt`。
    public func requestMediaCapture(
        in webView: Widget,
        _ request: WebViewMediaCaptureRequest
    ) -> WebViewMediaCaptureDecision {
        Self.mediaCaptureHandlers[ObjectIdentifier(webView)]?.decide(request) ?? .prompt
    }
}
