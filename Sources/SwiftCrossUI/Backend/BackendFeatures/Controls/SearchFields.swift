extension BackendFeatures {
    /// Backend methods for search fields; used by
    /// ``View/searchable(text:placement:prompt:)``.
    ///
    /// A search field is the platform's own: `NSSearchField`, `UISearchBar`,
    /// `GtkSearchEntry`, `AutoSuggestBox`, `android.widget.SearchView`. GtkBackend,
    /// WinUIBackend, AppKitBackend, UIKitBackend and AndroidBackend implement
    /// this; a backend outside that set gets a plain text field.
    ///
    /// 搜尋欄位的 backend 方法，供 ``View/searchable(text:placement:prompt:)`` 使用。搜尋欄位使用平台自己的控制項：
    /// `NSSearchField`、`UISearchBar`、`GtkSearchEntry`、`AutoSuggestBox`、`android.widget.SearchView`。五個已發布的
    /// backend 都實作它；其他 backend 得到一般的文字欄位。
    @MainActor
    public protocol SearchFields: Core {
        /// Creates an empty search field.
        /// 建立一個空的搜尋欄位。
        func createSearchField() -> Widget

        /// Sets a search field's prompt and handlers.
        ///
        /// - Parameters:
        ///   - searchField: The search field.
        ///   - prompt: The text shown while the field is empty.
        ///   - environment: The current environment.
        ///   - onChange: Called with the field's text whenever the user changes
        ///     it, including by the control's own clear button. Replaces the
        ///     previous handler.
        ///   - onSubmit: Called when the user presses Return or the keyboard's
        ///     search key.
        ///
        /// 設定搜尋欄位的提示文字與 handler。使用者每次改變文字(包括控制項自己的清除按鈕)都會呼叫 `onChange`;
        /// 按下 Return 或鍵盤的搜尋鍵時呼叫 `onSubmit`。
        func updateSearchField(
            _ searchField: Widget,
            prompt: String,
            environment: EnvironmentValues,
            onChange: @escaping (String) -> Void,
            onSubmit: @escaping () -> Void
        )

        /// Sets a search field's text, without calling its change handler.
        /// 設定搜尋欄位的文字，不呼叫它的 change handler。
        func setContent(ofSearchField searchField: Widget, to content: String)

        /// Gets a search field's text.
        /// 取得搜尋欄位的文字。
        func getContent(ofSearchField searchField: Widget) -> String
    }
}
