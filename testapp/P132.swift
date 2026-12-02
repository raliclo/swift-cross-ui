import DefaultBackend
import Foundation
import SwiftCrossUI
#if os(Windows)
    import WinSDK
#elseif canImport(Android)
    import Android
#endif

// P132 blendMode(_:): how a view's pixels combine with what is drawn behind it.
//
// A grid of 21 cells, one per BlendMode, each labelled with its mode. In every cell
// a horizontal gradient from yellow (255, 217, 26) to blue (26, 77, 230) is drawn
// first, and a pink square (230, 51, 128) is drawn over it with the cell's blend
// mode; the square's right and bottom edges stick out past the gradient onto the
// window background. "normal" is the control: the plain pink square.
//
// A last row of four cells covers what the grid's opaque backdrop cannot show
// (P132Extra): in "½ multiply", "½ plusLighter" and "½ plusDarker" the gradient is
// half transparent and the cell is drawn as a group (opacity 0.99), so the backdrop
// the square blends with is translucent -- the multiply square is half transparent
// as well -- and "op½ multiply" is `.opacity(0.5)` and `.blendMode(.multiply)` in one
// container, `visualEffect(VisualEffect(opacity: 0.5, blendMode: .multiply))`, over
// the opaque gradient.
//
// The screenshot is the check for the colours -- see the action files' header for
// what each cell should look like. The app also measures every blended square
// against the plain one and logs "P132 PASS" when they are all the same size (a
// blend mode never changes layout) or "P132 FAIL (...)", to p132-debug-events.log
// (SCUI_DEBUG_EVENTS_DIR) and stdout, a second after it appears.
//
// P132 blendMode(_:):view 的像素如何與其後方已畫好的內容結合。
//
// 21 格的格狀排列，每種 BlendMode 一格，並標上模式名稱。每一格先畫一條由黃(255, 217, 26)到藍(26, 77, 230)
// 的水平漸層，再以該格的混合模式在其上畫一個粉紅方塊(230, 51, 128);方塊的右緣與下緣超出漸層，落在視窗背景上。
// 「normal」是對照組：一般的粉紅方塊。
//
// 最後一列四格涵蓋格狀排列的不透明背景無法呈現的情況(P132Extra):「½ multiply」、「½ plusLighter」與
// 「½ plusDarker」的漸層半透明，且整格以群組繪製(opacity 0.99),因此方塊所混合的背景是半透明的——multiply 的
// 方塊本身也半透明;「op½ multiply」則是同一個容器中的 `.opacity(0.5)` 與 `.blendMode(.multiply)`,即
// `visualEffect(VisualEffect(opacity: 0.5, blendMode: .multiply))`,畫在不透明的漸層上。
//
// 顏色由截圖檢查——每格應有的樣子見動作檔開頭的說明。app 也會把每個混合後的方塊與一般方塊比較尺寸，全部相同時
// (混合模式從不改變版面)在出現一秒後於 p132-debug-events.log(SCUI_DEBUG_EVENTS_DIR)與 stdout 記下
// 「P132 PASS」,否則記下「P132 FAIL (...)」。
//
// Build this file as a standalone app target.

enum P132 {
    static let title = "P132 Blend mode"

    @MainActor static var sizes: [String: ViewSize] = [:]

    static func log(_ message: String) {
        FileHandle.standardOutput.write(Data((message + "\n").utf8))
        let path = URL(
            fileURLWithPath: ProcessInfo.processInfo.environment["SCUI_DEBUG_EVENTS_DIR"]
                ?? FileManager.default.currentDirectoryPath
        ).appendingPathComponent("p132-debug-events.log")
        let data = Data("\(Date()) \(message)\n".utf8)
        if let handle = try? FileHandle(forWritingTo: path) {
            _ = try? handle.seekToEnd()
            try? handle.write(contentsOf: data)
            try? handle.close()
        } else {
            try? data.write(to: path)
        }
    }

