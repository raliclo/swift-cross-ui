import AndroidKit
import SwiftJava

/// The hooks object behind a `SwiftLinearLayout`; the same arrangement as `SwiftViewGroupHooks`.
/// Each method runs only when its bit is in `hooks`, and the defaults do what the platform would.
///
/// `SwiftLinearLayout` 背後的 hooks 物件；安排與 `SwiftViewGroupHooks` 相同。每個方法只在其位元位於 `hooks` 中時
/// 執行，預設行為與平台相同。
protocol SwiftLinearLayoutHooks: AnyObject {
    var hooks: SwiftHooks { get }

    func keyEvent(_ view: SwiftLinearLayout, _ event: AndroidView.KeyEvent) -> Bool
    func attached(_ view: SwiftLinearLayout, _ attached: Bool)
    func childChanged(_ view: SwiftLinearLayout, _ child: AndroidKit.View?, added: Bool)
}

extension SwiftLinearLayoutHooks {
    func keyEvent(_ view: SwiftLinearLayout, _ event: AndroidView.KeyEvent) -> Bool {
        view.superDispatchKeyEvent(event)
    }

    func attached(_ view: SwiftLinearLayout, _ attached: Bool) {}

    func childChanged(_ view: SwiftLinearLayout, _ child: AndroidKit.View?, added: Bool) {}
}

/// The Swift side of `Kotlin/SwiftLinearLayout.kt`, which carries the notes.
/// `Kotlin/SwiftLinearLayout.kt` 的 Swift 側；說明在那個檔案裡。
@JavaClass(
    "dev.swiftcrossui.androidbackend.SwiftLinearLayout",
    extends: AndroidKit.LinearLayout.self
)
class SwiftLinearLayout: AndroidKit.LinearLayout {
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
    func superDispatchKeyEvent(_ event: AndroidView.KeyEvent?) -> Bool
}

extension SwiftLinearLayout {
    /// A layout driven by `hooks`, whose mask it takes. 由 `hooks` 驅動、採用其遮罩的 layout。
    convenience init(
        _ context: AndroidKit.Context?,
        hooks: any SwiftLinearLayoutHooks,
        environment: JNIEnvironment? = nil
    ) {
        let handle = SwiftObject(hooks as AnyObject, environment: environment)
        self.init(context, handle, hooks.hooks.rawValue, environment: environment)
    }

    /// The hooks object this view was made with. 建立此 view 時所用的 hooks 物件。
    func hooksObject<Hooks: SwiftLinearLayoutHooks>(as type: Hooks.Type) -> Hooks? {
        guard let handle = getHandle() else { return nil }
        return handle.value() as AnyObject as? Hooks
    }

    fileprivate static func hooks(_ handle: Int64) -> any SwiftLinearLayoutHooks {
        Box.from(pointerValue: handle).value as AnyObject as! any SwiftLinearLayoutHooks
    }
}

@JavaImplementation("dev.swiftcrossui.androidbackend.SwiftLinearLayout")
extension SwiftLinearLayout {
    @JavaMethod
    func swiftKeyEvent(_ handle: Int64, _ event: AndroidView.KeyEvent?) -> Bool {
        Self.hooks(handle).keyEvent(self, event!)
    }

    @JavaMethod
    func swiftAttached(_ handle: Int64, _ attached: Bool) {
        Self.hooks(handle).attached(self, attached)
    }

    @JavaMethod
    func swiftChildChanged(_ handle: Int64, _ child: AndroidKit.View?, _ added: Bool) {
        Self.hooks(handle).childChanged(self, child, added: added)
    }
}
