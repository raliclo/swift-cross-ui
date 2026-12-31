import AndroidGraphics
import AndroidKit
import SwiftJava

/// The hook bits of `SwiftViewGroup`, `SwiftView` and `SwiftEditText`; the values are
/// `Kotlin/SwiftHooks.kt`'s and must change with them. A forwarder crosses JNI for a hook only
/// when its bit is set; a clear bit leaves the override calling `super` inside Kotlin.
///
/// `SwiftViewGroup`、`SwiftView` 與 `SwiftEditText` 的 hook 位元；數值與 `Kotlin/SwiftHooks.kt` 相同，必須一起改。
/// 轉接類別只在位元設定時為該 hook 跨 JNI;位元未設時覆寫在 Kotlin 內直接呼叫 `super`。
struct SwiftHooks: OptionSet {
    let rawValue: Int32

    static let measure = SwiftHooks(rawValue: 1 << 0)
    static let layout = SwiftHooks(rawValue: 1 << 1)
    static let sizeChanged = SwiftHooks(rawValue: 1 << 2)
    static let layoutParams = SwiftHooks(rawValue: 1 << 3)
    static let draw = SwiftHooks(rawValue: 1 << 4)
    static let dispatchDraw = SwiftHooks(rawValue: 1 << 5)
    static let onDraw = SwiftHooks(rawValue: 1 << 6)
    static let childDrawingOrder = SwiftHooks(rawValue: 1 << 7)
    static let dispatchTouch = SwiftHooks(rawValue: 1 << 8)
    static let interceptTouch = SwiftHooks(rawValue: 1 << 9)
    static let touch = SwiftHooks(rawValue: 1 << 10)
    static let genericMotion = SwiftHooks(rawValue: 1 << 11)
    static let hover = SwiftHooks(rawValue: 1 << 12)
    static let key = SwiftHooks(rawValue: 1 << 13)
    static let attach = SwiftHooks(rawValue: 1 << 14)
    static let scrollChanged = SwiftHooks(rawValue: 1 << 15)
    static let accessibility = SwiftHooks(rawValue: 1 << 16)
    static let textChanged = SwiftHooks(rawValue: 1 << 17)
    static let inputConnection = SwiftHooks(rawValue: 1 << 18)
    static let keyPreIme = SwiftHooks(rawValue: 1 << 19)
    /// `SwiftLinearLayout` only: onViewAdded / onViewRemoved. 僅 `SwiftLinearLayout`:onViewAdded / onViewRemoved。
    static let childChanged = SwiftHooks(rawValue: 1 << 20)
    static let selectionChanged = SwiftHooks(rawValue: 1 << 21)
}

/// The hooks object behind a `SwiftViewGroup`. Each method runs only when its bit is in `hooks`;
/// the defaults below do what the platform would, so a conformer writes only the hooks it sets.
/// The view is passed in, never stored: the view holds this object, and a stored reference back
/// would be a JNI global reference Java's collector cannot see through (`JavaWeakReference`).
///
/// `SwiftViewGroup` 背後的 hooks 物件。每個方法只在其位元位於 `hooks` 中時執行；下方的預設行為與平台相同，所以實作者只需
/// 寫自己設定的那些 hook。view 以參數傳入、從不儲存:view 持有這個物件，反向儲存的參照會是 Java 回收器看不穿的 JNI 全域
/// 參照(見 `JavaWeakReference`)。
protocol SwiftViewGroupHooks: AnyObject {
    var hooks: SwiftHooks { get }

