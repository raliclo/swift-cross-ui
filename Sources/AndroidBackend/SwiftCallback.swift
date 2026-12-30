import AndroidKit
import SwiftJava

/// The Swift side of `Kotlin/SwiftCallback.kt`, which carries the notes: one Java object that
/// implements every listener interface and hands each call to a Swift closure.
///
/// `Kotlin/SwiftCallback.kt` 的 Swift 側(說明在那個檔案裡):一個實作所有 listener 介面的 Java 物件，把每次呼叫交給
/// 一個 Swift closure。
@JavaClass("dev.swiftcrossui.androidbackend.SwiftCallback")
class SwiftCallback: JavaObject {
    @JavaMethod
    @_nonoverride convenience init(_ handle: SwiftObject?, environment: JNIEnvironment? = nil)

    /// Runs the Swift closure with `event` and `args` as if a listener method had fired; lets
    /// Swift send a message to the state a handler captured (an event id no interface uses).
    /// 以 `event` 與 `args` 執行 Swift closure,如同某個 listener 方法觸發;讓 Swift 能把訊息送給 handler 捕捉的
    /// 狀態(用一個沒有介面使用的事件編號)。
    @JavaMethod
    func invoke(_ event: Int32, _ args: [JavaObject?]) -> JavaObject?
}

extension SwiftCallback {
    /// Which interface method fired; the values are `SwiftCallback.kt`'s companion constants and
    /// must change with them.
    /// 觸發的是哪個介面方法；數值即 `SwiftCallback.kt` 的 companion 常數，必須一起改。
    struct Event: RawRepresentable, Equatable {
        let rawValue: Int32

        static let click = Event(rawValue: 1)
        static let longClick = Event(rawValue: 2)
        static let contextClick = Event(rawValue: 3)
        static let touch = Event(rawValue: 4)
        static let focusChange = Event(rawValue: 5)
        static let key = Event(rawValue: 6)
        static let unhandledKey = Event(rawValue: 7)
        static let drag = Event(rawValue: 8)
        static let checkedChange = Event(rawValue: 9)
        static let menuItemClick = Event(rawValue: 10)
        static let popupDismiss = Event(rawValue: 11)
        static let itemSelected = Event(rawValue: 12)
        static let nothingSelected = Event(rawValue: 13)
        static let itemClick = Event(rawValue: 14)
        static let dialogClick = Event(rawValue: 15)
        static let dialogDismiss = Event(rawValue: 16)
        static let dialogCancel = Event(rawValue: 17)
        static let activityResult = Event(rawValue: 18)
        static let run = Event(rawValue: 19)
        static let editorAction = Event(rawValue: 20)
        static let radioCheckedChange = Event(rawValue: 21)
        static let numberValueChange = Event(rawValue: 22)
        static let dialogShow = Event(rawValue: 23)
        static let sliderValueChange = Event(rawValue: 24)
        static let sliderStartTouch = Event(rawValue: 25)
        static let sliderStopTouch = Event(rawValue: 26)
        static let scrollChange = Event(rawValue: 27)
        static let lifecycleEvent = Event(rawValue: 28)
        static let animationUpdate = Event(rawValue: 29)
        static let animationStart = Event(rawValue: 30)
        static let animationEnd = Event(rawValue: 31)
        static let animationCancel = Event(rawValue: 32)
        static let animationRepeat = Event(rawValue: 33)
        static let dateSet = Event(rawValue: 34)
        static let timeSet = Event(rawValue: 35)
        static let viewAttached = Event(rawValue: 36)
        static let viewDetached = Event(rawValue: 37)
        static let globalFocusChange = Event(rawValue: 38)
        static let lifecycleStart = Event(rawValue: 39)
        static let lifecycleResume = Event(rawValue: 40)
        static let lifecyclePause = Event(rawValue: 41)
        static let lifecycleStop = Event(rawValue: 42)
        static let lifecycleDestroy = Event(rawValue: 43)
        static let accept = Event(rawValue: 44)
        static let queryTextSubmit = Event(rawValue: 45)
        static let queryTextChange = Event(rawValue: 46)
        static let locationChanged = Event(rawValue: 47)
        static let locationProviderEnabled = Event(rawValue: 48)
        static let locationProviderDisabled = Event(rawValue: 49)
        static let authenticationSucceeded = Event(rawValue: 50)
        static let authenticationError = Event(rawValue: 51)
        static let authenticationFailed = Event(rawValue: 52)
        static let applyWindowInsets = Event(rawValue: 53)
        static let surfaceTextureAvailable = Event(rawValue: 54)
        static let surfaceTextureSizeChanged = Event(rawValue: 55)
        static let surfaceTextureDestroyed = Event(rawValue: 56)
        static let surfaceTextureUpdated = Event(rawValue: 57)
        static let preDraw = Event(rawValue: 58)
        static let accessibilityAction = Event(rawValue: 59)
        static let webPage = Event(rawValue: 60)
    }

    /// The event and the callback's own arguments, boxed (an Int arrives as `java.lang.Integer`).
    /// Returns the callback's result: nil for one that returns nothing; a Boolean callback treats
    /// nil as false (`boolean(_:)` makes the value).
    /// 事件與該回呼自己的參數(已裝箱;Int 以 `java.lang.Integer` 送達)。回傳該回呼的結果：沒有回傳值的回呼回傳 nil;
    /// 回傳 Boolean 的回呼把 nil 視為 false(以 `boolean(_:)` 產生值)。
    typealias Handler = (Event, [JavaObject?]) -> JavaObject?

    convenience init(environment: JNIEnvironment? = nil, handler: @escaping Handler) {
        let object = SwiftObject(handler, environment: environment)
        self.init(object, environment: environment)
    }

    /// A `java.lang.Boolean` for a callback that returns one. 給回傳 Boolean 的回呼用的 `java.lang.Boolean`。
    static func boolean(_ value: Bool, environment: JNIEnvironment? = nil) -> JavaObject? {
        // swiftlint:disable:next force_try
        try! JavaClass<JavaBoolean>(environment: environment).valueOf(value)
    }

    /// A `View.OnClickListener` that runs `action`; what `ViewOnClickListener.kt` was.
    /// 執行 `action` 的 `View.OnClickListener`;即過去的 `ViewOnClickListener.kt`。
    static func clickListener(
        environment: JNIEnvironment? = nil,
        action: @escaping () -> Void
    ) -> AndroidView.View.OnClickListener? {
        let callback = SwiftCallback(environment: environment) { event, _ in
            if event == .click {
                action()
            }
            return nil
        }
        return callback.as(AndroidView.View.OnClickListener.self)
    }
}

@JavaImplementation("dev.swiftcrossui.androidbackend.SwiftCallback")
extension SwiftCallback {
    @JavaMethod
    func swiftInvoke(_ handle: Int64, _ event: Int32, _ args: [JavaObject?]) -> JavaObject? {
        let handler = Box.from(pointerValue: handle).value as! Handler
        return handler(Event(rawValue: event), args)
    }
}
