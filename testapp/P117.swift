import DefaultBackend
import Foundation
import SwiftCrossUI
#if canImport(CGtk)
    import CGtk
#endif

// P117 TextEditor sizing on GtkBackend: reproduces todo item 16, GTK's
// "Widget reports min width of 4 for height of 18, but overall min width of
// 10" warning, which SoftPCB-UI prints 22 times on its tab 8.
//
// The suspect is SoftPCB-UI's TextEditor (CrossleaderPane.swift:284): empty
// text, `.frame(height: 80)` with no width, `.background` and
// `.cornerRadius(6)`, in a leading VStack with spacing 6. P2's TextEditor,
// with a fixed width of 560 and text in it, prints nothing. GTK prints the
// warning (gtksizerequestcache.c, a G_ENABLE_DEBUG build such as C:/gtk4)
// when a widget's minimum width for a given height is smaller than its
// minimum width for no height, so the width the editor is given matters.
//
// P117_VARIANT picks one shape, so a warning can be pinned to it; unset shows
// all four:
//   a  SoftPCB-UI's: empty, height 80, background, corner radius
//   b  a without the background and corner radius
//   c  a with text in it
//   d  a with a fixed width of 560, as P2 (the control)
//   e  SoftPCB-UI's BubbleText: one Text per paragraph, " " and "." among
//      them, each .frame(width: 640) -- the shape that warned
// Count the warnings in the app's stderr.
//
// P117 GtkBackend 上的 TextEditor 尺寸：重現 todo 第 16 項,GTK 的「Widget reports min width of 4 for height of 18, but overall
// min width of 10」警告,SoftPCB-UI 在 tab 8 印出 22 次。嫌疑是 SoftPCB-UI 的 TextEditor(CrossleaderPane.swift:284):空文字、
// 只有 `.frame(height: 80)` 沒有寬度、`.background` 與 `.cornerRadius(6)`,放在 spacing 6 的靠左 VStack 裡。P2 的 TextEditor
// 寬度固定 560 且有文字，什麼都沒印。GTK 在 widget 給定高度時的最小寬度小於不限高度時的最小寬度時印出這個警告
// (gtksizerequestcache.c,需 G_ENABLE_DEBUG 建置，例如 C:/gtk4),所以 editor 拿到的寬度是關鍵。P117_VARIANT 選一種形狀，好把
// 警告歸到它身上；不設時四種都顯示:a 是 SoftPCB-UI 的形狀(空、高 80、背景、圓角),b 是 a 去掉背景與圓角,c 是 a 加上文字，
// d 是 a 加上固定寬度 560(與 P2 相同，對照組)。到 app 的 stderr 數警告。
//
// Build this file as a standalone app target.

enum P117Log {
    /// Appends a line to p117-debug-events.log (SCUI_DEBUG_EVENTS_DIR) and stdout. / 在 p117-debug-events.log 與 stdout 加一行。
    static func write(_ message: String) {
        FileHandle.standardOutput.write(Data(("[P117] \(message)\n").utf8))
        let path = URL(
            fileURLWithPath: ProcessInfo.processInfo.environment["SCUI_DEBUG_EVENTS_DIR"]
                ?? FileManager.default.currentDirectoryPath
        ).appendingPathComponent("p117-debug-events.log")
        let data = Data("\(Date()) \(message)\n".utf8)
        if let handle = try? FileHandle(forWritingTo: path) {
            _ = try? handle.seekToEnd()
            try? handle.write(contentsOf: data)
            try? handle.close()
        } else {
            try? data.write(to: path)
        }
    }

    nonisolated(unsafe) static var sizes: [String: SIMD2<Int>] = [:]
    nonisolated(unsafe) static var judged = false

    /// What each editor was laid out at, that the typed text arrived, and on GTK the contract behind the warning.
    /// 每個 editor 的排版尺寸、輸入的文字有沒有送到，以及 GTK 上那個警告背後的約定。
    @MainActor
    static func judge(typed: String) {
        guard !judged else { return }
        judged = true
        var failures: [String] = []
        for (name, size) in sizes.sorted(by: { $0.key < $1.key }) { write("editor \(name) is \(size.x)x\(size.y)") }
        for name in ["a", "b", "c"] {
            guard let size = sizes[name] else {
                failures.append("editor \(name) was not laid out")
                continue
            }
            // No width given: the editor takes what the stack offers, the same for all three. / 沒有給寬度:editor 取得
            // stack 提供的寬度，三者相同。
            if size.y != 80 || size.x < 100 || size.x != sizes["a"]?.x {
                failures.append("editor \(name) is \(size.x)x\(size.y), want editor a's width by 80")
            }
        }
        if sizes["d"] != SIMD2(560, 80) { failures.append("editor d is \(String(describing: sizes["d"])), want 560x80") }
        if typed.lowercased() != "ab" { failures.append("editor a holds \"\(typed)\", want ab") }
        #if canImport(CGtk)
            failures += narrowerForAHeight()
        #endif
        write(failures.isEmpty ? "P117 PASS" : "P117 FAIL (\(failures.joined(separator: "; ")))")
    }

