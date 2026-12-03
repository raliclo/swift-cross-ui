import DummyBackend
import Foundation
import Testing

@testable @_spi(Backends) import SwiftCrossUI

@MainActor
struct ModifierStateAndHitRegionTests {
    final class CapturedState {
        var identity: UUID?
        var draft: Binding<String>?
    }

    struct RowContent: View {
        let captured: CapturedState
        @State var identity = UUID()
        @State var draft = ""

        var body: some View {
            captured.identity = identity
            captured.draft = $draft
            return Text(draft)
        }
    }

    @Test("Showing and hiding a badge preserves the row's state and draft")
    func badgePreservesState() throws {
        let environment = ViewGraphHelpers.environment
        let captured = CapturedState()
        func row(_ count: Int) -> some View {
            RowContent(captured: captured).badge(count).environment(\.isListRowContent, true)
        }
        let node = ViewGraphHelpers.committedNode(for: row(0), proposedSize: ProposedViewSize(200, nil))
        let identity = try #require(captured.identity)
        try #require(captured.draft).wrappedValue = "unsaved draft"
        for count in [3, 0, 1, 0] {
            _ = node.computeLayout(with: row(count), proposedSize: ProposedViewSize(200, nil), environment: environment)
            _ = node.commit()
            #expect(captured.identity == identity)
            #expect(captured.draft?.wrappedValue == "unsaved draft")
        }
    }

    func adoptedShape<V: View>(of view: V) throws -> HitRegion {
        let node = ViewGraphHelpers.committedNode(for: view)
        let target = ViewGraphHelpers.backend.createContainer()
        ViewGraphHelpers.backend.adoptContentShape(of: node.commit(), for: target, wrapping: node.widget)
        return try #require(target.contentShape)
    }

    @Test("Padding translates a content shape without enlarging it")
    func paddedShape() throws {
        let shape = try adoptedShape(
            of: Color.red.frame(width: 80, height: 80).contentShape(Circle()).padding(20)
        )
        #expect(shape.contains([60, 60]))
        #expect(!shape.contains([5, 60]))
        #expect(!shape.contains([60, 5]))
        #expect(!shape.contains([115, 60]))
    }

    @Test("Asymmetric padding uses the same rounded offset as the child widget")
    func asymmetricPadding() throws {
        let shape = try adoptedShape(
            of: Color.red.frame(width: 20, height: 10).contentShape(Rectangle())
                .padding(EdgeInsets(top: 5.5, bottom: 3, leading: 30.5, trailing: 2))
        )
        let offset = Position(30.5, 5.5).vector
        #expect(shape.contains([Double(offset.x) + 1, Double(offset.y) + 1]))
        #expect(!shape.contains([Double(offset.x) - 1, Double(offset.y) + 1]))
        #expect(!shape.contains([Double(offset.x) + 21, Double(offset.y) + 1]))
    }

    @Test("Fixed and flexible frames translate a content shape using their alignment")
    func framedShape() throws {
        let content = Color.red.frame(width: 20, height: 10).contentShape(Rectangle())
        let fixed = try adoptedShape(of: content.frame(width: 100, height: 50, alignment: .bottomTrailing))
        #expect(fixed.contains([90, 45]))
        #expect(!fixed.contains([10, 10]))
        let flexible = try adoptedShape(of: content.frame(minWidth: 100, minHeight: 50, alignment: .bottomTrailing))
        #expect(flexible.contains([90, 45]))
        #expect(!flexible.contains([10, 10]))
    }

    @Test("A geometric effect inside padding is not omitted for the padding widget")
    func effectInsidePadding() throws {
        let view = Color.red.frame(width: 20, height: 20).contentShape(Rectangle())
            .offset(x: 40).padding(10)
        let node = ViewGraphHelpers.committedNode(for: view)
        ViewGraphHelpers.backend.adoptContentShape(of: node.commit(), for: node.widget, wrapping: node.widget)
        let shape = try #require(node.widget.contentShape)
        #expect(shape.contains([55, 15]))
        #expect(!shape.contains([15, 15]))
    }

    @Test("A control created at regular size scales directly and resets on return to regular")
    func dynamicControlSize() {
        let control = ControlSizeScaler(body: TupleView1(Color.red.frame(width: 100, height: 20)))
        let node = ViewGraphHelpers.committedNode(for: control)
        let widget = node.widget
        #expect(!(widget is DummyBackend.GeometricEffectContainer))
        for size in [ControlSize.large, .small, .extraLarge, .regular] {
            let environment = ViewGraphHelpers.environment.with(\.controlSize, size)
            let result = node.computeLayout(proposedSize: .unspecified, environment: environment)
            _ = node.commit()
            #expect(node.widget === widget)
            #expect(widget.appliedGeometricEffect.linearTransform.x == size.scale)
            #expect(widget.appliedGeometricEffect.linearTransform.w == size.scale)
            #expect(result.size == ViewSize(100 * size.scale, 20 * size.scale))
        }
    }
}
