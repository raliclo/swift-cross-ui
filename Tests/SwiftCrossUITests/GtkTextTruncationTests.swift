// Native font metrics can exceed the requested line height without wrapping.
// 原生字型的行高可能超過指定行高，即使文字沒有換行。
// Runs under Linux CI Xvfb; macOS widget tests require an AppKit application loop.
// 使用 Linux CI 的 Xvfb；macOS widget 測試需要 AppKit 應用程式迴圈。
#if canImport(GtkBackend) && os(Linux)
    import CGtk
    import Gtk
    import GtkBackend
    import Testing

    @testable @_spi(Backends) import SwiftCrossUI

    @MainActor
    struct GtkTextTruncationTests {
        @Test(
            "Head and middle truncation retain letters with taller native metrics",
            arguments: [Text.TruncationMode.head, .middle]
        )
        func nativeLineHeight(mode: Text.TruncationMode) throws {
            gtk_init()
            let backend = GtkBackend(appIdentifier: nil)
            let widget = backend.createTextView()
            let window = UnsafeMutableRawPointer(gtk_window_new()!).assumingMemoryBound(to: GtkWindow.self)
            gtk_window_set_child(window, widget.widgetPointer)
            defer { gtk_window_destroy(window) }
            let font = Font.system(size: 13).pointSize(20)
            // Environment construction installs a global animation backend; restore it.
            // 環境建構會設定全域動畫 backend；測試結束時還原，避免污染其他測試。
            let previousBackend = AnimationDriver.shared.backend
            defer { AnimationDriver.shared.backend = previousBackend }
            let environment = EnvironmentValues(backend: backend)
                .with(\.font, font)
                .with(\.lineLimitSettings, LineLimit(limit: 1, reservesSpace: false))
                .with(\.truncationMode, mode)
            let text = Text("A sentence too long for its frame")
            _ = text.computeLayout(
                widget,
                proposedSize: ProposedViewSize(120, nil),
                environment: environment,
                backend: backend
            )
            let rendered = try #require(widget as? Gtk.Label).label
            let nativeLine = backend.size(
                of: "M", whenDisplayedIn: widget,
                proposedWidth: nil, proposedHeight: nil, environment: environment
            )
            #expect(Double(nativeLine.y) > environment.resolvedFont.lineHeight)
            #expect(rendered.contains("…"))
            #expect(rendered.count > 1)
            if mode == .head { #expect(rendered.hasSuffix("frame")) }
            if mode == .middle { #expect(rendered.hasPrefix("A")) }
        }
    }
#endif
