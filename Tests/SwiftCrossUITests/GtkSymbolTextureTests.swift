// A symbol that is drawn again lets its old texture go. On macOS GtkBackend draws SF Symbols itself, in three places:
// `Image(systemName:)`, toolbar items and tab icons. Each made a texture, handed it to a picture that takes a
// reference of its own, and never released it. Measuring a symbol made one more, which nothing showed at all.
//
// Each test is a process of its own that ends before the run loop goes on: GTK for macOS drains its own autorelease
// pool from a run loop observer, and under the test runner's loop that stops the process ("autorelease pool page
// corrupted", 2026-12-25). Widgets are made there, but no window is.
//
// 重畫的符號會放開舊的 texture。GtkBackend 在 macOS 上自己畫 SF Symbol,共三個地方:`Image(systemName:)`、工具列項目與分頁圖示。
// 每一處都建立 texture、交給自己持有參照的 picture,卻從未釋放。量測符號的大小還會再多建立一個完全沒人顯示的 texture。
//
// 每個測試都是獨立的行程，並在 run loop 繼續之前結束:macOS 版 GTK 由 run loop observer 清空自己的 autorelease pool,
// 而在測試執行器的 loop 底下，那會中止行程(「autorelease pool page corrupted」,2026-12-25)。那裡會建立 widget,但不建立視窗。
#if canImport(GtkBackend) && os(macOS)
    import CGtk
    import Darwin
    import Foundation
    import Gtk
    import Testing

    @testable import GtkBackend
    @testable @_spi(Backends) import SwiftCrossUI

    @Suite("GtkBackend symbol textures", .serialized)
    struct GtkSymbolTextureTests {
        /// Runs in the child process, prints what it counted, and exits. 在子行程中執行，印出數到的結果後結束。
        @MainActor
        struct Child {
            final class Counter {
                var seen = 0
                var freed = 0
            }

            static let updates = 50
            let counter = Counter()
            let backend: GtkBackend
            let environment: EnvironmentValues
            let symbol: SystemSymbol

            init() {
                guard gtk_init_check() != 0, let symbol = SystemSymbol.named("trash") else {
                    Self.finish("GTK found no display, or there is no symbol")
                }
                backend = GtkBackend(appIdentifier: nil)
                environment = EnvironmentValues(backend: backend)
                self.symbol = symbol
            }

            static func finish(_ message: String) -> Never {
                print(message)
                fflush(stdout)
                exit(0)
            }

            /// Counts the texture of every picture under `widget`, and again when it is freed.
            /// 計算 `widget` 之下每個 picture 的 texture,並在它被釋放時再數一次。
            func watch(_ widget: UnsafeMutablePointer<GtkWidget>) {
                let object = UnsafeMutableRawPointer(widget)
                if g_type_check_instance_is_a(
                    object.assumingMemoryBound(to: GTypeInstance.self), gtk_picture_get_type()) != 0,
                    let texture = gtk_picture_get_paintable(OpaquePointer(object))
                {
                    counter.seen += 1
                    g_object_weak_ref(
                        UnsafeMutableRawPointer(texture).assumingMemoryBound(to: GObject.self),
                        { data, _ in Unmanaged<Counter>.fromOpaque(data!).takeUnretainedValue().freed += 1 },
                        Unmanaged.passRetained(counter).toOpaque())
                }
                var child = gtk_widget_get_first_child(widget)
                while let current = child {
                    watch(current)
                    child = gtk_widget_get_next_sibling(current)
                }
            }

            func finish() -> Never {
                Self.finish("\(counter.seen) shown, \(counter.seen - counter.freed) alive")
            }

            func symbolView() -> Never {
                let view = backend.createSymbolView()
                for _ in 0..<Self.updates {
                    backend.updateSymbolView(view, symbol: symbol, environment: environment)
                    watch(view.widgetPointer)
                }
                finish()
            }

            func toolbar() -> Never {
                // In a parent, as in the header bar: a widget that never had one keeps its first reference.
                // 放進一個 parent,與在 header bar 中相同：從未有過 parent 的 widget 會留住它的第一個參照。
                let parent = backend.createContainer()
                for update in 0..<Self.updates {
                    backend.removeAllChildren(of: parent)
                    let item = ToolbarItem("Delete \(update)", systemImage: "trash") {}
                    backend.insert(backend.makeToolbarButton(for: item), into: parent, at: 0)
                    watch(parent.widgetPointer)
                }
                finish()
            }

            func tabs() -> Never {
                let view = backend.createTabView(content: backend.createContainer())
                for update in 0..<Self.updates {
                    backend.updateTabView(
                        view, items: [TabViewItem(title: "Tab \(update)", symbol: symbol)],
                        environment: environment, onSelect: { _ in }, onChromeChange: {})
                    watch(view.widgetPointer)
                }
                finish()
            }

            /// Megabytes this process holds, as Activity Monitor counts them. 此行程佔用的 MB 數，與活動監視器的算法相同。
            func footprint() -> Int {
                var info = rusage_info_v2()
                _ = withUnsafeMutablePointer(to: &info) {
                    $0.withMemoryRebound(to: rusage_info_t?.self, capacity: 1) {
                        proc_pid_rusage(getpid(), RUSAGE_INFO_V2, $0)
                    }
                }
                return Int(info.ri_phys_footprint) / 1_048_576
            }

            /// 60 sizes of a symbol 400 points high; its picture takes about 3 MB. 量測一個 400 點高的符號 60 次；其圖片約佔 3 MB。
            func size() -> Never {
                let view = backend.createSymbolView()
                let large = environment.with(\.font, .system(size: 400))
                let measure = { [backend, symbol] in
                    autoreleasepool { _ = backend.size(ofSymbol: symbol, whenDisplayedIn: view, environment: large) }
                }
                measure()
                let before = footprint()
                for _ in 0..<60 { measure() }
                Self.finish("\(footprint() - before)")
            }
        }

        /// What the child printed. 子行程印出的內容。
        func output(_ place: String, _ result: ExitTest.Result?) -> String {
            let text = (String(bytes: result?.standardOutputContent ?? [], encoding: .utf8) ?? "")
                .trimmingCharacters(in: .whitespacesAndNewlines)
            print("symbol textures, \(place): \(text)")
            return text
        }

        @Test("Image(systemName:) keeps only the texture it shows")
        func symbolView() async {
            let result = await #expect(processExitsWith: .success, observing: [\.standardOutputContent]) {
                await MainActor.run { Child().symbolView() }
            }
            #expect(output("Image(systemName:)", result) == "50 shown, 1 alive")
        }

        @Test("A toolbar item keeps only the texture it shows")
        func toolbar() async {
            let result = await #expect(processExitsWith: .success, observing: [\.standardOutputContent]) {
                await MainActor.run { Child().toolbar() }
            }
            #expect(output("toolbar", result) == "50 shown, 1 alive")
        }

        /// GTK itself keeps the first label a notebook page had for as long as the page is there (GTK 4.24.2, seen without
        /// this code), so one more texture may be alive. One a page, and it does not grow.
        /// GTK 自己會保留 notebook 頁面的第一個 label,直到該頁消失(GTK 4.24.2,不經這段程式碼也看得到),所以可能多一個 texture
        /// 還活著。每頁一個，不會增加。
        @Test("A tab keeps only the texture it shows")
        func tabs() async {
            let result = await #expect(processExitsWith: .success, observing: [\.standardOutputContent]) {
                await MainActor.run { Child().tabs() }
            }
            #expect(["50 shown, 1 alive", "50 shown, 2 alive"].contains(output("tab icon", result)))
        }

        @Test("Measuring a symbol keeps no picture of it")
        func size() async throws {
            let result = await #expect(processExitsWith: .success, observing: [\.standardOutputContent]) {
                await MainActor.run { Child().size() }
            }
            let megabytes = try #require(Int(output("MB more after 60 sizes", result)))
            #expect(megabytes < 50)
        }
    }
#endif
