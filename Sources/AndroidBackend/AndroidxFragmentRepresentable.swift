import AndroidKit
@_spi(Backends) import SwiftCrossUI
import SwiftJava

@MainActor
public struct AndroidxFragmentRepresentableContext<Representable: AndroidxFragmentRepresentable> {
    public let coordinator: Representable.Coordinator
    public internal(set) var environment: EnvironmentValues
}

public protocol AndroidxFragmentRepresentable: SwiftCrossUI.View where Content == Never {
    associatedtype FragmentType: AndroidxFragment
    associatedtype Coordinator = Void

    /// Make the coordinator for this fragment.
    ///
    /// The coordinator is used when the fragment needs to communicate changes to the rest of
    /// the view hierarchy (i.e. through bindings).
    @MainActor
    func makeCoordinator() -> Coordinator

    /// Create the initial `androidx.fragment.app.Fragment` instance.
    @MainActor
    func makeFragment(context: Self.Context) -> FragmentType

    /// Update the fragment with new values.
    /// - Parameters:
    ///   - fragment: The fragment to update.
    ///   - context: The context, including the coordinator and potentially new environment
    ///     values.
    /// - Note: This may be called even when `context` has not changed.
    @MainActor
    func updateFragment(
        _ fragment: FragmentType,
        context: Self.Context
    )

    /// Compute the fragment's preferred size.
    ///
    /// The default implementation uses `fragment.getView().measure(_:_:)` to determine the
    /// fragment's preferred size.
    /// - Parameters:
    ///   - proposal: The proposed size for the fragment.
    ///   - fragment: The fragment being queried for its preferred size.
    ///   - context: The context, including the coordinator and environment values.
    /// - Returns: The fragment's preferred size.
    @MainActor
    func sizeThatFits(
        _ proposal: ProposedViewSize,
        fragment: FragmentType,
        context: Self.Context
    ) -> ViewSize

    /// Called to clean up the fragment when it's removed.
    ///
    /// The default implementation does nothing.
    /// - Parameters:
    ///   - fragment: The fragment being dismantled.
    ///   - coordinator: The coordinator.
    static func dismantleFragment(
        _ fragment: FragmentType,
        coordinator: Coordinator
    )
}

// swiftlint:disable force_try
extension AndroidxFragmentRepresentable {
    public typealias Context = AndroidxFragmentRepresentableContext<Self>

    @MainActor
    public func sizeThatFits(
        _ proposal: ProposedViewSize,
        fragment: FragmentType,
        context: Self.Context
    ) -> ViewSize {
        guard let view = fragment.getView() else {
            // onCreateView has not been called yet. onStart will trigger a relayout, but for now,
            // return a placeholder value.
            return .zero
        }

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

        // For some reason, the measured size often prefers to return the current size over the
        // ideal size when given AT_MOST. Set the size to WRAP_CONTENT to suppress this effect.
        let layoutParamsClass = try! JavaClass<AndroidKit.ViewGroup.LayoutParams>()
        let layoutParams = view.getLayoutParams()!
        layoutParams.width = layoutParamsClass.WRAP_CONTENT
        layoutParams.height = layoutParamsClass.WRAP_CONTENT
        view.setLayoutParams(layoutParams)

        view.measure(widthMeasureSpec, heightMeasureSpec)

        let width = Double(view.getMeasuredWidth()) / density
        let height = Double(view.getMeasuredHeight()) / density

        return ViewSize(width, height)
    }

    public static func dismantleFragment(
        _ fragment: FragmentType,
        coordinator: Coordinator
    ) {
        // no-op
    }
}

extension AndroidxFragmentRepresentable where Coordinator == Void {
    public func makeCoordinator() {}
}

@JavaClass("androidx.fragment.app.FragmentTransaction")
class AndroidxFragmentTransaction: JavaObject {
    @JavaMethod
    func setReorderingAllowed(_ reorderingAllowed: Bool) -> AndroidxFragmentTransaction?

