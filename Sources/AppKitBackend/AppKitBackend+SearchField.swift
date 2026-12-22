import AppKit
@_spi(Backends) import SwiftCrossUI

/// `NSSearchField` for ``SwiftCrossUI/View/searchable(text:placement:prompt:)``.
/// 供 ``SwiftCrossUI/View/searchable(text:placement:prompt:)`` 使用的 `NSSearchField`。
extension AppKitBackend {  // BackendFeatures.SearchFields, through FullAppBackend
    public func createSearchField() -> Widget {
        NSObservableSearchField(frame: .zero)
    }

    public func updateSearchField(
        _ searchField: Widget,
        prompt: String,
        environment: EnvironmentValues,
        onChange: @escaping (String) -> Void,
        onSubmit: @escaping () -> Void
    ) {
        let field = searchField as! NSObservableSearchField
        field.isEnabled = environment.isEnabled
        field.placeholderString = prompt
        field.appearance = environment.colorScheme.nsAppearance
        field.onEdit = onChange
        field.onSubmit = onSubmit
    }

    public func setContent(ofSearchField searchField: Widget, to content: String) {
        (searchField as! NSObservableSearchField).stringValue = content
    }

    public func getContent(ofSearchField searchField: Widget) -> String {
        (searchField as! NSObservableSearchField).stringValue
    }
}

/// Reports every edit, and Return as a submission.
///
/// `NSSearchField`'s own action is not used: it fires for the edits, for the
/// clear button and for Return alike, so a submission could not be told from an
/// edit. Typing arrives in `textDidChange`; the clear button and Escape empty the
/// field, which AppKit also announces through `textDidChange` only while the field
/// is being edited, so the action reports a text that no edit has reported.
///
/// 回報每一次編輯，並把 Return 回報為送出。不使用 `NSSearchField` 自己的 action 來判斷送出：編輯、清除按鈕與 Return 都會觸發它，
/// 分不出送出與編輯。輸入由 `textDidChange` 送達；清除按鈕與 Escape 會清空欄位，而 AppKit 只在編輯中才經 `textDidChange`
/// 宣告它，因此 action 用來回報「還沒有任何編輯回報過」的文字。
final class NSObservableSearchField: NSSearchField, NSSearchFieldDelegate {
    var onEdit: ((String) -> Void)?
    var onSubmit: (() -> Void)?
    private var lastReported = ""

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        delegate = self
        sendsSearchStringImmediately = true
        target = self
        action = #selector(report)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) is not used")
    }

    override var stringValue: String {
        didSet { lastReported = stringValue }
    }

    override func textDidChange(_ notification: Notification) {
        super.textDidChange(notification)
        report()
    }

    @objc private func report() {
        let text = stringValue
        guard text != lastReported else { return }
        lastReported = text
        onEdit?(text)
    }

    func control(
        _ control: NSControl,
        textView: NSTextView,
        doCommandBy commandSelector: Selector
    ) -> Bool {
        if commandSelector == #selector(NSResponder.insertNewline(_:)) {
            report()
            onSubmit?()
            return true
        }
        return false
    }
}
