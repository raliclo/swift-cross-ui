/// A text field of the platform's. Its height is that of its font, which the widget has only once it is updated.
///
/// `computeLayout` measures the widget as the last commit left it. When the font changed since, with the user's text
/// size for one, that was the height of the old font, and the field kept it until something else was laid out (P160,
/// 2026-12-29). The first layout still measures the widget as it was created.
///
/// 平台的文字欄位。其高度取決於字型，而 widget 要更新之後才有新的字型。`computeLayout` 量測的是上次 commit 留下的 widget:若字型在那之後改變(例如使用者的文字大小)，量到的就是舊字型的高度，欄位會維持該高度，直到下一次排版(P160,2026-12-29)。
/// 第一次排版仍量測剛建立時的 widget。
@MainActor
protocol NativeTextField: ElementaryView {
    /// Gives the widget its font, text and handlers, and its size unless `layout` is `nil`.
    /// 給 widget 字型、文字與 handler;`layout` 不為 `nil` 時也設定尺寸。
    func update<Backend: BaseAppBackend>(
        _ widget: Backend.Widget,
        layout: ViewLayoutResult?,
        environment: EnvironmentValues,
        backend: Backend
    )
}

/// The font a ``NativeTextField`` was last updated with. / ``NativeTextField`` 上次更新時的字型。
final class NativeTextFieldFont: ViewGraphNodeChildren {
    var updated: Font.Resolved?
    var widgets: [AnyWidget] { [] }
    var erasedNodes: [ErasedViewGraphNode] { [] }
}

extension NativeTextField {
    public func children<Backend: BaseAppBackend>(
        backend: Backend,
        snapshots: [ViewGraphSnapshotter.NodeSnapshot]?,
        environment: EnvironmentValues
    ) -> any ViewGraphNodeChildren {
        NativeTextFieldFont()
    }

    public func computeLayout<Backend: BaseAppBackend>(
        _ widget: Backend.Widget,
        children: any ViewGraphNodeChildren,
        proposedSize: ProposedViewSize,
        environment: EnvironmentValues,
        backend: Backend
    ) -> ViewLayoutResult {
        let font = children as! NativeTextFieldFont
        if let updated = font.updated, updated != environment.resolvedFont {
            update(widget, layout: nil, environment: environment, backend: backend)
            font.updated = environment.resolvedFont
        }
        return computeLayout(widget, proposedSize: proposedSize, environment: environment, backend: backend)
    }

    public func commit<Backend: BaseAppBackend>(
        _ widget: Backend.Widget,
        children: any ViewGraphNodeChildren,
        layout: ViewLayoutResult,
        environment: EnvironmentValues,
        backend: Backend
    ) {
        (children as! NativeTextFieldFont).updated = environment.resolvedFont
        commit(widget, layout: layout, environment: environment, backend: backend)
    }

    func commit<Backend: BaseAppBackend>(
        _ widget: Backend.Widget,
        layout: ViewLayoutResult,
        environment: EnvironmentValues,
        backend: Backend
    ) {
        update(widget, layout: layout, environment: environment, backend: backend)
    }
}
