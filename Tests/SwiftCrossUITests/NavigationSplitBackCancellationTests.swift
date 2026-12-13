import DummyBackend
import Foundation
import Testing

@testable @_spi(Backends) import SwiftCrossUI

extension DummyBackend: BackendFeatures.BackNavigation {
    public func setBackNavigationHandler(ofWindow window: Window, to action: (@MainActor () -> Bool)?) {}
}

@MainActor
struct NavigationSplitBackCancellationTests {
    @Test("Cancelling compact Back restores the selected row and detail")
    func cancelledSplitBackRestoresSelection() async throws {
        defer { _ = NavigationBackRegistry.takeLastUndo() }
        let backend = DummyBackend()
        let window = backend.createWindow(withDefaultSize: nil, id: "review-split")
        let environment = EnvironmentValues(backend: backend)
            .with(\.window, window).with(\.horizontalSizeClass, .compact)
        let helpers = NavigationSplitViewTests()
        let node = ViewGraphNode(
            for: NavigationSplitViewTests.TwoColumns(),
            backend: backend,
            environment: environment
        )
        _ = node.computeLayout(proposedSize: ProposedViewSize(390, 800), environment: environment)
        _ = node.commit()
        let list = try #require(helpers.list(under: node.widget))
        let choose = try #require(list.selectionHandler)
        choose(1)
        try await Task.sleep(for: .milliseconds(200))
        #expect(helpers.texts(under: node.widget).contains("Detail 2"))
        #expect(NavigationBackRegistry.goBack(in: ObjectIdentifier(window)))
        try await Task.sleep(for: .milliseconds(200))
        #expect(BackNavigationUndo.undoLastBack())
        try await Task.sleep(for: .milliseconds(200))
        let texts = helpers.texts(under: node.widget)
        #expect(texts.contains("Detail 2"))
        #expect(!BackNavigationUndo.undoLastBack())

        // Completing the next Back still clears selection, and the row can be chosen again.
        // 下一次返回若完成，仍會清除選取，且能再次選取同一列。
        #expect(NavigationBackRegistry.goBack(in: ObjectIdentifier(window)))
        try await helpers.settle()
        let sidebar = try #require(helpers.list(under: node.widget))
        #expect(sidebar.selectedIndex == nil)
        let chooseAgain = try #require(sidebar.selectionHandler)
        chooseAgain(1)
        try await helpers.settle()
        #expect(helpers.texts(under: node.widget).contains("Detail 2"))
    }
}
