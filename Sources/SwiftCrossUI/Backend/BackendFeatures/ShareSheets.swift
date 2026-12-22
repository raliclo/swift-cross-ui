extension BackendFeatures {
    /// Backend methods for the operating system's share sheet, used by
    /// ``ShareLink`` and ``EnvironmentValues/share``. The service follows the
    /// operating system, not the UI toolkit; all five shipped backends
    /// implement it (CLAUDE.md).
    /// 作業系統分享表單的 backend 方法，由 ``ShareLink`` 與 ``EnvironmentValues/share`` 使用。服務跟著作業系統，不跟
    /// UI toolkit;已發布的五個 backend 全部實作(CLAUDE.md)。
    @MainActor
    public protocol ShareSheets: Core {
        /// Opens the share sheet with `request`.
        ///
        /// - Parameters:
        ///   - request: At least one item; every file in it is readable.
        ///   - anchor: The widget the sheet belongs to, for systems whose sheet
        ///     points at something. `nil` when opened from code.
        ///   - window: The window it is opened over.
        ///   - onPresented: Called once, when the system shows that the sheet is
        ///     up; not merely after asking for it.
        ///   - onFinished: Called once, last. Without `onPresented` before it, no
        ///     sheet appeared.
        ///
        /// 以 `request` 開啟分享表單。`request` 至少有一個項目，其中每個檔案都可讀。`anchor` 是表單所屬的 widget(表單會指向
        /// 某物的系統才用),從程式碼開啟時為 `nil`。`onPresented` 在系統顯示表單已出現時呼叫一次，而不只是提出要求之後；
        /// `onFinished` 最後呼叫一次。之前沒有 `onPresented` 就表示表單沒有出現。
        func presentShareSheet(
            _ request: ShareRequest,
            relativeTo anchor: Widget?,
            window: Window?,
            onPresented: @escaping @MainActor (SharePresentation) -> Void,
            onFinished: @escaping @MainActor (Result<ShareResult, ShareError>) -> Void
        )
    }
}
