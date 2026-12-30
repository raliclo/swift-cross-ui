import DummyBackend
import Testing

@testable @_spi(Backends) import SwiftCrossUI

/// The accessibility modifiers that make an element: traits, headings, children, actions and rotors.
/// 會產生元素的無障礙 modifier:特徵、標題、子元件、動作與 rotor。
@MainActor
@Suite("Accessibility elements")
struct AccessibilityElementTests {
    final class Log {
        var lines: [String] = []
    }

    func element<V: View>(of view: V) throws -> DummyBackend.AccessibilityElement {
        let node = ViewGraphHelpers.committedNode(for: view)
        let widget: DummyBackend.Widget = node.widget
        return try #require(widget.firstWidget(ofType: DummyBackend.AccessibilityElement.self))
    }

    @Test("A chain of modifiers makes one element and describes it once")
    func chain() throws {
        let element = try element(
            of: Text("a")
                .accessibilityAddTraits([.isHeader, .isSelected])
                .accessibilityLabel("A")
                .accessibilityRemoveTraits(.isSelected)
                .accessibilityHeading(.h2)
        )
        #expect(element.updateCount == 1)
        #expect(element.children.count == 1)
        #expect(!(element.children[0].widget is DummyBackend.AccessibilityElement))
        #expect(element.accessibilityStrings["label"] == "A")
        #expect(element.properties.headingLevel == .h2)
        #expect(element.properties.traits(base: [.isStaticText, .isSelected]) == [.isStaticText, .isHeader])
    }

    @Test("The outer of two opposite trait modifiers wins")
    func order() throws {
        let added = try element(of: Text("a").accessibilityRemoveTraits(.isButton).accessibilityAddTraits(.isButton))
        #expect(added.properties.traits(base: []) == .isButton)
        let removed = try element(of: Text("a").accessibilityAddTraits(.isButton).accessibilityRemoveTraits(.isButton))
        #expect(removed.properties.traits(base: .isButton) == [])
    }

