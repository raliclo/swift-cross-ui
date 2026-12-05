import DefaultBackend
import Foundation
import SwiftCrossUI

// P48 exercises LazyVGrid, the first of the three views task #33 still listed as
// missing.
//
// A grid is the one layout whose correctness a screenshot can actually settle,
// and the reason is that its failure modes are all visible and none of them
// raise anything. Columns that resolve too wide push their last cell off the
// edge; columns that resolve too narrow leave a gutter; a wrong modulo puts the
// fourth cell under the first instead of beside the third; and an adaptive
// column that computes its count from the wrong width silently becomes a
// one-column list. Every one of those compiles, runs, and returns.
//
// So this app draws three grids whose expected shapes differ from each other in
// exactly the way the three GridItem sizes differ, and each cell is numbered so
// that the order the grid filled them in is readable off the picture rather
// than inferred.
//
// P48 演練 LazyVGrid,即任務 #33 仍列為缺失的三個 view 中的第一個。
//
// 格線是「其正確性真的能由一張截圖判定」的那種版面,理由是它的失敗形式全部看得見,而且沒有一種會
// 引發任何錯誤。欄位解析得太寬,會把最後一格擠出邊界;解析得太窄,會留下一條空隙;取餘數取錯,會
// 讓第四格跑到第一格底下而不是第三格旁邊;而一個「以錯誤寬度計算欄數」的 adaptive 欄,會靜默地變成
// 一個單欄清單。上述每一種都編得過、跑得動、也會正常返回。
//
// 因此本 app 畫出三個格線,它們的預期形狀彼此之間的差異,正好就是三種 GridItem 尺寸之間的差異;
// 而每一格都有編號,好讓「格線是以什麼順序填入的」能從圖上讀出來,而不是被推測出來。

enum P48Diagnostics {
    static let isEnabled = CommandLine.arguments.contains("--debug")
    nonisolated(unsafe) private static var didAnnounceRender = false

    static func write(_ message: String) {
        guard isEnabled else { return }
        print("[P48] \(message)")

        // Printed AND written, because a GUI process does not flush its pipe:
        // this app only printed, so `testapp/test.zsh P48` waited for a marker
        // that could never arrive, timed out, and captured the whole screen.
        // The capture still looked like a result.
        // 既 print 也寫檔，因為 GUI 行程不會沖出它的管線:本 app 過去只有 print，於是
        // `testapp/test.zsh P48` 在等一個永遠不會抵達的 marker、逾時，然後擷取了整個螢幕
        // ——而那張擷圖看起來仍然像是一個結果。
        guard let data = "P48 \(Date()) \(message)\n".data(using: .utf8) else { return }
        let directory =
            ProcessInfo.processInfo.environment["SCUI_DEBUG_EVENTS_DIR"]
            ?? FileManager.default.currentDirectoryPath
        let url = URL(fileURLWithPath: directory)
            .appendingPathComponent("p48-debug-events.log")
        if FileManager.default.fileExists(atPath: url.path),
            let handle = try? FileHandle(forWritingTo: url)
        {
            _ = try? handle.seekToEnd()
            try? handle.write(contentsOf: data)
            try? handle.close()
        } else {
            try? data.write(to: url)
        }
    }

    static func renderComplete() {
        guard !didAnnounceRender else { return }
        didAnnounceRender = true
        write("RENDER COMPLETE -- P48 ready for grid checks")
    }
}

@main
@HotReloadable
struct P48GridApp: App {
    var body: some Scene {
        WindowGroup("P48 lazy grids") {
            #hotReloadable {
                P48RootView()
            }
        }
        // Test builds honor defaultSize in actualView; phones must use their viewport.
        // 測試建置的 actualView 會採用 defaultSize；手機應依自身視口排版。
        #if !os(iOS) && !os(Android)
        .defaultSize(width: 820, height: 900)
        #endif
    }
}

struct P48RootView: View {
    // Seeded to a colour that is none of the primaries, so a picker that
    // silently resets its binding is visible as a change rather than as a
    // colour that happened to already be there.
    // 起始值刻意不是任何一個原色,如此「靜默重置了自己 binding 的選擇器」會表現為一次改變,
    // 而不是一個「碰巧本來就是那個顏色」的顏色。
    @State var chosen = Color(red: 0.85, green: 0.45, blue: 0.20)

