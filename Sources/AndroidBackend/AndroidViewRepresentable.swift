import AndroidKit
@_spi(Backends) import SwiftCrossUI
import SwiftJava

@MainActor
public struct AndroidViewRepresentableContext<Representable: AndroidViewRepresentable> {
    public let coordinator: Representable.Coordinator
    public internal(set) var environment: EnvironmentValues
}

public protocol AndroidViewRepresentable: SwiftCrossUI.View where Content == Never {
    associatedtype ViewType: AndroidKit.View
    associatedtype Coordinator = Void

    /// Make the coordinator for this view.
    ///
    /// The coordinator is used when the view needs to communicate changes to the rest of
    /// the view hierarchy (i.e. through bindings).
    @MainActor
    func makeCoordinator() -> Coordinator

    /// Create the initial `android.view.View` instance.
    @MainActor
    func makeAndroidView(context: Self.Context) -> ViewType

    /// Update the view with new values.
    /// - Parameters:
    ///   - view: The view to update.
    ///   - context: The context, including the coordinator and potentially new environment
    ///     values.
    /// - Note: This may be called even when `context` has not changed.
    @MainActor
    func updateAndroidView(
        _ view: ViewType,
        context: Self.Context
    )

    /// Compute the view's preferred size.
    ///
    /// The default implementation uses `view.measure(_:_:)` to determine the view's preferred size.
    /// - Parameters:
    ///   - proposal: The proposed size for the view.
    ///   - view: The view being queried for its preferred size.
    ///   - context: The context, including the coordinator and environment values.
    /// - Returns: The view's preferred size.
    @MainActor
    func sizeThatFits(
        _ proposal: ProposedViewSize,
        view: ViewType,
        context: Self.Context
    ) -> ViewSize

    /// Called when the view leaves the view graph, to undo what
    /// `makeAndroidView` set up (observers, timers, listeners). The default does
    /// nothing.
    ///
    /// Run when the view graph node holding the view is released, the same
    /// moment UIKitBackend calls `dismantleUIView` -- not from an Android View
    /// lifecycle callback, which has no single "this view is done" event (a
    /// detach also happens on every scroll-out).
    ///
    /// view 離開 view graph 時呼叫，用來撤銷 `makeAndroidView` 所設定的東西(觀察者、計時器、監聽器)。
    /// 預設什麼都不做。在持有該 view 的 view graph 節點被釋放時執行，與 UIKitBackend 呼叫
    /// `dismantleUIView` 的時機相同——而不是來自 Android View 的生命週期回呼，那裡沒有單一的「這個 view
    /// 結束了」事件(每次捲出畫面也會 detach)。
    @MainActor
    static func dismantleAndroidView(_ view: ViewType, coordinator: Coordinator)
}

extension AndroidViewRepresentable {
    public typealias Context = AndroidViewRepresentableContext<Self>

    @MainActor
    public func sizeThatFits(
        _ proposal: ProposedViewSize,
        view: ViewType,
        context: Self.Context
    ) -> ViewSize {
        let density = context.environment.windowScaleFactor

        // 0x80000000 = View.MeasureSpec.AT_MOST
        // 0x3FFFFFFF = View.MeasureSpec.makeMeasureSpec(Int32.max, View.MeasureSpec.UNSPECIFIED)
        let widthMeasureSpec =
            if
                let proposedWidth = proposal.width,
                proposedWidth > 0
            {
                Int32(bitPattern: 0x80000000 | UInt32(min(proposedWidth * density, 0x3FFFFFFF)))
            } else {
                0x3FFFFFFF as Int32
            }

        let heightMeasureSpec =
            if
                let proposedHeight = proposal.height,
                proposedHeight > 0
            {
                Int32(bitPattern: 0x80000000 | UInt32(min(proposedHeight * density, 0x3FFFFFFF)))
            } else {
                0x3FFFFFFF as Int32
            }

        view.measure(widthMeasureSpec, heightMeasureSpec)

        let width = Double(view.getMeasuredWidth()) / density
        let height = Double(view.getMeasuredHeight()) / density

        return ViewSize(width, height)
    }
}

extension AndroidViewRepresentable {
    @MainActor
    public static func dismantleAndroidView(_: ViewType, coordinator _: Coordinator) {}
}

/// The representable's node children: none, plus the dismantle call, made
/// when the node -- and so this object -- is released.
/// representable 節點的 children:沒有子節點，只帶著 dismantle 呼叫；在節點(因而此物件)被釋放時執行。
final class AndroidRepresentableChildren: ViewGraphNodeChildren {
    var widgets: [AnyWidget] { [] }
    var erasedNodes: [ErasedViewGraphNode] { [] }
    var dismantle: (@MainActor () -> Void)?

    deinit {
        if let dismantle {
            Task { @MainActor in dismantle() }
        }
    }
}

extension AndroidViewRepresentable where Coordinator == Void {
    public func makeCoordinator() {}
}

