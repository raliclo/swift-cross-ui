#if os(macOS)
    import AppKit
    @testable import AppKitBackend
    import DummyBackend
    @_spi(Backends) @testable import SwiftCrossUI
    import Testing

    /// A List's table is as wide as the scroll view it is in, also after an update.
    /// It grew by `NSTableView`'s 17-point intercell spacing on the second update, so the
    /// selection and the swipe buttons were cut off at the right, and a full swipe was not
    /// recognised (P142, 2026-12-22).
    /// List 的表格與它所在的 scroll view 同寬，更新之後也是。它曾在第二次更新時多出 `NSTableView` 的 17 點 intercell
    /// spacing,於是選取與滑動按鈕的右端被切掉，滑到底也不被辨識(P142,2026-12-22)。
    @MainActor
    @Suite("AppKit list width")
    struct AppKitListWidthTests {
        /// Lays a List of three rows out `updates` times in a 400-point window.
        /// 在 400 點寬的視窗中，把三列的 List 排版 `updates` 次。
        func layOut(updates: Int) throws -> (NSWindow, NSCustomTableView) {
            let backend = AppKitBackend()
            let window = NSWindow(
                contentRect: NSRect(x: 0, y: 0, width: 400, height: 200),
                styleMask: [.borderless],
                backing: .buffered,
                defer: false
            )
            window.isReleasedWhenClosed = false
            // On DummyBackend for the reason AppKitRadioGroupTests gives.
            // 建在 DummyBackend 上，理由見 AppKitRadioGroupTests。
            let environment = EnvironmentValues(backend: DummyBackend()).with(\.window, window)
            let selection = Binding<String?>(get: { nil }, set: { _ in })
            let view = List(["Alpha", "Bravo", "Charlie"], id: \.self, selection: selection) { row in
                HStack {
                    Text(row)
                    Spacer()
                    Text("trailing")
                }
            }
            let node = ViewGraphNode(for: view, backend: backend, environment: environment)
            let content = try #require(window.contentView)
            node.widget.translatesAutoresizingMaskIntoConstraints = false
            content.addSubview(node.widget)
            node.widget.leadingAnchor.constraint(equalTo: content.leadingAnchor).isActive = true
            node.widget.topAnchor.constraint(equalTo: content.topAnchor).isActive = true
            for _ in 0..<updates {
                _ = node.computeLayout(
                    with: view,
                    proposedSize: ProposedViewSize(400, 200),
                    environment: environment
                )
                _ = node.commit()
                window.contentView?.layoutSubtreeIfNeeded()
            }
            let scrollView = try #require(node.widget as? NSScrollView)
            return (window, try #require(scrollView.documentView as? NSCustomTableView))
        }

        @Test("The table is no wider than what is visible", arguments: [1, 2, 3])
        func tableFits(updates: Int) throws {
            let (window, table) = try layOut(updates: updates)
            defer { window.close() }
            let visible = try #require(table.enclosingScrollView).contentSize.width
            #expect(visible == 400)
            #expect(table.frame.width == visible)
        }

        @Test("A row's content fits in the table", arguments: [1, 2, 3])
        func contentFits(updates: Int) throws {
            let (window, table) = try layOut(updates: updates)
            defer { window.close() }
            for row in 0..<3 {
                let content = try #require(table.view(atColumn: 0, row: row, makeIfNecessary: true))
                window.contentView?.layoutSubtreeIfNeeded()
                // The row's views too: the content is laid out 1 point wider than its cell.
                // 列中的 view 也要檢查：內容的版面比它的儲存格寬 1 點。
                func check(_ view: NSView) {
                    let frame = view.convert(view.bounds, to: table)
                    #expect(frame.minX >= 0)
                    #expect(frame.maxX <= 400)
                    view.subviews.forEach(check)
                }
                check(content)
            }
        }
    }
#endif
