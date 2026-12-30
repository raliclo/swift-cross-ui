import CGtk
import Foundation
import Gtk
import SwiftCrossUI

/// Document windows on GTK: a dot before the title of a changed document, as GNOME's Text Editor has; a question before
/// a close or a quit loses the changes; and, while there are any, the session is asked to wait before it ends.
///
/// GTK 上的文件視窗：已修改文件的標題前有一個點，與 GNOME 的文字編輯器相同；關閉或結束程式會損失變更之前先詢問；有變更時，也請求工作階段在結束前等待。
extension GtkBackend: BackendFeatures.DocumentWindows {
    public nonisolated var unsavedDocumentMark: String? { "• " }

    public func setCloseRequestHandler(
        ofWindow window: Window,
        to handler: @escaping @MainActor () -> Bool,
        saveAndClose: @escaping @MainActor () -> Void
    ) {
        // Around the handler `setCloseHandler` installed, which closes the window. `close-request` is sent for the close
        // button, Alt-F4, the menu's Close and `close(window:)` alike.
        // 包在 `setCloseHandler` 所安裝、會關閉視窗的 handler 外面。關閉按鈕、Alt-F4、選單的 Close 與 `close(window:)` 都會送出 `close-request`。
        let close = window.onCloseRequest
        window.onCloseRequest = { window in
            guard window.deletable else { return true }
            guard MainActor.assumeIsolated({ handler() }) else { return true }
            return close?(window) ?? false
        }
    }

    public func setDocument(ofWindow window: Window, fileURL: URL?, hasUnsavedChanges: Bool) {
        let key = ObjectIdentifier(window)
        if hasUnsavedChanges, sessionInhibitions[key] == nil {
            // Logging out and shutting down name the app and wait for an answer. 0 where the desktop has no session manager.
            // 登出與關機會列出此 app 並等待回答。桌面沒有 session manager 時為 0。
            let cookie = gtkApp.inhibitSessionEnd(of: window, because: "A document has unsaved changes.")
            if cookie != 0 { sessionInhibitions[key] = cookie }
        } else if !hasUnsavedChanges, let cookie = sessionInhibitions[key] {
            sessionInhibitions[key] = nil
            gtkApp.allowSessionEnd(cookie)
        }
    }

    public func setQuitRequestHandler(
        _ handler: @escaping @MainActor (_ reply: @escaping @MainActor (Bool) -> Void) -> Void
    ) {
        quitRequestHandler = handler
    }

    /// Nothing ends a desktop app because it is hidden. 桌面 app 不會因為隱藏而被結束。
    public func setSuspensionHandler(_ handler: @escaping @MainActor () async -> Void) {}

    /// Quits, after the documents with unsaved changes have been asked about.
    /// 詢問過有未儲存變更的文件之後，結束程式。
    func requestQuit() {
        guard let quitRequestHandler else {
            gtkApp.quit()
            return
        }
        quitRequestHandler { [weak self] mayQuit in
            if mayQuit { self?.gtkApp.quit() }
        }
    }
}
