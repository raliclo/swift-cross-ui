import AndroidKit
import SwiftJava

/// The popover object of `BackendFeatures.Popovers` on Android: a `CustomPopupWindow` and the
/// three things `PopupWindow` does not have, which lived in `CustomPopupWindow.kt` until
/// 2026-12-17 and are here now with the same arithmetic.
///
/// 1. **The preference.** #109 sets a side on the popover object before the popover is shown, and
///    `PopupWindow` -- unlike `GtkPopover.position` or `Flyout.placement` -- has no property for a
///    placement at all: the side is decided by the arguments to `showAsDropDown`, which are spent
///    at presentation time. So it is kept here (`preferredEdge`).
/// 2. **The tail.** A `PopupWindow` is a plain window with a background drawable, and Android
///    draws no arrow on one. GTK, AppKit and UIKit all draw one, and it is the thing that says
///    WHICH control a panel belongs to when two are open near each other. So it is drawn
///    (`PopoverBackground` in `CustomPopupWindow.kt`, sized here).
/// 3. **The fit.** `showAsDropDown` shifts a popup that does not fit, which is not the same as
///    moving it to the other side of the anchor: a panel taller than the room below gets pushed up
///    until it clears the screen edge, which can leave it covering the very control it was opened
///    from. UIKitBackend measures the room and asks for the opposite side instead; `resolveEdge`
///    does the same measurement so the two answer alike.
///
/// The edges are numbered 0 platform, 1 top, 2 bottom, 3 leading, 4 trailing;
/// `AndroidBackend+Popover.swift` is the only place that converts them to ``SwiftCrossUI/Edge``.
///
/// Android 上 `BackendFeatures.Popovers` 的 popover 物件：一個 `CustomPopupWindow`,加上 `PopupWindow` 沒有的三樣東西；
/// 2026-12-17 之前它們在 `CustomPopupWindow.kt`,現在以相同的算術放在這裡。1. **偏好**:#109 在 popover 顯示之前把某一側
/// 設在 popover 物件上，而 `PopupWindow`——不同於 `GtkPopover.position` 或 `Flyout.placement`——根本沒有表示位置的屬性：
/// 那一側由 `showAsDropDown` 的引數決定，要到呈現時才花掉，所以存在這裡(`preferredEdge`)。2. **尾巴**:`PopupWindow`
/// 是帶背景 drawable 的普通視窗,Android 不會在上面畫箭頭;GTK、AppKit 與 UIKit 都會畫，而當兩塊面板開在附近時，正是它說出
/// 面板屬於哪個控制項。因此畫出來(`CustomPopupWindow.kt` 的 `PopoverBackground`,尺寸在這裡決定)。3. **放不放得下**:
/// `showAsDropDown` 會把放不下的 popup 推進畫面，那不等於移到錨點另一側：比下方空間高的面板會被往上推到離開螢幕邊緣，
/// 可能蓋住開啟它的控制項。UIKitBackend 量出空間、改要相反的一側;`resolveEdge` 做同一個量測，讓兩者答得一樣。
/// 邊的編號:0 平台、1 上、2 下、3 前緣、4 後緣；只有 `AndroidBackend+Popover.swift` 把它們轉成 ``SwiftCrossUI/Edge``。
public final class AndroidPopover {
    static let edgePlatform: Int32 = 0
    static let edgeTop: Int32 = 1
    static let edgeBottom: Int32 = 2
    static let edgeLeading: Int32 = 3
    static let edgeTrailing: Int32 = 4

    let popup: CustomPopupWindow
    var preferredEdge: Int32 = AndroidPopover.edgePlatform
    /// The panel's own colour, so the tail is the same colour as the panel; nil for the theme's.
    /// 面板自己的顏色，讓尾巴與面板同色;nil 表示主題的顏色。
    var panelColor: Int32?

    private let activity: AndroidKit.Activity

    init(activity: AndroidKit.Activity, environment: JNIEnvironment? = nil) {
        self.activity = activity
        popup = CustomPopupWindow(activity, environment: environment)
    }

    private func dp(_ value: Float) -> Int32 {
        // swiftlint:disable:next force_try
        let typedValue = try! JavaClass<AndroidKit.TypedValue>(environment: popup.javaEnvironment)
        return Int32(
            typedValue.applyDimension(
                typedValue.COMPLEX_UNIT_DIP,
                value,
                activity.getResources().getDisplayMetrics()
            )
        )
    }

    /// The theme's `android.R.attr.colorBackground`, white when it has none.
    /// 主題的 `android.R.attr.colorBackground`,沒有時為白色。
    private func themeBackground() -> Int32 {
        let environment = popup.javaEnvironment
        let value = AndroidKit.TypedValue(environment: environment)
        // swiftlint:disable:next force_try
        let colorBackground = try! JavaClass<AndroidR.R.attr>(environment: environment).colorBackground
        let found = activity.getTheme().resolveAttribute(colorBackground, value, true)
        return found ? value.data : Int32(bitPattern: 0xFFFF_FFFF)
    }