    #if canImport(CGtk)
        /// GTK's warning, asked of every widget instead of waited for: only a G_ENABLE_DEBUG build prints it, but any
        /// build answers gtk_widget_measure. A widget's least width for its height may not be below its least width
        /// for any height. / 向每個 widget 詢問 GTK 的那個警告，而不是等它印出來：只有 G_ENABLE_DEBUG 建置會印，但任何建置都
        /// 回答 gtk_widget_measure。widget 在某高度下的最小寬度，不可以小於不限高度時的最小寬度。
        @MainActor
        private static func narrowerForAHeight() -> [String] {
            var wrong: [String] = []
            var asked = 0
            func least(_ widget: UnsafeMutablePointer<GtkWidget>, _ height: gint) -> gint {
                var minimum: gint = 0
                var natural: gint = 0
                gtk_widget_measure(widget, GTK_ORIENTATION_HORIZONTAL, height, &minimum, &natural, nil, nil)
                return minimum
            }
            func walk(_ widget: UnsafeMutablePointer<GtkWidget>) {
                let height = gtk_widget_get_height(widget)
                if gtk_widget_get_mapped(widget) != 0, height > 0 {
                    asked += 1
                    let (any, given) = (least(widget, -1), least(widget, height))
                    if given < any {
                        let type = String(cString: g_type_name_from_instance(UnsafeMutablePointer(OpaquePointer(widget))))
                        wrong.append("\(type) reports min width \(given) for height \(height), but \(any) overall")
                    }
                }
                var child = gtk_widget_get_first_child(widget)
                while let current = child {
                    walk(current)
                    child = gtk_widget_get_next_sibling(current)
                }
            }
            let toplevels = gtk_window_list_toplevels()
            defer { g_list_free(toplevels) }
            var node = toplevels
            while let current = node {
                if let raw = current.pointee.data { walk(raw.assumingMemoryBound(to: GtkWidget.self)) }
                node = current.pointee.next
            }
            write("measured \(asked) widgets, \(wrong.count) narrower for their height")
            return Array(wrong.prefix(5))
        }
    #endif
}

/// Reports the size its editor was given. / 回報它的 editor 取得的尺寸。
struct P117Size: View {
    let name: String

    var body: some View {
        GeometryReader { geometry in
            let size = SIMD2(Int(geometry.size.width.rounded()), Int(geometry.size.height.rounded()))
            Color.clear.onChange(of: size, initial: true) { P117Log.sizes[name] = size }
        }
    }
}

@main
struct P117App: App {
    var body: some Scene {
        WindowGroup("P117 TextEditor sizing") {
            P117View()
        }
        .defaultSize(width: 760, height: 620)
    }
}

struct P117View: View {
    static let variant = ProcessInfo.processInfo.environment["P117_VARIANT"] ?? "all"

    @State var emptyA = ""
    @State var emptyB = ""
    @State var filledC = "Some prompt text\nover two lines"
    @State var emptyD = ""
    static let paragraphs = ["First paragraph of a reply", " ", "Second paragraph", ".", "x"]

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                Text("P117: TextEditor sizing (todo item 16), variant \(Self.variant)")
                    .padding(.bottom, 8)
                if Self.shows("a") {
                    section("a: empty, height 80, background, corner radius") {
                        TextEditor(text: $emptyA)
                            .frame(height: 80)
                            .background(P117Size(name: "a"))
                            .background(Color.gray)
                            .cornerRadius(6)
                    }
                }
                if Self.shows("b") {
                    section("b: empty, height 80") {
                        TextEditor(text: $emptyB)
                            .frame(height: 80)
                            .background(P117Size(name: "b"))
                    }
                }
                if Self.shows("c") {
                    section("c: text, height 80, background, corner radius") {
                        TextEditor(text: $filledC)
                            .frame(height: 80)
                            .background(P117Size(name: "c"))
                            .background(Color.gray)
                            .cornerRadius(6)
                    }
                }
                if Self.shows("d") {
                    section("d: empty, 560 x 80, background, corner radius (control)") {
                        TextEditor(text: $emptyD)
                            .frame(width: 560, height: 80)
                            .background(P117Size(name: "d"))
                            .background(Color.gray)
                            .cornerRadius(6)
                    }
                }
                if Self.shows("e") {
                    // SoftPCB-UI's BubbleText: one Text per paragraph, a blank
                    // paragraph as " ", each in a fixed-width frame. The one that
                    // reproduced (SoftPCB-W11, 2026-11-14).
                    // SoftPCB-UI 的 BubbleText:每段一個 Text,空段落是 " ",每個都放在固定寬度的框裡。重現出來的就是這個
                    // (SoftPCB-W11,2026-11-14)。
                    section("e: one Text per paragraph, \" \" and \".\" among them, 640 wide") {
                        VStack(alignment: .leading, spacing: 0) {
                            ForEach(Array(Self.paragraphs.enumerated()), id: \.offset) { item in
                                Text(item.element)
                                    .frame(width: 640, alignment: .leading)
                            }
                        }
                    }
                }
            }
            .padding(12)
        }
        .onAppear {
            P117Log.write("P117 ready variant=\(Self.variant)")
            P117Log.write("RENDER COMPLETE -- P117 ready")
            DispatchQueue.main.asyncAfter(deadline: .now() + 60) {
                MainActor.assumeIsolated {
                    if !P117Log.judged { P117Log.judge(typed: emptyA) }
                }
            }
        }
        .onChange(of: emptyA) {
            // The action files type "ab" into editor a. iOS may capitalise. / 動作檔在 editor a 輸入「ab」;iOS 可能轉成大寫。
            guard emptyA.lowercased() == "ab" else { return }
            DispatchQueue.main.asyncAfter(deadline: .now() + 1) {
                MainActor.assumeIsolated { P117Log.judge(typed: emptyA) }
            }
        }
    }

    static func shows(_ name: String) -> Bool {
        variant == "all" || variant == name
    }

    /// One SoftPCB-shaped block: a caption, the editor, a row of buttons.
    /// 一個 SoftPCB 形狀的區塊：說明、editor、一列按鈕。
    func section<Editor: View>(_ title: String, @ViewBuilder editor: () -> Editor) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title)
            editor()
            HStack(spacing: 8) {
                Button("Send") {}
                Button("Stop") {}
            }
        }
        .padding(.bottom, 12)
    }
}
