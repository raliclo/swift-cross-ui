import AndroidKit
import SwiftJava

/// The sheet object of `BackendFeatures.Sheets` on Android: a `SwiftDialogFragment` whose dialog is
/// a Material `BottomSheetDialog`, driven by `SheetHooks`. It was `Kotlin/CustomSheet.kt` (a
/// `BottomSheetDialogFragment`) until 2026-12-17. `BottomSheetDialogFragment` adds two things to
/// the AppCompat dialog fragment: `onCreateDialog` returns `BottomSheetDialog(context, theme)`,
/// which `createDialog` does here, and a dismissal that animates when `dismissWithAnimation` is
/// set, which this backend never set. So the fragment is the same as before.
///
/// Android 上 `BackendFeatures.Sheets` 的 sheet 物件：一個 dialog 為 Material `BottomSheetDialog`、由 `SheetHooks` 驅動的
/// `SwiftDialogFragment`。2026-12-17 之前它是 `Kotlin/CustomSheet.kt`(一個 `BottomSheetDialogFragment`)。
/// `BottomSheetDialogFragment` 在 AppCompat dialog fragment 上只多兩件事:`onCreateDialog` 回傳
/// `BottomSheetDialog(context, theme)`(此處由 `createDialog` 做),以及設定 `dismissWithAnimation` 時帶動畫的關閉——本
/// backend 從未設定。所以 fragment 與以往相同。
public final class AndroidSheet {
    let fragment: SwiftDialogFragment
    let hooks: SheetHooks

    init(content: AndroidKit.View, environment: JNIEnvironment? = nil) {
        hooks = SheetHooks(content: content, environment: environment)
        fragment = SwiftDialogFragment(hooks: hooks, environment: environment)
    }
}

/// A Material bottom sheet with SwiftCrossUI's presentation options: detents, corner radius and the
/// drag indicator.
///
/// Material can set a corner radius at run time: the sheet's background is a MaterialShapeDrawable
/// that can be replaced with any corner size. The bottom-sheet frame is as tall as the largest
/// detent, so the background does not stop short when the sheet is taller than its contents.
///
/// Detents map onto BottomSheetBehavior's resting states, which are at most three: collapsed
/// (peekHeight), half-expanded (halfExpandedRatio) and expanded (expandedOffset). Up to three
/// heights in dp arrive, smallest first; AndroidBackend+Sheets.swift picks the smallest, the
/// largest and one between when there are more.
///
/// 帶有 SwiftCrossUI 呈現選項(detents、圓角與拖曳指示器)的 Material bottom sheet。Material 可以在執行期設定圓角:sheet 的
/// 背景是可換成任何圓角的 MaterialShapeDrawable。bottom-sheet 框架與最高的 detent 一樣高，因此 sheet 比內容高時背景不會短
/// 一截。detents 對應到 BottomSheetBehavior 的停靠狀態，最多三個:collapsed(peekHeight)、half-expanded
/// (halfExpandedRatio)與 expanded(expandedOffset)。送來最多三個 dp 高度，由小到大；更多時由 AndroidBackend+Sheets.swift
/// 取最小、最大與中間一個。
final class SheetHooks: SwiftDialogFragmentHooks {
    private static let baseHooks: SwiftDialogFragment.Hooks = [.createDialog, .lifecycle, .dismiss]
    let hooks: SwiftDialogFragment.Hooks = SheetHooks.baseHooks

    /// The sheet's content until its view is destroyed; read by `size(ofSheet:)` before showing.
    /// sheet 的內容，直到其 view 銷毀；`size(ofSheet:)` 在顯示前讀它。
    private(set) var content: AndroidKit.View?
    var onDismiss: (() -> Void)?

    private var backgroundColor: Int32 = 0
    private var isDismissable = false
    private var cornerRadiusDp: Float = -1
    private var detentsDp: [Float] = []
    private var showsDragHandle = false
    private var fillsWindow = false
    // Material's own cap, read once before it is lifted, so a sheet that stops filling gets it
    // back (640 dp on swift-cross-ui-tablet36).
    // Material 自己的上限，在拿掉之前讀一次，讓不再填滿的 sheet 能拿回它(swift-cross-ui-tablet36 上是 640 dp)。
    private var materialMaxWidth: Int32?

