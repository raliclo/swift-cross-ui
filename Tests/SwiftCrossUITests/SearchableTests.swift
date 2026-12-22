import DummyBackend
import Testing

@testable @_spi(Backends) import SwiftCrossUI

/// searchable(text:placement:prompt:): the field above the content, and what
/// passes between it and the binding.
/// searchable(text:placement:prompt:):內容上方的欄位，以及它與 binding 之間往來的內容。
@MainActor
struct SearchableTests {
    final class Model {
        var text = ""
        var submits = 0
        var binding: Binding<String> {
            Binding(get: { self.text }, set: { self.text = $0 })
        }
    }

    func field<V: View>(
        of view: V,
        width: Double = 300
    ) throws -> (DummyBackend.TextField, ViewGraphNode<V, DummyBackend>) {
        let node = ViewGraphHelpers.committedNode(
            for: view, proposedSize: ProposedViewSize(width, 400)
        )
        func find(_ widget: DummyBackend.Widget) -> DummyBackend.TextField? {
            if let field = widget as? DummyBackend.TextField { return field }
            return widget.getChildren().lazy.compactMap(find).first
        }
        return (try #require(find(node.widget)), node)
    }

    @Test("Typing writes the binding, and Return runs onSubmit once")
    func typing() throws {
        let model = Model()
        let (field, _) = try field(
            of: Text("Content")
                .searchable(text: model.binding, prompt: "Find")
                .onSubmit { model.submits += 1 }
        )
        #expect(field.placeholder == "Find")
        field.changeHandler?("an")
        #expect(model.text == "an")
        field.submitHandler?()
        #expect(model.submits == 1)
    }

    @Test("A text set by the app reaches the field")
    func programmaticText() throws {
        let model = Model()
        model.text = "seed"
        let view = Text("Content").searchable(text: model.binding)
        let (field, node) = try field(of: view)
        #expect(field.placeholder == "Search")
        #expect(field.value == "seed")
        model.text = ""
        _ = node.computeLayout(
            with: view,
            proposedSize: ProposedViewSize(300, 400),
            environment: ViewGraphHelpers.environment
        )
        _ = node.commit()
        #expect(field.value.isEmpty)
    }

    @Test("The placement and the space decide the field's width")
    func placementWidth() throws {
        let model = Model()
        func width(_ placement: SearchFieldPlacement, in space: Double) throws -> Int {
            try field(
                of: Text("Content")
                    .frame(maxWidth: .infinity)
                    .searchable(text: model.binding, placement: placement),
                width: space
            ).0.size.x
        }
        #expect(try width(.automatic, in: 300) == 284)
        #expect(try width(.automatic, in: 800) == 320)
        #expect(try width(.toolbar, in: 800) == 320)
        #expect(try width(.sidebar, in: 800) == 784)
        #expect(try width(.navigationBarDrawer(displayMode: .always), in: 800) == 784)
    }
}
