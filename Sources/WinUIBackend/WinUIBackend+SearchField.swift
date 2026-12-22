@_spi(Backends) import SwiftCrossUI
import WinUI

/// `AutoSuggestBox`, WinUI's search box, for
/// ``SwiftCrossUI/View/searchable(text:placement:prompt:)``.
///
/// It has no magnifier: that is `QueryIcon`, an `IconElement`, and the Swift
/// binding generates no concrete icon class to put there.
///
/// 供 ``SwiftCrossUI/View/searchable(text:placement:prompt:)`` 使用的 `AutoSuggestBox`,WinUI 的搜尋框。它沒有放大鏡：那是
/// `QueryIcon`,型別為 `IconElement`,而 Swift 綁定沒有產生任何可放進去的具體圖示類別。
extension WinUIBackend: BackendFeatures.SearchFields {
    public func createSearchField() -> Widget {
        SearchBox()
    }

    public func updateSearchField(
        _ searchField: Widget,
        prompt: String,
        environment: EnvironmentValues,
        onChange: @escaping (String) -> Void,
        onSubmit: @escaping () -> Void
    ) {
        let field = searchField as! SearchBox
        field.box.placeholderText = prompt
        field.onChange = onChange
        field.onSubmit = onSubmit
        environment.apply(to: field.box)
    }

    public func setContent(ofSearchField searchField: Widget, to content: String) {
        let field = searchField as! SearchBox
        field.reported = content
        if field.box.text != content {
            field.box.text = content
        }
    }

    /// The text last reported or set, not what the box holds: an edit reaches
    /// `TextChanged` later, and an update in between that read the box would find
    /// it different from the app's text and put the old text back.
    /// 最近一次回報或設定的文字，而不是框中的文字：編輯要晚一點才會抵達 `TextChanged`,期間若有更新讀取該框，會發現它與 app 的
    /// 文字不同而把舊文字放回去。
    public func getContent(ofSearchField searchField: Widget) -> String {
        (searchField as! SearchBox).reported
    }
}

/// `AutoSuggestBox` is `final` in the binding, so a `Grid` around it holds the
/// state. / `AutoSuggestBox` 在綁定中是 `final`,因此由外圍的 `Grid` 持有狀態。
final class SearchBox: WinUI.Grid {
    /// WinUI's `TextControlThemeMinHeight`; `measure` answers 0 before the box has
    /// a template. / WinUI 的 `TextControlThemeMinHeight`;框還沒有 template 之前，`measure` 回答 0。
    static let height = 32

    let box = AutoSuggestBox()
    var reported = ""
    var onChange: ((String) -> Void)?
    var onSubmit: (() -> Void)?

    override init() {
        super.init()
        children.append(box)
        box.textChanged.addHandler { [weak self] _, _ in
            self?.report()
        }
        // Raised by Return, possibly before the last edit's `TextChanged`.
        // 由 Return 觸發，可能早於最後一次編輯的 `TextChanged`。
        box.querySubmitted.addHandler { [weak self] _, _ in
            guard let self else { return }
            self.report()
            self.onSubmit?()
        }
    }

    private func report() {
        let text = box.text
        guard text != reported else { return }
        reported = text
        onChange?(text)
    }
}
