import DefaultBackend
import Foundation
import SwiftCrossUI

#if canImport(CGtk)
    import CGtk
    import Gtk
    import GtkBackend
#endif
#if os(Android)
    import AndroidBackend
    import AndroidKit
    import SwiftJava
#endif
#if !canImport(CGtk) && canImport(UIKitBackend)
    import UIKit
    import UIKitBackend
#elseif !canImport(CGtk) && canImport(AppKitBackend)
    import AppKit
    import AppKitBackend
#elseif !canImport(CGtk) && canImport(WinUIBackend)
    import WinUI
    import WinUIBackend
#endif

// P134 A native view hosted through a representable shows its content: on Android, through
// AndroidxFragmentRepresentable.
//
// The number was checked: `ls testapp` gives P0..P133, and no branch on origin has a P134
// (2026-12-17).
//
// Until 2026-12-17 nothing in testapp used AndroidxFragmentRepresentable, so its container
// (FragmentRepresentingView.kt, then FragmentRepresentingHooks in Swift) was checked by the
// build alone. On Android the app hosts a real androidx Fragment, made with
// `Fragment(android.R.layout.simple_list_item_1)`, whose TextView is given "P134 fragment
// content" once the fragment has a view. The other backends show the same line through their
// own representable (UILabel, NSTextField, TextBlock, GtkLabel), so the screen reads the same
// everywhere.
//
// The app needs no input. It checks, for up to 6 seconds, that the representable was made once,
// that it was laid out larger than zero (on Android that happens only after the fragment's
// ON_START asked for a new layout: until the fragment has a view its size is zero), and that the
// native view shows the line. On Android it also checks that the TextView is the fragment's,
// inside a FragmentContainerView inside a SwiftViewGroup, attached to the window. It logs
// "P134 PASS" or "P134 FAIL (...)" to p134-debug-events.log (SCUI_DEBUG_EVENTS_DIR), stdout
// (logcat on Android) and the window.
//
// P134 透過 representable 承載的原生 view 會顯示它的內容；在 Android 上經由 AndroidxFragmentRepresentable。
//
// 編號查過:`ls testapp` 給出 P0..P133,origin 上也沒有任何分支有 P134(2026-12-17)。
//
// 2026-12-17 之前 testapp 裡沒有任何東西用到 AndroidxFragmentRepresentable,所以它的容器(FragmentRepresentingView.kt,
// 之後是 Swift 的 FragmentRepresentingHooks)只有建置在檢查。在 Android 上本 app 承載一個真正的 androidx Fragment
// (以 `Fragment(android.R.layout.simple_list_item_1)` 建立),fragment 有了 view 之後，它的 TextView 會被設成
// 「P134 fragment content」。其他 backend 以各自的 representable(UILabel、NSTextField、TextBlock、GtkLabel)顯示同一行，
// 所以每個平台的畫面都一樣。
//
// 這支 app 不需要任何輸入。它在最多 6 秒內檢查:representable 只建立一次；排版出來的尺寸大於零(在 Android 上，這只會在
// fragment 的 ON_START 要求重新排版之後發生：fragment 還沒有 view 時尺寸為零);原生 view 顯示那一行。在 Android 上另外檢查
// 那個 TextView 屬於 fragment、位於 SwiftViewGroup 裡的 FragmentContainerView 之中，且已附加到視窗。結果「P134 PASS」或
// 「P134 FAIL (...)」寫到 p134-debug-events.log(SCUI_DEBUG_EVENTS_DIR)、stdout(Android 上是 logcat)與視窗。
//
// Build this file as a standalone app target.

enum P134 {
    static let title = "P134 Fragment representable"
    static let text = "P134 fragment content"

    nonisolated(unsafe) static var made = 0
    nonisolated(unsafe) static var size = SIMD2<Double>(0, 0)
    /// What the native view shows, read back from it. 原生 view 顯示的內容，從它讀回。
    nonisolated(unsafe) static var shown = ""

    static func log(_ message: String) {
        FileHandle.standardOutput.write(Data((message + "\n").utf8))
        let path = URL(
            fileURLWithPath: ProcessInfo.processInfo.environment["SCUI_DEBUG_EVENTS_DIR"]
                ?? FileManager.default.currentDirectoryPath
        ).appendingPathComponent("p134-debug-events.log")
        let data = Data("\(Date()) \(message)\n".utf8)
        if let handle = try? FileHandle(forWritingTo: path) {
            _ = try? handle.seekToEnd()
            try? handle.write(contentsOf: data)
            try? handle.close()
        } else {
            try? data.write(to: path)
        }
    }

    /// The failures now, or none. 目前的失敗，沒有則為空。
    @MainActor static func failures() -> [String] {
        var failures: [String] = []
        if made != 1 {
            failures.append("made \(made) times, not once")
        }
        if size.x < 1 || size.y < 1 {
            failures.append("laid out at \(size.x) x \(size.y)")
        }
        if shown != text {
            failures.append("shows \"\(shown)\"")
        }
        #if os(Android)
            failures += androidFailures()
        #endif
        return failures
    }

    #if os(Android)
        nonisolated(unsafe) static var fragment: AndroidxFragment?

