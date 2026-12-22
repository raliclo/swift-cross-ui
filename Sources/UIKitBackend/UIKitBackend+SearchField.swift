@_spi(Backends) import SwiftCrossUI
import UIKit

/// `UISearchBar` for ``SwiftCrossUI/View/searchable(text:placement:prompt:)``.
/// 供 ``SwiftCrossUI/View/searchable(text:placement:prompt:)`` 使用的 `UISearchBar`。
extension UIKitBackend: BackendFeatures.SearchFields {
    public func createSearchField() -> Widget {
        SearchFieldWidget()
    }

    public func updateSearchField(
        _ searchField: Widget,
        prompt: String,
        environment: EnvironmentValues,
        onChange: @escaping (String) -> Void,
        onSubmit: @escaping () -> Void
    ) {
        let widget = searchField as! SearchFieldWidget
        widget.child.placeholder = prompt
        widget.child.isUserInteractionEnabled = environment.isEnabled
        widget.child.alpha = environment.isEnabled ? 1 : 0.5
        widget.child.overrideUserInterfaceStyle =
            environment.colorScheme == .dark ? .dark : .light
        widget.onChange = onChange
        widget.onSubmit = onSubmit
    }

    public func setContent(ofSearchField searchField: Widget, to content: String) {
        (searchField as! SearchFieldWidget).child.text = content
    }

    public func getContent(ofSearchField searchField: Widget) -> String {
        (searchField as! SearchFieldWidget).child.text ?? ""
    }
}

final class SearchFieldWidget: WrapperWidget<UISearchBar>, UISearchBarDelegate {
    var onChange: ((String) -> Void)?
    var onSubmit: (() -> Void)?

    init() {
        super.init(child: UISearchBar())
        // No bar behind the field: it sits in the app's own layout.
        // 欄位後方不要有 bar:它位於 app 自己的版面中。
        child.searchBarStyle = .minimal
        // A query is not a sentence. / 查詢字串不是句子。
        child.autocapitalizationType = .none
        child.autocorrectionType = .no
        child.delegate = self
    }

    // Also called when the clear button empties the field, not when the app sets
    // the text. / 清除按鈕清空欄位時也會呼叫;app 設定文字時不會。
    func searchBar(_ searchBar: UISearchBar, textDidChange searchText: String) {
        onChange?(searchText)
    }

    func searchBarSearchButtonClicked(_ searchBar: UISearchBar) {
        onSubmit?()
    }

    // Refused inside `.focusDisabled`, as a text field is.
    // 在 `.focusDisabled` 之內拒絕，與文字欄位相同。
    func searchBarShouldBeginEditing(_ searchBar: UISearchBar) -> Bool {
        !UIKitFocusMarks.excludes(searchBar)
    }
}
