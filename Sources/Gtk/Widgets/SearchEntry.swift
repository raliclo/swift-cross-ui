import CGtk

/// `GtkSearchEntry`, written by hand: GtkCodeGen does not generate it. An entry
/// with a search icon and a clear button. `changed` is `GtkEditable`'s, sent at
/// each edit; `GtkSearchEntry`'s own `search-changed` waits 150 ms after the last.
///
/// `GtkSearchEntry` 的手寫包裝:GtkCodeGen 不會產生它。帶有搜尋圖示與清除按鈕的輸入欄位。`changed` 來自 `GtkEditable`,
/// 每次編輯都會發出;`GtkSearchEntry` 自己的 `search-changed` 則在最後一次編輯後等待 150 ms。
open class SearchEntry: Widget {
    public convenience init() {
        self.init(gtk_search_entry_new())
    }

    /// The text in the entry. / 欄位中的文字。
    public var text: String {
        get { gtk_editable_get_text(opaquePointer).map { String(cString: $0) } ?? "" }
        set { gtk_editable_set_text(opaquePointer, newValue) }
    }

    /// The text shown while the entry is empty. / 欄位為空時顯示的文字。
    @GObjectProperty(named: "placeholder-text") public var placeholderText: String?

    open override func registerSignals() {
        super.registerSignals()
        addSignal(name: "changed") { [weak self] () in
            guard let self else { return }
            self.changed?(self)
        }
        addSignal(name: "activate") { [weak self] () in
            guard let self else { return }
            self.activate?(self)
        }
    }

    /// Emitted when the text changes. / 文字改變時發出。
    public var changed: ((SearchEntry) -> Void)?
    /// Emitted when the user presses Return. / 使用者按下 Return 時發出。
    public var activate: ((SearchEntry) -> Void)?
}