    func measure(_ view: SwiftViewGroup, widthSpec: Int32, heightSpec: Int32)
    func layout(_ view: SwiftViewGroup, changed: Bool, left: Int32, top: Int32, right: Int32, bottom: Int32)
    func sizeChanged(_ view: SwiftViewGroup, width: Int32, height: Int32, oldWidth: Int32, oldHeight: Int32)
    /// Must return a `FrameLayout.LayoutParams`; the Kotlin override casts to it.
    /// 必須回傳 `FrameLayout.LayoutParams`;Kotlin 覆寫會轉型成它。
    func defaultLayoutParams(_ view: SwiftViewGroup) -> AndroidKit.ViewGroup.LayoutParams?
    func draw(_ view: SwiftViewGroup, canvas: AndroidGraphics.Canvas)
    func dispatchDraw(_ view: SwiftViewGroup, canvas: AndroidGraphics.Canvas)
    func onDraw(_ view: SwiftViewGroup, canvas: AndroidGraphics.Canvas)
    func childDrawingOrder(_ view: SwiftViewGroup, childCount: Int32, drawingPosition: Int32) -> Int32
    func dispatchTouchEvent(_ view: SwiftViewGroup, _ event: AndroidView.MotionEvent) -> Bool
    func interceptTouchEvent(_ view: SwiftViewGroup, _ event: AndroidView.MotionEvent) -> Bool
    func touchEvent(_ view: SwiftViewGroup, _ event: AndroidView.MotionEvent) -> Bool
    func genericMotionEvent(_ view: SwiftViewGroup, _ event: AndroidView.MotionEvent) -> Bool
    func hoverEvent(_ view: SwiftViewGroup, _ event: AndroidView.MotionEvent) -> Bool
    func keyEvent(_ view: SwiftViewGroup, _ event: AndroidView.KeyEvent) -> Bool
    func attached(_ view: SwiftViewGroup, _ attached: Bool)
    func scrollChanged(_ view: SwiftViewGroup, x: Int32, y: Int32, oldX: Int32, oldY: Int32)
    /// `info` is an `android.view.accessibility.AccessibilityNodeInfo`, which AndroidKit does not bind.
    /// `info` 是 `android.view.accessibility.AccessibilityNodeInfo`,AndroidKit 沒有綁定它。
    func accessibilityNodeInfo(_ view: SwiftViewGroup, _ info: JavaObject)
}

extension SwiftViewGroupHooks {
    func measure(_ view: SwiftViewGroup, widthSpec: Int32, heightSpec: Int32) {
        view.superOnMeasure(widthSpec, heightSpec)
    }

    func layout(_ view: SwiftViewGroup, changed: Bool, left: Int32, top: Int32, right: Int32, bottom: Int32) {
        view.superOnLayout(changed, left, top, right, bottom)
    }

    func sizeChanged(_ view: SwiftViewGroup, width: Int32, height: Int32, oldWidth: Int32, oldHeight: Int32) {}

    func defaultLayoutParams(_ view: SwiftViewGroup) -> AndroidKit.ViewGroup.LayoutParams? {
        view.fillLayoutParams()
    }

    func draw(_ view: SwiftViewGroup, canvas: AndroidGraphics.Canvas) {
        view.superDraw(canvas)
    }

    func dispatchDraw(_ view: SwiftViewGroup, canvas: AndroidGraphics.Canvas) {
        view.superDispatchDraw(canvas)
    }

    func onDraw(_ view: SwiftViewGroup, canvas: AndroidGraphics.Canvas) {
        view.superOnDraw(canvas)
    }

    func childDrawingOrder(_ view: SwiftViewGroup, childCount: Int32, drawingPosition: Int32) -> Int32 {
        drawingPosition
    }

    func dispatchTouchEvent(_ view: SwiftViewGroup, _ event: AndroidView.MotionEvent) -> Bool {
        view.superDispatchTouchEvent(event)
    }

    func interceptTouchEvent(_ view: SwiftViewGroup, _ event: AndroidView.MotionEvent) -> Bool {
        view.superOnInterceptTouchEvent(event)
    }

    func touchEvent(_ view: SwiftViewGroup, _ event: AndroidView.MotionEvent) -> Bool {
        view.superOnTouchEvent(event)
    }

    func genericMotionEvent(_ view: SwiftViewGroup, _ event: AndroidView.MotionEvent) -> Bool {
        view.superDispatchGenericMotionEvent(event)
    }