    @MainActor static func verdict() -> String {
        guard let plain = sizes["normal"] else {
            return "P132 FAIL (normal not measured)"
        }
        log("P132 normal: \(plain.width)x\(plain.height)")
        var failures: [String] = []
        let names = BlendMode.allCases.filter { $0 != .normal }.map { "\($0)" }
            + P132Extra.allCases.map(\.rawValue)
        for name in names {
            guard let size = sizes[name] else {
                failures.append("\(name) not measured")
                continue
            }
            if size.width != plain.width || size.height != plain.height {
                failures.append("\(name) is \(size.width)x\(size.height)")
            }
        }
        return failures.isEmpty ? "P132 PASS" : "P132 FAIL (\(failures.joined(separator: "; ")))"
    }
}

@main
struct P132App: App {
    var body: some Scene {
        WindowGroup(P132.title) {
            if P132BenchSpec.isManual || P132BenchSpec.current != nil { P132BenchView() } else { P132View() }
        }
        .defaultSize(width: P132BenchSpec.current?.width ?? 420, height: P132BenchSpec.current?.height ?? 760)
    }
}

struct P132Recorder: View {
    var name: String
    var size: ViewSize

    var body: some View {
        P132.sizes[name] = size
        return Color.clear
    }
}

/// One cell: the gradient, the square over it with `mode`, and the mode's name.
/// 一格：漸層、以 `mode` 疊在其上的方塊，以及模式名稱。
struct P132Cell: View {
    var mode: BlendMode

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            ZStack(alignment: .topLeading) {
                LinearGradient(
                    colors: [
                        Color(red: 1, green: 0.85, blue: 0.1),
                        Color(red: 0.1, green: 0.3, blue: 0.9),
                    ],
                    startPoint: .leading,
                    endPoint: .trailing
                )
                .frame(width: 64, height: 36)
                Color(red: 0.9, green: 0.2, blue: 0.5)
                    .frame(width: 36, height: 36)
                    .blendMode(mode)
                    .background(
                        GeometryReader { proxy in
                            P132Recorder(name: "\(mode)", size: proxy.size)
                        }
                    )
                    .padding(.leading, 36)
                    .padding(.top, 14)
            }
            .frame(width: 72, height: 50, alignment: .topLeading)
            Text("\(mode)").font(.caption)
        }
        .frame(width: 80, alignment: .leading)
    }
}

/// The last row: a translucent backdrop, and opacity with a blend mode in one container.
/// 最後一列：半透明的背景，以及同一容器中的 opacity 與混合模式。
enum P132Extra: String, CaseIterable {
    /// A half-transparent square multiplied over the half-transparent gradient.
    /// 半透明的方塊以 multiply 疊在半透明的漸層上。
    case halfMultiply = "½ multiply"
    /// The opaque square, plusLighter, over the half-transparent gradient.
    /// 不透明的方塊以 plusLighter 疊在半透明的漸層上。
    case halfPlusLighter = "½ plusLighter"
    /// The opaque square, plusDarker, over the half-transparent gradient.
    /// 不透明的方塊以 plusDarker 疊在半透明的漸層上。
    case halfPlusDarker = "½ plusDarker"
    /// The opaque square at opacity 0.5 with multiply, in one container, over the
    /// opaque gradient. / 不透明的方塊在同一容器中設 opacity 0.5 與 multiply,疊在不透明的漸層上。
    case opacityMultiply = "op½ multiply"

    var translucentBackdrop: Bool { self != .opacityMultiply }

    var effect: VisualEffect {
        switch self {
            case .halfMultiply: VisualEffect(blendMode: .multiply)
            case .halfPlusLighter: VisualEffect(blendMode: .plusLighter)
            case .halfPlusDarker: VisualEffect(blendMode: .plusDarker)
            case .opacityMultiply: VisualEffect(opacity: 0.5, blendMode: .multiply)
        }
    }

    var squareOpacity: Double { self == .halfMultiply ? 0.5 : 1 }
}

/// A cell of the last row, laid out as P132Cell.
/// 最後一列的一格，版面與 P132Cell 相同。
struct P132ExtraCell: View {
    var extra: P132Extra

