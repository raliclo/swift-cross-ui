import DefaultBackend
import Foundation
import SwiftCrossUI

#if canImport(AndroidBackend)
    import AndroidBackend
    import AndroidKit
    import SwiftJava
#elseif canImport(WinUIBackend)
    import WinUI
    import WinUIBackend
#elseif canImport(GtkBackend)
    import Gtk
    import GtkBackend
#elseif canImport(UIKitBackend)
    import UIKit
    import UIKitBackend
#elseif canImport(AppKitBackend)
    import AppKit
    import AppKitBackend
#endif

// P79: is an AndroidViewRepresentable dismantled when it leaves the view graph?
//
// The number was checked: `ls testapp` gives P0..P78.
//
// **Both counts on screen, make and dismantle.** A dismantle that never runs
// and one that runs for every update both leave a plausible single number;
// only the pair says which. Show, hide, show, hide must read "made 2,
// dismantled 2". Dismantling runs when the node is released, a moment after
// the hide, so "refresh" re-reads the counts. Written 2026-10-06, when
// `dismantleAndroidView` was added; UIKit and AppKit have had their
// counterparts all along, so this app is Android's.
//
// P79:AndroidViewRepresentable 離開 view graph 時有沒有被 dismantle?編號查過:`ls testapp` 給出 P0..P78。
// **畫面同時顯示 make 與 dismantle 兩個計數。** 從不執行的 dismantle 與每次更新都執行的 dismantle,單看一個數字
// 都說得通；只有兩者並列才看得出是哪一種。顯示、隱藏、顯示、隱藏之後必須是「made 2, dismantled 2」。dismantle
// 在節點被釋放時執行，比隱藏晚一點，因此用「refresh」重新讀取計數。2026-10-06 撰寫，當時加入了
// `dismantleAndroidView`;UIKit 與 AppKit 一直都有對應的方法，所以這支 app 是給 Android 的。

enum P79Counts {
    nonisolated(unsafe) static var made = 0
    nonisolated(unsafe) static var dismantled = 0

    /// Appends a line to p79-debug-events.log (SCUI_DEBUG_EVENTS_DIR) and stdout. / 在 p79-debug-events.log 與 stdout 加一行。
    static func write(_ message: String) {
        FileHandle.standardOutput.write(Data(("[P79] \(message)\n").utf8))
        let path = URL(
            fileURLWithPath: ProcessInfo.processInfo.environment["SCUI_DEBUG_EVENTS_DIR"]
                ?? FileManager.default.currentDirectoryPath
        ).appendingPathComponent("p79-debug-events.log")
        let data = Data("\(Date()) \(message)\n".utf8)
        if let handle = try? FileHandle(forWritingTo: path) {
            _ = try? handle.seekToEnd()
            try? handle.write(contentsOf: data)
            try? handle.close()
        } else {
            try? data.write(to: path)
        }
    }

    /// "refresh" is the action files' last press, after show, hide, show, hide. / 「refresh」是動作檔的最後一次按壓。
    static func judge() {
        write(
            made == 2 && dismantled == 2
                ? "P79 PASS made 2, dismantled 2"
                : "P79 FAIL (made \(made), dismantled \(dismantled), want 2 and 2)"
        )
    }
}

@main
@HotReloadable
struct P79DismantleApp: App {
    var body: some Scene {
        WindowGroup("P79 representable dismantle") {
            #hotReloadable {
                P79RootView()
            }
        }
        .defaultSize(width: 560, height: 360)
    }
}

struct P79RootView: SwiftCrossUI.View {
    @State var shown = false
    @State var tick = 0

