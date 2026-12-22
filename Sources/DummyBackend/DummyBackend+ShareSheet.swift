@_spi(Backends) import SwiftCrossUI

// Records the request; the sheet is "open" until dismissed. / 記錄要求；表單在被關閉之前都算「開啟」。
extension DummyBackend: BackendFeatures.ShareSheets {
    public func presentShareSheet(
        _ request: ShareRequest,
        relativeTo anchor: Widget?,
        window: Window?,
        onPresented: @escaping @MainActor (SharePresentation) -> Void,
        onFinished: @escaping @MainActor (Result<ShareResult, ShareError>) -> Void
    ) {
        shareRequests.append((request, hasAnchor: anchor != nil))
        onPresented(
            SharePresentation(
                service: "DummyBackend",
                evidence: "recorded",
                items: request.items.map { "\($0)" },
                dismiss: { onFinished(.success(.cancelled)) }
            ))
    }
}