    var body: some View {
        let backdrop = extra.translucentBackdrop ? 0.5 : 1
        VStack(alignment: .leading, spacing: 4) {
            ZStack(alignment: .topLeading) {
                LinearGradient(
                    colors: [
                        Color(red: 1, green: 0.85, blue: 0.1).opacity(backdrop),
                        Color(red: 0.1, green: 0.3, blue: 0.9).opacity(backdrop),
                    ],
                    startPoint: .leading,
                    endPoint: .trailing
                )
                .frame(width: 64, height: 36)
                Color(red: 0.9, green: 0.2, blue: 0.5).opacity(extra.squareOpacity)
                    .frame(width: 36, height: 36)
                    .visualEffect(extra.effect)
                    .background(
                        GeometryReader { proxy in
                            P132Recorder(name: extra.rawValue, size: proxy.size)
                        }
                    )
                    .padding(.leading, 36)
                    .padding(.top, 14)
            }
            .frame(width: 72, height: 50, alignment: .topLeading)
            // A group below 1, so the square's backdrop is the translucent gradient
            // alone rather than the window behind it.
            // 小於 1 的群組，讓方塊的背景只有半透明的漸層，而不是其後方的視窗。
            .opacity(extra.translucentBackdrop ? 0.99 : 1)
            Text(extra.rawValue).font(.caption)
        }
        .frame(width: 80, alignment: .leading)
    }
}

/// destinationOut inside a group: a red-to-green gradient, and over it a group
/// (opacity 0.99) holding an opaque blue panel and a destinationOut bar. The bar erases
/// the panel within the group only, so the hole shows the gradient beneath the group --
/// red towards its left end, green towards its right -- not the window and not black.
/// The gradient is 160 x 40 points; the hole is 120 x 24, 20 points in from the left
/// and 8 down, so its left, centre and right are at x = 30, 80 and 130 (the gradient's
/// colour there is about (207, 48, 0), (128, 128, 0) and (48, 207, 0)). Checked by the
/// action files' `# expect: pixel ... P132 DSTOUT` lines; P132's own verdict does not
/// cover it. Designed with W11 (2026-12-01).
/// 群組內的 destinationOut:紅到綠的漸層，其上一個群組(opacity 0.99),內含不透明的藍色面板與一條
/// destinationOut 長條。長條只在群組內擦除面板，所以洞露出群組底下的漸層——左端偏紅、右端偏綠——而不是
/// 視窗，也不是黑色。漸層 160 x 40 點；洞 120 x 24,距左 20、距上 8,因此其左、中、右位於 x = 30、80、130
/// (該處漸層約為 (207, 48, 0)、(128, 128, 0)、(48, 207, 0))。由動作檔的 `# expect: pixel ... P132 DSTOUT`
/// 行檢查;P132 自己的判定不涵蓋它。與 W11 共同設計(2026-12-01)。
struct P132GroupCell: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            ZStack(alignment: .topLeading) {
                LinearGradient(
                    colors: [Color(red: 1, green: 0, blue: 0), Color(red: 0, green: 1, blue: 0)],
                    startPoint: .leading,
                    endPoint: .trailing
                )
                .frame(width: 160, height: 40)
                ZStack(alignment: .topLeading) {
                    Color(red: 0.1, green: 0.2, blue: 0.9)
                        .frame(width: 160, height: 40)
                    Color.black
                        .frame(width: 120, height: 24)
                        .blendMode(.destinationOut)
                        .padding(.leading, 20)
                        .padding(.top, 8)
                }
                .frame(width: 160, height: 40, alignment: .topLeading)
                .opacity(0.99)
            }
            .frame(width: 160, height: 40, alignment: .topLeading)
            Text("group destinationOut").font(.caption)
        }
    }
}

struct P132View: View {
    @State var verdict = "Measuring"

