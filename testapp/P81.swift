import DefaultBackend
import Foundation
import SwiftCrossUI
#if canImport(CGtk)
    import CGtk
#elseif canImport(UIKitBackend)
    import UIKit
#elseif canImport(AppKitBackend)
    import AppKit
#endif

// P81: a sheet, an alert, a popover and an open dialog, from either of two
// windows -- each must appear over the window that asked for it.
//
// The number was checked: `ls testapp` gives P0..P80.
//
// Written 2026-10-07, when AndroidBackend gave each window after the first an
// activity of its own (e71a8327) and presentations still went to the first
// one. Each window says its name in every presentation, so a capture shows
// both WHERE it appeared and WHO asked for it: "sheet from window B" over
// window A is the defect.
//
// P81:從兩個視窗中任一個打開 sheet、alert、popover 與開檔對話框——每一個都必須出現在要求它的那個視窗上。
// 編號查過:`ls testapp` 給出 P0..P80。2026-10-07 撰寫：當時 AndroidBackend 已讓第一個之後的每個視窗有自己的
// activity(e71a8327),但呈現仍跑到第一個視窗。每個視窗都在每次呈現中寫出自己的名字，所以一張擷圖就看得出它
// 出現在**哪裡**、是**誰**要求的:window A 上出現「sheet from window B」就是缺陷。

enum P81Log {
    /// Appends a line to p81-debug-events.log (SCUI_DEBUG_EVENTS_DIR) and stdout. / 在 p81-debug-events.log 與 stdout 加一行。
    static func write(_ message: String) {
        FileHandle.standardOutput.write(Data(("[P81] \(message)\n").utf8))
        let path = URL(
            fileURLWithPath: ProcessInfo.processInfo.environment["SCUI_DEBUG_EVENTS_DIR"]
                ?? FileManager.default.currentDirectoryPath
        ).appendingPathComponent("p81-debug-events.log")
        let data = Data("\(Date()) \(message)\n".utf8)
        if let handle = try? FileHandle(forWritingTo: path) {
            _ = try? handle.seekToEnd()
            try? handle.write(contentsOf: data)
            try? handle.close()
        } else {
            try? data.write(to: path)
        }
    }

    /// Asks the platform, not the backend, which window a presentation is on, 1.5 seconds after it was asked for:
    /// "P81 PASS sheet from window B is on P81 window B". A popover is read on iOS only, where it is a presented
    /// controller; WinUI and Android are read off the capture. / 在要求之後 1.5 秒，向平台(而不是 backend)詢問呈現出現在
    /// 哪個視窗上。popover 只在 iOS 上讀取(在那裡它是被呈現的 controller);WinUI 與 Android 從擷圖讀取。
    @MainActor
    static func judge(_ kind: String, from label: String, shown: Bool) {
        guard shown else { return }
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) {
            MainActor.assumeIsolated {
                guard let hosts = hosts() else { return }
                let right = hosts == ["P81 \(label)"]
                write(
                    "P81 \(right ? "PASS" : "FAIL") \(kind) from \(label) is on "
                        + (hosts.isEmpty ? "no window" : hosts.joined(separator: " and "))
                )
            }
        }
    }

    /// The titles of the windows something is presented on, or nil where the app does not read it.
    /// 有東西呈現在其上的視窗標題；app 不讀取的平台為 nil。
    @MainActor
    private static func hosts() -> [String]? {
        #if canImport(CGtk)
            var titles: [String] = []
            let toplevels = gtk_window_list_toplevels()
            defer { g_list_free(toplevels) }
            var node = toplevels
            while let current = node {
                node = current.pointee.next
                guard let raw = current.pointee.data else { continue }
                let window = raw.assumingMemoryBound(to: GtkWindow.self)
                guard gtk_widget_get_visible(raw.assumingMemoryBound(to: GtkWidget.self)) != 0,
                    let parent = gtk_window_get_transient_for(window), let title = gtk_window_get_title(parent)
                else { continue }
                titles.append(String(cString: title))
            }
            return titles
        #elseif canImport(UIKitBackend)
            return UIApplication.shared.connectedScenes
                .compactMap { $0 as? UIWindowScene }
                .flatMap(\.windows)
                .compactMap(\.rootViewController)
                .filter { $0.presentedViewController != nil }
                .map { $0.title ?? "untitled" }
        #elseif canImport(AppKitBackend)
            return NSApplication.shared.windows.filter { $0.attachedSheet != nil }.map(\.title)
        #else
            return nil
        #endif
    }
}

@main
@HotReloadable
struct P81PresentationsApp: App {
    var body: some Scene {
        WindowGroup("P81 window A") {
            #hotReloadable {
                P81RootView(label: "window A")
            }
        }
        .defaultSize(width: 520, height: 420)

        Window("P81 window B", id: "p81-second") {
            #hotReloadable {
                P81RootView(label: "window B")
            }
        }
        .defaultSize(width: 520, height: 420)
        .defaultLaunchBehavior(.suppressed)
    }
}

struct P81RootView: View {
    var label: String
    @State var sheetShown = false
    @State var alertShown = false
    @State var popoverShown = false
    @State var opened = "-"
    @Environment(\.openWindow) var openWindow
    @Environment(\.chooseFile) var chooseFile

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("P81: \(label)")
                .font(.system(size: 18))
            Text("backend -> \(String(describing: DefaultBackend.self))")
            Button("open second window") { openWindow(id: "p81-second") }
            Button("sheet") { sheetShown = true }
            Button("alert") { alertShown = true }
            Button("popover") { popoverShown = true }
                .popover(isPresented: $popoverShown) {
                    Text("popover from \(label)").padding(12)
                }
            Button("open file") {
                Task {
                    let url = await chooseFile()
                    opened = url?.lastPathComponent ?? "cancelled"
                }
            }
            Text("open file -> \(opened)")
            Text("Expected: each presentation appears over \(label) and names it.")
            Text("預期：每個呈現都出現在 \(label) 上，並寫出它的名字。")
        }
        .padding(16)
        .onAppear { P81Log.write("RENDER COMPLETE -- P81 \(label) ready") }
        .onChange(of: sheetShown) { P81Log.judge("sheet", from: label, shown: sheetShown) }
        .onChange(of: alertShown) { P81Log.judge("alert", from: label, shown: alertShown) }
        .onChange(of: popoverShown) { P81Log.judge("popover", from: label, shown: popoverShown) }
        .sheet(isPresented: $sheetShown) {
            VStack(spacing: 12) {
                Text("sheet from \(label)")
                Button("close") { sheetShown = false }
            }
            .padding(24)
        }
        .alert("alert from \(label)", isPresented: $alertShown) {
            Button("OK") {}
        }
    }
}
