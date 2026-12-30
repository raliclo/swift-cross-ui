#if canImport(AppKitBackend)
    import AppKit
    import Testing

    @testable import AppKitBackend
    @testable @_spi(Backends) import SwiftCrossUI

    /// What NSAccessibility reports for the accessibility modifiers. NSAccessibility 對各無障礙 modifier 的回報。
    @MainActor
    @Suite("AppKit accessibility elements")
    struct AppKitAccessibilityElementTests {
        final class Log {
            var lines: [String] = []
        }

        func element<V: SwiftCrossUI.View>(of view: V) throws -> AccessibilityElementView {
            let backend = AppKitBackend()
            let window = backend.createWindow(withDefaultSize: SIMD2(300, 300), id: "window")
            // The initialiser gives the animation driver this backend; other tests need theirs back.
            // 這個初始化會把此 backend 交給動畫驅動器；其他測試需要原本的那個。
            let driver = AnimationDriver.shared
            let previous = driver.backend
            defer { driver.backend = previous }
            let environment = EnvironmentValues(backend: backend).with(\.window, window)
            let node = ViewGraphNode(for: view, backend: backend, environment: environment)
            _ = node.computeLayout(proposedSize: ProposedViewSize(300, 300), environment: environment)
            _ = node.commit()
            func find(_ view: NSView) -> AccessibilityElementView? {
                (view as? AccessibilityElementView) ?? view.subviews.lazy.compactMap(find).first
            }
            return try #require(find(node.widget))
        }

        @Test("A header has the heading role, its level and its text")
        func header() throws {
            let element = try element(of: Text("Title").accessibilityAddTraits(.isHeader).accessibilityHeading(.h2))
            #expect(element.accessibilityRole()?.rawValue == "AXHeading")
            #expect(element.accessibilityLabel() == "Title")
            #expect(element.accessibilityValue() as? Int == 2)
            #expect(element.accessibilityChildren()?.isEmpty == true)
        }

        @Test("Combining joins the labels and turns the buttons into actions")
        func combine() throws {
            let log = Log()
            let element = try element(
                of: HStack {
                    Text("Ann")
                    Text("Lunch")
                    Button("Reply") { log.lines.append("reply") }
                    Button("Delete") { log.lines.append("delete") }
                }
                .accessibilityElement(children: .combine)
                .accessibilityAction(named: "Mark") { log.lines.append("mark") }
            )
            #expect(element.accessibilityRole() == .button)
            #expect(element.accessibilityLabel() == "Ann, Lunch, Reply")
            let actions = try #require(element.accessibilityCustomActions())
            #expect(actions.map(\.name) == ["Mark", "Reply", "Delete"])
            for action in actions { _ = action.handler?() }
            #expect(element.accessibilityPerformPress())
            #expect(log.lines == ["mark", "reply", "delete", "reply"])
        }

        @Test("Ignoring leaves only what the app says; an adjustable element moves both ways")
        func ignore() throws {
            let log = Log()
            let element = try element(
                of: HStack { Text("*"); Text("*") }
                    .accessibilityElement()
                    .accessibilityLabel("Rating")
                    .accessibilityValue("3 of 5")
                    .accessibilityAdjustableAction { log.lines.append("\($0)") }
            )
            #expect(element.accessibilityLabel() == "Rating")
            #expect(element.accessibilityValue() as? String == "3 of 5")
            #expect(element.accessibilityRole() == .incrementor)
            #expect(element.accessibilityPerformIncrement() && element.accessibilityPerformDecrement())
            #expect(log.lines == ["increment", "decrement"])
            #expect(!element.isAccessibilitySelectorAllowed(#selector(NSView.accessibilityPerformPress)))
        }

        @Test("A .contain element round a single button is a group, not that button")
        func containOne() throws {
            let element = try element(of: HStack { Button("Newest") {} }.accessibilityElement(children: .contain).accessibilityLabel("Sort"))
            #expect(element.accessibilityRole() == .group)
            #expect(element.accessibilityLabel() == "Sort")
            #expect(element.accessibilityChildren()?.isEmpty == false)
        }

        @Test("Several children stay without accessibilityElement(children:), and a rotor goes through them")
        func contain() throws {
            let element = try element(
                of: VStack {
                    Text("first").id(1)
                    Text("second").id(2)
                }
                .accessibilityRotor("Unread", entries: [1, 2], entryID: \.self, entryLabel: \.description)
            )
            #expect(element.accessibilityRole() == .group)
            #expect(element.accessibilityChildren()?.isEmpty == false)
            let rotor = try #require(element.accessibilityCustomRotors().first)
            #expect(rotor.label == "Unread")
            let parameters = NSAccessibilityCustomRotor.SearchParameters()
            parameters.searchDirection = .next
            let first = try #require(element.rotor(rotor, resultFor: parameters))
            #expect((first.targetElement as? NSTextField)?.stringValue == "first")
            parameters.currentItem = first
            let second = try #require(element.rotor(rotor, resultFor: parameters))
            #expect((second.targetElement as? NSTextField)?.stringValue == "second")
            parameters.currentItem = second
            #expect(element.rotor(rotor, resultFor: parameters) == nil)
        }

        @Test("A trait that is added is selected, and one that is removed is gone")
        func traits() throws {
            let selected = try element(of: Text("a").accessibilityAddTraits([.isButton, .isSelected]))
            #expect(selected.accessibilityRole() == .button && selected.isAccessibilitySelected())
            let plain = try element(of: Button("Go") {}.accessibilityRemoveTraits(.isButton))
            #expect(plain.accessibilityRole() != .button)
            #expect(plain.accessibilityLabel() == "Go")
        }
    }
#endif