    var body: some View {
        #if os(iOS) || os(Android)
        GeometryReader { proxy in
            content(availableWidth: Double(proxy.size.width))
        }
        #else
        content(availableWidth: nil)
        #endif
    }

    private func content(availableWidth: Double?) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                Text("P48: LazyVGrid")
                    .font(.system(size: 20))
                Text("backend -> \(String(describing: DefaultBackend.self))")

                // Three flexible columns share whatever is left over equally, so
                // the eight cells must read 1 2 3 / 4 5 6 / 7 8 with the last
                // row short and left-aligned rather than spread.
                //
                // Written out as `minimum: 10, maximum: .infinity` even though
                // those are the defaults, because until task #108 this exact
                // line -- the commonest way a SwiftUI grid is spelled -- did not
                // compile: `maximum` was `Int?` and `.infinity` is not an `Int`.
                // Its rendering is identical to `GridItem(.flexible())`, so it
                // costs this app nothing and it fails at BUILD time if the
                // widening is ever reverted, which is earlier than a screenshot
                // can fail.
                //
                // 三個 flexible 欄平均分配剩餘空間,因此八格必須讀作 1 2 3 / 4 5 6 / 7 8,
                // 且最後一列是短的、靠左,而不是被撐開。
                //
                // 即使 `minimum: 10, maximum: .infinity` 就是預設值，此處仍完整寫出，因為在任務
                // #108 之前，這一行——SwiftUI 格線最常見的寫法——根本編不過：`maximum` 當時是
                // `Int?`，而 `.infinity` 不是 `Int`。它畫出來的結果與 `GridItem(.flexible())`
                // 完全相同，因此對本 app 毫無代價，而若那次放寬日後被還原，它會在**建置**時就失敗，
                // 那比任何截圖能失敗的時機都更早。
                Text("1. three flexible columns -- expect 1 2 3 / 4 5 6 / 7 8")
                LazyVGrid(
                    columns: Array(
                        repeating: GridItem(.flexible(minimum: 10, maximum: .infinity)),
                        count: 3
                    ),
                    spacing: 8
                ) {
                    ForEach(Array(1...8), id: \.self) { n in
                        P48Cell(number: n)
                    }
                }

                // Fixed columns ignore the proposed width entirely, so these
                // must stay 90.5 points wide no matter how the window is sized
                // -- the check a flexible column would fail by growing.
                //
                // The half point is the other half of task #108, and the reason
                // it is here rather than in a comment: `.fixed(90.5)` did not
                // compile at all while the size was `Int`. It also exercises how
                // a fractional column becomes whole points -- `LazyVGrid.resolve`
                // rounds the column EDGES, so the two columns come out 91 and 90
                // and still span exactly 2 x 90.5 + 8 = 189 points, where
                // rounding each width on its own would have given 91 + 91 and
                // overhung by one. Grid 3 below keeps its integer literal, so
                // both spellings are compiled by this app.
                //
                // fixed 欄完全忽略被建議的寬度,因此無論視窗多大,它們都必須維持 90.5 點寬
                // ——而那正是 flexible 欄會因為變寬而失敗的那一項檢查。
                //
                // 那半個點是任務 #108 的另一半，而它之所以寫在程式裡而不是註解裡：在尺寸還是 `Int`
                // 的年代，`.fixed(90.5)` 根本編不過。它同時也演練了「帶小數的欄如何變成整數點」
                // ——`LazyVGrid.resolve` 取整的是欄位**邊界**，因此兩欄會得出 91 與 90，且仍恰好
                // 橫跨 2 x 90.5 + 8 = 189 點；若改為各自對寬度取整，會得到 91 + 91 而多出一點。
                // 下方的第 3 個格線保留整數字面量，因此兩種寫法都被本 app 編譯到。
                Text("2. two fixed 90.5pt columns -- expect a narrow two-wide block")
                LazyVGrid(
                    columns: [GridItem(.fixed(90.5)), GridItem(.fixed(90.5))],
                    spacing: 8
                ) {
                    ForEach(Array(1...6), id: \.self) { n in
                        P48Cell(number: n)
                    }
                }

