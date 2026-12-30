extension View {
    /// Adds traits to this view's accessibility element: a header, a button, selected, and so on.
    /// 為這個 view 的無障礙元素加上特徵：標題、按鈕、已選取等。
    public func accessibilityAddTraits(_ traits: AccessibilityTraits) -> some View {
        accessibilityElement { $0.addedTraits = traits }
    }

    /// Removes traits, also those the view has by itself, such as a button's.
    /// 移除特徵，包括 view 本來就有的，例如按鈕的特徵。
    public func accessibilityRemoveTraits(_ traits: AccessibilityTraits) -> some View {
        accessibilityElement { $0.removedTraits = traits }
    }

    /// Sets the level of this view as a heading. The view is one with ``accessibilityAddTraits(_:)`` and `.isHeader`.
    /// 設定這個 view 作為標題時的層級。以 ``accessibilityAddTraits(_:)`` 加上 `.isHeader` 才會成為標題。
    public func accessibilityHeading(_ level: AccessibilityHeadingLevel) -> some View {
        accessibilityElement { $0.headingLevel = level }
    }

    /// Makes this view one accessibility element, and says what becomes of the elements inside it.
    /// 使這個 view 成為一個無障礙元素，並指定其中的元素如何處理。
    public func accessibilityElement(children: AccessibilityChildBehavior = .ignore) -> some View {
        accessibilityElement { $0.childBehavior = children }
    }

    /// Adds an action an assistive technology can run; `.default` is what activating the view does.
    /// 加入輔助技術可以執行的動作;`.default` 是啟動這個 view 時的動作。
    public func accessibilityAction(
        _ actionKind: AccessibilityActionKind = .default,
        _ handler: @escaping @MainActor @Sendable () -> Void
    ) -> some View {
        accessibilityElement { $0.actions = [.init(kind: actionKind, perform: handler)] }
    }

    /// Adds an action with a name. 加入具名動作。
    public func accessibilityAction(
        named name: Text,
        _ handler: @escaping @MainActor @Sendable () -> Void
    ) -> some View {
        accessibilityAction(AccessibilityActionKind(named: name), handler)
    }

    /// Adds an action with a name. 加入具名動作。
    public func accessibilityAction(
        named name: String,
        _ handler: @escaping @MainActor @Sendable () -> Void
    ) -> some View {
        accessibilityAction(named: Text(name), handler)
    }

    /// Adds a named action for every button. 為每個按鈕加入一個具名動作。
    public func accessibilityActions(@AlertActionsBuilder _ content: () -> [AlertAction]) -> some View {
        let actions = content().map { action in
            AccessibilityElementProperties.Action(
                kind: AccessibilityActionKind(named: Text(action.label)),
                perform: { action.action() }
            )
        }
        return accessibilityElement { $0.actions = actions }
    }

    /// Lets an assistive technology move this view's value up and down, as it does a slider's. The view says its value with
    /// ``accessibilityValue(_:)``.
    /// 讓輔助技術能如同滑桿般增減這個 view 的值。其值由 ``accessibilityValue(_:)`` 說明。
    public func accessibilityAdjustableAction(
        _ handler: @escaping @MainActor @Sendable (AccessibilityAdjustmentDirection) -> Void
    ) -> some View {
        accessibilityElement { $0.adjust = handler }
    }

    /// Adds a rotor: a list of places inside this view that a screen reader goes through. VoiceOver has it in its rotor. The
    /// other platforms have no rotor an app can add to, so there it is two actions of this view, "<label>: next" and
    /// "<label>: previous", which move the screen reader to the place.
    /// 加入 rotor:螢幕閱讀器可逐一前往的、這個 view 內的位置清單。VoiceOver 會列在它的轉子中。其他平台沒有 app 可以加入的 rotor,因此在那裡是這個 view 的兩個動作,
    /// 「<label>: next」與「<label>: previous」,把螢幕閱讀器移到該處。
    public func accessibilityRotor(
        _ label: String,
        @AccessibilityRotorEntryBuilder entries: () -> [AccessibilityRotorEntry]
    ) -> some View {
        AccessibilityElementModifier(body: TupleView1(self), rotor: (label, nil, entries()))
    }

    /// Adds what one of the system's own rotors goes through. 加入系統既有 rotor 所經過的位置。
    public func accessibilityRotor(
        _ systemRotor: AccessibilitySystemRotor,
        @AccessibilityRotorEntryBuilder entries: () -> [AccessibilityRotorEntry]
    ) -> some View {
        AccessibilityElementModifier(body: TupleView1(self), rotor: ("", systemRotor, entries()))
    }

    /// A rotor over a collection; each entry goes to the view with the same `id`. 以集合建立 rotor;每一站前往具有相同 `id` 的 view。
    public func accessibilityRotor<EntryModel: Identifiable>(
        _ rotorLabel: String,
        entries: [EntryModel],
        entryLabel: KeyPath<EntryModel, String>
    ) -> some View {
        accessibilityRotor(rotorLabel, entries: entries, entryID: \.id, entryLabel: entryLabel)
    }

    /// A rotor over a collection, with the `id` at `entryID`. 以集合建立 rotor,`id` 取自 `entryID`。
    public func accessibilityRotor<EntryModel, ID: Hashable>(
        _ rotorLabel: String,
        entries: [EntryModel],
        entryID: KeyPath<EntryModel, ID>,
        entryLabel: KeyPath<EntryModel, String>
    ) -> some View {
        accessibilityRotor(rotorLabel) {
            for entry in entries {
                AccessibilityRotorEntry(entry[keyPath: entryLabel], id: entry[keyPath: entryID])
            }
        }
    }

    private func accessibilityElement(
        _ change: (inout AccessibilityElementProperties) -> Void
    ) -> some View {
        var properties = AccessibilityElementProperties()
        change(&properties)
        return AccessibilityElementModifier(body: TupleView1(self), properties: properties)
    }
}

