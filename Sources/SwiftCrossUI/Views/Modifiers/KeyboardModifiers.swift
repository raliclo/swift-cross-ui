extension View {
    /// Sets the on-screen keyboard for the text inputs in this view.
    ///
    /// Overrides the keyboard ``textContentType(_:)`` would choose, which still
    /// decides autofill. It goes to the platform as a `UIKeyboardType` on iOS, an
    /// `inputType` on Android, an `InputScope` with WinUIBackend and a
    /// `GtkInputPurpose` with GtkBackend. macOS has no such keyboard to choose;
    /// there the ASCII types select a Roman input source, as a password field does.
    ///
    /// 設定此 view 內文字輸入的螢幕鍵盤。會覆寫 ``textContentType(_:)`` 所選的鍵盤，後者仍決定自動填寫。交給平台的形式:iOS 為
    /// `UIKeyboardType`,Android 為 `inputType`,WinUIBackend 為 `InputScope`,GtkBackend 為 `GtkInputPurpose`。macOS 沒有這種
    /// 鍵盤可選；在那裡,ASCII 類型會選用羅馬字輸入來源，如同密碼欄位。
    ///
    /// - Parameter type: The keyboard to show.
    public func keyboardType(_ type: KeyboardType) -> some View {
        environment(\.keyboardType, type)
    }

    /// Sets what the key that submits the text fields in this view says.
    ///
    /// The key is the on-screen keyboard's: `UIReturnKeyType` on iOS,
    /// `imeOptions` on Android. Where the platform has no way to name that key,
    /// the label names the field's submit action for assistive technology.
    ///
    /// 設定此 view 內文字欄位「送出」鍵上所寫的字。該鍵屬於螢幕鍵盤:iOS 為 `UIReturnKeyType`,Android 為 `imeOptions`。平台無法為
    /// 該鍵命名時，此標籤用來為輔助科技命名欄位的送出動作。
    ///
    /// - Parameter submitLabel: The label.
    public func submitLabel(_ submitLabel: SubmitLabel) -> some View {
        environment(\.submitLabel, submitLabel)
    }

    /// Extends this view into a part of the safe area it would otherwise avoid.
    ///
    /// ```swift
    /// ChatBackground().ignoresSafeArea(.keyboard)
    /// ```
    ///
    /// The keyboard takes space from the bottom of the window, and by default the
    /// content is laid out in what is left. A view that reaches the bottom edge
    /// and has this modifier is laid out as if the keyboard were not there, and
    /// the keyboard covers it; text inputs inside it are not moved. A view that
    /// does not reach the bottom edge, or `edges` without `bottom`, changes
    /// nothing, as in SwiftUI.
    ///
    /// 讓此 view 延伸到原本會避開的 safe area 部分(如上)。鍵盤佔用視窗下方的空間，預設以剩下的部分排版內容。觸及下緣且帶有此 modifier 的
    /// view 會以「鍵盤不存在」的方式排版，由鍵盤蓋住它；其中的文字輸入不會被移動。沒有觸及下緣的 view,或 `edges` 不含 `bottom` 時,
    /// 與 SwiftUI 相同，不改變任何事。
    ///
    /// - Parameters:
    ///   - regions: The regions to ignore.
    ///   - edges: The edges along which to ignore them.
    public func ignoresSafeArea(
        _ regions: SafeAreaRegions,
        edges: Edge.Set = .all
    ) -> some View {
        IgnoresSafeAreaView(
            self,
            isActive: regions.contains(.keyboard) && edges.contains(.bottom)
        )
    }
}

extension EnvironmentValues {
    /// Set with ``View/keyboardType(_:)``; `nil` leaves it to ``textContentType``.
    /// 以 ``View/keyboardType(_:)`` 設定;`nil` 表示由 ``textContentType`` 決定。
    @Entry public var keyboardType: KeyboardType?

    /// Set with ``View/submitLabel(_:)``; `nil` is the platform's own label.
    /// 以 ``View/submitLabel(_:)`` 設定;`nil` 表示平台自己的標籤。
    @Entry public var submitLabel: SubmitLabel?

    /// Whether the text inputs here stay where they are when the keyboard opens.
    /// 鍵盤開啟時，此處的文字輸入是否留在原位。
    @_spi(Backends) @Entry public var ignoresKeyboardSafeArea: Bool = false

    /// What the keyboard took from the bottom of the space this view is in;
    /// `nil` when that is nothing, or inside a scroll view.
    /// 鍵盤從此 view 所在空間的下方取走的部分；沒有取走時，或在 scroll view 之中，為 `nil`。
    @Entry internal var keyboardRegion: KeyboardRegion?
}

/// The space an open keyboard took from a window's content.
/// 開啟的鍵盤從視窗內容取走的空間。
struct KeyboardRegion {
    /// Its height, in points. 其高度(點)。
    var overlap: Int
    /// Where the remaining content ends, in the coordinates of
    /// ``BackendFeatures/WidgetGeometry``; `nil` when the window cannot say yet.
    /// 剩餘內容的終點，以 ``BackendFeatures/WidgetGeometry`` 的座標表示；視窗尚無法回答時為 `nil`。
    var bottomInWindow: @MainActor () -> Int?
}

