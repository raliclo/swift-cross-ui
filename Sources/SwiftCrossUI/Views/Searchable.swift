/// Where ``View/searchable(text:placement:prompt:)`` puts its search field.
///
/// SwiftUI treats a placement as a preference, and so does SwiftCrossUI: the
/// field is always pinned above the searchable content, and the placement
/// decides its width. It is not hosted in the window's toolbar because
/// SwiftCrossUI rebuilds a toolbar on every update, which would take the
/// keyboard focus from the field at each key press.
///
/// ``View/searchable(text:placement:prompt:)`` 將搜尋欄位放在哪裡。SwiftUI 把 placement 視為偏好，SwiftCrossUI 也是：
/// 欄位一律固定在可搜尋內容的上方，placement 決定它的寬度。它不放進視窗的工具列，因為 SwiftCrossUI 每次更新都會重建工具列，
/// 那會讓欄位在每次按鍵時失去鍵盤焦點。
public struct SearchFieldPlacement: Sendable, Hashable {
    /// Whether a drawer below a navigation bar hides when scrolled.
    /// 導覽列下方的抽屜在捲動時是否隱藏。
    public struct NavigationBarDrawerDisplayMode: Sendable, Hashable {
        enum Kind { case automatic, always }
        var kind: Kind
        /// SwiftCrossUI keeps the field visible. / SwiftCrossUI 讓欄位保持可見。
        public static let automatic = Self(kind: .automatic)
        public static let always = Self(kind: .always)
    }

    enum Kind { case automatic, toolbar, sidebar, navigationBarDrawer }
    var kind: Kind

    /// Full width in a narrow space, a trailing field in a wide one.
    /// 空間窄時為整個寬度，寬時為靠尾端的欄位。
    public static let automatic = Self(kind: .automatic)
    /// The same as ``automatic``. / 與 ``automatic`` 相同。
    public static let toolbar = Self(kind: .toolbar)
    /// The full width of the content. / 內容的整個寬度。
    public static let sidebar = Self(kind: .sidebar)
    /// The full width of the content. / 內容的整個寬度。
    public static let navigationBarDrawer = Self(kind: .navigationBarDrawer)

    /// The full width of the content. / 內容的整個寬度。
    public static func navigationBarDrawer(
        displayMode: NavigationBarDrawerDisplayMode
    ) -> Self {
        .navigationBarDrawer
    }

    var fillsWidth: Bool {
        kind == .sidebar || kind == .navigationBarDrawer
    }
}

extension View {
    /// Adds a search field above this view.
    ///
    /// The field writes what the user types to `text`; filtering is up to the
    /// view, which reads the same value:
    ///
    /// ```swift
    /// List(fruits.filter { query.isEmpty || $0.contains(query) }, id: \.self, selection: $selection) {
    ///     Text($0)
    /// }
    /// .searchable(text: $query, prompt: "Search fruit")
    /// ```
    ///
    /// Return, or the keyboard's search key, runs the ``View/onSubmit(perform:)``
    /// action around this view. The field is the platform's own search control
    /// on every backend.
    ///
    /// 在此 view 上方加上一個搜尋欄位。欄位把使用者輸入的文字寫進 `text`;過濾由讀取同一個值的 view 自己負責。
    /// Return 或鍵盤的搜尋鍵會執行此 view 外圍的 ``View/onSubmit(perform:)`` 動作。每個 backend 都使用平台自己的搜尋控制項。
    ///
    /// - Parameters:
    ///   - text: The text in the search field.
    ///   - placement: The preferred placement of the field; see
    ///     ``SearchFieldPlacement``.
    ///   - prompt: The text shown while the field is empty; "Search" by default.
    public func searchable(
        text: Binding<String>,
        placement: SearchFieldPlacement = .automatic,
        prompt: Text? = nil
    ) -> some View {
        VStack(alignment: .trailing, spacing: 0) {
            SearchField(
                text: text,
                prompt: prompt?.string ?? "Search",
                fillsWidth: placement.fillsWidth
            )
            .padding(8)
            .frame(maxWidth: .infinity, alignment: .trailing)
            self
        }
    }

    /// Adds a search field above this view, with a prompt given as a string; see
    /// ``searchable(text:placement:prompt:)``.
    /// 在此 view 上方加上一個搜尋欄位，提示文字以字串給定。
    public func searchable<S: StringProtocol>(
        text: Binding<String>,
        placement: SearchFieldPlacement = .automatic,
        prompt: S
    ) -> some View {
        searchable(text: text, placement: placement, prompt: Text(String(prompt)))
    }
}

/// The platform's search field; see ``View/searchable(text:placement:prompt:)``.
/// 平台的搜尋欄位；見 ``View/searchable(text:placement:prompt:)``。
struct SearchField: NativeTextField, View {
    /// Narrower than this, a field fills the space it is given.
    /// 比這更窄時，欄位填滿它得到的空間。
    static let compactWidth: Double = 480
    static let regularWidth: Double = 320

    var text: Binding<String>
    var prompt: String
    var fillsWidth: Bool

    func asWidget<Backend: BaseAppBackend>(backend: Backend) -> Backend.Widget {
        func create<B: BackendFeatures.SearchFields>(_ backend: B) -> Backend.Widget {
            backend.createSearchField() as! Backend.Widget
        }
        if let backend = backend as? any BackendFeatures.SearchFields {
            return create(backend)
        }
        return backend.createTextField()
    }

    func computeLayout<Backend: BaseAppBackend>(
        _ widget: Backend.Widget,
        proposedSize: ProposedViewSize,
        environment: EnvironmentValues,
        backend: Backend
    ) -> ViewLayoutResult {
        let proposed = proposedSize.width ?? Self.regularWidth
        let width =
            fillsWidth || proposed < Self.compactWidth
            ? proposed : min(proposed, Self.regularWidth)
        return ViewLayoutResult.leafView(
            size: ViewSize(width, Double(backend.naturalSize(of: widget).y))
        )
    }

    func update<Backend: BaseAppBackend>(
        _ widget: Backend.Widget,
        layout: ViewLayoutResult?,
        environment: EnvironmentValues,
        backend: Backend
    ) {
        let onChange: (String) -> Void = { newValue in
            // A control reports a change once per edit; some also report the text
            // they were just given. Writing an equal value would only cost an
            // update. / 控制項每次編輯回報一次變更;有些也會回報剛被設定的文字。寫入相同的值只會多花一次更新。
            guard text.wrappedValue != newValue else { return }
            text.wrappedValue = newValue
        }
        let onSubmit = environment.onSubmit ?? {}
        let content = text.wrappedValue

        func update<B: BackendFeatures.SearchFields>(_ backend: B) {
            let field = widget as! B.Widget
            backend.updateSearchField(
                field,
                prompt: prompt,
                environment: environment,
                onChange: onChange,
                onSubmit: onSubmit
            )
            if backend.getContent(ofSearchField: field) != content {
                backend.setContent(ofSearchField: field, to: content)
            }
        }
        if let backend = backend as? any BackendFeatures.SearchFields {
            update(backend)
        } else {
            backend.updateTextField(
                widget,
                placeholder: prompt,
                environment: environment,
                onChange: onChange,
                onSubmit: onSubmit
            )
            if backend.getContent(ofTextField: widget) != content {
                backend.setContent(ofTextField: widget, to: content)
            }
        }
        if let layout { backend.setSize(of: widget, to: layout.size.vector) }
    }
}
