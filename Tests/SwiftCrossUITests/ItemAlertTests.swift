import DummyBackend
import Testing

@testable @_spi(Backends) import SwiftCrossUI

/// The item-driven `alert` and `confirmationDialog`. 由項目驅動的 `alert` 與 `confirmationDialog`。
@MainActor
@Suite("Item-driven alerts", .serialized)
struct ItemAlertTests {
    struct File {
        var name: String
    }

    final class Model {
        var file: File?
        var chosen: [String] = []

        var binding: Binding<File?> {
            Binding(get: { self.file }, set: { self.file = $0 })
        }
    }

    /// Shows `view` and returns a function that updates it. 顯示 `view`,並回傳用來更新它的函式。
    func host<V: View>(_ view: @escaping () -> V) -> () -> Void {
        DummyBackend.Alert.shown = []
        let environment = ViewGraphHelpers.environment
        let node = ViewGraphHelpers.committedNode(for: view())
        return {
            _ = node.computeLayout(with: view(), proposedSize: .unspecified, environment: environment)
            _ = node.commit()
        }
    }

    @Test("The alert is about the item it opened with; choosing clears the item and runs the action")
    func alert() throws {
        let model = Model()
        let update = host {
            Text("a").alert("Delete?", item: model.binding) { file in
                Button("Delete \(file.name)") { model.chosen.append(file.name) }
                Button("Keep") {}
            } message: { file in
                Text("\(file.name) is lost.")
            }
        }
        #expect(DummyBackend.Alert.shown.isEmpty)

        model.file = File(name: "a.txt")
        update()
        let alert = try #require(DummyBackend.Alert.shown.first)
        #expect(alert.title == "Delete?")
        #expect(alert.message == "a.txt is lost.")
        #expect(alert.actionLabels == ["Delete a.txt", "Keep"])

        // Another item while it is up changes nothing. 顯示期間換成另一個項目不會改變任何東西。
        model.file = File(name: "b.txt")
        update()
        #expect(DummyBackend.Alert.shown.count == 1)
        #expect(alert.message == "a.txt is lost.")

        alert.choose("Delete a.txt")
        #expect(model.file == nil)
        #expect(model.chosen == ["a.txt"])
        update()
        #expect(DummyBackend.Alert.shown.isEmpty)
    }

    @Test("Setting the item to nil closes the alert and runs nothing")
    func closedByCode() {
        let model = Model()
        model.file = File(name: "a.txt")
        let update = host {
            Text("a").alert(Text("Delete?"), item: model.binding) { file in
                Button("Delete") { model.chosen.append(file.name) }
            }
        }
        #expect(DummyBackend.Alert.shown.count == 1)
        #expect(DummyBackend.Alert.shown.first?.message == nil)
        model.file = nil
        update()
        #expect(DummyBackend.Alert.shown.isEmpty)
        #expect(model.chosen.isEmpty)
    }

    @Test("A dialog adds Cancel, which clears the item; a hidden title is empty")
    func dialog() throws {
        let model = Model()
        model.file = File(name: "a.png")
        _ = host {
            Text("a").confirmationDialog("Move?", item: model.binding, titleVisibility: .hidden) { file in
                Button("Move \(file.name)") { model.chosen.append(file.name) }
            } message: { file in
                Text("To the album.")
            }
        }
        let alert = try #require(DummyBackend.Alert.shown.first)
        #expect(alert.title == "")
        #expect(alert.message == "To the album.")
        #expect(alert.actionLabels == ["Move a.png", "Cancel"])
        alert.choose("Cancel")
        #expect(model.file == nil)
        #expect(model.chosen.isEmpty)
    }
}
