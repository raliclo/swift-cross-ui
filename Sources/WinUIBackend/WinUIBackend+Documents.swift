import Foundation
import SwiftCrossUI
import WinSDK
import WinUI

/// Document windows on Windows: an asterisk before the title of a changed document, as Notepad has; a question before a
/// close or a quit loses the changes; and, while there are any, Windows is told why it should not shut down yet.
///
/// Windows 上的文件視窗：已修改文件的標題前有星號，與記事本相同；關閉或結束程式會損失變更之前先詢問；有變更時，也告訴 Windows 為何還不應該關機。
extension WinUIBackend: BackendFeatures.DocumentWindows {
    public nonisolated var unsavedDocumentMark: String? { "*" }

    @MainActor static var quitRequestHandler:
        (@MainActor (_ reply: @escaping @MainActor (Bool) -> Void) -> Void)?

    public func setCloseRequestHandler(
        ofWindow window: Window,
        to handler: @escaping @MainActor () -> Bool,
        saveAndClose: @escaping @MainActor () -> Void
    ) {
        // Asked in `AppWindow.Closing`, which is raised for the close button and Alt-F4 and not for `close(window:)`.
        // 在 `AppWindow.Closing` 中詢問；它在按下關閉按鈕與 Alt-F4 時發生，`close(window:)` 則不會。
        window.mayClose = handler
    }

    public func setDocument(ofWindow window: Window, fileURL: Foundation.URL?, hasUnsavedChanges: Bool) {
        guard window.hasUnsavedDocument != hasUnsavedChanges else { return }
        window.hasUnsavedDocument = hasUnsavedChanges
        guard !window.isClosed, let hwnd = window.cachedAppWindow.getHWND() else { return }
        // The text Windows shows beside the app's name when it cannot shut down; WM_QUERYENDSESSION is refused in
        // `CustomWindow.windowProc` meanwhile. / Windows 無法關機時顯示在 app 名稱旁的文字；此期間 `CustomWindow.windowProc` 會拒絕 WM_QUERYENDSESSION。
        if hasUnsavedChanges {
            let reason: [WCHAR] = Array("A document has unsaved changes.".utf16) + [0]
            _ = ShutdownBlockReasonCreate(hwnd, reason)
        } else {
            _ = ShutdownBlockReasonDestroy(hwnd)
        }
    }

    public func setQuitRequestHandler(
        _ handler: @escaping @MainActor (_ reply: @escaping @MainActor (Bool) -> Void) -> Void
    ) {
        Self.quitRequestHandler = handler
    }

    /// Nothing ends an unpackaged Windows app because it is minimized. 未封裝的 Windows app 不會因為最小化而被結束。
    public func setSuspensionHandler(_ handler: @escaping @MainActor () async -> Void) {}

    /// Quits, after the documents with unsaved changes have been asked about.
    /// 詢問過有未儲存變更的文件之後，結束程式。
    @MainActor
    static func requestQuit() {
        guard let quitRequestHandler else {
            try? WinUI.Application.current?.exit()
            return
        }
        quitRequestHandler { mayQuit in
            if mayQuit { try? WinUI.Application.current?.exit() }
        }
    }
}
