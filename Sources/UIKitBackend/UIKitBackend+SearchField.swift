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

/// Reports Return on a hardware keyboard, which `UISearchBar` does not pass to its
/// delegate: with P141 on iOS 27.2 the letters typed on one arrived and Return never
/// called `searchBarSearchButtonClicked` (CI run 51201435532).
/// 回報實體鍵盤的 Return。`UISearchBar` 不會把它交給 delegate:P141 在 iOS 27.2 上，由實體鍵盤輸入的字母都到了，Return 卻從未
/// 呼叫 `searchBarSearchButtonClicked`(CI run 51201435532)。
final class ReturnReportingSearchBar: UISearchBar {
    var onReturn: (() -> Void)?

    override func pressesBegan(_ presses: Set<UIPress>, with event: UIPressesEvent?) {
        let isReturn = presses.contains {
            $0.key?.keyCode == .keyboardReturnOrEnter || $0.key?.keyCode == .keypadEnter
        }
        // While an input method has text to confirm, Return confirms it and submits nothing.
        // 輸入法有待確認的文字時，Return 是確認它，不送出任何東西。
        #if os(tvOS)
            let isComposing = false
        #else
            let isComposing = searchTextField.markedTextRange != nil
        #endif
        if isReturn, !isComposing { onReturn?() }
        super.pressesBegan(presses, with: event)
    }
}

final class SearchFieldWidget: WrapperWidget<UISearchBar>, UISearchBarDelegate {
    var onChange: ((String) -> Void)?
    var onSubmit: (() -> Void)?
    private var lastSubmit = -Double.infinity

    init() {
        let searchBar = ReturnReportingSearchBar()
        super.init(child: searchBar)
        searchBar.onReturn = { [weak self] in self?.submit() }
        #if !os(tvOS)
            child.searchTextField.addTarget(
                self, action: #selector(submit), for: .primaryActionTriggered
            )
        #endif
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
        submit()
    }

    /// One Return can arrive by more than one of the three ways above, in the same moment;
    /// nobody presses it twice within a tenth of a second.
    /// 一次 Return 可能同時經由上述三條路中的多條抵達；沒有人會在十分之一秒內按兩次。
    @objc private func submit() {
        let now = ProcessInfo.processInfo.systemUptime
        guard now - lastSubmit > 0.1 else { return }
        lastSubmit = now
        onSubmit?()
    }

    // Refused inside `.focusDisabled`, as a text field is.
    // 在 `.focusDisabled` 之內拒絕，與文字欄位相同。
    func searchBarShouldBeginEditing(_ searchBar: UISearchBar) -> Bool {
        !UIKitFocusMarks.excludes(searchBar)
    }
}