/// Lays its child out as if the keyboard were not there.
///
/// The child is offered the space the keyboard took on top of what this view is
/// offered, and this view reports the size it would have without that, so nothing
/// around it moves and the child reaches under the keyboard. Only at the bottom
/// edge: whether the view touches it is known once the view has been placed, so
/// it is taken to be true first and corrected by a second layout.
///
/// 以「鍵盤不存在」的方式排版其子 view。子 view 得到的空間是本 view 的空間加上鍵盤取走的部分，而本 view 回報的是沒有那部分時的大小，
/// 因此周圍的東西都不會移動，子 view 則延伸到鍵盤之下。只在下緣有效:view 是否觸及下緣要等它被放置之後才知道，所以先假定為是，再以第二次排版更正。
struct IgnoresSafeAreaView<Child: View>: TypeSafeView {
    var body: TupleView1<Child>
    var isActive: Bool

    init(_ child: Child, isActive: Bool) {
        body = TupleView1(child)
        self.isActive = isActive
    }

    final class Children: ViewGraphNodeChildren {
        let children: TupleViewChildren1<Child>
        var touchesBottomEdge = true
        var hasScheduledLayout = false

        init(_ children: TupleViewChildren1<Child>) {
            self.children = children
        }

        var widgets: [AnyWidget] { children.widgets }
        var erasedNodes: [ErasedViewGraphNode] { children.erasedNodes }
    }

    private func childEnvironment(_ environment: EnvironmentValues) -> EnvironmentValues {
        guard isActive else { return environment }
        return environment.with(\.ignoresKeyboardSafeArea, true).with(\.keyboardRegion, nil)
    }

    func children<Backend: BaseAppBackend>(
        backend: Backend,
        snapshots: [ViewGraphSnapshotter.NodeSnapshot]?,
        environment: EnvironmentValues
    ) -> Children {
        Children(
            TupleViewChildren1(
                body.view0,
                backend: backend,
                snapshots: snapshots,
                environment: childEnvironment(environment)
            )
        )
    }

    func asWidget<Backend: BaseAppBackend>(
        _ children: Children,
        backend: Backend
    ) -> Backend.Widget {
        let container = backend.createContainer()
        backend.insert(children.children.child0.widget.into(), into: container, at: 0)
        return container
    }

    func computeLayout<Backend: BaseAppBackend>(
        _ widget: Backend.Widget,
        children: Children,
        proposedSize: ProposedViewSize,
        environment: EnvironmentValues,
        backend: Backend
    ) -> ViewLayoutResult {
        let region = isActive ? environment.keyboardRegion : nil
        let overlap = children.touchesBottomEdge ? Double(region?.overlap ?? 0) : 0
        if region == nil {
            children.touchesBottomEdge = true
        }
        let childResult = children.children.child0.computeLayout(
            with: body.view0,
            proposedSize: ProposedViewSize(
                proposedSize.width,
                proposedSize.height.map { $0 + overlap }
            ),
            environment: childEnvironment(environment)
        )
        var size = childResult.size
        if let height = proposedSize.height {
            size.height = min(size.height, max(height, size.height - overlap))
        }
        return ViewLayoutResult(size: size, childResults: [childResult])
    }

    func commit<Backend: BaseAppBackend>(
        _ widget: Backend.Widget,
        children: Children,
        layout: ViewLayoutResult,
        environment: EnvironmentValues,
        backend: Backend
    ) {
        _ = children.children.child0.commit()
        backend.setSize(of: widget, to: layout.size.vector)
        backend.setPosition(ofChildAt: 0, in: widget, to: .zero)

        guard isActive, environment.keyboardRegion != nil, !children.hasScheduledLayout else {
            return
        }
        // Its place is final only when the containers around it have committed.
        // 要等周圍的容器都 commit 之後，它的位置才是最終的。
        children.hasScheduledLayout = true
        let widget = AnyWidget(widget)
        let height = layout.size.vector.y
        backend.runInMainThread { [weak children] in
            guard let children else { return }
            children.hasScheduledLayout = false
            guard let region = environment.keyboardRegion,
                let bottomEdge = region.bottomInWindow(),
                let origin = GeometryReader<EmptyView>.originInWindow(
                    of: widget.into() as Backend.Widget,
                    backend: backend
                )
            else { return }
            let touches = origin.y + height >= bottomEdge - 1
            if touches != children.touchesBottomEdge {
                children.touchesBottomEdge = touches
                environment.requestWindowUpdate()
            }
        }
    }
}

/// The focused text input as the platform sees it, for tests. P146 reads this.
/// 平台所見的取得焦點之文字輸入，供測試使用。P146 讀取它。
@_spi(Backends)
@MainActor
public enum KeyboardInspection {
    static var readers: [@MainActor () -> (KeyboardSafeArea, NativeTextInputState)?] = []

    /// The keyboard and the focused text input of the first window that has one.
    /// 第一個有取得焦點之文字輸入的視窗，其鍵盤與該文字輸入。
    public static var focusedTextInput: (keyboard: KeyboardSafeArea, input: NativeTextInputState)? {
        readers.lazy.compactMap { $0() }.first
    }
}