    /// Four modes to a row, in BlendMode's order, so a phone shows all 21 at once (seven
    /// ran off an Android screen after the third, CI run 45505727478).
    /// 每列四種模式，依 BlendMode 的順序，讓手機一次顯示全部 21 種(七種時 Android 畫面在第三種之後就超出，CI run 45505727478)。
    var rows: [[BlendMode]] {
        let modes = BlendMode.allCases
        return stride(from: 0, to: modes.count, by: 4).map {
            Array(modes[$0..<min($0 + 4, modes.count)])
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text(P132.title)
            Text(verdict)
            ForEach(rows, id: \.self) { row in
                HStack(spacing: 6) {
                    ForEach(row, id: \.self) { mode in
                        P132Cell(mode: mode)
                    }
                    // The last row holds plusLighter alone, so the group cell sits beside it
                    // and no row above it moves. / 最後一列只有 plusLighter,群組格放在它旁邊，上方各列都不移動。
                    if row == rows.last {
                        P132GroupCell()
                    }
                }
            }
            HStack(spacing: 6) {
                ForEach(P132Extra.allCases, id: \.self) { extra in
                    P132ExtraCell(extra: extra)
                }
            }
        }
        .padding(20)
        .onAppear {
            DispatchQueue.main.asyncAfter(deadline: .now() + 1) {
                let result = P132.verdict()
                P132.log(result)
                verdict = result
            }
        }
    }
}

// The cost of blending over the window, for P132's `--bench` mode and CI's log; it judges
// nothing. P132_BENCH=KIND:ROWS:MODE:WxH[:list] runs one setting, for a script that samples
// the process; `--bench` shows buttons that switch between them by hand. KIND: plain,
// multiply, hole (destinationOut with no group, so on WinUI the window becomes one group),
// small (the same hole inside a group of its own). MODE: anim (only a square moves) or busy
// (everything is re-evaluated). Switching by hand stays in one process: a window once made
// see-through keeps that tree, so only a fresh run of one setting is comparable.
// 在視窗之上混合的成本，供 P132 的 `--bench` 模式與 CI 的 log 使用，不判定任何東西。P132_BENCH=KIND:ROWS:MODE:WxH[:list]
// 只跑一個設定，供腳本取樣該行程;`--bench` 顯示按鈕，以手動切換。KIND:plain、multiply、hole(沒有群組的 destinationOut,
// WinUI 上整個視窗成為一個群組)、small(同一個洞放在自己的群組裡)。MODE:anim(只有小方塊移動)或 busy(整個畫面重算)。
// 手動切換都在同一個行程：視窗一旦變成可看穿就保留那棵樹，因此只有全新執行的單一設定可以互相比較。
struct P132BenchSpec {
    var kind = "plain"
    var rows = 4
    var busy = false
    var list = false
    var width = 420
    var height = 760
    /// Characters per text, from `cN`; 0 keeps the short texts. / 每段文字的字元數，取自 `cN`;0 為短文字。
    var chars = 0

    init() {}

    var name: String {
        "\(kind)/\(rows)/\(list ? "List" : "VStack")/\(busy ? "busy" : "anim")/\(width)x\(height)" + (chars > 0 ? "/c\(chars)" : "")
    }

    init?(_ text: String?) {
        guard let parts = text?.split(separator: ":").map(String.init), parts.count >= 4,
            let rows = Int(parts[1])
        else { return nil }
        let size = parts[3].split(separator: "x").compactMap { Int($0) }
        guard size.count == 2 else { return nil }
        kind = parts[0]
        self.rows = rows
        busy = parts[2] == "busy"
        list = parts.dropFirst(4).contains("list")
        chars = parts.dropFirst(4).first { $0.hasPrefix("c") }.flatMap { Int($0.dropFirst()) } ?? 0
        width = size[0]
        height = size[1]
    }

    /// From the environment, or from `-bench SPEC` where the harness passes only arguments
    /// (iOS through simctl, Android through the scui_args extra).
    /// 取自環境變數，或在 harness 只傳參數的地方取自 `-bench SPEC`(iOS 經 simctl,Android 經 scui_args extra)。
    static let current = P132BenchSpec(
        ProcessInfo.processInfo.environment["P132_BENCH"] ?? argument(after: "-bench"))

