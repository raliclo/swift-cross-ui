import Foundation

extension BackendFeatures {
    /// Backend methods for a window that shows a document: asking before unsaved changes are lost, and saying that
    /// there are some.
    ///
    /// These are used by ``DocumentGroup``.
    ///
    /// 用於「顯示文件之視窗」的 backend 方法：在未儲存的變更遺失之前詢問，以及標示有這樣的變更。由 ``DocumentGroup`` 使用。
    @MainActor
    public protocol DocumentWindows<Window>: WindowClosing {
        /// What the platform's own editors put before the title of a changed document, or `nil` where they mark it in
        /// another way (or have no title to mark).
        /// 平台自己的編輯器在已修改文件的標題前加上的記號；以其他方式標示(或沒有標題可標)的平台為 `nil`。
        nonisolated var unsavedDocumentMark: String? { get }

        /// Sets what is asked when the user wants to close the window, by whatever means the platform has.
        ///
        /// `false` keeps the window open; the core then asks the user and calls ``WindowClosing/close(window:)``
        /// itself. That call must close the window without asking here again, or ask and get `true`.
        ///
        /// 設定使用者以平台提供的任何方式要求關閉視窗時所詢問的對象。`false` 讓視窗保持開啟；之後由核心詢問使用者，並自行呼叫
        /// ``WindowClosing/close(window:)``。該呼叫必須直接關閉視窗而不再詢問，或詢問後得到 `true`。
        ///
        /// `saveAndClose` is for a platform that asks the user by itself: what its Save button does.
        /// `saveAndClose` 供會自行詢問使用者的平台使用：即其「儲存」按鈕所做的事。
        func setCloseRequestHandler(
            ofWindow window: Window,
            to handler: @escaping @MainActor () -> Bool,
            saveAndClose: @escaping @MainActor () -> Void
        )

        /// Says which file a window shows and whether it has unsaved changes, for a platform that shows either.
        /// 告知視窗顯示哪個檔案、是否有未儲存的變更，供會呈現這些資訊的平台使用。
        func setDocument(ofWindow window: Window, fileURL: URL?, hasUnsavedChanges: Bool)

        /// Sets what is asked before the user quits the app. The handler may answer later, through `reply`; the app
        /// ends only on `true`. A platform where users do not quit apps has nothing to ask.
        /// 設定使用者結束 app 之前所詢問的對象。handler 可以稍後才透過 `reply` 回答；只有 `true` 才結束 app。使用者不會自行結束 app 的平台則無須詢問。
        func setQuitRequestHandler(
            _ handler: @escaping @MainActor (_ reply: @escaping @MainActor (Bool) -> Void) -> Void
        )

        /// Sets what runs when the app leaves the screen, on a platform that may then end it without asking.
        /// 設定 app 離開畫面時所執行的內容，用於之後可能不詢問就結束 app 的平台。
        func setSuspensionHandler(_ handler: @escaping @MainActor () async -> Void)
    }
}
