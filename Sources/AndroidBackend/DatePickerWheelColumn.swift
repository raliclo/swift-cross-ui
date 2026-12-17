import AndroidGraphics
import AndroidKit
import Foundation
import SwiftJava

// swiftlint:disable force_try

/// The rows of a wheel column: how many, and the text of row `i`, made when the row is
/// first drawn. The Kotlin column held a `List<String>` built up front; a year column of
/// 1...9999 or the date-and-time wheel's six years of days would be thousands of JNI
/// calls to build here, and only about eleven rows are ever drawn.
/// 一個滾輪欄的列：有幾列，以及第 i 列的文字(第一次畫到時才產生)。Kotlin 的欄位事先建好 `List<String>`;在這裡，
/// 1...9999 的年欄或「日期＋時間」滾輪六年份的日，要建好得花上千次 JNI 呼叫，而實際畫到的只有大約十一列。
struct WheelItems {
    let count: Int
    let text: (Int) -> String

    init(count: Int, text: @escaping (Int) -> String) {
        self.count = count
        self.text = text
    }

    init(_ strings: [String]) {
        count = strings.count
        text = { strings[$0] }
    }

    static var empty: WheelItems { WheelItems(count: 0) { _ in "" } }
}

enum WheelAlign {
    case left, center, right
}

/// One column of UIDatePicker's wheel, to measurements from UIKitBackend (P41, 2026-10-10):
/// rows on a cylinder of radius 100 at 18.2 degrees apart -- so 31, 59 and 78 from the
/// middle -- seven showing in 216 and an eighth pair just entering; the middle row 23 in the
/// label colour, the others 20.5 in grey (164, then 204 at the third and 238 at the
/// fourth). A column that `wraps` goes round, as UIKit's months, days, hours and minutes
/// do. The framework's NumberPicker shows three flat rows between two blue rules.
///
/// A `SwiftView` driven by this object since 2026-12-17; it was `WheelColumn.kt`, and the
/// drawing, the drag, the fling and the tap are the same steps. The settle is still a
/// `ValueAnimator`, so the emulator's animator scale (0 on CI) applies to it as before.
///
/// UIDatePicker 滾輪的一欄，尺寸取自 UIKitBackend(P41,2026-10-10):列排在半徑 100 的圓柱上、相隔 18.2 度
/// (距中央 31、59、78),216 內顯示七列，第八對剛要進來；中央列 23、標籤色，其餘 20.5、灰色(164,第三列 204、
/// 第四列 238)。`wraps` 的欄會循環，如同 UIKit 的月、日、時、分。框架的 NumberPicker 是兩條藍線之間三列平的。
/// 自 2026-12-17 起是由這個物件驅動的 `SwiftView`;之前是 `WheelColumn.kt`,繪製、拖曳、甩動與點按的步驟相同。
/// 停靠仍是 `ValueAnimator`,所以模擬器的 animator 倍率(CI 上為 0)照舊作用在它上面。
final class WheelColumnHooks: SwiftViewHooks {
    let hooks: SwiftHooks = [.onDraw, .touch]

    var items: WheelItems = .empty {
        didSet {
            cache.removeAll()
            if index > items.count - 1 { index = max(items.count - 1, 0) }
            invalidate()
        }
    }

    var index: Int = 0 {
        didSet {
            if !dragging && animator == nil { position = Float(index) }
            invalidate()
        }
    }

    var onChange: ((Int) -> Void)?
    var align: WheelAlign = .center

    /// Where the text is anchored, in dp from the column's left. 文字的錨點，距欄左緣的 dp。
    var anchor: Float = 0

    /// Whether the last row is followed by the first. 最後一列之後是否接第一列。
    var wraps = false

    var foreground: Int32 = PickerColor.black {
        didSet { invalidate() }
    }

