import AndroidKit
import SwiftJava

/// The hooks object behind a `SwiftDialogFragment`; each method runs only when its bit is in
/// `hooks`. The fragment is passed in, never stored (see `SwiftViewGroupHooks`).
/// `SwiftDialogFragment` 背後的 hooks 物件；每個方法只在其位元位於 `hooks` 中時執行。fragment 以參數傳入、從不儲存
/// (見 `SwiftViewGroupHooks`)。
protocol SwiftDialogFragmentHooks: AnyObject {
    var hooks: SwiftDialogFragment.Hooks { get }

    func createDialog(_ fragment: SwiftDialogFragment, savedInstanceState: AndroidOS.Bundle?) -> AndroidKit.Dialog?
    /// `dialog` is the `DialogInterface` for `.dismissed` and `.cancelled`, nil otherwise.
    /// `.dismissed` 與 `.cancelled` 時 `dialog` 是 `DialogInterface`,其餘為 nil。
    func lifecycle(_ fragment: SwiftDialogFragment, _ event: SwiftDialogFragment.Event, dialog: JavaObject?)
    func back(_ fragment: SwiftDialogFragment)
}

extension SwiftDialogFragmentHooks {
    func createDialog(_ fragment: SwiftDialogFragment, savedInstanceState: AndroidOS.Bundle?) -> AndroidKit.Dialog? {
        fragment.superOnCreateDialog(savedInstanceState)
    }

    func lifecycle(_ fragment: SwiftDialogFragment, _ event: SwiftDialogFragment.Event, dialog: JavaObject?) {}

    func back(_ fragment: SwiftDialogFragment) {}
}

/// The Swift side of `Kotlin/SwiftDialogFragment.kt`, which carries the notes.
/// `Kotlin/SwiftDialogFragment.kt` 的 Swift 側；說明在那個檔案裡。
@JavaClass("dev.swiftcrossui.androidbackend.SwiftDialogFragment")
class SwiftDialogFragment: JavaObject {
    @JavaMethod
    @_nonoverride convenience init(environment: JNIEnvironment? = nil)

    @JavaMethod
    func bind(_ handle: SwiftObject?, _ hooks: Int32)

    @JavaMethod
    func getHandle() -> SwiftObject?

    @JavaMethod
    func setHooks(_ hooks: Int32)

    @JavaMethod
    func showIn(_ activity: FragmentActivity?, _ tag: String)

    @JavaMethod
    func dismiss()

    @JavaMethod
    func superOnCreateDialog(_ savedInstanceState: AndroidOS.Bundle?) -> AndroidKit.Dialog?
}

extension SwiftDialogFragment {
    /// Hook bits; `SwiftDialogFragment.kt`'s companion constants, which must change with them.
    /// Hook 位元；即 `SwiftDialogFragment.kt` 的 companion 常數，必須一起改。
    struct Hooks: OptionSet {
        let rawValue: Int32

        static let createDialog = Hooks(rawValue: 1 << 0)
        static let lifecycle = Hooks(rawValue: 1 << 1)
        static let dismiss = Hooks(rawValue: 1 << 2)
        static let back = Hooks(rawValue: 1 << 3)
    }

    /// Lifecycle events, as `SwiftDialogFragment.kt` numbers them. 生命週期事件，編號同 `SwiftDialogFragment.kt`。
    struct Event: RawRepresentable, Equatable {
        let rawValue: Int32

        static let start = Event(rawValue: 1)
        static let resume = Event(rawValue: 2)
        static let pause = Event(rawValue: 3)
        static let stop = Event(rawValue: 4)
        static let destroyView = Event(rawValue: 5)
        static let dismissed = Event(rawValue: 6)
        static let cancelled = Event(rawValue: 7)
    }

    /// A fragment driven by `hooks`, whose mask it takes. 由 `hooks` 驅動、採用其遮罩的 fragment。
    convenience init(hooks: any SwiftDialogFragmentHooks, environment: JNIEnvironment? = nil) {
        self.init(environment: environment)
        bind(SwiftObject(hooks as AnyObject, environment: environment), hooks.hooks.rawValue)
    }

    /// The hooks object this fragment was bound to. 此 fragment 所綁定的 hooks 物件。
    func hooksObject<Object: SwiftDialogFragmentHooks>(as type: Object.Type) -> Object? {
        guard let handle = getHandle() else { return nil }
        return handle.value() as AnyObject as? Object
    }

    fileprivate static func hooks(_ handle: Int64) -> any SwiftDialogFragmentHooks {
        Box.from(pointerValue: handle).value as AnyObject as! any SwiftDialogFragmentHooks
    }
}

@JavaImplementation("dev.swiftcrossui.androidbackend.SwiftDialogFragment")
extension SwiftDialogFragment {
    @JavaMethod
    func swiftCreateDialog(_ handle: Int64, _ savedInstanceState: AndroidOS.Bundle?) -> AndroidKit.Dialog? {
        Self.hooks(handle).createDialog(self, savedInstanceState: savedInstanceState)
    }

    @JavaMethod
    func swiftLifecycle(_ handle: Int64, _ event: Int32, _ dialog: JavaObject?) {
        Self.hooks(handle).lifecycle(self, Event(rawValue: event), dialog: dialog)
    }

    @JavaMethod
    func swiftBack(_ handle: Int64) {
        Self.hooks(handle).back(self)
    }
}