    private var root: AndroidKit.ViewGroup?
    private var dragHandle: AndroidKit.View?
    private var fragmentReference: JavaWeakReference?
    /// Set once the dismiss handler has run, so a dismissal is reported once.
    /// dismiss handler 執行過後設定，讓一次關閉只回報一次。
    private var dismissReported = false

    // android.view.ViewGroup.LayoutParams, android.view.View and LinearLayout values (stable since
    // API 1); CornerFamily.ROUNDED from Material. 平台與 Material 的常數值。
    private static let matchParent: Int32 = -1
    private static let wrapContent: Int32 = -2
    private static let visible: Int32 = 0
    private static let gone: Int32 = 8
    private static let vertical: Int32 = 1
    private static let gravityCenterHorizontal: Int32 = 0x01
    private static let cornerFamilyRounded: Int32 = 0
    // BottomSheetBehavior.STATE_EXPANDED and STATE_COLLAPSED. BottomSheetBehavior 的兩個狀態值。
    private static let stateExpanded: Int32 = 3
    private static let stateCollapsed: Int32 = 4

    init(content: AndroidKit.View, environment: JNIEnvironment?) {
        self.content = content
        let layoutParams = AndroidKit.LinearLayout.LayoutParams(
            Self.wrapContent,
            Self.wrapContent,
            environment: environment
        )
        layoutParams.gravity = Self.gravityCenterHorizontal
        content.setLayoutParams(layoutParams.as(AndroidKit.ViewGroup.LayoutParams.self))
    }

    // ---- Back (BackendFeatures.SheetBackNavigation) / 返回

    /// Back while the sheet is in front pops a NavigationStack in it. The fragment's Back callback
    /// is on the dialog's own OnBackPressedDispatcher and is enabled (the `.back` bit) only while
    /// there is a handler; disabled, Back reaches the dialog's own handling, which cancels the sheet
    /// only when it is dismissable, as before. A handler that pops nothing lets this Back through:
    /// the callback is disabled and Back dispatched again on the dialog, as
    /// ScuiBackNavigation.dispatch did for CustomSheet.
    /// sheet 在前景時的返回彈出其中的 NavigationStack。fragment 的返回 callback 掛在 dialog 自己的 OnBackPressedDispatcher
    /// 上，只在有 handler 時啟用(`.back` 位元);停用時返回抵達 dialog 自己的處理，只在 sheet 可關閉時取消它，與以往相同。
    /// 什麼都沒彈出的 handler 讓這次返回通過:callback 停用、在 dialog 上再派送一次返回，與 ScuiBackNavigation.dispatch
    /// 過去為 CustomSheet 做的相同。
    private var backAction: (() -> Bool)?

    func setBackAction(_ action: (() -> Bool)?, fragment: SwiftDialogFragment) {
        backAction = action
        let mask = action == nil ? Self.baseHooks : Self.baseHooks.union(.back)
        fragment.setHooks(mask.rawValue)
    }

    func back(_ fragment: SwiftDialogFragment) {
        guard let action = backAction else { return }
        if action() { return }
        log("nothing to pop; Back passed on")
        fragment.setHooks(Self.baseHooks.rawValue)
        guard let dialog = fragment.getDialog(),
            let decorView = dialog.getWindow()?.getDecorView()
        else { return }
        let dialogReference = JavaWeakReference(dialog, environment: fragment.javaEnvironment)
        let again = SwiftCallback(environment: fragment.javaEnvironment) { event, _ in
            if event == .run {
                dialogReference.get()?.as(ComponentDialog.self)?
                    .getOnBackPressedDispatcher()?.onBackPressed()
            }
            return nil
        }
        _ = decorView.post(again.as(JavaLang.Runnable.self))
    }

    // ---- presentation options / 呈現選項

    func update(
        fragment: SwiftDialogFragment,
        isDismissable: Bool,
        backgroundColor: Int32,
        cornerRadiusDp: Float,
        detentsDp: [Float],
        showsDragHandle: Bool
    ) {
        self.isDismissable = isDismissable
        self.backgroundColor = backgroundColor
        self.cornerRadiusDp = cornerRadiusDp
        self.detentsDp = detentsDp.filter { $0 >= 0 }
        self.showsDragHandle = showsDragHandle
        fragment.getDialog()?.setCancelable(isDismissable)
        apply(fragment)
    }

