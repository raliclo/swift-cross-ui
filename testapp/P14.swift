import DefaultBackend
import Foundation
import SwiftCrossUI

// P14 iOS (UIKitBackend) repro app: size proposals across rotation, and the
// app background colour after a system theme change.
//
// - #324 On an orientation change the content is given a proposal wider than
//   usual, and the layout only corrects itself on the next layout update.
//   Upstream suspects safe area insets.
// - #254 UIKitBackend detects system theme changes and restyles controls, but
//   does not update the app's background colour.
//
// Both need the running app to report what it was given, not what it looks
// like: #324 is about a transient wrong value that corrects itself, and #254 is
// about one surface staying the wrong colour while others change. So the app
// records the width it receives on every layout pass and keeps the history
// visible, rather than asking the tester to catch a flicker.
//
// Build and run:
//   zsh testapp/compile.zsh -ios P14
//   xcrun simctl install swift-cross-ui testapp/output/P14.app
//   xcrun simctl launch swift-cross-ui dev.swiftcrossui.testapp.P14

enum P14Diagnostics {
    static let isEnabled = CommandLine.arguments.contains("--debug")
    nonisolated(unsafe) private static var didAnnounceRender = false

    static func write(_ message: String) {
        guard isEnabled else { return }
        FileHandle.standardOutput.write(Data("[P14] \(message)\n".utf8))

        guard let data = "P14 \(Date()) \(message)\n".data(using: .utf8) else { return }
        // SCUI_DEBUG_EVENTS_DIR when a launcher sets it, so every app's log lands
        // in one place; unset, the launch directory exactly as before. The
        // contract is documented in testapp/test_support/test_common.zsh.
        // 有 SCUI_DEBUG_EVENTS_DIR 時取自該變數，讓每支 app 的 log 集中一處；未設定時仍為啟動
        // 目錄，行為與過去完全相同。該約定記載於 testapp/test_support/test_common.zsh。
        let url = URL(fileURLWithPath: ProcessInfo.processInfo.environment["SCUI_DEBUG_EVENTS_DIR"]
            ?? FileManager.default.currentDirectoryPath)
            .appendingPathComponent("p14-debug-events.log")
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

    nonisolated(unsafe) private static var proposals: [Int] = []
    nonisolated(unsafe) private static var settled: [Int] = []

    /// The verdict for #324, on any platform that can widen the window and bring it back -- a rotation, or a desktop
    /// window maximised and restored. A width counts as settled when nothing follows it for a second. Going out and
    /// back must settle at the first width again, and nothing proposed on the way may be wider than the wide one:
    /// that transient is what #324 reports. / #324 的判定，適用於任何能把視窗變寬再還原的平台——旋轉，或桌面視窗最大化後
    /// 還原。某個寬度之後一秒內沒有新值就算停穩。來回之後必須回到最初的寬度，途中被提議的寬度不可以超過較寬的那一個:
    /// 那個暫時值正是 #324 所說的。
    static func proposed(_ width: Int) {
        guard proposals.last != width else { return }
        proposals.append(width)
        let count = proposals.count
        write("width \(width)")
        DispatchQueue.main.asyncAfter(deadline: .now() + 1) {
            guard proposals.count == count, settled.last != width else { return }
            settled.append(width)
            write("width settled at \(width)")
            guard settled.count >= 3 else { return }
            let (before, wide, after) = (settled[settled.count - 3], settled[settled.count - 2], width)
            guard wide > before else { return }
            var failures: [String] = []
            if after != before { failures.append("came back to \(after), not \(before)") }
            if let most = proposals.max(), most > wide { failures.append("was proposed \(most) on the way to \(wide)") }
            write(
                failures.isEmpty
                    ? "P14 PASS \(before) -> \(wide) -> \(after)"
                    : "P14 FAIL (\(failures.joined(separator: "; ")))"
            )
        }
    }

    static func renderComplete() {
        guard !didAnnounceRender else { return }
        didAnnounceRender = true
        write("RENDER COMPLETE -- P14 ready for #324 and #254 checks")
    }
}

@main
@HotReloadable
struct P14UIKitApp: App {
    var body: some Scene {
        WindowGroup("P14 rotation and theme") {
            #hotReloadable {
                P14RootView()
            }
        }
        .defaultSize(width: 420, height: 720)
    }
}

struct P14RootView: View {
    // A rolling log of the widths the content has been proposed. #324 shows up
    // as an entry wider than the others appearing immediately after a rotation
    // and then being superseded, which a still screenshot would miss.
    @State var widthLog: [String] = []
    @State var lastWidth = 0
    @State var rotations = 0
    @State var status = "Rotate the device. Widths are logged as they arrive."

    var body: some View {
        VStack(spacing: 12) {
            Text("P14: UIKit rotation and theme")
                .font(.system(size: 18))

            Text(status)

            // ---- #324 ------------------------------------------------------
            VStack(alignment: .leading, spacing: 6) {
                Text("Proposed width across rotation (#324)")

                // GeometryReader reports the proposal this subtree actually
                // received, which is the value #324 is about. Anything measured
                // after the layout settles would already be corrected.
                GeometryReader { geometry in
                    // Int, so a sub-pixel wobble does not fill the log. onChange
                    // takes no parameters here, hence reading the width back
                    // from geometry inside the action.
                    let width = Int(geometry.size.width)

                    VStack(alignment: .leading, spacing: 2) {
                        Text("Current proposed width: \(width)")
                        Text("Screen edge to edge should match this.")
                    }
                    .onAppear { P14Diagnostics.proposed(width) }
                    .onChange(of: width) {
                        lastWidth = width
                        P14Diagnostics.proposed(width)
                        widthLog.append("\(width)")
                        if widthLog.count > 8 {
                            widthLog.removeFirst()
                        }
                    }
                }
                .frame(height: 44)

                Text("Width history: \(widthLog.joined(separator: " -> "))")

                HStack(spacing: 10) {
                    Button("Clear history") {
                        widthLog = []
                        status = "History cleared. Rotate once and read the entries."
                    }

                    Button("Count a rotation (\(rotations))") {
                        rotations += 1
                        status = "Marked rotation \(rotations) at width \(lastWidth)."
                    }
                }
            }

            // ---- #254 ------------------------------------------------------
            VStack(alignment: .leading, spacing: 6) {
                Text("Background colour after a theme change (#254)")

                // Three surfaces that should all follow the system theme. The
                // window background is the one #254 says stays behind, so the
                // comparison is against controls and an explicit colour that do
                // update. No text describes the "correct" colour, because the
                // point is whether these agree with each other.
                VStack(spacing: 0) {
                    Text("1. Plain text on the app background")
                        .padding(6)

                    Button("2. A control, which upstream says does update") {
                        status = "Controls restyle on theme change; the background is the question."
                    }
                    .padding(6)

                    Text("3. Explicit adaptive colour block below")
                        .padding(6)

                    // Color.adaptive resolves per appearance, so this block is a
                    // known-good control: if it flips and the app background
                    // does not, the difference is #254 rather than the theme
                    // change failing to arrive.
                    Color.adaptive(light: .black, dark: .white)
                        .frame(width: 200, height: 24)
                }
            }

            Text(
                "Switch the system appearance while this is open. In the "
                    + "simulator: Features > Toggle Appearance, or "
                    + "`xcrun simctl ui <device> appearance dark`."
            )
        }
        .padding(16)
        .onAppear {
            P14Diagnostics.renderComplete()
        }
    }
}