        /// The fragment's view must be the TextView it inflated, inside the container's
        /// FragmentContainerView, inside the SwiftViewGroup, in the window.
        /// fragment 的 view 必須是它 inflate 出的 TextView,位於容器的 FragmentContainerView 裡、SwiftViewGroup 裡、視窗裡。
        @MainActor static func androidFailures() -> [String] {
            guard let view = fragment?.getView() else {
                return ["the fragment has no view"]
            }
            var failures: [String] = []
            if view.as(TextView.self) == nil {
                failures.append("the fragment's view is not a TextView")
            }
            let parent = view.getParent()?.as(AndroidKit.ViewGroup.self)
            let grandparent = parent?.getParent()?.as(AndroidKit.ViewGroup.self)
            if !(parent?.toString() ?? "").contains("FragmentContainerView") {
                failures.append("parent is \(parent?.toString() ?? "none")")
            }
            if !(grandparent?.toString() ?? "").contains("SwiftViewGroup") {
                failures.append("grandparent is \(grandparent?.toString() ?? "none")")
            }
            if !view.isAttachedToWindow() {
                failures.append("the fragment's view is not attached to the window")
            }
            return failures
        }
    #endif
}

@main
struct P134App: App {
    var body: some Scene {
        WindowGroup(P134.title) {
            P134View()
        }
        .defaultSize(width: 440, height: 360)
    }
}

struct P134Recorder: SwiftCrossUI.View {
    var size: SIMD2<Double>

    var body: some SwiftCrossUI.View {
        P134.size = size
        return Color.clear
    }
}

struct P134View: SwiftCrossUI.View {
    @State var verdict = "Checking"

    var body: some SwiftCrossUI.View {
        VStack(alignment: .leading, spacing: 12) {
            Text(P134.title)
            Text(verdict)
            Text("Below, in a native view:")
            P134Content()
                .background(
                    GeometryReader { proxy in
                        P134Recorder(size: SIMD2(proxy.size.width, proxy.size.height))
                    }
                )
            Text("Expected: the line \"\(P134.text)\" above, and P134 PASS.")
            Text("預期：上方顯示「\(P134.text)」這一行，以及 P134 PASS。")
        }
        .padding(24)
        .onAppear {
            check(after: 1.0, remaining: 10)
        }
    }

    /// Checks every half second, up to 6 seconds after the first; logs the first pass, or the
    /// last failure. 每半秒檢查一次，直到第一次之後 6 秒；記下第一次通過，或最後一次失敗。
    func check(after delay: Double, remaining: Int) {
        DispatchQueue.main.asyncAfter(deadline: .now() + delay) {
            let failures = P134.failures()
            if failures.isEmpty || remaining == 0 {
                let result =
                    failures.isEmpty ? "P134 PASS" : "P134 FAIL (\(failures.joined(separator: "; ")))"
                P134.log("P134 made \(P134.made), size \(P134.size.x) x \(P134.size.y), shows \"\(P134.shown)\"")
                P134.log(result)
                verdict = result
            } else {
                check(after: 0.5, remaining: remaining - 1)
            }
        }
    }
}

#if os(Android)
    // android.R.layout.simple_list_item_1: a public framework id, fixed across releases
    // (android.R.layout in the SDK's android.jar), a single TextView.
    // android.R.layout.simple_list_item_1:公開的框架 id,各版本固定(SDK android.jar 的 android.R.layout),一個 TextView。
    let p134SimpleListItem1: Int32 = 0x0109_0003

    struct P134Content: AndroidxFragmentRepresentable {
        func makeFragment(context: Self.Context) -> AndroidxFragment {
            P134.made += 1
            let fragment = AndroidxFragment(p134SimpleListItem1, environment: context.environment.jniEnv)
            P134.fragment = fragment
            return fragment
        }

        /// Called on every layout; the TextView exists only once the fragment has made its view.
        /// 每次排版都會呼叫;TextView 要等 fragment 做出它的 view 才存在。
        func updateFragment(_ fragment: AndroidxFragment, context: Self.Context) {
            guard let textView = fragment.getView()?.as(TextView.self) else { return }
            if textView.getText()?.toString() != P134.text {
                textView.setText(
                    JavaString(P134.text, environment: context.environment.jniEnv).as(CharSequence.self)
                )
            }
            P134.shown = textView.getText()?.toString() ?? ""
        }
    }
#elseif canImport(CGtk)
    struct P134Content: GtkWidgetRepresentable {
        func makeGtkWidget(context: Context) -> Gtk.Label {
            P134.made += 1
            return Gtk.Label(string: P134.text)
        }

        func updateGtkWidget(_ label: Gtk.Label, context: Context) {
            P134.shown = P134.text
        }
    }
#elseif canImport(UIKitBackend)
    struct P134Content: UIViewRepresentable {
        func makeUIView(context: Context) -> UILabel {
            P134.made += 1
            let label = UILabel()
            label.text = P134.text
            return label
        }

        func updateUIView(_ label: UILabel, context: Context) {
            P134.shown = label.text ?? ""
        }
    }
#elseif canImport(AppKitBackend)
    struct P134Content: NSViewRepresentable {
        func makeNSView(context: Context) -> NSTextField {
            P134.made += 1
            return NSTextField(labelWithString: P134.text)
        }

        func updateNSView(_ field: NSTextField, context: Context) {
            P134.shown = field.stringValue
        }
    }
#elseif canImport(WinUIBackend)
    struct P134Content: WinUIElementRepresentable {
        func makeWinUIElement(context: Context) -> WinUI.TextBlock {
            P134.made += 1
            let block = WinUI.TextBlock()
            block.text = P134.text
            return block
        }

        func updateWinUIElement(_ block: WinUI.TextBlock, context: Context) {
            P134.shown = block.text
        }
    }
#endif