    func hoverEvent(_ view: SwiftViewGroup, _ event: AndroidView.MotionEvent) -> Bool {
        view.superDispatchHoverEvent(event)
    }

    func keyEvent(_ view: SwiftViewGroup, _ event: AndroidView.KeyEvent) -> Bool {
        view.superDispatchKeyEvent(event)
    }

    func attached(_ view: SwiftViewGroup, _ attached: Bool) {}

    func scrollChanged(_ view: SwiftViewGroup, x: Int32, y: Int32, oldX: Int32, oldY: Int32) {}

    func accessibilityNodeInfo(_ view: SwiftViewGroup, _ info: JavaObject) {}
}

/// The Swift side of `Kotlin/SwiftViewGroup.kt`, which carries the notes.
/// `Kotlin/SwiftViewGroup.kt` 的 Swift 側；說明在那個檔案裡。
@JavaClass(
    "dev.swiftcrossui.androidbackend.SwiftViewGroup",
    extends: AndroidKit.ViewGroup.self
)
class SwiftViewGroup: AndroidKit.ViewGroup {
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
    func superOnLayout(_ changed: Bool, _ left: Int32, _ top: Int32, _ right: Int32, _ bottom: Int32)

    @JavaMethod
    func fillLayoutParams() -> AndroidKit.ViewGroup.LayoutParams?

    @JavaMethod
    func newScrollView(_ vertical: Bool) -> AndroidKit.FrameLayout?

    /// Moves a child that holds the focus, keeping it; see ChildMover.kt. 搬移持有焦點的子 view 並保留焦點；見 ChildMover.kt。
    @JavaMethod
    func moveChild(_ child: AndroidKit.View?, _ from: AndroidKit.ViewGroup?, _ to: AndroidKit.ViewGroup?)

    @JavaMethod
    func superDraw(_ canvas: AndroidGraphics.Canvas?)

    @JavaMethod
    func superDispatchDraw(_ canvas: AndroidGraphics.Canvas?)

    @JavaMethod
    func superOnDraw(_ canvas: AndroidGraphics.Canvas?)

    @JavaMethod
    func superDispatchTouchEvent(_ event: AndroidView.MotionEvent?) -> Bool

    @JavaMethod
    func superOnInterceptTouchEvent(_ event: AndroidView.MotionEvent?) -> Bool

    @JavaMethod
    func superOnTouchEvent(_ event: AndroidView.MotionEvent?) -> Bool

    @JavaMethod
    func superDispatchGenericMotionEvent(_ event: AndroidView.MotionEvent?) -> Bool

    @JavaMethod
    func superDispatchHoverEvent(_ event: AndroidView.MotionEvent?) -> Bool

    @JavaMethod
    func superDispatchKeyEvent(_ event: AndroidView.KeyEvent?) -> Bool
}

extension SwiftViewGroup {
    /// A container driven by `hooks`, whose mask it takes. 由 `hooks` 驅動、採用其遮罩的容器。
    convenience init(
        _ context: AndroidKit.Context?,
        hooks: any SwiftViewGroupHooks,
        environment: JNIEnvironment? = nil
    ) {
        let handle = SwiftObject(hooks as AnyObject, environment: environment)
        self.init(context, handle, hooks.hooks.rawValue, environment: environment)
    }

    /// The hooks object this view was made with. 建立此 view 時所用的 hooks 物件。
    func hooksObject<Hooks: SwiftViewGroupHooks>(as type: Hooks.Type) -> Hooks? {
        guard let handle = getHandle() else { return nil }
        return handle.value() as AnyObject as? Hooks
    }

    fileprivate static func hooks(_ handle: Int64) -> any SwiftViewGroupHooks {
        Box.from(pointerValue: handle).value as AnyObject as! any SwiftViewGroupHooks
    }
}

