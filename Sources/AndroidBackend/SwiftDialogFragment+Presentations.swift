import AndroidKit
import SwiftJava

// Java methods the alert and the sheet call that the wave-1 bindings and AndroidKit leave out.
// Each is declared against its Java signature, as `PopupWindowContent` does. Added with
// `AndroidAlert` and `AndroidSheet` (2026-12-17), which replaced AlertFragment.kt and
// CustomSheet.kt.
//
// alert 與 sheet 會呼叫、而 wave-1 綁定與 AndroidKit 沒有包含的 Java 方法。每一個都依其 Java 簽章宣告，與
// `PopupWindowContent` 的做法相同。隨 `AndroidAlert` 與 `AndroidSheet`(2026-12-17,取代 AlertFragment.kt 與
// CustomSheet.kt)加入。

/// androidx DialogFragment / Fragment methods, inherited by `SwiftDialogFragment`.
/// 繼承自 androidx DialogFragment / Fragment 的方法，`SwiftDialogFragment` 都有。
extension SwiftDialogFragment {
    @JavaMethod
    func getContext() -> AndroidKit.Context?

    @JavaMethod
    func getActivity() -> FragmentActivity?

    @JavaMethod
    func getDialog() -> AndroidKit.Dialog?

    @JavaMethod
    func getTheme() -> Int32

    @JavaMethod
    func setCancelable(_ cancelable: Bool)

    @JavaMethod
    func getChildFragmentManager() -> AndroidxFragmentManager?

    /// DialogFragment.show, for a nested sheet in its parent's child FragmentManager.
    /// DialogFragment.show,讓巢狀 sheet 顯示在父 sheet 的 child FragmentManager 中。
    @JavaMethod
    func show(_ manager: AndroidxFragmentManager?, _ tag: String)
}

/// `android.app.Dialog` methods whose Java signatures name `android.view` types, which
/// AndroidKit's AndroidApp module does not bind.
/// 簽章含 `android.view` 型別、AndroidKit 的 AndroidApp 模組沒有綁定的 `android.app.Dialog` 方法。
extension AndroidKit.Dialog {
    @JavaMethod
    func getWindow() -> AndroidView.Window?

    @JavaMethod
    func setOnShowListener(_ listener: AndroidKit.DialogInterface.OnShowListener?)
}

/// `android.app.AlertDialog.Builder`, for the constructor and `setView(View)` AndroidKit leaves out.
/// `android.app.AlertDialog.Builder`,為了 AndroidKit 沒有的建構式與 `setView(View)`。
@JavaClass("android.app.AlertDialog$Builder")
class AlertDialogBuilder: JavaObject {
    @JavaMethod
    @_nonoverride convenience init(_ context: AndroidKit.Context?, environment: JNIEnvironment? = nil)

    @JavaMethod
    func setView(_ view: AndroidKit.View?) -> AlertDialogBuilder?

    @JavaMethod
    func create() -> AndroidKit.AlertDialog?
}

/// `android.widget.TextView`, for its four-argument constructor (a default style resource),
/// which AndroidKit does not bind.
/// `android.widget.TextView`,為了 AndroidKit 沒有綁定的四參數建構式(預設樣式資源)。
@JavaClass("android.widget.TextView")
class StyledTextView: JavaObject {
    @JavaMethod
    @_nonoverride convenience init(
        _ context: AndroidKit.Context?,
        _ attrs: AndroidUtil.AttributeSet?,
        _ defStyleAttr: Int32,
        _ defStyleRes: Int32,
        environment: JNIEnvironment? = nil
    )
}