    @Test("A container between two modifiers separates their elements")
    func separateElements() throws {
        let outer = try element(
            of: VStack {
                Text("a").accessibilityAddTraits(.isHeader)
                Text("b")
            }
            .accessibilityElement(children: .contain)
        )
        #expect(outer.properties.childBehavior == .contain)
        #expect(outer.properties.addedTraits == [])
        let inner = try #require(
            outer.children[0].widget.firstWidget(ofType: DummyBackend.AccessibilityElement.self)
        )
        #expect(inner.properties.addedTraits == .isHeader)
        #expect(inner.properties.childBehavior == nil)
        #expect(inner.updateCount == 1)
    }

    @Test("Named actions add up; of the same other kind the outer one is kept")
    func actions() throws {
        let log = Log()
        let element = try element(
            of: Text("a")
                .accessibilityAction { log.lines.append("inner") }
                .accessibilityAction(named: "Copy") { log.lines.append("copy") }
                .accessibilityActions {
                    Button("Move") { log.lines.append("move") }
                    Button("Share") { log.lines.append("share") }
                }
                .accessibilityAction(.default) { log.lines.append("outer") }
                .accessibilityAction(.escape) { log.lines.append("escape") }
                .accessibilityAdjustableAction { log.lines.append("\($0)") }
        )
        let properties = element.properties
        #expect(properties.actions.map(\.kind.name) == ["Copy", "Move", "Share", "Activate", "Dismiss"])
        #expect(properties.listedActions(except: [.default]).map(\.kind.name) == ["Copy", "Move", "Share", "Dismiss"])
        properties.action(.default)?()
        properties.action(AccessibilityActionKind(named: Text("Share")))?()
        properties.adjust?(.decrement)
        #expect(log.lines == ["outer", "share", "decrement"])
        #expect(properties.action(.magicTap) == nil)
    }

    @Test("Without accessibilityElement(children:) several children stay and one is taken in")
    func children() {
        var properties = AccessibilityElementProperties()
        #expect(properties.keepsChildren(count: 2))
        #expect(!properties.keepsChildren(count: 1))
        properties.childBehavior = .combine
        #expect(!properties.keepsChildren(count: 2) && properties.readsContent)
        properties.childBehavior = .ignore
        #expect(!properties.keepsChildren(count: 2) && !properties.readsContent)
        properties.childBehavior = .contain
        #expect(properties.keepsChildren(count: 1) && !properties.readsContent)
    }

    @Test("A rotor's entries lead to the views with their ids")
    func rotor() throws {
        struct Message: Identifiable {
            var id: Int
            var name: String
        }
        let messages = [Message(id: 1, name: "one"), Message(id: 2, name: "two"), Message(id: 3, name: "gone")]
        let log = Log()
        let element = try element(
            of: VStack {
                Text("first").id(1)
                Text("second").id(2)
            }
            .accessibilityRotor("Messages", entries: messages, entryLabel: \.name)
            .accessibilityRotor(.headings) {
                AccessibilityRotorEntry("second", id: 2) { log.lines.append("prepared") }
            }
        )
        let rotors = element.properties.rotors
        #expect(rotors.map(\.label) == ["Messages", ""])
        #expect(rotors[1].system == .headings)
        #expect(rotors[0].entries.map(\.label) == ["one", "two", "gone"])
        let widgets = rotors[0].entries.map { $0.target()?.into() as DummyBackend.Widget? }
        #expect((widgets[1] as? DummyBackend.TextView)?.content == "second")
        #expect(widgets[2] == nil)
        #expect(rotors[1].entries[0].target() != nil)
        #expect(log.lines == ["prepared"])
    }

    @Test("Where there is no rotor, two actions go through the entries and stop at the ends")
    func rotorActions() throws {
        func rotor(_ ids: [Int]) throws -> AccessibilityElementProperties.Rotor {
            let element = try element(
                of: VStack {
                    Text("first").id(1)
                    Text("third").id(3)
                }
                .accessibilityRotor("Flagged", entries: ids, entryID: \.self, entryLabel: \.description)
            )
            return element.properties.rotors[0]
        }
        let actions = AccessibilityRotorActions()
        actions.rotors = [try rotor([1, 2, 3]), .init(label: "", system: .headings(level: .h2), entries: [])]
        #expect(actions.names == ["Flagged: next", "Flagged: previous", "Level 2 headings: next", "Level 2 headings: previous"])
        func step(_ action: Int, from entry: Int? = nil) -> String? {
            actions.step(action, from: entry) { ($0.into() as DummyBackend.Widget as? DummyBackend.TextView)?.content }?.element
        }
        #expect(step(0) == "first")
        #expect(step(0) == "third")
        #expect(step(0) == nil)
        #expect(step(1) == "first")
        #expect(step(1) == nil)
        #expect(step(1, from: 2) == "first")
        #expect(step(2) == nil && step(9) == nil)
        // The place is kept by its label when the entries before it go away. 前面的站消失時，以標籤保持位置。
        #expect(step(0) == "third")
        actions.rotors = [try rotor([3])]
        #expect(step(0) == nil)
    }

    @Test("Changed properties reach the same element")
    func update() throws {
        func view(_ isSelected: Bool) -> some View {
            Text("a").accessibilityAddTraits(isSelected ? .isSelected : [])
        }
        let environment = ViewGraphHelpers.environment
        let node = ViewGraphHelpers.committedNode(for: view(false))
        let widget: DummyBackend.Widget = node.widget
        let element = try #require(widget.firstWidget(ofType: DummyBackend.AccessibilityElement.self))
        #expect(element.properties.addedTraits == [])
        _ = node.computeLayout(with: view(true), proposedSize: .unspecified, environment: environment)
        _ = node.commit()
        #expect(element.properties.addedTraits == .isSelected)
    }
}