@JavaImplementation("dev.swiftcrossui.androidbackend.SwiftViewGroup")
extension SwiftViewGroup {
    @JavaMethod
    func swiftMeasure(_ handle: Int64, _ widthMeasureSpec: Int32, _ heightMeasureSpec: Int32) {
        Self.hooks(handle).measure(self, widthSpec: widthMeasureSpec, heightSpec: heightMeasureSpec)
    }

    @JavaMethod
    func swiftLayout(_ handle: Int64, _ changed: Bool, _ left: Int32, _ top: Int32, _ right: Int32, _ bottom: Int32) {
        Self.hooks(handle).layout(self, changed: changed, left: left, top: top, right: right, bottom: bottom)
    }

    @JavaMethod
    func swiftSizeChanged(_ handle: Int64, _ w: Int32, _ h: Int32, _ oldw: Int32, _ oldh: Int32) {
        Self.hooks(handle).sizeChanged(self, width: w, height: h, oldWidth: oldw, oldHeight: oldh)
    }

    @JavaMethod
    func swiftDefaultLayoutParams(_ handle: Int64) -> AndroidKit.ViewGroup.LayoutParams? {
        Self.hooks(handle).defaultLayoutParams(self)
    }

    @JavaMethod
    func swiftDraw(_ handle: Int64, _ canvas: AndroidGraphics.Canvas?) {
        Self.hooks(handle).draw(self, canvas: canvas!)
    }

    @JavaMethod
    func swiftDispatchDraw(_ handle: Int64, _ canvas: AndroidGraphics.Canvas?) {
        Self.hooks(handle).dispatchDraw(self, canvas: canvas!)
    }

    @JavaMethod
    func swiftOnDraw(_ handle: Int64, _ canvas: AndroidGraphics.Canvas?) {
        Self.hooks(handle).onDraw(self, canvas: canvas!)
    }

    @JavaMethod
    func swiftChildDrawingOrder(_ handle: Int64, _ childCount: Int32, _ drawingPosition: Int32) -> Int32 {
        Self.hooks(handle).childDrawingOrder(self, childCount: childCount, drawingPosition: drawingPosition)
    }

    @JavaMethod
    func swiftDispatchTouchEvent(_ handle: Int64, _ event: AndroidView.MotionEvent?) -> Bool {
        Self.hooks(handle).dispatchTouchEvent(self, event!)
    }

    @JavaMethod
    func swiftInterceptTouchEvent(_ handle: Int64, _ event: AndroidView.MotionEvent?) -> Bool {
        Self.hooks(handle).interceptTouchEvent(self, event!)
    }

    @JavaMethod
    func swiftTouchEvent(_ handle: Int64, _ event: AndroidView.MotionEvent?) -> Bool {
        Self.hooks(handle).touchEvent(self, event!)
    }

    @JavaMethod
    func swiftGenericMotionEvent(_ handle: Int64, _ event: AndroidView.MotionEvent?) -> Bool {
        Self.hooks(handle).genericMotionEvent(self, event!)
    }

    @JavaMethod
    func swiftHoverEvent(_ handle: Int64, _ event: AndroidView.MotionEvent?) -> Bool {
        Self.hooks(handle).hoverEvent(self, event!)
    }

    @JavaMethod
    func swiftKeyEvent(_ handle: Int64, _ event: AndroidView.KeyEvent?) -> Bool {
        Self.hooks(handle).keyEvent(self, event!)
    }

    @JavaMethod
    func swiftAttached(_ handle: Int64, _ attached: Bool) {
        Self.hooks(handle).attached(self, attached)
    }

    @JavaMethod
    func swiftScrollChanged(_ handle: Int64, _ l: Int32, _ t: Int32, _ oldl: Int32, _ oldt: Int32) {
        Self.hooks(handle).scrollChanged(self, x: l, y: t, oldX: oldl, oldY: oldt)
    }

    @JavaMethod
    func swiftAccessibilityNodeInfo(_ handle: Int64, _ info: JavaObject?) {
        Self.hooks(handle).accessibilityNodeInfo(self, info!)
    }
}