    @JavaMethod
    func replace(_ containerViewId: Int32, _ fragment: AndroidxFragment?) -> AndroidxFragmentTransaction?

    @JavaMethod
    func commitNow()
}

extension AndroidxFragmentManager {
    @JavaMethod
    func beginTransaction() -> AndroidxFragmentTransaction?
}

/// Made with FrameLayout's inherited `init(_:environment:)`, which constructs this class.
/// 以繼承自 FrameLayout 的 `init(_:environment:)` 建立，它建構的是這個類別。
@JavaClass(
    "androidx.fragment.app.FragmentContainerView",
    extends: AndroidKit.FrameLayout.self
)
class AndroidxFragmentContainerView: AndroidKit.FrameLayout {}

@JavaInterface("androidx.lifecycle.LifecycleObserver")
struct AndroidxLifecycleObserver {}

@JavaClass("androidx.lifecycle.Lifecycle")
class AndroidxLifecycle: JavaObject {
    @JavaMethod
    func addObserver(_ observer: AndroidxLifecycleObserver?)
}

extension AndroidxFragment {
    @JavaMethod
    func getLifecycle() -> AndroidxLifecycle?
}

/// `AndroidxFragmentRepresentable`'s container: a `SwiftViewGroup` with no hooks set, holding a
/// `FragmentContainerView` that fills it. It was `FragmentRepresentingView.kt` until 2026-12-17;
/// the steps are the same, moved into Swift. FragmentContainerView is final, which is why the
/// container wraps one rather than being one.
///
/// The hooks object keeps the representable's context. The fragment is kept as the
/// FragmentContainerView's tag, on the Java side, rather than here: the fragment's view is a
/// descendant of this container, so a reference from this object would be a JNI global reference
/// to something whose ancestor holds the object (`SwiftViewGroupHooks`).
///
/// `AndroidxFragmentRepresentable` 的容器：一個不設任何 hook、裝著一個填滿自己的 `FragmentContainerView` 的
/// `SwiftViewGroup`。2026-12-17 之前它是 `FragmentRepresentingView.kt`;步驟相同、移到 Swift。FragmentContainerView 是
/// final,所以容器是包住它而不是繼承它。hooks 物件保存 representable 的 context。fragment 存成 FragmentContainerView 的
/// tag(在 Java 側),而不存在這裡:fragment 的 view 是本容器的後代，從這個物件指向它的參照，會是一個指向「其祖先持有這個
/// 物件」之物的 JNI 全域參照(見 `SwiftViewGroupHooks`)。
final class FragmentRepresentingHooks: SwiftViewGroupHooks {
    let hooks: SwiftHooks = []
    var context: Any?

    /// A container holding its FragmentContainerView, as `FragmentRepresentingView`'s initialiser
    /// made it. 裝著其 FragmentContainerView 的容器，與 `FragmentRepresentingView` 的初始化方式相同。
    static func makeContainer(_ activity: FragmentActivity, environment: JNIEnvironment?) -> SwiftViewGroup {
        let container = SwiftViewGroup(activity, hooks: FragmentRepresentingHooks(), environment: environment)
        let containerView = AndroidxFragmentContainerView(activity, environment: environment)
        // An id of its own: the transaction targets the container view by id. 自己的 id:transaction 以 id 指定容器 view。
        containerView.setId(try! JavaClass<AndroidKit.View>(environment: environment).generateViewId())
        containerView.setLayoutParams(container.fillLayoutParams())
        container.addView(containerView)
        return container
    }
}

extension SwiftViewGroup {
    /// The FragmentContainerView inside a `FragmentRepresentingHooks` container.
    /// `FragmentRepresentingHooks` 容器裡的 FragmentContainerView。
    fileprivate func fragmentContainerView() -> AndroidKit.View {
        getChildAt(0)!
    }

    /// The fragment `setFragment` installed, or nil. `setFragment` 裝上的 fragment,或 nil。
    fileprivate func representedFragment() -> AndroidxFragment? {
        fragmentContainerView().getTag()?.as(AndroidxFragment.self)
    }