    private(set) var weakView: WeakPickerView?
    private var cache: [Int: String] = [:]
    private var position: Float = 0
    private var dragging = false
    private var lastY: Float = 0
    private var downY: Float = 0
    private var travelled: Float = 0
    private var animator: DatePickerValueAnimator?
    /// Which animation `animator` is; the Kotlin compared the two objects (`animator !== animation`).
    /// `animator` 是哪一個動畫;Kotlin 是比較兩個物件(`animator !== animation`)。
    private var animationID = 0
    private var tracker: AndroidView.VelocityTracker?
    private let density: Float
    private let paint: AndroidGraphics.Paint
    private let step = 18.2 / 180.0 * Double.pi
    private let radius: Float = 100
    private lazy var alignments: [WheelAlign: AndroidGraphics.Paint.Align] = {
        let align = try! JavaClass<AndroidGraphics.Paint.Align>()
        return [.left: align.LEFT!, .center: align.CENTER!, .right: align.RIGHT!]
    }()
    private lazy var defaultTypeface: AndroidGraphics.Typeface = try! JavaClass<AndroidGraphics.Typeface>().DEFAULT!
    /// `-(descent + ascent)` by text size; the typeface is always the default one.
    /// 依字級記下的 `-(descent + ascent)`;字型一律是預設字型。
    private var centring: [Float: Float] = [:]

    init(density: Float, environment: JNIEnvironment? = nil) {
        self.density = density
        // Paint.ANTI_ALIAS_FLAG is 1. / Paint.ANTI_ALIAS_FLAG 為 1。
        paint = AndroidGraphics.Paint(1, environment: environment)
    }

    /// The column view, made with this object as its hooks. 以此物件為 hooks 建立的欄位 view。
    func makeView(_ context: AndroidKit.Context?, environment: JNIEnvironment? = nil) -> SwiftView {
        let view = SwiftView(context, hooks: self, environment: environment)
        weakView = WeakPickerView(view)
        return view
    }

    var view: AndroidKit.View? { weakView?.view }

    private func invalidate() {
        view?.invalidate()
    }

    private func item(_ row: Int) -> String? {
        if items.count == 0 { return nil }
        let index: Int
        if wraps {
            index = floorMod(row, items.count)
        } else {
            guard row >= 0, row < items.count else { return nil }
            index = row
        }
        if let text = cache[index] { return text }
        let text = items.text(index)
        cache[index] = text
        return text
    }

    func onDraw(_ view: SwiftView, canvas: AndroidGraphics.Canvas) {
        view.superOnDraw(canvas)
        if items.count == 0 { return }
        let centreY = Float(view.getHeight()) / 2
        let nearest = javaRound(position)
        _ = paint.setTypeface(defaultTypeface)
        paint.setTextAlign(alignments[align])
        let light = PickerColor.isLight(foreground)
        let middle =
            light
            ? PickerColor.rgb(
                PickerColor.red(foreground) * 230 / 255,
                PickerColor.green(foreground) * 230 / 255,
                PickerColor.blue(foreground) * 232 / 255
            )
            : foreground
        let enabled = view.isEnabled()
        for row in (nearest - 5)...(nearest + 5) {
            guard let text = item(row) else { continue }
            let distance = Float(row) - position
            let angle = Double(distance) * step
            if abs(angle) > 80.0 / 180.0 * Double.pi { continue }
            let away = abs(distance)
            let near = min(away, 1)
            // Label colour in the middle; 164 grey beside it, 204 at the third row and
            // 238 at the fourth (on dark: their complements).
            // 中央是標籤色；旁邊 164 灰，第三列 204、第四列 238(深色時取補色)。
            let shade = 164 + 40 * min(max(away - 2, 0), 1) + 34 * min(max(away - 3, 0), 1)
            // On dark the complement, less 4 as UIKit's measure (87 beside the middle), and the
            // middle row is the label colour at (230, 230, 232) of 255. 深色時取補色再減 4(中央旁是 87),中央列是標籤色的 (230, 230, 232)/255。
            let grey = light ? 251 - javaRound(shade) : javaRound(shade)
            let red = PickerColor.red(middle) + javaRound(Float(grey - PickerColor.red(middle)) * near)
            let green = PickerColor.green(middle) + javaRound(Float(grey - PickerColor.green(middle)) * near)
            let blue = PickerColor.blue(middle) + javaRound(Float(grey - PickerColor.blue(middle)) * near)
            paint.setColor(PickerColor.rgb(red, green, blue))
            paint.setAlpha(enabled ? 255 : 77)
            let size = (23 - 2.5 * near) * density
            paint.setTextSize(size)
            let save = canvas.save()
            canvas.translate(anchor * density, centreY + Float(Double(radius) * sin(angle)) * density)
            canvas.scale(1, Float(cos(angle)))
            canvas.drawText(text, 0, centringOffset(size) / 2, paint)
            canvas.restoreToCount(save)
        }
    }

