#if os(macOS)
    import AppKit
    @testable import AppKitBackend
    import DummyBackend
    @_spi(Backends) @testable import SwiftCrossUI
    import Testing

    /// A drag through AppKit's own events lifts an item, and the drop reports it, whatever recognizers
    /// the table or the scroll view has.
    /// 透過 AppKit 自己的事件拖動會拿起項目，放下時回報，無論表格或捲動視圖有哪些辨識器。
    @MainActor
    @Suite("AppKit reordering", .serialized)
    struct AppKitReorderTests {
        struct Item: Identifiable {
            var id: String
        }

        @Test("A mouse drag moves an item, in a stack, a scroll view and a list", arguments: ["stack", "scroll", "list"])
        func drag(kind: String) async throws {
            let backend = AppKitBackend()
            _ = NSApplication.shared
            // Beside other tests a step can take longer than the limit, and then the press would be
            // posted to the app, which ends the run loop of a test process.
            // 與其他測試同時執行時，一個步驟可能比上限更久，按壓便會被投遞給 app,而那會結束測試行程的 run loop。
            NSReorderTarget.holdLimit = 60
            defer { NSReorderTarget.holdLimit = 0.3 }
            // Never shown. / 從不顯示。
            let window = NSWindow(
                contentRect: NSRect(x: 0, y: 0, width: 200, height: 200),
                styleMask: [.borderless], backing: .buffered, defer: false
            )
            window.isReleasedWhenClosed = false
            defer { window.close() }

            let items = ["A", "B", "C", "D"].map(Item.init)
            var moves: [String] = []
            var update: () -> Void = {}
            var environment = EnvironmentValues(backend: DummyBackend()).with(\.window, window)
            environment.onResize = { _ in update() }
            let rows = ForEach(items) { item in Text(item.id).frame(width: 200, height: 40) }
            let report: (IndexSet, Int) -> Void = { moves.append("\($0.first!) to \($1)") }
            let stack = VStack(spacing: 0) { rows.reorderable() }
                .reorderContainer(for: Item.self) { difference in
                    let source = items.firstIndex { $0.id == difference.sources[0] }!
                    var end = items.count
                    if case .before(let id) = difference.destination.position {
                        end = items.firstIndex { $0.id == id }!
                    }
                    report(IndexSet(integer: source), end)
                }
            let view = AnyView(
                Group {
                    switch kind {
                        case "list": List { rows.onMove(perform: report) }
                        case "scroll": ScrollView { stack }
                        default: stack
                    }
                }
            )
            let node = ViewGraphNode(for: view, backend: backend, environment: environment)
            let content = try #require(window.contentView)
            node.widget.translatesAutoresizingMaskIntoConstraints = false
            content.addSubview(node.widget)
            node.widget.leadingAnchor.constraint(equalTo: content.leadingAnchor).isActive = true
            node.widget.topAnchor.constraint(equalTo: content.topAnchor).isActive = true
            update = {
                _ = node.computeLayout(
                    with: view, proposedSize: ProposedViewSize(200, 200), environment: environment
                )
                _ = node.commit()
                content.layoutSubtreeIfNeeded()
            }
            update()

            func send(_ type: NSEvent.EventType, _ y: Double) async throws {
                let event = try #require(
                    NSEvent.mouseEvent(
                        with: type, location: NSPoint(x: 100, y: 200 - y), modifierFlags: [],
                        timestamp: ProcessInfo.processInfo.systemUptime,
                        windowNumber: window.windowNumber, context: nil, eventNumber: 0,
                        clickCount: 1, pressure: 1
                    )
                )
                NSApp.sendEvent(event)
                try await Task.sleep(nanoseconds: 30_000_000)
            }
            try await send(.leftMouseDown, 20)
            for y in stride(from: 30.0, through: 100, by: 10) { try await send(.leftMouseDragged, y) }
            try await send(.leftMouseUp, 100)
            try await Task.sleep(nanoseconds: 300_000_000)
            #expect(moves == [kind == "list" ? "0 to 2" : "0 to 3"])
        }
    }
#endif