    /// `FragmentRepresentingView.set`: the fragment replaces whatever the container view held, now,
    /// and its ON_START / ON_DESTROY run the two actions.
    /// 即 `FragmentRepresentingView.set`:fragment 立即取代容器 view 原本裝的東西，它的 ON_START / ON_DESTROY 執行兩個 action。
    fileprivate func setFragment(
        _ fragment: AndroidxFragment,
        manager: AndroidxFragmentManager,
        onStart: @escaping () -> Void,
        onDestroy: @escaping () -> Void
    ) {
        let containerView = fragmentContainerView()
        containerView.setTag(fragment.as(JavaObject.self))

        let transaction = manager.beginTransaction()!
        _ = transaction.setReorderingAllowed(true)
        _ = transaction.replace(containerView.getId(), fragment)
        transaction.commitNow()

        let observer = SwiftCallback { event, args in
            if event == .lifecycleEvent, args.count > 1 {
                switch args[1]?.toString() ?? "" {
                    case "ON_START": onStart()
                    case "ON_DESTROY": onDestroy()
                    default: break
                }
            }
            return nil
        }
        fragment.getLifecycle()?.addObserver(observer.as(AndroidxLifecycleObserver.self))
    }

    @MainActor
    func updateAndGetFragmentSize<T: AndroidxFragmentRepresentable>(
        environment: EnvironmentValues,
        proposedSize: ProposedViewSize,
        representable: T
    ) -> ViewSize {
        let hooks = hooksObject(as: FragmentRepresentingHooks.self)!
        var context: T.Context
        if let untypedContext = hooks.context {
            context = untypedContext as! T.Context
            context.environment = environment
        } else {
            context = AndroidxFragmentRepresentableContext(
                coordinator: representable.makeCoordinator(),
                environment: environment
            )
        }

        hooks.context = context

        let fragment: T.FragmentType
        if let untypedFragment = representedFragment() {
            fragment = untypedFragment.as(T.FragmentType.self)!
        } else {
            fragment = representable.makeFragment(context: context)
            let fragmentActivity = environment.androidActivity.as(FragmentActivity.self)!
            let coordinator = context.coordinator

            setFragment(
                fragment,
                manager: fragmentActivity.getSupportFragmentManager()!,
                onStart: {
                    let context = self.hooksObject(as: FragmentRepresentingHooks.self)!.context as! T.Context
                    context.environment.onResize(.zero)
                },
                onDestroy: {
                    T.dismantleFragment(fragment, coordinator: coordinator)
                }
            )
        }

        representable.updateFragment(fragment, context: context)

        return representable.sizeThatFits(proposedSize, fragment: fragment, context: context)
    }
}

extension SwiftCrossUI.View where Self: AndroidxFragmentRepresentable {
    public var body: Never {
        preconditionFailure("This should never be called")
    }

    public func children<Backend: BaseAppBackend>(
        backend _: Backend,
        snapshots _: [ViewGraphSnapshotter.NodeSnapshot]?,
        environment _: EnvironmentValues
    ) -> any ViewGraphNodeChildren {
        EmptyViewChildren()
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
        if let widget = FragmentRepresentingHooks.makeContainer(
            AndroidBackend.activity.as(FragmentActivity.self)!,
            environment: AndroidBackend.env
        ) as? Backend.Widget {
            return widget
        } else {
            fatalError("AndroidxFragmentRepresentable requested by \(Backend.self)")
        }
    }

    public func computeLayout<Backend: BaseAppBackend>(
        _ widget: Backend.Widget,
        children: any ViewGraphNodeChildren,
        proposedSize: ProposedViewSize,
        environment: EnvironmentValues,
        backend: Backend
    ) -> ViewLayoutResult {
        let widget = (widget as! AndroidBackend.Widget).as(SwiftViewGroup.self)!
        let size = widget.updateAndGetFragmentSize(
            environment: environment,
            proposedSize: proposedSize,
            representable: self
        )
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
// swiftlint:enable force_try