    static func argument(after flag: String) -> String? {
        let arguments = CommandLine.arguments
        guard let index = arguments.firstIndex(of: flag), index + 1 < arguments.count else { return nil }
        return arguments[index + 1]
    }

    static let isManual = CommandLine.arguments.contains("--bench")
    static let flipsFonts = ProcessInfo.processInfo.environment["P132_BENCH_FONTS"] == "1"
}

/// The CPU seconds this process has used and its memory in MB, or nil where the platform
/// has no way to ask. / 此行程已用的 CPU 秒數與記憶體(MB);平台無法查詢時為 nil。
enum P132Usage {
    static func cpuSeconds() -> Double? {
        #if os(Windows)
            var created = FILETIME(), exited = FILETIME(), kernel = FILETIME(), user = FILETIME()
            guard GetProcessTimes(GetCurrentProcess(), &created, &exited, &kernel, &user) else { return nil }
            func seconds(_ time: FILETIME) -> Double {
                Double(UInt64(time.dwHighDateTime) << 32 | UInt64(time.dwLowDateTime)) / 10_000_000
            }
            return seconds(kernel) + seconds(user)
        #else
            var time = timespec()
            guard clock_gettime(CLOCK_PROCESS_CPUTIME_ID, &time) == 0 else { return nil }
            return Double(time.tv_sec) + Double(time.tv_nsec) / 1_000_000_000
        #endif
    }

    static func memoryMegabytes() -> Double? {
        #if os(Windows)
            var counters = PROCESS_MEMORY_COUNTERS()
            let size = DWORD(MemoryLayout<PROCESS_MEMORY_COUNTERS>.size)
            guard K32GetProcessMemoryInfo(GetCurrentProcess(), &counters, size) else { return nil }
            return Double(counters.WorkingSetSize) / 1_048_576
        #elseif os(Linux) || os(Android)
            guard let text = try? String(contentsOfFile: "/proc/self/statm", encoding: .utf8),
                let pages = text.split(separator: " ").dropFirst().first.flatMap({ Double($0) })
            else { return nil }
            return pages * Double(sysconf(Int32(_SC_PAGESIZE))) / 1_048_576
        #elseif canImport(Darwin)
            // The footprint Activity Monitor and Xcode show. / 活動監視器與 Xcode 顯示的 footprint。
            var info = task_vm_info_data_t()
            var count = mach_msg_type_number_t(
                MemoryLayout<task_vm_info_data_t>.size / MemoryLayout<natural_t>.size)
            let result = withUnsafeMutablePointer(to: &info) {
                $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                    task_info(mach_task_self_, task_flavor_t(TASK_VM_INFO), $0, &count)
                }
            }
            guard result == KERN_SUCCESS else { return nil }
            return Double(info.phys_footprint) / 1_048_576
        #else
            return nil
        #endif
    }

    static func text(_ value: Double?) -> String {
        value.map { "\(($0 * 10).rounded() / 10)" } ?? "n/a"
    }
}

/// Steps until cancelled, and logs a line every 3 s: what this process did itself, so every
/// platform reports the same way. / 一直執行到取消，每 3 秒記一行本行程自己的用量，各平台回報方式相同。
@MainActor
func p132Run(_ name: String, _ pause: UInt64, _ step: @escaping @MainActor () -> Void) async {
    var start = Date()
    var cpu = P132Usage.cpuSeconds()
    var count = 0
    while !Task.isCancelled {
        try? await Task.sleep(nanoseconds: pause)
        step()
        count += 1
        let elapsed = Date().timeIntervalSince(start)
        guard elapsed >= 3 else { continue }
        let now = P132Usage.cpuSeconds()
        let percent = now.flatMap { end in cpu.map { (end - $0) / elapsed * 100 } }
        P132.log(
            "P132 BENCH \(name) ticks/s=\(P132Usage.text(Double(count) / elapsed)) "
                + "cpu%=\(P132Usage.text(percent)) memMB=\(P132Usage.text(P132Usage.memoryMegabytes()))"
        )
        start = Date()
        cpu = now
        count = 0
    }
}