    private func centringOffset(_ size: Float) -> Float {
        if let known = centring[size] { return known }
        let offset = -(paint.descent() + paint.ascent())
        centring[size] = offset
        return offset
    }

    private func settle(_ target: Int) {
        let last = max(items.count - 1, 0)
        let end = wraps ? target : min(max(target, 0), last)
        // Cancelling runs the old animation's end below while it is still `animator`, as in
        // the Kotlin, so it lands on its own target first.
        // 取消會在舊動畫仍是 `animator` 時執行下方的結束處理，與 Kotlin 相同，所以它先停在自己的目標上。
        let previous = animator
        previous?.cancel()
        let animation = try! JavaClass<DatePickerValueAnimator>().ofFloat([position, Float(end)])!
        _ = animation.setDuration(min(Int64(120 + 60 * abs(Float(end) - position)), 900))
        animation.setInterpolator(AndroidView.DecelerateInterpolator(1.6).as(DatePickerTimeInterpolator.self))
        animationID += 1
        let id = animationID
        let listener = SwiftCallback { [weak self] event, args in
            guard let self else { return nil }
            if event == .animationUpdate {
                let animator = (args.first ?? nil)?.as(DatePickerValueAnimator.self)
                if let value = animator?.getAnimatedValue()?.as(JavaFloat.self) {
                    self.position = value.floatValue()
                    self.invalidate()
                }
            } else if event == .animationEnd {
                self.animationEnded(id: id, end: end)
            }
            return nil
        }
        animation.addUpdateListener(listener.as(DatePickerAnimatorUpdateListener.self))
        animation.addListener(listener.as(DatePickerAnimatorListener.self))
        animator = animation
        animation.start()
    }

    private func animationEnded(id: Int, end: Int) {
        guard animator != nil, id == animationID else { return }
        animator = nil
        let landed = wraps ? floorMod(end, max(items.count, 1)) : end
        position = Float(landed)
        if landed != index {
            index = landed
            onChange?(landed)
        }
        invalidate()
    }

    func touchEvent(_ view: SwiftView, _ event: AndroidView.MotionEvent) -> Bool {
        if !view.isEnabled() || items.count == 0 { return false }
        let rowHeight = 31.3 * density
        // MotionEvent.ACTION_DOWN 0, UP 1, MOVE 2, CANCEL 3, fixed since API 1.
        // MotionEvent.ACTION_DOWN 0、UP 1、MOVE 2、CANCEL 3,自 API 1 起固定。
        let action = event.getActionMasked()
        switch action {
            case 0:
                if let running = animator {
                    animator = nil
                    running.cancel()
                }
                dragging = true
                lastY = event.getY()
                downY = lastY
                travelled = 0
                let newTracker = try! JavaClass<AndroidView.VelocityTracker>().obtain()!
                newTracker.addMovement(event)
                tracker = newTracker
                view.getParent()?.requestDisallowInterceptTouchEvent(true)
            case 2:
                tracker?.addMovement(event)
                let y = event.getY()
                travelled += abs(y - lastY)
                position -= (y - lastY) / rowHeight
                if !wraps { position = min(max(position, -0.4), Float(items.count) - 0.6) }
                lastY = y
                invalidate()
            case 1, 3:
                dragging = false
                let moved = tracker
                moved?.addMovement(event)
                moved?.computeCurrentVelocity(1000)
                let velocity = moved?.getYVelocity() ?? 0
                moved?.recycle()
                tracker = nil
                let slop = try! JavaClass<AndroidView.ViewConfiguration>().get(view.getContext())!.getScaledTouchSlop()
                if action == 1 && travelled < Float(slop) {
                    // A tap on a row brings that row to the middle, as UIKit's does.
                    // 點某一列會把那一列帶到中央，與 UIKit 相同。
                    let offset = min(max((downY - Float(view.getHeight()) / 2) / density / radius, -0.98), 0.98)
                    settle(javaRound(Double(position) + asin(Double(offset)) / step))
                } else {
                    // A fifth of a second of the release speed, in rows.
                    // 放開時速度的五分之一秒，以列計。
                    settle(javaRound(position - velocity * 0.2 / rowHeight))
                }
            default:
                break
        }
        return true
    }
}

// swiftlint:enable force_try
