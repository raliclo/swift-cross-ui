// An image view that gets a new picture lets the old texture go. GtkBackend made one texture an update and gave its
// own reference to nobody, so each stayed for as long as the app ran: 200 of 200 (2026-12-25).
// Runs under Linux CI Xvfb; macOS widget tests require an AppKit application loop.
// 得到新圖片的 image view 會放開舊的 texture。GtkBackend 每次更新都建立一個 texture,卻沒有把自己的參照交給任何人，所以每一個都活到 app 結束:200 個中有 200 個(2026-12-25)。使用 Linux CI 的 Xvfb;
// macOS widget 測試需要 AppKit 應用程式迴圈。
#if canImport(GtkBackend) && os(Linux)
    import CGtk
    import Foundation
    import Gtk
    import GtkBackend
    import Testing

    @testable @_spi(Backends) import SwiftCrossUI

    @MainActor
    struct GtkImageTextureTests {
        final class Counter {
            var freed = 0
        }

        /// Megabytes of this process in memory. 此行程在記憶體中的 MB 數。
        static func residentMegabytes() -> Int {
            let pages = (try? String(contentsOfFile: "/proc/self/statm", encoding: .utf8))?.split(separator: " ")
            return (pages.flatMap { $0.count > 1 ? Int($0[1]) : nil } ?? 0) * sysconf(Int32(_SC_PAGESIZE)) / 1_048_576
        }

        @Test("updateImageView keeps the texture that is shown and frees the others")
        func textures() throws {
            gtk_init()
            let backend = GtkBackend(appIdentifier: nil)
            let previousBackend = AnimationDriver.shared.backend
            defer { AnimationDriver.shared.backend = previousBackend }
            let environment = EnvironmentValues(backend: backend)
            let widget = backend.createImageView()
            let window = UnsafeMutableRawPointer(gtk_window_new()!).assumingMemoryBound(to: GtkWindow.self)
            gtk_window_set_child(window, widget.widgetPointer)
            defer { gtk_window_destroy(window) }
            let picture = try #require(widget as? Gtk.Picture)

            let (updates, side) = (200, 512)  // 1 MB each / 每個 1 MB
            let counter = Counter()
            let context = Unmanaged.passRetained(counter)
            let before = Self.residentMegabytes()
            for update in 0..<updates {
                backend.updateImageView(
                    widget,
                    rgbaData: [UInt8](repeating: UInt8(update), count: side * side * 4),
                    width: side, height: side, targetWidth: side, targetHeight: side,
                    dataHasChanged: true, environment: environment)
                let texture = try #require(gtk_picture_get_paintable(picture.opaquePointer))
                g_object_weak_ref(
                    UnsafeMutableRawPointer(texture).assumingMemoryBound(to: GObject.self),
                    { data, _ in Unmanaged<Counter>.fromOpaque(data!).takeUnretainedValue().freed += 1 },
                    context.toOpaque())
            }
            print(
                "textures: \(updates) updates of \(side)x\(side), \(updates - counter.freed) textures alive, "
                    + "\(before) MB before and \(Self.residentMegabytes()) MB after")
            #expect(counter.freed == updates - 1)
        }
    }
#endif