struct P132Mover: View {
    var name: String
    @State var tick = 0

    var body: some View {
        Color(red: 1, green: 1, blue: 1).frame(width: 20, height: 20)
            .offset(x: Double(tick % 200), y: 4)
            .task { await p132Run(name, 50_000_000) { tick += 1 } }
    }
}

struct P132BenchContent: View {
    var spec: P132BenchSpec
    @State var tick = 0
    @State var selected: Int?

    var mode: BlendMode {
        switch spec.kind {
            case "multiply": .multiply
            case "hole", "small": .destinationOut
            default: .normal
        }
    }

    /// With P132_BENCH_FONTS=1 the rows alternate between two font sizes each tick, so every
    /// label's font changes: what a text size cache must notice (SCUI_TEXT_CACHE_CHECK, 2026-12-02).
    /// P132_BENCH_FONTS=1 時各列每個 tick 在兩種字級間交替，讓每個 label 的字型都會改變：文字尺寸快取必須察覺這一點。
    var rowFont: Font {
        P132BenchSpec.flipsFonts ? .system(size: tick % 2 == 0 ? 11 : 15) : .caption
    }

    func rowText(_ row: Int, _ column: Int) -> String {
        let base = "r\(row)c\(column) \(spec.busy ? (tick + column) % 10 : 0)"
        // `cN` in the spec: each text padded with words to N characters, the changing digit
        // kept in front, so long texts are measured and wrapped (2026-12-02). / 規格中的 `cN`:每段文字以單字補到 N 個字元，變動的數字留在前面，讓長文字被量測與換行。
        guard spec.chars > base.count else { return base }
        let filler = String(repeating: " lorem ipsum dolor", count: spec.chars / 18 + 1)
        return String((base + filler).prefix(spec.chars))
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            ZStack(alignment: .topLeading) {
                Color(red: 0.2, green: 0.4, blue: 0.8).frame(width: 300, height: 60)
                if spec.busy {
                    Color(red: 1, green: 1, blue: 1).frame(width: 20, height: 20)
                        .offset(x: Double(tick % 200), y: 4)
                } else {
                    P132Mover(name: spec.name)
                }
                Color(red: 0.9, green: 0.2, blue: 0.5).frame(width: 60, height: 20)
                    .blendMode(mode)
                    .padding(.leading, 40)
                    .padding(.top, 34)
            }
            .frame(width: 300, height: 60, alignment: .topLeading)
            .opacity(spec.kind == "small" ? 0.999 : 1)
            if spec.list {
                List(Array(0..<spec.rows), id: \.self, selection: $selected) { row in
                    Text((0..<8).map { rowText(row, $0) }.joined(separator: "  ")).font(rowFont)
                }
                .frame(height: 400)
            } else {
                ForEach(Array(0..<spec.rows), id: \.self) { row in
                    HStack(spacing: 4) {
                        ForEach(Array(0..<8), id: \.self) { column in
                            Text(rowText(row, column)).font(rowFont)
                        }
                    }
                }
            }
        }
        .padding(10)
        .task { if spec.busy { await p132Run(spec.name, 1_000_000) { tick += 1 } } }
    }
}

struct P132BenchView: View {
    @State var spec = P132BenchSpec.current ?? P132BenchSpec()

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            if P132BenchSpec.isManual {
                Text("P132 bench: \(spec.name)")
                HStack(spacing: 4) {
                    ForEach(["plain", "multiply", "hole", "small"], id: \.self) { kind in
                        Button(kind) { spec.kind = kind }
                    }
                }
                HStack(spacing: 4) {
                    ForEach([4, 20, 100], id: \.self) { rows in
                        Button("\(rows)") { spec.rows = rows }
                    }
                    Button(spec.list ? "VStack" : "List") { spec.list.toggle() }
                    Button(spec.busy ? "anim" : "busy") { spec.busy.toggle() }
                }
            }
            P132BenchContent(spec: spec).id(spec.name)
        }
        .padding(P132BenchSpec.isManual ? 10 : 0)
    }
}
