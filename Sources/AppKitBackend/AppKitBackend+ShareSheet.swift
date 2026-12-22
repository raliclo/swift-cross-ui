import AppKit
@_spi(Backends) import SwiftCrossUI

// NSSharingServicePicker, shared with GtkBackend on macOS. See MacShareSheet.
// NSSharingServicePicker,與 macOS 上的 GtkBackend 共用。見 MacShareSheet。
extension AppKitBackend: BackendFeatures.ShareSheets {
    public func presentShareSheet(
        _ request: ShareRequest,
        relativeTo anchor: Widget?,
        window: Window?,
        onPresented: @escaping @MainActor (SharePresentation) -> Void,
        onFinished: @escaping @MainActor (Result<ShareResult, ShareError>) -> Void
    ) {
        // Without a link to point at, the middle of the window. / 沒有連結可指時，用視窗中央。
        guard let view = anchor ?? (window ?? NSApplication.shared.mainWindow)?.contentView else {
            onFinished(
                .failure(.failed(service: "NSSharingServicePicker", answer: "the app has no window")))
            return
        }
        let bounds = view.bounds
        MacShareSheet.present(
            request,
            relativeTo: anchor != nil
                ? bounds : NSRect(x: bounds.midX, y: bounds.midY, width: 1, height: 1),
            of: view,
            onPresented: onPresented,
            onFinished: onFinished
        )
    }
}