                // One adaptive item, which becomes as many columns as fit. On
                // an 820 point window that is more than two, so a result of one
                // column would mean the count was computed from a width the
                // grid never received.
                // 一個 adaptive 項目,它會變成塞得下的欄數。在 820 點寬的視窗上那多於兩欄,
                // 因此若結果是單欄,就表示欄數是用「格線從未收到的寬度」算出來的。
                Text("3. one adaptive column, minimum 120pt -- expect several per row")
                LazyVGrid(
                    columns: [GridItem(.adaptive(minimum: 120))],
                    spacing: 8
                ) {
                    ForEach(Array(1...9), id: \.self) { n in
                        P48Cell(number: n)
                    }
                }
                // The transpose, and the assertion is the ORDER: filling two
                // fixed rows top-to-bottom then moving right puts 1 above 2,
                // 3 above 4, and so on across. A LazyHGrid that had quietly
                // fallen back to a stack would show 1 2 3 4 5 6 in one line --
                // which is a picture a reader accepts, because a horizontal
                // grid and a horizontal stack look the same until you check
                // which cell is under which.
                // 這是轉置的版本，而判定的是**順序**:由上而下填滿兩條固定的列、滿了再往右移，
                // 會讓 1 在 2 上方、3 在 4 上方，依此橫向排開。一個悄悄退回成 stack 的
                // LazyHGrid 會把 1 2 3 4 5 6 排成一行——而那是一張讀者會接受的圖，因為在你去
                // 核對「哪一格在哪一格底下」之前，水平格線與水平 stack 長得一模一樣。
                Text("5. LazyHGrid, two fixed 34pt rows -- expect 1/2, 3/4, 5/6 across")
                LazyHGrid(
                    rows: [GridItem(.fixed(34)), GridItem(.fixed(34))],
                    spacing: 8
                ) {
                    ForEach(Array(1...6), id: \.self) { n in
                        P48Cell(number: n)
                    }
                }

                // Every lane alignment in one grid, so a lane that ignored its
                // own `verticalAlignment` is visible rather than plausible.
                //
                // The lanes are DRAWN, behind the grid, and that is what makes it
                // visible. Three equal cells in three equal lanes are always
                // evenly spaced -- top-to-centre and centre-to-bottom add the
                // same offset -- so spacing alone shows nothing, and with 40pt
                // lanes around 38pt cells the steps were 1pt (2026-10-01). Now the
                // lanes are 60pt and grey: each cell must sit against the top,
                // in the middle, and against the bottom of its own band.
                // 把三種 lane 對齊方式放在同一個格線裡，好讓「忽略了自身 `verticalAlignment` 的
                // lane」是看得見的。lane 被**畫出來**（在格線後方），這才是看得見的原因：三個等高
                // 的儲存格放在三條等高的 lane 裡，間距永遠相等——光看間距什麼也看不出來；而 40 點
                // 的 lane 配 38 點的儲存格，每階只有 1 點（2026-10-01）。現在 lane 是 60 點的灰帶：
                // 每個儲存格必須分別貼著自己那條帶子的頂端、置中、貼著底端。
                Text("6. LazyHGrid rows aligned top / center / bottom -- each cell against the top, middle, bottom of its grey lane")
                ZStack(alignment: .topLeading) {
                    VStack(alignment: .leading, spacing: P48Lanes.spacing) {
                        ForEach(Array(0..<3), id: \.self) { _ in
                            Color(red: 0.5, green: 0.5, blue: 0.5, opacity: 0.3)
                                .frame(width: 220, height: P48Lanes.height)
                        }
                    }
                    LazyHGrid(
                        rows: [
                            GridItem(.fixed(P48Lanes.height), verticalAlignment: .top),
                            GridItem(.fixed(P48Lanes.height), verticalAlignment: .center),
                            GridItem(.fixed(P48Lanes.height), verticalAlignment: .bottom),
                        ],
                        spacing: P48Lanes.spacing
                    ) {
                        ForEach(Array(1...6), id: \.self) { n in
                            P48Cell(number: n)
                        }
                    }
                }