    private var resolvedPanelColor: Int32 {
        panelColor ?? themeBackground()
    }

    /// `value` clamped to `low...high`, as Kotlin's coerceIn; when `high < low` it gives `high`
    /// rather than throwing as coerceIn did. 與 Kotlin 的 coerceIn 相同地夾住；`high < low` 時給 `high`,而不像 coerceIn 丟例外。
    private static func clamp(_ value: Int32, _ low: Int32, _ high: Int32) -> Int32 {
        min(max(value, low), high)
    }

    /// The side the panel will actually be placed on: the requested side when the panel fits
    /// there, the opposite side when it does not and the opposite one has room, and the requested
    /// side when neither does -- at which point the platform's own shifting is the floor, exactly
    /// as UIKit's shrinking is on the other one.
    /// 面板實際會放的那一側：放得下時是被要求的一側；放不下而相反一側放得下時是相反一側；兩側都放不下時仍是被要求的一側——
    /// 那時平台自己的推移就是底線，正如 UIKit 的縮小。
    func resolveEdge(anchor: AndroidKit.View, requested: Int32, arrowPx: Int32) -> Int32 {
        if requested == Self.edgePlatform { return Self.edgePlatform }

        let location = popup.locationOnScreen(anchor)
        let root = anchor.getRootView()!
        let insets = root.getRootWindowInsets()
        let top = insets?.getSystemWindowInsetTop() ?? 0
        let bottom = insets?.getSystemWindowInsetBottom() ?? 0

        let neededHeight = popup.getHeight() + arrowPx
        let neededWidth = popup.getWidth() + arrowPx
        let roomAbove = location[1] - top
        let roomBelow = root.getHeight() - bottom - (location[1] + anchor.getHeight())
        let roomLeading = location[0]
        let roomTrailing = root.getWidth() - (location[0] + anchor.getWidth())

        switch requested {
            case Self.edgeTop:
                return roomAbove < neededHeight && roomBelow >= neededHeight ? Self.edgeBottom : Self.edgeTop
            case Self.edgeBottom:
                return roomBelow < neededHeight && roomAbove >= neededHeight ? Self.edgeTop : Self.edgeBottom
            default:
                let preferred = requested == Self.edgeLeading ? roomLeading : roomTrailing
                let other = requested == Self.edgeLeading ? roomTrailing : roomLeading
                if preferred >= neededWidth { return requested }
                if other >= neededWidth {
                    return requested == Self.edgeLeading ? Self.edgeTrailing : Self.edgeLeading
                }
                // Neither side has room: above or below, whichever fits. Without this the panel
                // was clamped on screen over the very button it belongs to -- P50's first button
                // is 280 of 411 points wide (2026-10-04). UIKit's popover makes the same choice.
                // 兩側都放不下：改放上方或下方，看哪邊放得下。少了這一段，面板會被夾在畫面內、蓋住它所屬的那顆按鈕——P50
                // 第一顆按鈕寬 280 點、畫面 411 點(2026-10-04)。UIKit 的 popover 也是這樣選。
                return roomAbove >= neededHeight ? Self.edgeTop : Self.edgeBottom
        }
    }

    /// Puts the tail on the side facing the anchor and makes room for it. The popup grows by the
    /// tail's height on that axis, so the panel itself keeps the size the framework measured: a
    /// tail drawn inside the panel would eat a line of its content.
    /// 把尾巴放在面向錨點的那一側並為它騰出空間。popup 在該軸上長出尾巴的高度，讓面板本身維持框架量出的尺寸：畫在面板
    /// 之內的尾巴會吃掉一行內容。
    func applyArrow(edge: Int32, arrowPx: Int32, anchorWidthPx: Int32, anchorHeightPx: Int32) {
        let environment = popup.javaEnvironment
        if edge == Self.edgePlatform || arrowPx <= 0 {
            // A panel without an arrow, never no panel. A null background would make the
            // PopupWindow transparent: the default popover -- no preferred arrow edge, which is
            // what most code asks for -- would draw its text straight over the page beneath it
            // (P49 on Android).
            // 沒有箭頭的面板，而不是沒有面板。背景設為 null 時 PopupWindow 是透明的：預設的 popover(未指定箭頭方向，也是
            // 多數程式碼的寫法)會把文字直接畫在下方頁面上(Android 上的 P49)。
            let background = AndroidKit.GradientDrawable(environment: environment)
            background.setShape(0)  // GradientDrawable.RECTANGLE
            background.setCornerRadius(Float(dp(12)))
            background.setColor(resolvedPanelColor)
            popup.setBackgroundDrawable(background)
            popup.setElevation(Float(dp(8)))
            return
        }
        popup.setElevation(Float(dp(8)))

        let corner = dp(12)
        let horizontal = edge == Self.edgeLeading || edge == Self.edgeTrailing
        let panelWidth = popup.getWidth()
        let panelHeight = popup.getHeight()

        // Along the tail's own side, pointing at the middle of the anchor. `showAsDropDown` aligns
        // the popup's leading edge with the anchor's, so the anchor's middle is half its width
        // into the panel -- clamped so the tail never runs into a rounded corner.
        // 沿著尾巴自己那一側，指向錨點的中央。`showAsDropDown` 把 popup 的前緣對齊錨點的前緣，所以錨點的中央落在面板內
        // 它自己寬度的一半處——並夾住，讓尾巴不會撞進圓角。
        let along =
            horizontal
            ? Self.clamp(anchorHeightPx / 2, corner + arrowPx, panelHeight - corner - arrowPx)
            : Self.clamp(anchorWidthPx / 2, corner + arrowPx, panelWidth - corner - arrowPx)

        popup.setBackgroundDrawable(
            PopoverBackground(edge, resolvedPanelColor, arrowPx, Float(corner), along, environment: environment)
        )

        if horizontal {
            popup.setWidth(panelWidth + arrowPx)
        } else {
            popup.setHeight(panelHeight + arrowPx)
        }
    }

