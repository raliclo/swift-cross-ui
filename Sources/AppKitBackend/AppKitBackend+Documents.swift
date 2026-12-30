import AppKit
import SwiftCrossUI

/// Document windows on macOS, the way AppKit's own documents look: the file's icon and path in the title bar, a dot in
/// the close button while there are unsaved changes, and a question before a close or a quit loses them. Conformance
/// comes from `FullAppBackend`.
///
/// macOS 上的文件視窗，外觀與 AppKit 自己的文件相同：標題列有檔案圖示與路徑，有未儲存的變更時關閉按鈕中有一個點，關閉或結束程式會損失變更之前先詢問。
/// conformance 來自 `FullAppBackend`。
extension AppKitBackend {
    /// The dot in the close button says it. 由關閉按鈕中的點表示。
    public nonisolated var unsavedDocumentMark: String? { nil }

    public func setCloseRequestHandler(
        ofWindow window: Window,
        to handler: @escaping @MainActor () -> Bool,
        saveAndClose: @escaping @MainActor () -> Void
    ) {
        // `windowShouldClose` runs for the close button and Command-W, not for `close()`.
        // `windowShouldClose` 會因關閉按鈕與 Command-W 執行，`close()` 則不會。
        setShouldCloseHandler(ofWindow: window) { MainActor.assumeIsolated { handler() } }
    }

    public func setDocument(ofWindow window: Window, fileURL: URL?, hasUnsavedChanges: Bool) {
        let previous = window.representedURL
        window.representedURL = fileURL
        window.isDocumentEdited = hasUnsavedChanges
        if let fileURL, fileURL != previous {
            // Recent documents, in the Dock's menu. 最近的文件，在 Dock 的選單裡。
            NSDocumentController.shared.noteNewRecentDocumentURL(fileURL)
        }
    }

    public func setQuitRequestHandler(
        _ handler: @escaping @MainActor (_ reply: @escaping @MainActor (Bool) -> Void) -> Void
    ) {
        (NSApplication.shared.delegate as? NSCustomApplicationDelegate)?.onQuitRequest = handler
    }

    /// macOS ends an app only by the same request as Quit, which asks; there is nothing to do when it is hidden.
    /// macOS 只會透過與 Quit 相同、會先詢問的要求來結束 app;app 隱藏時沒有要做的事。
    public func setSuspensionHandler(_ handler: @escaping @MainActor () async -> Void) {}
}
