import AndroidGraphics
import AndroidKit
import SwiftJava

/// The hooks object behind a `SwiftView`; the same contract as `SwiftViewGroupHooks`.
/// `SwiftView` 背後的 hooks 物件；與 `SwiftViewGroupHooks` 的約定相同。
protocol SwiftViewHooks: AnyObject {
    var hooks: SwiftHooks { get }

    func measure(_ view: SwiftView, widthSpec: Int32, heightSpec: Int32)
    func sizeChanged(_ view: SwiftView, width: Int32, height: Int32, oldWidth: Int32, oldHeight: Int32)
    func onDraw(_ view: SwiftView, canvas: AndroidGraphics.Canvas)
    func touchEvent(_ view: SwiftView, _ event: AndroidView.MotionEvent) -> Bool
    func hoverEvent(_ view: SwiftView, _ event: AndroidView.MotionEvent) -> Bool
    func attached(_ view: SwiftView, _ attached: Bool)
    /// `info` is an `android.view.accessibility.AccessibilityNodeInfo`. `info` 是 `AccessibilityNodeInfo`。
    func accessibilityNodeInfo(_ view: SwiftView, _ info: JavaObject)
}

extension SwiftViewHooks {
    func measure(_ view: SwiftView, widthSpec: Int32, heightSpec: Int32) {
        view.superOnMeasure(widthSpec, heightSpec)
    }

    func sizeChanged(_ view: SwiftView, width: Int32, height: Int32, oldWidth: Int32, oldHeight: Int32) {}

    func onDraw(_ view: SwiftView, canvas: AndroidGraphics.Canvas) {
        view.superOnDraw(canvas)
    }

    func touchEvent(_ view: SwiftView, _ event: AndroidView.MotionEvent) -> Bool {
        view.superOnTouchEvent(event)
    }

    func hoverEvent(_ view: SwiftView, _ event: AndroidView.MotionEvent) -> Bool {
        view.superDispatchHoverEvent(event)
    }

    func attached(_ view: SwiftView, _ attached: Bool) {}

    func accessibilityNodeInfo(_ view: SwiftView, _ info: JavaObject) {}
}

/// The Swift side of `Kotlin/SwiftView.kt`. `Kotlin/SwiftView.kt` 的 Swift 側。
@JavaClass(
    "dev.swiftcrossui.androidbackend.SwiftView",
    extends: AndroidKit.View.self
)
class SwiftView: AndroidKit.View {
    @JavaMethod
    @_nonoverride convenience init(
        _ context: AndroidKit.Context?,
        _ handle: SwiftObject?,
        _ hooks: Int32,
        environment: JNIEnvironment? = nil
    )

    @JavaMethod
    func getHandle() -> SwiftObject?

    @JavaMethod
    func getHooks() -> Int32

    @JavaMethod
    func setHooks(_ hooks: Int32)

    @JavaMethod
    func superOnMeasure(_ widthMeasureSpec: Int32, _ heightMeasureSpec: Int32)

    @JavaMethod
    func setMeasured(_ width: Int32, _ height: Int32)

    @JavaMethod
    func superOnDraw(_ canvas: AndroidGraphics.Canvas?)

    @JavaMethod
    func superOnTouchEvent(_ event: AndroidView.MotionEvent?) -> Bool

    @JavaMethod
    func superDispatchHoverEvent(_ event: AndroidView.MotionEvent?) -> Bool
}

extension SwiftView {
    /// A view driven by `hooks`, whose mask it takes. 由 `hooks` 驅動、採用其遮罩的 view。
    convenience init(
        _ context: AndroidKit.Context?,
        hooks: any SwiftViewHooks,
        environment: JNIEnvironment? = nil
    ) {
        let handle = SwiftObject(hooks as AnyObject, environment: environment)
        self.init(context, handle, hooks.hooks.rawValue, environment: environment)
    }

    /// The hooks object this view was made with. 建立此 view 時所用的 hooks 物件。
    func hooksObject<Hooks: SwiftViewHooks>(as type: Hooks.Type) -> Hooks? {
        guard let handle = getHandle() else { return nil }
        return handle.value() as AnyObject as? Hooks
    }

    fileprivate static func hooks(_ handle: Int64) -> any SwiftViewHooks {
        Box.from(pointerValue: handle).value as AnyObject as! any SwiftViewHooks
    }
}

@JavaImplementation("dev.swiftcrossui.androidbackend.SwiftView")
extension SwiftView {
    @JavaMethod
    func swiftMeasure(_ handle: Int64, _ widthMeasureSpec: Int32, _ heightMeasureSpec: Int32) {
        Self.hooks(handle).measure(self, widthSpec: widthMeasureSpec, heightSpec: heightMeasureSpec)
    }

    @JavaMethod
    func swiftSizeChanged(_ handle: Int64, _ w: Int32, _ h: Int32, _ oldw: Int32, _ oldh: Int32) {
        Self.hooks(handle).sizeChanged(self, width: w, height: h, oldWidth: oldw, oldHeight: oldh)
    }

    @JavaMethod
    func swiftOnDraw(_ handle: Int64, _ canvas: AndroidGraphics.Canvas?) {
        Self.hooks(handle).onDraw(self, canvas: canvas!)
    }

    @JavaMethod
    func swiftTouchEvent(_ handle: Int64, _ event: AndroidView.MotionEvent?) -> Bool {
        Self.hooks(handle).touchEvent(self, event!)
    }

    @JavaMethod
    func swiftHoverEvent(_ handle: Int64, _ event: AndroidView.MotionEvent?) -> Bool {
        Self.hooks(handle).hoverEvent(self, event!)
    }

    @JavaMethod
    func swiftAttached(_ handle: Int64, _ attached: Bool) {
        Self.hooks(handle).attached(self, attached)
    }

    @JavaMethod
    func swiftAccessibilityNodeInfo(_ handle: Int64, _ info: JavaObject?) {
        Self.hooks(handle).accessibilityNodeInfo(self, info!)
    }
}