                Text("4. ColorPicker -- expect a swatch, an Edit button, and three sliders")
                ColorPicker("Accent", selection: $chosen)
                Text("chosen -> rgb")
                ColorPickerReadout(color: chosen)
            }
            .frame(width: availableWidth.map { max(0, $0 - 32) }, alignment: .leading)
            .padding(16)
        }
        // The root scroll view takes whatever height the window has: on a phone that is the
        // screen, not the .defaultSize below (test_support/root_scroll_warning.py asks for this).
        // 根捲動視圖佔滿視窗給的高度:在手機上那是螢幕，而不是下方的 .defaultSize(test_support/root_scroll_warning.py 要求寫明)。
        .frame(maxHeight: .infinity)
        .onAppear {
            P48Diagnostics.write("backend \(String(describing: DefaultBackend.self))")
            P48Diagnostics.write("grids flexible-3 fixed-90.5x2 adaptive-120 hgrid-fixed34x2 hgrid-aligned3")
            P48Diagnostics.renderComplete()
        }
    }
}

/// Grid 6's lane height and spacing, shared by the grid and the bands drawn
/// behind it so the two cannot disagree.
/// grid 6 的 lane 高度與間距，由格線與其後方的灰帶共用，兩者因此不會不一致。
enum P48Lanes {
    static let height: Double = 60
    static let spacing = 8
}

/// A numbered cell with a visible edge.
///
/// The border is the point of it: a grid that lays out correctly and a grid that
/// stacks every cell at the origin both draw the same numbers, and only the
/// edges tell them apart.
///
/// 一個帶有可見邊界的編號儲存格。
///
/// 邊界正是它的意義所在:一個正確佈局的格線,與一個把每格都疊在原點的格線,畫出來的數字完全相同,
/// 唯一分得出來的是邊界。
struct P48Cell: View {
    let number: Int

    var body: some View {
        Text("cell \(number)")
            .padding(8)
            .background(Color(red: 0.30, green: 0.42, blue: 0.55))
            .cornerRadius(6)
    }
}

/// Prints the chosen colour's components beside the picker.
///
/// The picker's own sliders show the same three numbers, so this is the check
/// that the binding actually reaches the app rather than only the control:
/// a ColorPicker that edited a copy would leave this line unchanged while its
/// own sliders moved, and those two are the same picture from inside the
/// control.
///
/// 在選擇器旁邊印出所選顏色的各分量。
///
/// 選擇器自身的 slider 顯示的是同樣的三個數字,因此這一行檢查的是「該 binding 真的抵達了 app」,
/// 而不只是抵達了那個控制項:一個「編輯的是副本」的 ColorPicker 會讓這一行維持不變、而它自己的
/// slider 照樣移動——從控制項內部看,那兩者是同一幅畫面。
struct ColorPickerReadout: View {
    let color: Color

    @Environment(\.self) var environment

    var body: some View {
        // Written with an explicit `return` ON PURPOSE. Until 2026-09-08 this
        // shape rendered nothing at all: an explicit return opts out of View's
        // @ViewBuilder, so Content became Text rather than TupleView1<Text>,
        // and the default implementations disagreed about what `children` was
        // -- defaultChildren asked `body` for them and the rest handed those to
        // a VStack that then found no layoutable children. It compiled, the
        // body ran, and the view was silently absent.
        //
        // So this stays as it is, and it is the regression test: if the fix in
        // View.swift is ever undone, this line disappears from P48 and nothing
        // else changes.
        //
        // 這裡**刻意**使用顯式 `return`。在 2026-09-08 之前,這個形狀完全不會被畫出來:顯式 return
        // 會跳出 View 的 @ViewBuilder,於是 Content 成為 Text 而非 TupleView1<Text>,而預設實作對
        // 「`children` 是什麼」失去共識——defaultChildren 是向 `body` 索取的,其餘的卻把它交給一個
        // 隨後找不到任何可佈局子節點的 VStack。它編得過、body 也跑了,而 view 靜默地不存在。
        //
        // 因此這裡維持原樣,而它就是那項回歸測試:若 View.swift 中的修正日後被還原,這一行會從 P48
        // 消失,而其他一切都不會改變。
        let r = color.resolve(in: environment)
        return Text("app sees r=\(r.red) g=\(r.green) b=\(r.blue)")
    }
}
