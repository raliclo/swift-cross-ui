import DummyBackend
import Testing

@testable @_spi(Backends) import SwiftCrossUI

/// `.ignoresSafeArea(.keyboard)`: what it is offered, and what it reports.
/// `.ignoresSafeArea(.keyboard)`:它得到多少空間，又回報多大。
@MainActor
struct KeyboardSafeAreaTests {
    /// A 300 x 400 window with 150 taken by the keyboard leaves 250.
    /// 300 x 400 的視窗被鍵盤取走 150 之後剩下 250。
    private func layout<V: View>(_ view: V, height: Double = 250) -> (outer: ViewSize, inner: SIMD2<Int>?) {
        let environment = ViewGraphHelpers.environment.with(
            \.keyboardRegion, KeyboardRegion(overlap: 150) { nil }
        )
        let node = ViewGraphNode(for: view, backend: ViewGraphHelpers.backend, environment: environment)
        let result = node.computeLayout(
            proposedSize: ProposedViewSize(300, height), environment: environment
        )
        _ = node.commit()
        return (result.size, node.widget.firstWidget(ofType: DummyBackend.Rectangle.self)?.size)
    }

    @Test("A view that fills its space is laid out under the keyboard, and reports the space left")
    func fills() {
        let ignoring = layout(Color.red.ignoresSafeArea(.keyboard))
        #expect(ignoring.outer == ViewSize(300, 250))
        #expect(ignoring.inner == SIMD2(300, 400))
        let avoiding = layout(Color.red)
        #expect(avoiding.inner == SIMD2(300, 250))
    }

    @Test("A small view keeps its size, and other edges change nothing")
    func unchanged() {
        let small = layout(Color.red.frame(width: 50, height: 60).ignoresSafeArea(.keyboard))
        #expect(small.outer == ViewSize(50, 60))
        let top = layout(Color.red.ignoresSafeArea(.keyboard, edges: .top))
        #expect(top.inner == SIMD2(300, 250))
    }

    @Test("Scrolled content has no keyboard edge")
    func scrolled() {
        let inner = layout(
            ScrollView { Color.red.frame(height: 100).ignoresSafeArea(.keyboard) }
        ).inner
        #expect(inner?.y == 100)
    }

    @Test("The content type chooses a keyboard only when keyboardType does not")
    func contentTypes() {
        #expect(TextContentType.emailAddress.keyboardType == .emailAddress)
        #expect(TextContentType.digits(ascii: true).keyboardType == .asciiCapableNumberPad)
        #expect(TextContentType.text.keyboardType == .default)
        #expect(SubmitLabel.search.title == "Search")
    }
}