/// What is known so far about the element of one widget, on its way from the innermost modifier to the outermost.
/// 目前為止對某個 widget 的元素所知的一切，由最內層 modifier 傳往最外層。
struct AccessibilityElementDescription: Sendable {
    /// The widget it is about. A modifier in between that wraps the view starts another element.
    /// 所描述的 widget。中間若有把 view 包起來的 modifier,就是另一個元素的開始。
    var widget: ObjectIdentifier
    var properties: AccessibilityElementProperties
}

/// Adds its properties to those of the modifiers inside it; the outermost one of a chain hands them all to the backend at
/// once, so the element never goes through a half-described state.
/// 把自己的屬性加到內層 modifier 的屬性上；一串中最外層的那個一次交給 backend,因此元素不會經過只描述了一半的狀態。
struct AccessibilityElementModifier<Content: View>: TypeSafeView {
    typealias Children = AccessibilityElementChildren<Content>

    var body: TupleView1<Content>
    var properties = AccessibilityElementProperties()
    var rotor: (label: String, system: AccessibilitySystemRotor?, entries: [AccessibilityRotorEntry])?

    func children<Backend: BaseAppBackend>(
        backend: Backend,
        snapshots: [ViewGraphSnapshotter.NodeSnapshot]?,
        environment: EnvironmentValues
    ) -> Children {
        Children(
            content: body.children(
                backend: backend, snapshots: snapshots, environment: environment
            )
        )
    }

    func asWidget<Backend: BaseAppBackend>(_ children: Children, backend: Backend) -> Backend.Widget {
        let child: Backend.Widget = children.content.child0.widget.into()
        guard let accessible = backend as? any BackendFeatures.AccessibilityElements else { return child }
        func wrap<B: BackendFeatures.AccessibilityElements>(_ backend: B) -> Backend.Widget {
            backend.createAccessibilityElement(wrapping: child as! B.Widget) as! Backend.Widget
        }
        return wrap(accessible)
    }

    func computeLayout<Backend: BaseAppBackend>(
        _ widget: Backend.Widget,
        children: Children,
        proposedSize: ProposedViewSize,
        environment: EnvironmentValues,
        backend: Backend
    ) -> ViewLayoutResult {
        let identity = ObjectIdentifier(widget as AnyObject)
        var childEnvironment = environment.with(\.accessibilityElementWidget, identity)
        if rotor != nil, environment.scrollAnchors == nil {
            childEnvironment = childEnvironment.with(\.scrollAnchors, children.anchors)
        }
        var result = children.content.child0.computeLayout(
            with: body.view0,
            proposedSize: proposedSize,
            environment: childEnvironment
        )
        var known = AccessibilityElementProperties()
        if let inner = result.preferences.accessibilityElement, inner.widget == identity {
            known = inner.properties
        }
        var own = properties
        if let rotor {
            let anchors = environment.scrollAnchors ?? children.anchors
            own.rotors = [
                .init(
                    label: rotor.label,
                    system: rotor.system,
                    entries: rotor.entries.map { entry in
                        .init(label: entry.label) {
                            entry.prepare()
                            anchors.scroll(to: entry.id, anchor: nil)
                            return anchors.anchors[entry.id]
                        }
                    }
                )
            ]
        }
        result.preferences.accessibilityElement = AccessibilityElementDescription(
            widget: identity, properties: known.adding(own)
        )
        return result
    }

    func commit<Backend: BaseAppBackend>(
        _ widget: Backend.Widget,
        children: Children,
        layout: ViewLayoutResult,
        environment: EnvironmentValues,
        backend: Backend
    ) {
        _ = children.content.child0.commit()

        guard let accessible = backend as? any BackendFeatures.AccessibilityElements else {
            logger.warnOnce("\(type(of: backend)) does not support accessibility elements")
            return
        }
        backend.setSize(of: widget, to: layout.size.vector)

        // A modifier further out on the same element will say it all. 同一元素更外層的 modifier 會一次說完。
        let identity = ObjectIdentifier(widget as AnyObject)
        guard environment.accessibilityElementWidget != identity,
            let element = layout.preferences.accessibilityElement, element.widget == identity
        else { return }
        func update<B: BackendFeatures.AccessibilityElements>(_ backend: B) {
            backend.updateAccessibilityElement(widget as! B.Widget, to: element.properties)
        }
        update(accessible)
    }
}

final class AccessibilityElementChildren<Content: View>: ViewGraphNodeChildren {
    let content: TupleView1<Content>.Children
    /// Where the views with an `id` are, for a rotor outside any ``ScrollViewReader``. 給位於 ``ScrollViewReader`` 之外的 rotor 使用：各個有 `id` 的 view 所在。
    let anchors = ScrollAnchorRegistry()

    init(content: TupleView1<Content>.Children) {
        self.content = content
    }

    var widgets: [AnyWidget] { content.widgets }
    var erasedNodes: [ErasedViewGraphNode] { content.erasedNodes }
}

extension EnvironmentValues {
    /// The widget of the accessibility element being described further out, if any. 外層正在描述的無障礙元素的 widget(若有)。
    @Entry var accessibilityElementWidget: ObjectIdentifier?
}
