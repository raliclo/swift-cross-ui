@_spi(Backends) import SwiftCrossUI
import WinSDK

// DataTransferManager, shared with GtkBackend on Windows. See WindowsShareSheet.
// DataTransferManager,與 Windows 上的 GtkBackend 共用。見 WindowsShareSheet。
extension WinUIBackend: BackendFeatures.ShareSheets {
    public func presentShareSheet(
        _ request: ShareRequest,
        relativeTo anchor: Widget?,
        window: Window?,
        onPresented: @escaping @MainActor (SharePresentation) -> Void,
        onFinished: @escaping @MainActor (Result<ShareResult, ShareError>) -> Void
    ) {
        guard let handle = window?.getHWND() else {
            onFinished(
                .failure(.failed(service: "DataTransferManager", answer: "the window has no HWND")))
            return
        }
        WindowsShareSheet.present(
            request,
            window: UnsafeMutableRawPointer(handle),
            onPresented: onPresented,
            onFinished: onFinished
        )
    }
}