    /// fullScreenCover: the sheet spans the window's width, past Material's tablet cap (P49 on
    /// swift-cross-ui-tablet36 drew its cover 640 dp wide in the middle of a 1280 dp window,
    /// 2026-10-20). Its height comes from the detent.
    /// fullScreenCover:sheet 橫跨整個視窗寬度，越過 Material 在平板上的上限(2026-10-20,swift-cross-ui-tablet36 上 P49 的
    /// cover 在 1280 dp 的視窗中間只畫了 640 dp 寬)。高度來自 detent。
    func setFillsWindow(_ fillsWindow: Bool, fragment: SwiftDialogFragment) {
        self.fillsWindow = fillsWindow
        apply(fragment)
    }

    func createDialog(_ fragment: SwiftDialogFragment, savedInstanceState: AndroidOS.Bundle?) -> AndroidKit.Dialog? {
        let environment = fragment.javaEnvironment
        fragmentReference = JavaWeakReference(fragment, environment: environment)
        let context = fragment.getContext()
        // What BottomSheetDialogFragment.onCreateDialog returns. BottomSheetDialogFragment.onCreateDialog 回傳的東西。
        let dialog = AndroidKit.BottomSheetDialog(context, fragment.getTheme(), environment: environment)

        if let content {
            let column = AndroidKit.LinearLayout(context, environment: environment)
            column.setOrientation(Self.vertical)
            let handle = AndroidKit.BottomSheetDragHandleView(context, environment: environment)
            column.addView(
                handle,
                AndroidKit.LinearLayout.LayoutParams(Self.matchParent, Self.wrapContent, environment: environment)
                    .as(AndroidKit.ViewGroup.LayoutParams.self)
            )
            column.addView(content)
            dialog.setContentView(column)
            dragHandle = handle
            root = column.getParent()?.as(AndroidKit.ViewGroup.self)
        }

        dialog.setCancelable(isDismissable)
        let fragmentReference = fragmentReference
        let onShow = SwiftCallback(environment: environment) { [weak self] event, _ in
            if event == .dialogShow, let self,
                let fragment = fragmentReference?.get()?.as(SwiftDialogFragment.self)
            {
                self.apply(fragment)
            }
            return nil
        }
        dialog.setOnShowListener(onShow.as(AndroidKit.DialogInterface.OnShowListener.self))
        return dialog
    }

    func lifecycle(_ fragment: SwiftDialogFragment, _ event: SwiftDialogFragment.Event, dialog: JavaObject?) {
        switch event {
            case .start:
                // Registered while shown, so the synthesiser can reach the sheet -- see
                // FrontWindows. The dialog is its Back owner: a BottomSheetDialog sets no
                // view-tree owner on its decor.
                // 顯示期間登記，好讓 synthesiser 碰得到 sheet——見 FrontWindows。dialog 是它的返回 owner:BottomSheetDialog
                // 不在 decor 上設定 view-tree owner。
                guard let shown = fragment.getDialog(),
                    let decorView = shown.getWindow()?.getDecorView()
                else { return }
                // swiftlint:disable:next force_try
                try! JavaClass<FrontWindows>(environment: fragment.javaEnvironment)
                    .add(decorView, shown.as(OnBackPressedDispatcherOwner.self))
            case .stop:
                guard let decorView = fragment.getDialog()?.getWindow()?.getDecorView() else { return }
                // swiftlint:disable:next force_try
                try! JavaClass<FrontWindows>(environment: fragment.javaEnvironment).remove(decorView)
            case .destroyView:
                content = nil
                root = nil
                dragHandle = nil
            case .dismissed:
                // onDismiss, not onCancel: a cancel (back, a tap outside, a swipe) ends in onDismiss
                // too, and so does dismiss() -- the programmatic path (`isPresented = false`), which
                // onCancel never saw, so SwiftUI's `sheet(onDismiss:)` did not run for it (todo.md,
                // "Six divergences", item 1; 2026-10-20). A configuration change dismisses the
                // dialog to rebuild it; that is not the sheet ending.
                // 用 onDismiss 而非 onCancel:取消(返回、點外面、滑掉)最後也會走到 onDismiss,dismiss()——程式關閉
                // (`isPresented = false`)——也是;onCancel 從來看不到後者，所以 SwiftUI 的 `sheet(onDismiss:)` 沒有為它執行
                // (todo.md「六項分歧」第 1 項;2026-10-20)。設定變更會為了重建而關閉 dialog,那不是 sheet 結束。
                if fragment.getActivity()?.isChangingConfigurations() == true || dismissReported { return }
                dismissReported = true
                onDismiss?()
            default:
                break
        }
    }

