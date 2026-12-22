import Gtk
@_spi(Backends) import SwiftCrossUI

/// `GtkSearchEntry` for ``SwiftCrossUI/View/searchable(text:placement:prompt:)``.
/// 供 ``SwiftCrossUI/View/searchable(text:placement:prompt:)`` 使用的 `GtkSearchEntry`。
extension GtkBackend: BackendFeatures.SearchFields {
    public func createSearchField() -> Widget {
        SearchEntry()
    }

    public func updateSearchField(
        _ searchField: Widget,
        prompt: String,
        environment: EnvironmentValues,
        onChange: @escaping (String) -> Void,
        onSubmit: @escaping () -> Void
    ) {
        let entry = searchField as! SearchEntry
        entry.sensitive = environment.isEnabled
        entry.placeholderText = prompt
        entry.changed = { onChange($0.text) }
        entry.activate = { _ in onSubmit() }
        entry.css.set(properties: cssProperties(for: environment, isControl: true), clear: true)
    }

    public func setContent(ofSearchField searchField: Widget, to content: String) {
        let entry = searchField as! SearchEntry
        entry.withBlockedSignal(named: "changed") {
            entry.text = content
        }
    }

    public func getContent(ofSearchField searchField: Widget) -> String {
        (searchField as! SearchEntry).text
    }
}