/// `AndroidViewRepresentable`'s container: a `SwiftViewGroup` with no hooks set, whose hooks
/// object keeps the representable's context. It was `RepresentingView.kt` until 2026-12-17, a
/// FrameLayout holding the context in a field and its one child filling it. The child is read back
/// as child 0 rather than kept here: a reference from this object would be a JNI global reference
/// to a view whose parent holds this object, which Java's collector cannot see through
/// (`SwiftViewGroupHooks`).
///
/// `AndroidViewRepresentable` 的容器：一個不設任何 hook 的 `SwiftViewGroup`,由其 hooks 物件保存 representable 的
/// context。2026-12-17 之前它是 `RepresentingView.kt`:一個以欄位保存 context、唯一子 view 填滿自己的 FrameLayout。
/// 子 view 以第 0 個子 view 讀回，而不存在這裡：從這個物件指向它的參照，會是一個指向「其父 view 持有這個物件」之 view 的
/// JNI 全域參照，Java 回收器看不穿(見 `SwiftViewGroupHooks`)。
final class RepresentingHooks: SwiftViewGroupHooks {
    let hooks: SwiftHooks = []
    var context: Any?
}

extension SwiftViewGroup {
    /// The representable's view, or nil before the first update. representable 的 view;第一次更新前為 nil。
    func representedChild() -> AndroidKit.View? {
        getChildCount() > 0 ? getChildAt(0) : nil
    }

    /// Replaces the child with `child`, filling this view, as `RepresentingView.child`'s setter did.
    /// 以 `child` 取代子 view 並填滿本 view,與 `RepresentingView.child` 的 setter 相同。
    func setRepresentedChild(_ child: AndroidKit.View) {
        removeAllViews()
        addView(child, fillLayoutParams())
    }

    @MainActor
    func updateAndGetSize<T: AndroidViewRepresentable>(
        environment: EnvironmentValues,
        proposedSize: ProposedViewSize,
        representable: T
    ) -> ViewSize {
        let hooks = hooksObject(as: RepresentingHooks.self)!
        var context: T.Context
        if let untypedContext = hooks.context {
            context = untypedContext as! T.Context
            context.environment = environment
        } else {
            context = AndroidViewRepresentableContext(
                coordinator: representable.makeCoordinator(),
                environment: environment
            )
        }

        hooks.context = context

        let child: T.ViewType
        if let untypedChild = representedChild() {
            child = untypedChild.as(T.ViewType.self)!
        } else {
            child = representable.makeAndroidView(context: context)
            setRepresentedChild(child)
        }

        representable.updateAndroidView(child, context: context)

        return representable.sizeThatFits(proposedSize, view: child, context: context)
    }
}

extension SwiftCrossUI.View where Self: AndroidViewRepresentable {
    public var body: Never {
        preconditionFailure("This should never be called")
    }

    public func children<Backend: BaseAppBackend>(
        backend _: Backend,
        snapshots _: [ViewGraphSnapshotter.NodeSnapshot]?,
        environment _: EnvironmentValues
    ) -> any ViewGraphNodeChildren {
        AndroidRepresentableChildren()
    }

    public func layoutableChildren<Backend: BaseAppBackend>(
        backend _: Backend,
        children _: any ViewGraphNodeChildren
    ) -> [LayoutSystem.LayoutableChild] {
        []
    }

    public func asWidget<Backend: BaseAppBackend>(
        _: any ViewGraphNodeChildren,
        backend _: Backend
    ) -> Backend.Widget {
        if let widget = SwiftViewGroup(
            AndroidBackend.activity,
            hooks: RepresentingHooks(),
            environment: AndroidBackend.env
        ) as? Backend.Widget {
            return widget
        } else {
            fatalError("AndroidViewRepresentable requested by \(Backend.self)")
        }
    }

    public func computeLayout<Backend: BaseAppBackend>(
        _ widget: Backend.Widget,
        children: any ViewGraphNodeChildren,
        proposedSize: ProposedViewSize,
        environment: EnvironmentValues,
        backend: Backend
    ) -> ViewLayoutResult {
        // The native view may keep state per proposal. / 原生 view 可能保留各提議尺寸的狀態。
        LayoutReuse.markUnsafe()
        let widget = (widget as! AndroidBackend.Widget).as(SwiftViewGroup.self)!
        let size = widget.updateAndGetSize(
            environment: environment,
            proposedSize: proposedSize,
            representable: self
        )
        if let children = children as? AndroidRepresentableChildren, children.dismantle == nil {
            children.dismantle = {
                guard let child = widget.representedChild()?.as(ViewType.self),
                    let context = widget.hooksObject(as: RepresentingHooks.self)?.context as? Context
                else {
                    return
                }
                Self.dismantleAndroidView(child, coordinator: context.coordinator)
            }
        }
        return ViewLayoutResult.leafView(size: size)
    }

    public func commit<Backend: BaseAppBackend>(
        _ widget: Backend.Widget,
        children: any ViewGraphNodeChildren,
        layout: ViewLayoutResult,
        environment: EnvironmentValues,
        backend: Backend
    ) {
        backend.setSize(of: widget, to: layout.size.vector)
    }
}