    private func apply(_ fragment: SwiftDialogFragment) {
        guard let root,
            let dialog = fragment.getDialog()?.as(AndroidKit.BottomSheetDialog.self)
        else { return }
        let environment = fragment.javaEnvironment
        let metrics = root.getResources().getDisplayMetrics()!
        let density = metrics.density

        // The background: one shape with the requested top corners, filled with the colour,
        // instead of a tint over Material's own shape.
        // 背景：一個帶有所要求上方圓角、以該顏色填滿的形狀，而不是在 Material 自己的形狀上加 tint。
        // swiftlint:disable force_try
        var shape = try! JavaClass<ShapeAppearanceModel>(environment: environment).builder()
        if cornerRadiusDp >= 0 {
            shape = shape?.setTopLeftCorner(Self.cornerFamilyRounded, cornerRadiusDp * density)
            shape = shape?.setTopRightCorner(Self.cornerFamilyRounded, cornerRadiusDp * density)
        } else if let current = root.getBackground()?.as(MaterialShapeDrawable.self)?
            .getShapeAppearanceModel()
        {
            shape = shape?.setTopLeftCorner(current.getTopLeftCorner())
            shape = shape?.setTopLeftCornerSize(current.getTopLeftCornerSize())
            shape = shape?.setTopRightCorner(current.getTopRightCorner())
            shape = shape?.setTopRightCornerSize(current.getTopRightCornerSize())
        }
        root.setBackgroundTintList(nil)
        let background = MaterialShapeDrawable(shape?.build(), environment: environment)
        background.setFillColor(
            try! JavaClass<AndroidKit.ColorStateList>(environment: environment).valueOf(backgroundColor)
        )
        // swiftlint:enable force_try
        root.setBackground(background)

        dragHandle?.setVisibility(showsDragHandle ? Self.visible : Self.gone)

        guard let behavior = dialog.getBehavior() else { return }
        if materialMaxWidth == nil { materialMaxWidth = behavior.getMaxWidth() }
        let maxWidth = fillsWindow ? Self.matchParent : materialMaxWidth!
        if behavior.getMaxWidth() != maxWidth {
            behavior.setMaxWidth(maxWidth)
            root.requestLayout()
        }
        let detents = detentsDp.map { Int32($0 * density) }
        if detents.isEmpty {
            // No detents: as tall as the content, Material's default.
            // 沒有 detent:與內容同高，即 Material 的預設。
            let layoutParams = root.getLayoutParams()!
            layoutParams.height = Self.wrapContent
            root.setLayoutParams(layoutParams)
            behavior.setFitToContents(true)
            behavior.setSkipCollapsed(true)
            behavior.setState(Self.stateExpanded)
            return
        }

        let parentHeightValue = root.getParent()?.as(AndroidKit.View.self)?.getHeight() ?? 0
        let parentHeight = parentHeightValue > 0 ? parentHeightValue : metrics.heightPixels
        let largest = min(detents.last!, parentHeight)
        // The frame is as tall as the largest detent, so the background reaches the bottom at
        // every detent rather than stopping under the content.
        // 框架與最高的 detent 等高，讓背景在每個 detent 都延伸到底，而不是停在內容下方。
        let layoutParams = root.getLayoutParams()!
        layoutParams.height = largest
        root.setLayoutParams(layoutParams)

        behavior.setFitToContents(false)
        behavior.setExpandedOffset(parentHeight - largest)
        behavior.setPeekHeight(min(detents.first!, largest))
        behavior.setSkipCollapsed(detents.count == 1)
        func ratio(_ height: Int32) -> Float {
            min(max(Float(height) / Float(parentHeight), 0.01), 0.99)
        }
        if detents.count == 3 {
            behavior.setHalfExpandedRatio(ratio(detents[1]))
        } else {
            // Two detents, or one: no half-expanded stop. A ratio equal to the peek makes the
            // half-expanded state coincide with collapsed.
            // 兩個或一個 detent:沒有半展開的停靠點。比例等於 peek 時，半展開與 collapsed 重合。
            behavior.setHalfExpandedRatio(ratio(detents.first!))
        }
        // Opens at the smallest detent, as UIKit's sheet does. 以最小的 detent 開啟，與 UIKit 的 sheet 相同。
        behavior.setState(detents.count == 1 ? Self.stateExpanded : Self.stateCollapsed)
    }
}

