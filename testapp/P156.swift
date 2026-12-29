import DefaultBackend
import Foundation
import SwiftCrossUI

// P156: materials and Liquid Glass show what is behind them.
//
// A sheet of stripes 6 points wide, red and white on the left half and blue and white on the right, lies behind
// thirteen rows: the six materials, five kinds of glass, a GlassEffectContainer with two pieces of glass, the two glass
// button styles, and `.identity` glass as the control. The screenshot is the check (check_p156_screenshot.py):
//   1. blurred: the stripes are gone under each row but the control.
//   2. sampled: each row is still redder on one side and bluer on the other, as the sheet is.
//   3. cut: just outside a round corner, and in the tent's cut upper corners, the stripes are sharp; its lower corners are not cut.
// The app itself checks that no panel changed size and that the three buttons were pressed.
// `-p156 swap`: two seconds after the start the sheet changes sides, with nothing else changed; the rows have to follow.
// `-p156 fake`: flat and translucent fills in place of every effect; the screenshot check must fail for all eleven rows but the buttons'.
//
// P156:材質與 Liquid Glass 顯示其後方的內容。
//
// 一張條紋寬 6 點的底圖，左半紅白、右半藍白，位於十三列之後：六種材質、五種玻璃、放有兩片玻璃的 GlassEffectContainer、兩種玻璃按鈕
// 樣式，以及作為對照的 `.identity` 玻璃。由截圖檢查(check_p156_screenshot.py):
//   1. 有模糊：除對照組外，每一列底下的條紋都消失。
//   2. 有取樣：每一列仍與底圖相同，一側偏紅、另一側偏藍。
//   3. 有裁切：圓角外緣與帳篷形被切去的上方兩角，條紋依然清晰；其下方兩角則未切去。
// app 自己檢查每塊面板的尺寸不變，以及三個按鈕都被按下。
// `-p156 swap`:啟動兩秒後底圖左右對調，其他一切不變；各列必須跟著改變。
// `-p156 fake`:以平面色與半透明填色取代所有效果；截圖檢查必須在按鈕以外的全部十一列失敗。
//
// Build this file as a standalone app target.

enum P156 {
    static let title = "P156 Materials and glass"
    static let isSwap = CommandLine.arguments.contains("swap")
    static let isFake = CommandLine.arguments.contains("fake")

    static let materials: [(String, Material)] = [
        ("ultraThin", .ultraThin), ("thin", .thin), ("regular", .regular),
        ("thick", .thick), ("ultraThick", .ultraThick), ("bar", .bar),
    ]

    @MainActor static var sizes: [String: ViewSize] = [:]
    @MainActor static var pressed: Set<String> = []

    static func log(_ message: String) {
        FileHandle.standardOutput.write(Data((message + "\n").utf8))
        let path = URL(
            fileURLWithPath: ProcessInfo.processInfo.environment["SCUI_DEBUG_EVENTS_DIR"]
                ?? FileManager.default.currentDirectoryPath
        ).appendingPathComponent("p156-debug-events.log")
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
        if isFake { return "P156 fake drawn" }
        var failures = sizes.filter { $0.value != ViewSize(288, 36) }
            .map { "\($0.key) is \($0.value.width)x\($0.value.height)" }.sorted()
        if sizes.count != 11 { failures.append("\(sizes.count) of 11 panels measured") }
        if !isSwap, pressed.count != 3 {
            failures.append("pressed only [\(pressed.sorted().joined(separator: ", "))]")
        }
        return failures.isEmpty
            ? "P156 PASS (11 panels keep their size\(isSwap ? ", sheet swapped" : ", 3 buttons pressed"))"
            : "P156 FAIL (\(failures.joined(separator: "; ")))"
    }
}

@main
struct P156App: App {
    var body: some Scene {
        WindowGroup(P156.title) {
            P156View()
        }
        .defaultSize(width: 360, height: 650)
    }
}

struct P156Stripes: Shape {
    nonisolated func path(in bounds: Path.Rect) -> Path {
        var path = Path()
        for x in stride(from: 6.0, to: bounds.width, by: 12) {
            path = path.addRectangle(
                Path.Rect(x: bounds.x + x, y: bounds.y, width: 6, height: bounds.height)
            )
        }
        return path
    }
}

/// Not the same upside down, unlike every other shape here. / 上下顛倒後不同，與此處其他形狀不同。
struct P156Tent: Shape {
    nonisolated func path(in bounds: Path.Rect) -> Path {
        Path()
            .move(to: SIMD2(bounds.x, bounds.maxY))
            .addLine(to: SIMD2(bounds.x + 30, bounds.y))
            .addLine(to: SIMD2(bounds.maxX - 30, bounds.y))
            .addLine(to: SIMD2(bounds.maxX, bounds.maxY))
    }
}

struct P156Sheet: View {
    var isSwapped: Bool

