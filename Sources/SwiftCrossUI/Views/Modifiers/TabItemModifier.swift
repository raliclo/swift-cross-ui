extension View {
    /// Sets the label of this view's tab in the ``TabView`` it is written in.
    ///
    /// ```swift
    /// TabView(selection: $page) {
    ///     InboxPage()
    ///         .tabItem { Label("Inbox", systemImage: "envelope") }
    ///         .badge(3)
    ///         .tag(Page.inbox)
    /// }
    /// ```
    ///
    /// The label is a ``Label``, a ``Text``, an ``Image`` or a `Text` and an
    /// `Image` together; as in SwiftUI, anything else in it is ignored. The icon
    /// is a symbol, ``Image/init(systemName:)``. The view has to be written
    /// directly in the ``TabView``, with only ``tag(_:)``, `badge(_:)` and
    /// environment modifiers after `tabItem`.
    ///
    /// 設定此 view 在其所屬 ``TabView`` 中的分頁標籤(如上)。標籤可以是 ``Label``、``Text``、``Image``,或 `Text` 與 `Image` 並用；
    /// 與 SwiftUI 相同，其他內容會被忽略。圖示為符號，即 ``Image/init(systemName:)``。此 view 必須直接寫在 ``TabView`` 中,
    /// 且 `tabItem` 之後只能接 ``tag(_:)``、`badge(_:)` 與環境 modifier。
    ///
    /// - Parameter label: The tab's label.
    public func tabItem<V: View>(@ViewBuilder _ label: () -> V) -> some View {
        TabItemView(body: TupleView1(self), label: label())
    }
}

/// A view with its tab's label. 一個帶有分頁標籤的 view。
struct TabItemView<Content: View, TabLabel: View>: View {
    // Stored, and in a `TupleView1`, for the reasons given in `_TaggedView`.
    // 用 stored 且放在 `TupleView1` 裡，理由見 `_TaggedView`。
    var body: TupleView1<Content>
    var label: TabLabel
}

/// What the modifiers on a view say about its tab. view 上的 modifier 對其分頁所作的說明。
@MainActor
struct TabItemAttributes {
    var title: String?
    var symbol: SystemSymbol?
    var value: AnyHashable?
    var badge: Text?

    init() {}

    init<V: View>(of view: V) {
        if let provider = view as? any TabItemAttributesProvider {
            self = provider.tabItemAttributes
        }
    }

    /// Reads a title and an icon out of a tab label. 從分頁標籤讀出標題與圖示。
    mutating func readLabel(_ label: any View) {
        if let text = label as? Text {
            title = title ?? text.string
        } else if let image = label as? Image {
            symbol = symbol ?? image.symbol
        } else if let parts = label as? any TabLabelParts {
            for part in parts.tabLabelParts {
                readLabel(part)
            }
        }
    }
}

/// A view that knows something about its tab. 知道其分頁某些資訊的 view。
@MainActor
protocol TabItemAttributesProvider {
    var tabItemAttributes: TabItemAttributes { get }
}

/// A view whose parts can make up a tab's label. 其各部分可組成分頁標籤的 view。
@MainActor
protocol TabLabelParts {
    var tabLabelParts: [any View] { get }
}

extension TabItemView: TabItemAttributesProvider {
    var tabItemAttributes: TabItemAttributes {
        var attributes = TabItemAttributes(of: body.view0)
        attributes.title = nil
        attributes.symbol = nil
        attributes.readLabel(label)
        return attributes
    }
}

extension _TaggedView: TabItemAttributesProvider {
    var tabItemAttributes: TabItemAttributes {
        var attributes = TabItemAttributes(of: content)
        attributes.value = (tag as? any Hashable).map { AnyHashable($0) }
        return attributes
    }
}

extension BadgeModifierView: TabItemAttributesProvider {
    var tabItemAttributes: TabItemAttributes {
        var attributes = TabItemAttributes(of: content)
        attributes.badge = label
        return attributes
    }
}

extension EnvironmentModifier: TabItemAttributesProvider {
    var tabItemAttributes: TabItemAttributes {
        TabItemAttributes(of: body.view0)
    }
}

extension Label: TabLabelParts {
    var tabLabelParts: [any View] { [title, icon] }
}

extension TupleView1: TabLabelParts {
    var tabLabelParts: [any View] { [view0] }
}

extension TupleView2: TabLabelParts {
    var tabLabelParts: [any View] { [view0, view1] }
}

extension Image {
    /// The image's symbol, if it is one. 此影像的符號(若它是符號)。
    var symbol: SystemSymbol? {
        guard case .symbol(let symbol) = source else { return nil }
        return symbol
    }
}
