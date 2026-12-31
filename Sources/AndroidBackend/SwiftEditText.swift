import AndroidGraphics
import AndroidKit
import SwiftJava

/// The hooks object behind a `SwiftEditText`; the same contract as `SwiftViewGroupHooks`.
/// `SwiftEditText` 背後的 hooks 物件；與 `SwiftViewGroupHooks` 的約定相同。
protocol SwiftEditTextHooks: AnyObject {
    var hooks: SwiftHooks { get }

    func textChanged(_ view: SwiftEditText, text: String, start: Int32, lengthBefore: Int32, lengthAfter: Int32)
    func onDraw(_ view: SwiftEditText, canvas: AndroidGraphics.Canvas)
    func touchEvent(_ view: SwiftEditText, _ event: AndroidView.MotionEvent) -> Bool
    func keyEvent(_ view: SwiftEditText, _ event: AndroidView.KeyEvent) -> Bool
    func keyPreIme(_ view: SwiftEditText, keyCode: Int32, _ event: AndroidView.KeyEvent) -> Bool
    /// `outAttrs` is an `android.view.inputmethod.EditorInfo` and `connection` an `InputConnection`,
    /// which AndroidKit does not bind; return the connection to use.
    /// `outAttrs` 是 `EditorInfo`、`connection` 是 `InputConnection`,AndroidKit 沒有綁定它們；回傳要用的連線。
    func inputConnection(_ view: SwiftEditText, outAttrs: JavaObject, connection: JavaObject?) -> JavaObject?
    func selectionChanged(_ view: SwiftEditText)
    /// After `startAttributedEditing(_:)`: an edit is complete. / 在 `startAttributedEditing(_:)` 之後：一次編輯完成了。
    func textEdited(_ view: SwiftEditText, isUndo: Bool)
    /// After `startAttributedEditing(_:)`: a format item was chosen. / 在 `startAttributedEditing(_:)` 之後：選了某個格式項目。
    func formatChosen(_ view: SwiftEditText, index: Int32)
}

extension SwiftEditTextHooks {
    func textChanged(_ view: SwiftEditText, text: String, start: Int32, lengthBefore: Int32, lengthAfter: Int32) {}

    func onDraw(_ view: SwiftEditText, canvas: AndroidGraphics.Canvas) {
        view.superOnDraw(canvas)
    }

    func touchEvent(_ view: SwiftEditText, _ event: AndroidView.MotionEvent) -> Bool {
        view.superOnTouchEvent(event)
    }

    func keyEvent(_ view: SwiftEditText, _ event: AndroidView.KeyEvent) -> Bool {
        view.superDispatchKeyEvent(event)
    }

    func keyPreIme(_ view: SwiftEditText, keyCode: Int32, _ event: AndroidView.KeyEvent) -> Bool {
        view.superOnKeyPreIme(keyCode, event)
    }

    func inputConnection(_ view: SwiftEditText, outAttrs: JavaObject, connection: JavaObject?) -> JavaObject? {
        connection
    }

    func selectionChanged(_ view: SwiftEditText) {}
    func textEdited(_ view: SwiftEditText, isUndo: Bool) {}
    func formatChosen(_ view: SwiftEditText, index: Int32) {}
}

/// The Swift side of `Kotlin/SwiftEditText.kt`. `Kotlin/SwiftEditText.kt` 的 Swift 側。
@JavaClass(
    "dev.swiftcrossui.androidbackend.SwiftEditText",
    extends: AndroidKit.EditText.self
)
class SwiftEditText: AndroidKit.EditText {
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
    func startAttributedEditing(_ formats: [String])

    @JavaMethod
    func superOnDraw(_ canvas: AndroidGraphics.Canvas?)

    @JavaMethod
    func superOnTouchEvent(_ event: AndroidView.MotionEvent?) -> Bool

    @JavaMethod
    func superDispatchKeyEvent(_ event: AndroidView.KeyEvent?) -> Bool

    @JavaMethod
    func superOnKeyPreIme(_ keyCode: Int32, _ event: AndroidView.KeyEvent?) -> Bool
}

extension SwiftEditText {
    /// A text field driven by `hooks`, whose mask it takes. 由 `hooks` 驅動、採用其遮罩的文字欄位。
    convenience init(
        _ context: AndroidKit.Context?,
        hooks: any SwiftEditTextHooks,
        environment: JNIEnvironment? = nil
    ) {
        let handle = SwiftObject(hooks as AnyObject, environment: environment)
        self.init(context, handle, hooks.hooks.rawValue, environment: environment)
    }

    /// The hooks object this field was made with. 建立此欄位時所用的 hooks 物件。
    func hooksObject<Hooks: SwiftEditTextHooks>(as type: Hooks.Type) -> Hooks? {
        guard let handle = getHandle() else { return nil }
        return handle.value() as AnyObject as? Hooks
    }

    fileprivate static func hooks(_ handle: Int64) -> any SwiftEditTextHooks {
        Box.from(pointerValue: handle).value as AnyObject as! any SwiftEditTextHooks
    }
}

@JavaImplementation("dev.swiftcrossui.androidbackend.SwiftEditText")
extension SwiftEditText {
    @JavaMethod
    func swiftTextChanged(_ handle: Int64, _ text: String, _ start: Int32, _ lengthBefore: Int32, _ lengthAfter: Int32) {
        Self.hooks(handle).textChanged(self, text: text, start: start, lengthBefore: lengthBefore, lengthAfter: lengthAfter)
    }

    @JavaMethod
    func swiftTextEdited(_ handle: Int64, _ isUndo: Bool) {
        Self.hooks(handle).textEdited(self, isUndo: isUndo)
    }

    @JavaMethod
    func swiftSelectionChanged(_ handle: Int64) {
        Self.hooks(handle).selectionChanged(self)
    }

    @JavaMethod
    func swiftFormat(_ handle: Int64, _ index: Int32) {
        Self.hooks(handle).formatChosen(self, index: index)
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
    func swiftKeyEvent(_ handle: Int64, _ event: AndroidView.KeyEvent?) -> Bool {
        Self.hooks(handle).keyEvent(self, event!)
    }

    @JavaMethod
    func swiftKeyPreIme(_ handle: Int64, _ keyCode: Int32, _ event: AndroidView.KeyEvent?) -> Bool {
        Self.hooks(handle).keyPreIme(self, keyCode: keyCode, event!)
    }

    @JavaMethod
    func swiftInputConnection(_ handle: Int64, _ outAttrs: JavaObject?, _ connection: JavaObject?) -> JavaObject? {
        Self.hooks(handle).inputConnection(self, outAttrs: outAttrs!, connection: connection)
    }
}