    var body: some SwiftCrossUI.View {
        VStack(alignment: .leading, spacing: 10) {
            Text("P79: representable dismantle")
                .font(.system(size: 18))
            Text("backend -> \(String(describing: DefaultBackend.self))")
            // `tick` is read so that "refresh" re-renders this line.
            // 讀取 `tick`,讓「refresh」重新繪製這一行。
            Text("made \(P79Counts.made), dismantled \(P79Counts.dismantled)  (\(tick))")
            HStack(spacing: 8) {
                Button(shown ? "hide" : "show") { shown.toggle() }
                Button("refresh") {
                    tick += 1
                    P79Counts.judge()
                }
            }
            if shown {
                P79NativeLabel()
            }
            Text("Expected after show, hide, show, hide, refresh: made 2, dismantled 2.")
            Text("預期：顯示、隱藏、顯示、隱藏、refresh 之後:made 2, dismantled 2。")
        }
        .padding(16)
        .onAppear { P79Counts.write("RENDER COMPLETE -- P79 ready") }
    }
}

#if canImport(AndroidBackend)
    struct P79NativeLabel: AndroidViewRepresentable {
        func makeAndroidView(context: Self.Context) -> TextView {
            P79Counts.made += 1
            let view = TextView(
                context.environment.androidActivity,
                environment: context.environment.jniEnv
            )
            view.setText(
                JavaString("a native TextView", environment: context.environment.jniEnv)
                    .as(CharSequence.self)
            )
            return view
        }

        func updateAndroidView(_ view: TextView, context: Self.Context) {}

        static func dismantleAndroidView(_ view: TextView, coordinator: Void) {
            P79Counts.dismantled += 1
        }
    }
#endif

// WinUI and GTK each have their own representable with a dismantle hook, and
// until 2026-10-20 this app never exercised either: on Windows it showed one
// line saying it was Android's. Same counts, same pass condition.
// WinUI 與 GTK 各有自己的 representable 與 dismantle hook,而在 2026-10-20 之前本 app 從未測到它們：在 Windows
// 上只顯示一行「這是 Android 的」。計數與通過條件相同。
#if canImport(WinUIBackend)
    struct P79NativeLabel: WinUIElementRepresentable {
        func makeWinUIElement(context: Self.Context) -> WinUI.TextBlock {
            P79Counts.made += 1
            let block = WinUI.TextBlock()
            block.text = "a native TextBlock"
            return block
        }

        func updateWinUIElement(_ block: WinUI.TextBlock, context: Self.Context) {}

        static func dismantleWinUIElement(_ block: WinUI.TextBlock, coordinator: Void) {
            P79Counts.dismantled += 1
        }
    }
#elseif canImport(GtkBackend)
    struct P79NativeLabel: GtkWidgetRepresentable {
        func makeGtkWidget(context: Self.Context) -> Gtk.Label {
            P79Counts.made += 1
            return Gtk.Label(string: "a native GtkLabel")
        }

        func updateGtkWidget(_ label: Gtk.Label, context: Self.Context) {}

        static func dismantleGtkWidget(_ label: Gtk.Label, coordinator: Void) {
            P79Counts.dismantled += 1
        }
    }
#endif

// AppKit and UIKit since 2026-12-23: their hooks existed all along and nothing showed that they run.
// 自 2026-12-23 起也有 AppKit 與 UIKit:它們的 hook 一直都在，但沒有任何東西證明它們會執行。
#if canImport(UIKitBackend)
    struct P79NativeLabel: UIViewRepresentable {
        func makeUIView(context: Self.Context) -> UILabel {
            P79Counts.made += 1
            let label = UILabel()
            label.text = "a native UILabel"
            return label
        }

        func updateUIView(_ label: UILabel, context: Self.Context) {}

        static func dismantleUIView(_ label: UILabel, coordinator: Void) {
            P79Counts.dismantled += 1
        }
    }
#elseif canImport(AppKitBackend) && !canImport(GtkBackend)
    struct P79NativeLabel: NSViewRepresentable {
        func makeNSView(context: Self.Context) -> NSTextField {
            P79Counts.made += 1
            return NSTextField(labelWithString: "a native NSTextField")
        }

        func updateNSView(_ label: NSTextField, context: Self.Context) {}

        static func dismantleNSView(_ label: NSTextField, coordinator: Void) {
            P79Counts.dismantled += 1
        }
    }
#endif
