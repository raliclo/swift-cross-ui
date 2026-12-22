import AndroidKit
@_spi(Backends) import SwiftCrossUI
import SwiftJava

/// `android.widget.SearchView` for
/// ``SwiftCrossUI/View/searchable(text:placement:prompt:)``.
///
/// Its listener is a ``SwiftCallback``, so the state is a Swift object that the
/// callback holds and the view reaches back to by asking for it; see
/// ``SearchFieldState``.
///
/// 供 ``SwiftCrossUI/View/searchable(text:placement:prompt:)`` 使用的 `android.widget.SearchView`。它的 listener 是
/// ``SwiftCallback``,所以狀態是由該 callback 持有的 Swift 物件;見 ``SearchFieldState``。
extension AndroidBackend: BackendFeatures.SearchFields {
    /// The state of each search field, by its Java object.
    /// 每個搜尋欄位的狀態，以其 Java 物件為鍵。
    @MainActor static let searchFields = LastSet<SearchFieldState>()

    public func createSearchField() -> Widget {
        let field = AndroidKit.SearchView(Self.activity, environment: Self.env)
        // Always the open field, not an icon that opens into one.
        // 一直是展開的欄位，而不是點了才展開的圖示。
        field.setIconifiedByDefault(false)

        let state = SearchFieldState()
        let listener = SwiftCallback(environment: Self.env) { event, args in
            switch event {
                case .queryTextChange:
                    let text = SwiftCallback.argument(args, 0, as: JavaString.self)?.toString()
                    state.onChange?(text ?? "")
                    return SwiftCallback.boolean(true)
                case .queryTextSubmit:
                    state.onSubmit?()
                    // Handled: without this `SearchView` looks for a search activity.
                    // 已處理：否則 `SearchView` 會去找搜尋用的 activity。
                    return SwiftCallback.boolean(true)
                default:
                    return nil
            }
        }
        field.setOnQueryTextListener(
            listener.as(AndroidKit.SearchView.OnQueryTextListener.self)
        )

        let widget = field.as(AndroidKit.View.self)!
        Self.searchFields.set(state, for: widget)
        return widget
    }

    public func updateSearchField(
        _ searchField: Widget,
        prompt: String,
        environment: EnvironmentValues,
        onChange: @escaping (String) -> Void,
        onSubmit: @escaping () -> Void
    ) {
        let field = searchField.as(AndroidKit.SearchView.self)!
        let state = Self.searchFields.value(for: searchField)
        state?.onChange = onChange
        state?.onSubmit = onSubmit
        if state?.prompt != prompt {
            state?.prompt = prompt
            field.setQueryHint(Self.charSequence(from: prompt))
        }
        guard let text = queryText(of: searchField) else { return }
        // `SearchView.setEnabled` does not reach the text inside it.
        // `SearchView.setEnabled` 不會影響它裡面的文字。
        text.setEnabled(environment.isEnabled)
        getTextStyle(from: environment).apply(to: text)
        // The style aligns text to the top, for paragraphs; here it is one centred line.
        // Gravity.START | Gravity.CENTER_VERTICAL.
        // 文字樣式為了段落而靠上對齊；這裡是單行、垂直置中。
        text.setGravity(0x0080_0013)
        let foreground = environment.suggestedForegroundColor.resolve(in: environment).asColorInt()
        text.setHintTextColor((foreground & 0x00FF_FFFF) | 0x4D00_0000)
    }

    public func setContent(ofSearchField searchField: Widget, to content: String) {
        searchField.as(AndroidKit.SearchView.self)!
            .setQuery(Self.charSequence(from: content), false)
    }

    public func getContent(ofSearchField searchField: Widget) -> String {
        searchField.as(AndroidKit.SearchView.self)!.getQuery()?.toString() ?? ""
    }

    /// The text field inside a `SearchView`, by the id its platform layout gives it.
    /// `SearchView` 裡面的文字欄位，以平台 layout 給它的 id 找到。
    private func queryText(of searchField: Widget) -> AndroidKit.TextView? {
        let id = searchField.getResources().getIdentifier("search_src_text", "id", "android")
        guard id != 0 else { return nil }
        return searchField.findViewById(id)?.as(AndroidKit.TextView.self)
    }
}

final class SearchFieldState {
    var prompt: String?
    var onChange: ((String) -> Void)?
    var onSubmit: (() -> Void)?
}
