import AndroidGraphics
import AndroidKit
import SwiftJava

/// One Material symbol (`MaterialSymbolPaths`), filling the view's shorter side, in one colour.
///
/// It was `MaterialSymbolView` in MaterialSymbols.kt until 2026-12-17; it is now a `SwiftView`
/// driven by this object. Kotlin scaled the outline into the view on every draw; here it is done
/// when the size or the symbol changes, with the same matrix (scale side/960, the box moved down
/// by 960, centred), so a draw is the upcall and one `drawPath`.
///
/// 一個 Material 符號(`MaterialSymbolPaths`),填滿 view 較短的一邊，單一顏色。2026-12-17 之前它是 MaterialSymbols.kt
/// 中的 `MaterialSymbolView`;現在是由這個物件驅動的 `SwiftView`。Kotlin 每次繪製都把輪廓縮放進 view;此處在尺寸或符號改變時
/// 才做，矩陣相同(縮放 side/960、框下移 960、置中),所以一次繪製是一次上呼叫加一次 `drawPath`。
final class MaterialSymbolHooks: SwiftViewHooks {
    let hooks: SwiftHooks = [.sizeChanged, .onDraw]

    private var outline: AndroidGraphics.Path?
    private let drawn: AndroidGraphics.Path
    private let paint: AndroidGraphics.Paint
    private let matrix: AndroidGraphics.Matrix
    private var width: Int32 = 0
    private var height: Int32 = 0
    private var drawnStale = true

    init(environment: JNIEnvironment? = nil) {
        drawn = AndroidGraphics.Path(environment: environment)
        // swiftlint:disable:next force_try
        let antiAlias = try! JavaClass<AndroidGraphics.Paint>(environment: environment).ANTI_ALIAS_FLAG
        paint = AndroidGraphics.Paint(antiAlias, environment: environment)
        matrix = AndroidGraphics.Matrix(environment: environment)
    }

    /// Returns false when there is no symbol of that name. 沒有該名稱的符號時回傳 false。
    func setSymbol(_ name: String, view: SwiftView) -> Bool {
        outline = MaterialSymbolPaths.paths[name].flatMap { data in
            // swiftlint:disable:next force_try
            try! JavaClass<AndroidxPathParser>().createPathFromPathData(data)
        }
        drawnStale = true
        view.invalidate()
        return outline != nil
    }

    func setColor(_ color: Int32, view: SwiftView) {
        paint.setColor(color)
        view.invalidate()
    }

    func sizeChanged(_ view: SwiftView, width: Int32, height: Int32, oldWidth: Int32, oldHeight: Int32) {
        self.width = width
        self.height = height
        drawnStale = true
    }

    func onDraw(_ view: SwiftView, canvas: AndroidGraphics.Canvas) {
        guard let outline else { return }
        if drawnStale {
            drawnStale = false
            let side = Float(min(width, height))
            matrix.reset()
            matrix.setScale(side / 960, side / 960)
            _ = matrix.preTranslate(0, 960)
            _ = matrix.postTranslate((Float(width) - side) / 2, (Float(height) - side) / 2)
            outline.transform(matrix, drawn)
        }
        canvas.drawPath(drawn, paint)
    }
}

extension SwiftView {
    /// A view showing the Material symbol `name` in `color`, or nil when there is no such symbol.
    /// 以 `color` 顯示 Material 符號 `name` 的 view;沒有該符號時為 nil。
    static func materialSymbol(
        _ name: String,
        color: Int32,
        context: AndroidKit.Context?,
        environment: JNIEnvironment? = nil
    ) -> SwiftView? {
        guard MaterialSymbolPaths.has(name) else { return nil }
        let hooks = MaterialSymbolHooks(environment: environment)
        let view = SwiftView(context, hooks: hooks, environment: environment)
        guard hooks.setSymbol(name, view: view) else { return nil }
        hooks.setColor(color, view: view)
        return view
    }
}

/// `androidx.core.graphics.PathParser`, which turns SVG path data into a `Path`; kept from R8 in
/// testapp/androidContainer/gradleProject/proguard-rules.pro, since only Swift names it.
/// `androidx.core.graphics.PathParser`,把 SVG 路徑資料轉為 `Path`;只有 Swift 指名它，所以在
/// proguard-rules.pro 中防止 R8 移除。
@JavaClass("androidx.core.graphics.PathParser")
class AndroidxPathParser: JavaObject {}

extension JavaClass<AndroidxPathParser> {
    @JavaStaticMethod
    func createPathFromPathData(_ pathData: String) -> AndroidGraphics.Path?
}
