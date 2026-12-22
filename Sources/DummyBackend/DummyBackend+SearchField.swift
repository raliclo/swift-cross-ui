@_spi(Backends) import SwiftCrossUI

/// A search field is a text field here, so a test types into it as into one.
/// 在此搜尋欄位就是文字欄位，所以測試以相同方式對它輸入。
extension DummyBackend: BackendFeatures.SearchFields {
    public func createSearchField() -> Widget {
        createTextField()
    }

    public func updateSearchField(
        _ searchField: Widget,
        prompt: String,
        environment: EnvironmentValues,
        onChange: @escaping (String) -> Void,
        onSubmit: @escaping () -> Void
    ) {
        updateTextField(
            searchField,
            placeholder: prompt,
            environment: environment,
            onChange: onChange,
            onSubmit: onSubmit
        )
    }

    public func setContent(ofSearchField searchField: Widget, to content: String) {
        setContent(ofTextField: searchField, to: content)
    }

    public func getContent(ofSearchField searchField: Widget) -> String {
        getContent(ofTextField: searchField)
    }
}