    /// Shows the panel beside `anchor` -- leading or trailing -- centred on it vertically and kept
    /// on screen, with the arrow pointing at the anchor's centre wherever the panel ended up.
    /// `showAsDropDown(anchor, anchorWidth, -anchorHeight)` would top-align the panel with the
    /// anchor, and when it did not fit Android would move it up on its own while the arrow stayed
    /// where the top-aligned layout put it: P50's trailing panel sat above its button with the
    /// arrow pointing at nothing. Here the position is computed and clamped first and the arrow
    /// follows it.
    /// 把面板顯示在 `anchor` 旁(前緣或後緣),與它垂直置中並保持在畫面內，箭頭指向 anchor 的中心——不論面板最後落在哪裡。
    /// `showAsDropDown(anchor, anchorWidth, -anchorHeight)` 會讓面板與 anchor 頂端對齊，放不下時 Android 自己把它往上推，
    /// 而箭頭仍停在頂端對齊時的位置:P50 的 trailing 面板跑到按鈕上方，箭頭什麼也沒指到。這裡先算出並夾住位置，箭頭再跟著它。
    func showBeside(anchor: AndroidKit.View, edge: Int32, arrowPx: Int32) {
        let environment = popup.javaEnvironment
        let location = popup.locationOnScreen(anchor)
        // getWindowVisibleDisplayFrame fills a Rect object, which Swift reads back after the call.
        // getWindowVisibleDisplayFrame 填入一個 Rect 物件，呼叫後 Swift 讀回它。
        let frame = AndroidKit.Rect(environment: environment)
        anchor.getWindowVisibleDisplayFrame(frame)
        let panelWidth = popup.getWidth()
        let panelHeight = popup.getHeight()
        let anchorCentreY = location[1] + anchor.getHeight() / 2

        let x = Self.clamp(
            edge == Self.edgeLeading ? location[0] - panelWidth : location[0] + anchor.getWidth(),
            frame.left,
            max(frame.left, frame.right - panelWidth)
        )
        let y = Self.clamp(
            anchorCentreY - panelHeight / 2,
            frame.top,
            max(frame.top, frame.bottom - panelHeight)
        )

        let corner = dp(12)
        let along = Self.clamp(
            anchorCentreY - y,
            corner + arrowPx,
            max(corner + arrowPx, panelHeight - corner - arrowPx)
        )
        popup.setBackgroundDrawable(
            PopoverBackground(edge, resolvedPanelColor, arrowPx, Float(corner), along, environment: environment)
        )
        popup.showAtLocation(anchor, 0, x, y)  // Gravity.NO_GRAVITY
        if let root = popup.as(PopupWindowContent.self)?.getContentView()?.getRootView() {
            // swiftlint:disable:next force_try
            try! JavaClass<FrontWindows>(environment: environment).add(root)
        }
    }
}

/// The Swift side of `Kotlin/CustomPopupWindow.kt`. `Kotlin/CustomPopupWindow.kt` 的 Swift 側。
@JavaClass(
    "dev.swiftcrossui.androidbackend.CustomPopupWindow",
    extends: AndroidKit.PopupWindow.self
)
class CustomPopupWindow: AndroidKit.PopupWindow {
    @JavaMethod
    @_nonoverride convenience init(
        _ activity: AndroidKit.Activity?,
        environment: JNIEnvironment? = nil
    )

    @JavaMethod
    func locationOnScreen(_ view: AndroidKit.View?) -> [Int32]
}

/// The Swift side of `PopoverBackground` in `Kotlin/CustomPopupWindow.kt`.
/// `Kotlin/CustomPopupWindow.kt` 中 `PopoverBackground` 的 Swift 側。
@JavaClass(
    "dev.swiftcrossui.androidbackend.PopoverBackground",
    extends: AndroidKit.Drawable.self
)
class PopoverBackground: AndroidKit.Drawable {
    @JavaMethod
    @_nonoverride convenience init(
        _ edge: Int32,
        _ color: Int32,
        _ arrow: Int32,
        _ corner: Float,
        _ along: Int32,
        environment: JNIEnvironment? = nil
    )
}