    static let red = Color(red: 0.9, green: 0.15, blue: 0.15)
    static let blue = Color(red: 0.15, green: 0.3, blue: 0.9)

    var body: some View {
        ZStack(alignment: .topLeading) {
            HStack(spacing: 0) {
                isSwapped ? Self.blue : Self.red
                isSwapped ? Self.red : Self.blue
            }
            P156Stripes().fill(Color.white)
        }
        .frame(width: 360, height: 650)
    }
}

struct P156Recorder: View {
    var name: String
    var size: ViewSize

    var body: some View {
        P156.sizes[name] = size
        return Color.clear
    }
}

struct P156View: View {
    @State var isSwapped = false

    var body: some View {
        ZStack(alignment: .topLeading) {
            P156Sheet(isSwapped: isSwapped)
            // What the screenshot check finds the scene by. / 截圖檢查用來定位場景的標記。
            Color(red: 0, green: 0.63, blue: 0.31).frame(width: 20, height: 20)
            Color(red: 0, green: 0.63, blue: 0.31).frame(width: 20, height: 20)
                .padding(.leading, 340).padding(.top, 630)
            if P156.isFake {
                Color.black.frame(width: 20, height: 20).padding(.leading, 340)
            }
            rows.padding(.leading, 36).padding(.top, 30)
        }
        .frame(width: 360, height: 650)
        .task {
            if P156.isSwap {
                try? await Task.sleep(nanoseconds: 2_000_000_000)
                isSwapped = true
            }
            if !P156.isSwap && !P156.isFake {
                // On iOS the presses begin long after the start, once the test runner is up.
                // iOS 上要等測試 runner 就緒才開始按，距啟動已久。
                for _ in 0..<240 where P156.pressed.count < 3 {
                    try? await Task.sleep(nanoseconds: 500_000_000)
                }
            }
            try? await Task.sleep(nanoseconds: 2_000_000_000)
            P156.log(P156.verdict())
        }
    }

    var rows: some View {
        VStack(alignment: .leading, spacing: 10) {
            ForEach(Array(0..<6), id: \.self) { index in
                material(P156.materials[index].0, P156.materials[index].1)
            }
            glass("glass regular", .regular, in: Capsule())
            glass("glass clear", .clear, in: Capsule())
            glass("glass tint", .regular.tint(.orange), in: RoundedRectangle(cornerRadius: 12))
            glass("glass tent", .regular, in: P156Tent())
            group
            buttons
            panel("glass identity").glassEffect(.identity)
        }
    }

    func panel(_ name: String) -> some View {
        Text(name).font(.caption)
            .frame(width: 288, height: 36)
            .background(GeometryReader { proxy in P156Recorder(name: name, size: proxy.size) })
    }

    @ViewBuilder
    func material(_ name: String, _ material: Material) -> some View {
        if P156.isFake {
            panel(name).background(
                Color(red: 1, green: 1, blue: 1, opacity: 0.5), in: RoundedRectangle(cornerRadius: 12))
        } else {
            panel(name).background(material, in: RoundedRectangle(cornerRadius: 12))
        }
    }

    @ViewBuilder
    func glass<S: Shape>(_ name: String, _ glass: Glass, in shape: S) -> some View {
        if P156.isFake {
            panel(name).background(Color(red: 0.8, green: 0.8, blue: 0.8), in: shape)
        } else {
            panel(name).glassEffect(glass, in: shape)
        }
    }

    @ViewBuilder
    var group: some View {
        let inGlass = Button("In glass") { press("In glass") }.buttonStyle(.plain)
            .frame(width: 120, height: 36)
        let beside = Text("group").font(.caption).frame(width: 120, height: 36)
        if P156.isFake {
            HStack(spacing: 48) {
                inGlass.background(Color(red: 0.8, green: 0.8, blue: 0.8), in: Capsule())
                beside.background(Color(red: 0.8, green: 0.8, blue: 0.8), in: Capsule())
            }
        } else {
            GlassEffectContainer(spacing: 8) {
                HStack(spacing: 48) {
                    inGlass.glassEffect(.regular.interactive())
                    beside.glassEffect()
                }
            }
        }
    }

    var buttons: some View {
        HStack(spacing: 48) {
            if P156.isFake {
                Color(red: 0.8, green: 0.8, blue: 0.8).frame(width: 120, height: 36)
                Color(red: 0.8, green: 0.8, blue: 0.8).frame(width: 120, height: 36)
            } else {
                Button(action: { press("Glass") }) { Text("Glass").frame(width: 88) }
                    .buttonStyle(.glass)
                Button(action: { press("Prominent") }) { Text("Prominent").frame(width: 88) }
                    .buttonStyle(.glassProminent)
            }
        }
        .frame(width: 288, height: 36)
    }

    @MainActor
    func press(_ name: String) {
        P156.pressed.insert(name)
        P156.log("P156 pressed \(name)")
    }
}
