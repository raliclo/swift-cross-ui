import DummyBackend
import Testing

@testable @_spi(Backends) import SwiftCrossUI

/// A button whose label takes all the width it is offered. A stack asks each child for its size at an
/// infinite length to learn how flexible it is, the label answers with infinity, and `Int(.infinity)`
/// trapped (found 2026-12-23 with `HStack { Button { } label: { Text("a").frame(maxWidth: .infinity) } }`).
/// 標籤會佔滿所提議寬度的按鈕。stack 為了得知子 view 的彈性，會以無限長度詢問尺寸;標籤回答無限大，而 `Int(.infinity)` 會 trap
/// (2026-12-23 以 `HStack { Button { } label: { Text("a").frame(maxWidth: .infinity) } }` 發現)。
@MainActor
struct InfiniteButtonLabelTests {
    func wideButton(_ title: String) -> some View {
        Button {
        } label: {
            Text(title).frame(maxWidth: .infinity)
        }
    }

    @Test("Wide buttons share a row")
    func row() {
        let node = ViewGraphHelpers.committedNode(
            for: HStack(spacing: 0) {
                wideButton("One")
                wideButton("Two")
            },
            proposedSize: ProposedViewSize(400, 100)
        )
        #expect(node.currentLayout?.size.width == 400)
    }

    @Test("A wide button leaves a fixed sibling its own width")
    func besideFixed() {
        let result = ViewGraphHelpers.computeLayout(
            of: HStack(spacing: 0) {
                Color.red.frame(width: 50, height: 10)
                wideButton("One")
            },
            proposedSize: ProposedViewSize(300, 100)
        )
        #expect(result.size.width == 300)
    }

    @Test("A wide toggle button in a row")
    func toggle() {
        let result = ViewGraphHelpers.computeLayout(
            of: HStack(spacing: 0) {
                Toggle(isOn: .constant(true)) {
                    Text("On").frame(maxWidth: .infinity)
                }
                .toggleStyle(.button)
                Color.red.frame(width: 50, height: 10)
            },
            proposedSize: ProposedViewSize(300, 100)
        )
        #expect(result.size.width == 300)
    }

    @Test("An infinite proposal gives an infinite width and a finite height")
    func infiniteProposal() {
        let size = ViewGraphHelpers.computeLayout(
            of: wideButton("One"), proposedSize: ProposedViewSize(.infinity, nil)
        ).size
        #expect(size.width == .infinity)
        #expect(size.height.isFinite)
    }

    @Test("A label that is not infinite keeps its size")
    func finiteLabel() {
        let label = ViewGraphHelpers.computeLayout(of: Text("Button")).size
        let button = ViewGraphHelpers.computeLayout(of: Button("Button") {}).size
        let padding = ViewGraphHelpers.backend.buttonPadding(in: ViewGraphHelpers.environment)
        #expect(button.width == label.width.rounded(.down) + Double(padding.x))
        #expect(button.height == label.height.rounded(.down) + Double(padding.y))
    }
}
