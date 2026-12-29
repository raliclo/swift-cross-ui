import DummyBackend
import Testing

@testable @_spi(Backends) import SwiftCrossUI

/// Toolbar content, what overflows, and which bars are hidden. 工具列的內容、哪些項目溢位，以及哪些列被隱藏。
@MainActor
struct ToolbarContentTests {
    func preferences<V: View>(of view: V) -> PreferenceValues {
        ViewGraphHelpers.computeLayout(of: view).preferences
    }

    @Test("Items, spacers and priorities reach the preferences in order, outer items after inner ones")
    func content() {
        let extra = true
        let items = preferences(
            of: Text("a")
                .toolbar {
                    ToolbarItem("One") {}
                    ToolbarSpacer(.fixed)
                    if extra {
                        ToolbarItem("Two") {}.visibilityPriority(.low)
                    }
                    ToolbarSpacer(placement: .bottomBar)
                }
                .toolbar(ToolbarItem("Three") {})
        ).toolbarItems
        #expect(items.map(\.label) == ["One", "", "Two", "", "Three"])
        #expect(
            items.map(\.kind) == [.button, .spacer(.fixed), .button, .spacer(.flexible), .button]
        )
        #expect(items[2].visibilityPriority == .low)
        #expect(items[3].placement == .bottomBar)
    }

    @Test("Priorities order as SwiftUI's do")
    func priorities() {
        #expect(ToolbarItemVisibilityPriority.low < .automatic)
        #expect(ToolbarItemVisibilityPriority.automatic < .high)
        #expect(ToolbarItemVisibilityPriority(lowerThan: .low) < .low)
        #expect(ToolbarItemVisibilityPriority(higherThan: .high) > .high)
        #expect(ToolbarItemVisibilityPriority(higherThan: .automatic) < .high)
    }

    @Test("The outermost view that names a bar decides, and a hidden bar takes its items along")
    func visibility() {
        let view = Text("a")
            .toolbar {
                ToolbarItem("Top") {}
                ToolbarItem("Bottom", placement: .bottomBar) {}
            }
            .toolbarVisibility(.hidden, for: .bottomBar)
        #expect(preferences(of: view).visibleToolbarItems.map(\.label) == ["Top"])
        #expect(
            preferences(of: view.toolbarVisibility(.visible, for: .bottomBar)).visibleToolbarItems.count == 2
        )
        #expect(preferences(of: view.toolbarVisibility(.hidden)).visibleToolbarItems.isEmpty)
        #expect(
            preferences(of: view.toolbarVisibility(.hidden, for: .windowToolbar)).hides(.navigationBar)
        )
        let status = preferences(of: view.toolbarVisibility(.hidden, for: .statusBar))
        #expect(status.hides(.statusBar) && !status.hides(.automatic))
    }

    func shown(_ items: [ToolbarItem], _ available: Double) -> [String] {
        let widths = items.map { item in
            switch item.kind {
                case .button: 50.0
                case .spacer(.fixed): 10.0
                case .spacer: 0.0
            }
        }
        let shown = ToolbarOverflow.shown(items, widths: widths, available: available, moreWidth: 30)
        return zip(items, shown).filter(\.1).map { $0.0.kind == .button ? $0.0.label : "|" }
    }

    @Test("What does not fit leaves by priority, then from the end")
    func overflow() {
        let items = [
            ToolbarItem("A") {}.visibilityPriority(.low),
            ToolbarItem("B") {},
            ToolbarItem("C") {},
            ToolbarItem("D") {}.visibilityPriority(.high),
        ]
        #expect(shown(items, 200) == ["A", "B", "C", "D"])
        #expect(shown(items, 199) == ["B", "C", "D"])
        #expect(shown(items, 179) == ["B", "D"])
        #expect(shown(items, 100) == ["D"])
        #expect(shown(items, 20) == [])
    }

    @Test("A fixed spacer goes with the button it set apart; a flexible one stays")
    func overflowSpacers() {
        func items(_ sizing: SpacerSizing) -> [ToolbarItem] {
            ToolbarContentList(
                toolbarItems: ToolbarItem("A") {}.toolbarItems + ToolbarSpacer(sizing).toolbarItems
                    + ToolbarItem("B") {}.visibilityPriority(.low).toolbarItems
            ).toolbarItems
        }
        #expect(shown(items(.fixed), 110) == ["A", "|", "B"])
        #expect(shown(items(.fixed), 109) == ["A"])
        #expect(shown(items(.flexible), 90) == ["A", "|"])
    }

    @Test("A toolbar whose actions alone changed counts as the same, and its old buttons run the new actions")
    func currentActions() {
        let actions = ToolbarActions()
        var ran: [String] = []
        let first = actions.take([ToolbarItem("A") { ran.append("old") }])
        #expect(!first.isSame)
        #expect(actions.take([ToolbarItem("A") { ran.append("new") }]).isSame)
        first.items[0].action()
        #expect(ran == ["new"])
        #expect(!actions.take([ToolbarItem("A", isEnabled: false) {}]).isSame)
    }
}
