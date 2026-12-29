import AndroidKit
import SwiftJava

/// The alert object of `BackendFeatures.Alerts` on Android: a `SwiftDialogFragment` driven by
/// `AlertHooks`. It was `Kotlin/AlertFragment.kt` until 2026-12-17; the dialog is built the same
/// way, in Swift: a title in the device's dialog-title style with 16 dp margins, and one
/// transparent button per action, in a row up to three and in a column past that. The dialog is
/// not cancelable and ignores a tap outside, so an action button is the only way out. A button
/// dismisses the fragment first and reports its index after.
///
/// The core holds this object, this object holds the fragment, and the fragment holds the hooks;
/// the hooks hold the fragment only through a Java weak reference, so nothing here is a cycle that
/// Java's collector cannot see through.
///
/// Android 上 `BackendFeatures.Alerts` 的 alert 物件：由 `AlertHooks` 驅動的 `SwiftDialogFragment`。2026-12-17 之前它是
/// `Kotlin/AlertFragment.kt`;dialog 的建法相同、改在 Swift:以裝置 dialog 標題樣式顯示的標題(16 dp 邊距),每個動作一顆
/// 透明按鈕，三顆以內排成一列、超過則排成一欄。dialog 不可取消、也不理會點擊外側，所以只能按動作按鈕離開。按鈕先關閉
/// fragment,再回報自己的索引。核心持有這個物件、這個物件持有 fragment、fragment 持有 hooks;hooks 只經 Java 弱參照持有
/// fragment,所以這裡沒有 Java 回收器看不穿的循環。
public final class AndroidAlert {
    let fragment: SwiftDialogFragment
    let hooks: AlertHooks

    init(environment: JNIEnvironment? = nil) {
        hooks = AlertHooks()
        fragment = SwiftDialogFragment(hooks: hooks, environment: environment)
    }
}

final class AlertHooks: SwiftDialogFragmentHooks {
    let hooks: SwiftDialogFragment.Hooks = [.createDialog, .lifecycle]

    private var title: String?
    /// Set before the dialog is made. 在對話框建立之前設定。
    var message: String?
    private var buttons: [String]?
    /// Runs with the index of the button pressed, after the fragment is dismissed.
    /// 在 fragment 關閉之後，以所按按鈕的索引執行。
    var responseHandler: ((Int) -> Void)?

    // The views of the dialog that is up, cleared when its view is destroyed.
    // 目前顯示中的 dialog 的 view,在其 view 銷毀時清掉。
    private var titleView: AndroidKit.TextView?
    private var buttonContainer: AndroidKit.LinearLayout?
    private var fragmentReference: JavaWeakReference?

    // android.widget.LinearLayout and android.view.Gravity values (stable since API 1).
    // LinearLayout 與 Gravity 的值(自 API 1 起不變)。
    private static let horizontal: Int32 = 0
    private static let vertical: Int32 = 1
    private static let gravityStartTop: Int32 = 0x0080_0003 | 0x30
    private static let gravityEnd: Int32 = 0x0080_0005
    private static let matchParent: Int32 = -1
    private static let wrapContent: Int32 = -2

    func update(title: String, buttons: [String]) {
        self.title = title
        titleView?.setText(javaCharSequence(title, environment: titleView?.javaEnvironment))
        self.buttons = buttons
        setButtons()
    }

    func createDialog(_ fragment: SwiftDialogFragment, savedInstanceState: AndroidOS.Bundle?) -> AndroidKit.Dialog? {
        let environment = fragment.javaEnvironment
        fragmentReference = JavaWeakReference(fragment, environment: environment)
        let context = fragment.getContext()
        let rootView = AndroidKit.LinearLayout(context, environment: environment)
        rootView.setOrientation(Self.vertical)

        // swiftlint:disable force_try
        let titleStyle = try! JavaClass<AndroidR.R.style>(environment: environment)
            .TextAppearance_DeviceDefault_DialogWindowTitle
        let titleView = StyledTextView(context, nil, 0, titleStyle, environment: environment)
            .as(AndroidKit.TextView.self)!
        let titleLayoutParams = AndroidKit.LinearLayout.LayoutParams(
            Self.matchParent,
            Self.wrapContent,
            0,
            environment: environment
        )
        let typedValue = try! JavaClass<AndroidKit.TypedValue>(environment: environment)
        // swiftlint:enable force_try
        let paddingAmount = Int32(
            typedValue.applyDimension(
                typedValue.COMPLEX_UNIT_DIP,
                16,
                context?.getResources().getDisplayMetrics()
            )
        )
        titleLayoutParams.setMargins(paddingAmount, paddingAmount, paddingAmount, 0)
        titleView.setLayoutParams(titleLayoutParams.as(AndroidKit.ViewGroup.LayoutParams.self))
        titleView.setGravity(Self.gravityStartTop)
        if let title {
            titleView.setText(javaCharSequence(title, environment: titleView.javaEnvironment))
        }
        self.titleView = titleView
        rootView.addView(titleView)
        if let message {
            let messageView = AndroidKit.TextView(context, environment: environment)
            let layoutParams = AndroidKit.LinearLayout.LayoutParams(
                Self.matchParent, Self.wrapContent, 0, environment: environment
            )
            layoutParams.setMargins(paddingAmount, paddingAmount / 2, paddingAmount, 0)
            messageView.setLayoutParams(layoutParams.as(AndroidKit.ViewGroup.LayoutParams.self))
            messageView.setText(javaCharSequence(message, environment: environment))
            messageView.setTextSize(16)
            rootView.addView(messageView)
        }

        let buttonContainer = AndroidKit.LinearLayout(context, environment: environment)
        buttonContainer.setGravity(Self.gravityEnd)
        self.buttonContainer = buttonContainer
        setButtons()
        rootView.addView(buttonContainer)

        let dialog = AlertDialogBuilder(fragment.getActivity(), environment: environment)
            .setView(rootView)?
            .create()
        dialog?.setCanceledOnTouchOutside(false)
        fragment.setCancelable(false)
        return dialog
    }

    func lifecycle(_ fragment: SwiftDialogFragment, _ event: SwiftDialogFragment.Event, dialog: JavaObject?) {
        if event == .destroyView {
            titleView = nil
            buttonContainer = nil
        }
    }

    private func setButtons() {
        guard let buttons, let buttonContainer else { return }
        let environment = buttonContainer.javaEnvironment
        buttonContainer.removeAllViews()
        buttonContainer.setOrientation(buttons.count > 3 ? Self.vertical : Self.horizontal)
        let context = buttonContainer.getContext()
        for (index, text) in buttons.enumerated() {
            let button = AndroidKit.Button(context, environment: environment)
            button.setText(javaCharSequence(text, environment: environment))
            button.setBackgroundColor(0)  // 0 = transparent / 透明
            let fragmentReference = fragmentReference
            button.setOnClickListener(
                SwiftCallback.clickListener(environment: environment) { [weak self] in
                    fragmentReference?.get()?.as(SwiftDialogFragment.self)?.dismiss()
                    self?.responseHandler?(index)
                }
            )
            buttonContainer.addView(button)
        }
    }
}