// ---- Material and AndroidX bindings the sheet needs that AndroidKit leaves out.
// ---- sheet 需要、而 AndroidKit 沒有的 Material 與 AndroidX 綁定。

@JavaClass("com.google.android.material.shape.ShapeAppearanceModel")
class ShapeAppearanceModel: JavaObject {
    @JavaMethod
    func getTopLeftCorner() -> CornerTreatment?

    @JavaMethod
    func getTopRightCorner() -> CornerTreatment?

    @JavaMethod
    func getTopLeftCornerSize() -> CornerSize?

    @JavaMethod
    func getTopRightCornerSize() -> CornerSize?
}

extension JavaClass<ShapeAppearanceModel> {
    @JavaStaticMethod
    func builder() -> ShapeAppearanceModelBuilder?
}

@JavaClass("com.google.android.material.shape.ShapeAppearanceModel$Builder")
class ShapeAppearanceModelBuilder: JavaObject {
    @JavaMethod
    func setTopLeftCorner(_ cornerFamily: Int32, _ cornerSize: Float) -> ShapeAppearanceModelBuilder?

    @JavaMethod
    func setTopRightCorner(_ cornerFamily: Int32, _ cornerSize: Float) -> ShapeAppearanceModelBuilder?

    @JavaMethod
    func setTopLeftCorner(_ treatment: CornerTreatment?) -> ShapeAppearanceModelBuilder?

    @JavaMethod
    func setTopRightCorner(_ treatment: CornerTreatment?) -> ShapeAppearanceModelBuilder?

    @JavaMethod
    func setTopLeftCornerSize(_ size: CornerSize?) -> ShapeAppearanceModelBuilder?

    @JavaMethod
    func setTopRightCornerSize(_ size: CornerSize?) -> ShapeAppearanceModelBuilder?

    @JavaMethod
    func build() -> ShapeAppearanceModel?
}

@JavaClass("com.google.android.material.shape.CornerTreatment")
class CornerTreatment: JavaObject {}

@JavaInterface("com.google.android.material.shape.CornerSize")
struct CornerSize {}

@JavaClass(
    "com.google.android.material.shape.MaterialShapeDrawable",
    extends: AndroidKit.Drawable.self
)
class MaterialShapeDrawable: AndroidKit.Drawable {
    @JavaMethod
    @_nonoverride convenience init(_ shapeAppearanceModel: ShapeAppearanceModel?, environment: JNIEnvironment? = nil)

    @JavaMethod
    func getShapeAppearanceModel() -> ShapeAppearanceModel?

    @JavaMethod
    func setFillColor(_ fillColor: AndroidKit.ColorStateList?)
}

@JavaClass("androidx.activity.ComponentDialog")
class ComponentDialog: JavaObject {
    @JavaMethod
    func getOnBackPressedDispatcher() -> OnBackPressedDispatcher?
}

@JavaClass("androidx.activity.OnBackPressedDispatcher")
class OnBackPressedDispatcher: JavaObject {
    @JavaMethod
    func onBackPressed()
}

@JavaInterface("androidx.activity.OnBackPressedDispatcherOwner")
struct OnBackPressedDispatcherOwner {}

/// FrontWindows.kt's registration, for the sheet and the popover.
/// FrontWindows.kt 的登記，給 sheet 與 popover 使用。
extension JavaClass<FrontWindows> {
    @JavaStaticMethod
    func add(_ root: AndroidKit.View?)

    @JavaStaticMethod
    func add(_ root: AndroidKit.View?, _ backOwner: OnBackPressedDispatcherOwner?)

    @JavaStaticMethod
    func remove(_ root: AndroidKit.View?)
}
