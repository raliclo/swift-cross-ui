import DummyBackend
import Testing

@testable @_spi(Backends) import SwiftCrossUI

/// Materials and glass: what the modifiers hand a backend. How they look, and that they are
/// sampled from what is behind them, is P156's screenshot check.
///
/// 材質與玻璃：modifier 交給 backend 的內容。外觀，以及它們確實取樣自後方內容，由 P156 的截圖檢查。
@MainActor
@Suite("Materials and glass")
struct BackdropEffectTests {
    /// Every backdrop container below the view, in order. / 該 view 之下的所有背景效果容器，依序。
    private func containers(
        of view: some View, size: ViewSize = ViewSize(200, 40)
    ) -> [DummyBackend.BackdropContainer] {
        let backend = DummyBackend()
        let window = backend.createWindow(withDefaultSize: nil, id: "window")
        let environment = EnvironmentValues(backend: backend).with(\.window, window)
        let node = ViewGraphNode(for: view, backend: backend, environment: environment)
        _ = node.computeLayout(proposedSize: ProposedViewSize(size), environment: environment)
        _ = node.commit()
        func walk(_ widget: DummyBackend.Widget) -> [DummyBackend.BackdropContainer] {
            ((widget as? DummyBackend.BackdropContainer).map { [$0] } ?? [])
                + (widget.getChildren() + [(widget as? DummyBackend.Button)?.label].compactMap { $0 }).flatMap(walk)
        }
        return walk(node.widget)
    }

    @Test("A material background reaches the backend as that material, cut to the shape")
    func materialBackground() throws {
        let found = containers(
            of: Color.red.background(.thinMaterial, in: RoundedRectangle(cornerRadius: 9))
        )
        let container = try #require(found.first)
        #expect(found.count == 1)
        #expect(container.effect?.style == .material(.thin))
        #expect(container.child == nil)
        #expect(container.shape?.cornerRadius == 9)
        #expect(container.shape?.size == ViewSize(200, 40))
    }

    @Test("Glass wraps its content, and its default shape is a capsule")
    func glass() throws {
        let container = try #require(
            containers(of: Color.red.glassEffect(.clear.tint(.green).interactive())).first
        )
        #expect(container.effect?.style == .clearGlass)
        #expect(container.effect?.isInteractive == true)
        #expect(container.effect?.tint != nil)
        #expect(container.child != nil)
        #expect(container.shape?.cornerRadius == 20)
    }

    @Test("A shape whose corners are not round has a path and no radius")
    func ellipse() throws {
        let container = try #require(
            containers(of: Color.red.glassEffect(in: Ellipse())).first
        )
        #expect(container.shape?.cornerRadius == nil)
        #expect(container.shape?.path.actions.isEmpty == false)
    }

    @Test("Identity glass draws nothing; every other effect has a drawing")
    func drawings() {
        #expect(BackdropEffect(style: .identity).drawing() == nil)
        let fills = Material.Kind.allCases.dropLast().compactMap {
            BackdropEffect(style: .material($0)).drawing()?.fill.opacity
        }
        // Thinnest first, and each one hides more. / 由薄到厚，每一種遮住的都更多。
        #expect(fills.count == 5)
        #expect(fills == fills.sorted())
        #expect(Set(fills).count == 5)
    }

    @Test("A tint moves the fill towards its colour, and a press brightens it")
    func tintAndPress() throws {
        let green = Color.Resolved(red: 0, green: 1, blue: 0)
        let plain = try #require(BackdropEffect(style: .regularGlass).drawing())
        let tinted = try #require(BackdropEffect(style: .regularGlass, tint: green).drawing())
        let pressed = try #require(BackdropEffect(style: .regularGlass).drawing(isPressed: true))
        #expect(tinted.fill.red < plain.fill.red)
        #expect(tinted.fill.opacity > plain.fill.opacity)
        #expect(pressed.fill.opacity > plain.fill.opacity)
    }

    @Test("A glass button's label is on glass, tinted for the prominent one")
    func buttons() throws {
        let plain = containers(of: Button("a") {}.buttonStyle(.glass))
        #expect(plain.first?.effect?.style == .regularGlass)
        #expect(plain.first?.effect?.tint == nil)
        let prominent = containers(of: Button("a") {}.buttonStyle(.glassProminent))
        #expect(prominent.first?.effect?.tint != nil)
    }
}
