import DummyBackend
import Foundation
import Observation
import Testing

@testable @_spi(Backends) import SwiftCrossUI

/// Documents: reading, writing without risk to the old file, and unsaved changes.
/// 文件：讀取、不危及舊檔案的寫入，以及尚未儲存的變更。
@MainActor
@Suite("Documents", .serialized)
struct DocumentTests {
    struct Failure: Error, LocalizedError {
        var errorDescription: String? { "the pen broke" }
    }

    struct NoteReader: DocumentReader {
        @concurrent func read(
            from source: sending URL, progress: consuming Subprogress
        ) async throws -> sending String {
            let text = String(decoding: try Data(contentsOf: source), as: UTF8.self)
            guard !text.hasPrefix("\0") else { throw Failure() }
            return text
        }
    }

    struct NoteWriter: DocumentWriter {
        @concurrent func write(
            snapshot: sending String, to destination: sending URL, previous: sending String?,
            progress: consuming Subprogress
        ) async throws {
            if snapshot.contains("BREAK") {
                // Half the document reaches the disk, then the disk is full. 文件寫到一半時磁碟滿了。
                try Data(snapshot.utf8.prefix(snapshot.utf8.count / 2)).write(to: destination)
                throw Failure()
            }
            try Data(snapshot.utf8).write(to: destination)
        }
    }

    @Observable
    final class Note: Document {
        static let readableContentTypes = [ContentType.plainText]
        var text = "new"
        /// Not part of the file. 不屬於檔案內容。
        var selection = 0

        func reader(configuration: sending ReadConfiguration) -> sending NoteReader { NoteReader() }
        func writer(configuration: sending WriteConfiguration) -> sending NoteWriter { NoteWriter() }
        func apply(snapshot: sending String, previous: sending String?) async throws { text = snapshot }
        func snapshot(contentType: ContentType) async throws -> sending String { text }
    }

    /// The app of a test: one document group on the dummy backend. 測試用的 app:dummy backend 上的一個文件 group。
    @MainActor
    final class App {
        typealias Group = DocumentGroup<Note, TupleView1<Text>>

        let folder: URL
        let environment = EnvironmentValues(backend: ViewGraphHelpers.backend)
            .with(\.documentRegistryStore, UncheckedSendable(wrappedValue: DocumentRegistry()))
        let node: DocumentGroupNode<Note, TupleView1<Text>>
        private let made: Made

        @MainActor
        final class Made {
            var notes: [Note] = []
        }

        var notes: [Note] { made.notes }
        var windows: [DummyBackend.Window] { DummyBackend.Documents.windows.map(\.window) }
        var registry: DocumentRegistry { environment.documentRegistry }

        /// An app whose first, untitled document is there. 第一份未命名文件已存在的 app。
        static func start() async throws -> App {
            let app = try App()
            while app.notes.isEmpty { try await Task.sleep(for: .milliseconds(5)) }
            return app
        }

        init() throws {
            DummyBackend.Documents.reset()
            DummyBackend.Alert.shown = []
            folder = FileManager.default.temporaryDirectory
                .appendingPathComponent("scui-document-tests-\(UUID().uuidString)")
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            let made = Made()
            self.made = made
            node = DocumentGroupNode(
                from: DocumentGroup { note in
                    Text(note.text)
                } makeDocument: { _, _ in
                    let note = Note()
                    made.notes.append(note)
                    return note
                },
                backend: ViewGraphHelpers.backend,
                environment: environment
            )
        }

        func file(_ name: String, _ text: String? = nil) throws -> URL {
            let url = folder.appendingPathComponent(name)
            if let text { try Data(text.utf8).write(to: url) }
            return url
        }

        func text(_ url: URL) -> String? {
            (try? Data(contentsOf: url)).map { String(decoding: $0, as: UTF8.self) }
        }

        func names() -> [String] {
            ((try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? []).sorted()
        }

        func state(_ index: Int) -> DummyBackend.Documents.State? {
            DummyBackend.Documents.states[ObjectIdentifier(windows[index])]
        }

        func open(_ url: URL) async throws {
            try await OpenDocumentAction(environment: environment)(at: url)
        }
    }

    /// Waits until `condition` holds, for five seconds at most. 等到 `condition` 成立，最多五秒。
    func wait(
        _ what: Comment, sourceLocation: SourceLocation = #_sourceLocation,
        _ condition: @MainActor () -> Bool
    ) async {
        for _ in 0 ..< 500 {
            if condition() { return }
            try? await Task.sleep(for: .milliseconds(10))
        }
        Issue.record("never happened: \(what)", sourceLocation: sourceLocation)
    }

    func alert() async -> DummyBackend.Alert? {
        await wait("an alert") { !DummyBackend.Alert.shown.isEmpty }
        return DummyBackend.Alert.shown.first
    }

    // MARK: Opening and saving 開啟與儲存

    @Test("The first save asks where, later ones do not; Save As moves the document to the new file")
    func save() async throws {
        let app = try await App.start()
        await wait("a new document") { app.notes.count == 1 }
        #expect(app.windows[0].title == "Untitled")
        app.notes[0].text = "one"
        await wait("the change mark") { app.windows[0].title == "*Untitled" }
        #expect(app.state(0)?.hasUnsavedChanges == true)

        let first = try app.file("first.txt")
        DummyBackend.Documents.answers = [first]
        let document = try #require(app.registry.front)
        #expect(await document.save(as: false, startingIn: nil))
        #expect(app.text(first) == "one")
        #expect(DummyBackend.Documents.saveDialogs.first?.defaultFileName == "Untitled.txt")
        await wait("the file's name") { app.windows[0].title == "first.txt" }
        #expect(app.state(0)?.fileURL == first)
        #expect(app.state(0)?.hasUnsavedChanges == false)

        app.notes[0].text = "two"
        #expect(await document.save(as: false, startingIn: nil))
        #expect(app.text(first) == "two")
        #expect(DummyBackend.Documents.saveDialogs.count == 1)

        let second = try app.file("second.txt")
        DummyBackend.Documents.answers = [second]
        app.notes[0].text = "three"
        #expect(await document.save(as: true, startingIn: nil))
        #expect(app.text(first) == "two")
        #expect(app.text(second) == "three")
        #expect(document.fileURL == second)
        #expect(app.names() == ["first.txt", "second.txt"])

        // Cancelled: nothing is written and the document stays where it was. 取消：不寫出任何東西，文件留在原處。
        DummyBackend.Documents.answers = [nil]
        #expect(await document.save(as: true, startingIn: nil) == false)
        #expect(document.fileURL == second)
    }

    @Test("A file opens in its own window, once; an unreadable one is an error and opens nothing")
    func open() async throws {
        let app = try await App.start()
        let file = try app.file("a.txt", "from disk")
        await wait("a new document") { app.notes.count == 1 }
        try await app.open(file)
        #expect(app.windows.count == 2)
        #expect(app.notes.last?.text == "from disk")
        #expect(app.windows[1].title == "a.txt")
        try await app.open(file)
        #expect(app.windows.count == 2)

        let bad = try app.file("bad.txt", "\0")
        await #expect(throws: Failure.self) { try await app.open(bad) }
        await #expect(throws: (any Error).self) { try await app.open(app.folder.appendingPathComponent("none.txt")) }
        #expect(app.windows.count == 2)
    }

    @Test("openDocument() asks for the user's own file, not a copy")
    func openDialog() async throws {
        let app = try await App.start()
        DummyBackend.Documents.answers = [try app.file("a.txt", "x")]
        await OpenDocumentAction(environment: app.environment)()
        #expect(DummyBackend.Documents.openDialogs.first?.opensInPlace == true)
        #expect(app.windows.count == 2)
    }

    // MARK: Failed writes 失敗的寫入

    @Test("A write that fails half way leaves the file, no leftovers, and the document unsaved")
    func failedWrite() async throws {
        let app = try await App.start()
        let file = try app.file("a.txt", "the old contents")
        try await app.open(file)
        let document = try #require(app.registry.documents.last)
        app.notes.last?.text = "BREAK the new contents"
        async let saved = document.save(as: false, startingIn: nil)
        let alert = try #require(await alert())
        #expect(alert.title == "“a.txt” could not be saved.")
        #expect(alert.message?.contains("the pen broke") == true)
        alert.choose("OK")
        #expect(await saved == false)
        #expect(app.text(file) == "the old contents")
        #expect(app.names() == ["a.txt"])
        await wait("the change mark") { app.windows[1].title == "*a.txt" }

        app.notes.last?.text = "mended"
        #expect(await document.save(as: false, startingIn: nil))
        #expect(app.text(file) == "mended")
    }

    #if !os(Windows)
        @Test("A locked file is not replaced")
        func lockedFile() async throws {
            let app = try await App.start()
            let file = try app.file("a.txt", "old")
            let staged = try app.file("staged", "new")
            try FileManager.default.setAttributes([.posixPermissions: 0o444], ofItemAtPath: file.path)
            await #expect(throws: DocumentError.self) { try await DocumentFiles.install(staged, at: file) }
            #expect(app.text(file) == "old")
            #expect(app.names() == ["a.txt", "staged"])
        }

        @Test("Replacing a file keeps its permissions and the link that leads to it")
        func permissionsAndLinks() async throws {
            let app = try await App.start()
            let file = try app.file("a.txt", "old")
            let link = app.folder.appendingPathComponent("link.txt")
            try FileManager.default.createSymbolicLink(at: link, withDestinationURL: file)
            try FileManager.default.setAttributes([.posixPermissions: 0o640], ofItemAtPath: file.path)
            try await DocumentFiles.install(try app.file("staged", "new"), at: link)
            #expect(app.text(file) == "new")
            #expect(try FileManager.default.destinationOfSymbolicLink(atPath: link.path) == file.path)
            let mode = try FileManager.default.attributesOfItem(atPath: file.path)[.posixPermissions]
            #expect((mode as? NSNumber)?.intValue == 0o640)
        }

        @Test("In a closed folder the file itself is written")
        func closedFolder() async throws {
            let app = try await App.start()
            let staged = try app.file("staged", "new")
            let inner = app.folder.appendingPathComponent("closed")
            try FileManager.default.createDirectory(at: inner, withIntermediateDirectories: true)
            let file = inner.appendingPathComponent("a.txt")
            try Data("old and longer".utf8).write(to: file)
            try FileManager.default.setAttributes([.posixPermissions: 0o555], ofItemAtPath: inner.path)
            defer { try? FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: inner.path) }
            try await DocumentFiles.install(staged, at: file)
            #expect(app.text(file) == "new")
        }
    #endif

    @Test("A place that does not exist is an error, and a folder document is replaced whole")
    func placesAndFolders() async throws {
        let app = try await App.start()
        let staged = try app.file("staged", "new")
        await #expect(throws: (any Error).self) {
            try await DocumentFiles.install(staged, at: app.folder.appendingPathComponent("no/such/a.txt"))
        }
        func package(_ name: String, _ file: String) throws -> URL {
            let url = app.folder.appendingPathComponent(name)
            try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
            try Data(file.utf8).write(to: url.appendingPathComponent(file))
            return url
        }
        let target = try package("doc.pkg", "old")
        try await DocumentFiles.install(try package("staged.pkg", "new"), at: target)
        #expect(try FileManager.default.contentsOfDirectory(atPath: target.path) == ["new"])
        #expect(app.names() == ["doc.pkg", "staged", "staged.pkg"])
    }

    @Test("A file that something else changed is replaced only after asking")
    func changedOnDisk() async throws {
        let app = try await App.start()
        let file = try app.file("a.txt", "old")
        try await app.open(file)
        let document = try #require(app.registry.documents.last)
        try Data("theirs".utf8).write(to: file)
        try FileManager.default.setAttributes([.modificationDate: Date(timeIntervalSinceNow: 60)], ofItemAtPath: file.path)
        app.notes.last?.text = "mine"
        await wait("the change") { app.windows[1].title == "*a.txt" }

        // Never without the user. 絕不在使用者不知情時進行。
        await DummyBackend.Documents.suspend?()
        #expect(app.text(file) == "theirs")

        async let first = document.save(as: false, startingIn: nil)
        await alert()?.choose("Cancel")
        #expect(await first == false)
        #expect(app.text(file) == "theirs")
        async let second = document.save(as: false, startingIn: nil)
        await alert()?.choose("Save Anyway")
        #expect(await second)
        #expect(app.text(file) == "mine")
    }

    // MARK: Closing 關閉

    @Test("Closing asks only when something would be lost")
    func close() async throws {
        let app = try await App.start()
        let file = try app.file("a.txt", "old")
        try await app.open(file)
        let (window, note) = (app.windows[1], try #require(app.notes.last))

        note.text = "changed"
        DummyBackend.Documents.pressClose(window)
        var alert = try #require(await alert())
        #expect(alert.title == "Save the changes to “a.txt”?")
        #expect(alert.actionLabels == ["Save", "Don’t Save", "Cancel"])
        alert.choose("Cancel")
        try await Task.sleep(for: .milliseconds(100))
        #expect(app.registry.documents.count == 2)

        // Changed back: nothing would be lost. 改回來了：不會損失任何東西。
        note.selection = 3
        note.text = "old"
        try await Task.sleep(for: .milliseconds(100))
        DummyBackend.Documents.pressClose(window)
        await wait("the window to close") { app.registry.documents.count == 1 }
        #expect(DummyBackend.Alert.shown.isEmpty)

        // Save. 儲存。
        try await app.open(file)
        app.notes.last?.text = "kept"
        DummyBackend.Documents.pressClose(try #require(app.windows.last))
        alert = try #require(await self.alert())
        alert.choose("Save")
        await wait("the window to close") { app.registry.documents.count == 1 }
        #expect(app.text(file) == "kept")

        // Don't Save. 不儲存。
        try await app.open(file)
        app.notes.last?.text = "dropped"
        DummyBackend.Documents.pressClose(try #require(app.windows.last))
        await self.alert()?.choose("Don’t Save")
        await wait("the window to close") { app.registry.documents.count == 1 }
        #expect(app.text(file) == "kept")
    }

    @Test("A close that wanted to save, and could not, does not close")
    func closeWithFailedSave() async throws {
        let app = try await App.start()
        let file = try app.file("a.txt", "old")
        try await app.open(file)
        app.notes.last?.text = "BREAK it"
        DummyBackend.Documents.pressClose(app.windows[1])
        await alert()?.choose("Save")
        let failure = try #require(await alert())
        #expect(failure.actionLabels == ["OK"])
        failure.choose("OK")
        try await Task.sleep(for: .milliseconds(100))
        #expect(app.registry.documents.count == 2)
        #expect(app.text(file) == "old")
    }

    @Test("Quitting asks about each changed document, and one Cancel stops it")
    func quit() async throws {
        let app = try await App.start()
        await wait("a new document") { app.notes.count == 1 }
        try await app.open(try app.file("a.txt", "a"))
        var replies: [Bool] = []
        DummyBackend.Documents.quit? { replies.append($0) }
        await wait("a reply") { replies == [true] }

        app.notes[0].text = "1"
        app.notes[1].text = "2"
        DummyBackend.Documents.quit? { replies.append($0) }
        await alert()?.choose("Don’t Save")
        await alert()?.choose("Cancel")
        await wait("a reply") { replies == [true, false] }
        #expect(app.registry.documents.count == 2)
    }

    @Test("Leaving the screen saves a document that has a file and leaves an untitled one alone")
    func suspension() async throws {
        let app = try await App.start()
        await wait("a new document") { app.notes.count == 1 }
        let file = try app.file("a.txt", "old")
        try await app.open(file)
        app.notes[0].text = "untitled"
        app.notes[1].text = "written"
        await wait("the changes") { app.windows.allSatisfy { $0.title.hasPrefix("*") } }
        await DummyBackend.Documents.suspend?()
        #expect(app.text(file) == "written")
        #expect(app.names() == ["a.txt"])
        #expect(DummyBackend.Documents.saveDialogs.isEmpty)
        #expect(DummyBackend.Alert.shown.isEmpty)
    }

    // MARK: Menus, value documents, the exporter 選單、值型別文件、匯出

    @Test("The File menu gets New, Open…, Save and Save As…")
    func menus() async throws {
        let app = try await App.start()
        func labels(_ items: [ResolvedMenu.Item]?) -> [String] {
            (items ?? []).map {
                switch $0 {
                    case .modifiedEnvironment(.button(let label, _), _), .button(let label, _): label
                    default: "?"
                }
            }
        }
        let items = DocumentCommands.menuItems(for: app.registry, isNewFirst: true)
        #expect(labels(items[.newItem]) == ["New", "Open…"])
        #expect(labels(items[.saveItem]) == ["Save", "Save As…"])
        #expect(DocumentCommands.menuItems(for: DocumentRegistry(), isNewFirst: true).isEmpty)
    }

    struct Plain: FileDocument {
        static let readableContentTypes = [ContentType.plainText]
        var text = ""
        init() {}
        init(data: Data) throws { text = String(decoding: data, as: UTF8.self) }
        func data() throws -> Data { Data(text.utf8) }
    }

    @Test("A value document's editor writes through its binding; a viewer cannot")
    func fileDocument() async throws {
        var given: FileDocumentConfiguration<Plain>?
        let kind = DocumentKind<Text>.fileDocument(new: { Plain() }) { given = $0; return Text($0.document.text) }
        let document = OpenDocument(kind: kind, configuration: URLDocumentConfiguration())
        #expect(document.makeNow())
        _ = document.handle?.content()
        #expect(given?.isEditable == true)
        #expect(await document.hasUnsavedChanges() == false)
        given?.document.text = "a"
        #expect(document.isChanged)
        given?.document.text = "ab"
        #expect(await document.hasUnsavedChanges())

        let viewer = OpenDocument(
            kind: DocumentKind<Text>.fileDocument(new: nil) { given = $0; return Text($0.document.text) },
            configuration: URLDocumentConfiguration()
        )
        try await viewer.load(from: try App().file("a.txt", "read"))
        _ = viewer.handle?.content()
        #expect(given?.isEditable == false)
        given?.document.text = "changed"
        #expect(given?.document.text == "read")
        #expect(viewer.closeRequested())
    }

    @Test("The exporter writes the bytes, keeps the old file when the writer fails, and numbers several")
    func exporter() async throws {
        let app = try await App.start()
        let export = DocumentExport(environment: app.environment)
        func item(_ name: String, _ text: String) -> DocumentExport.Item {
            let note = Note()
            note.text = text
            return .init(name: name, type: .plainText) { try await writeDocument(note, to: $0, as: $1) }
        }
        var results: [Result<[URL], any Error>] = []
        var cancelled = 0
        func run(_ items: [DocumentExport.Item], answer: URL?) async {
            DummyBackend.Documents.answers = [answer]
            await export.export(items, onCompletion: { results.append($0) }, onCancellation: { cancelled += 1 })
        }
        let file = try app.file("out.txt", "old")
        await run([item("Note", "BREAK here")], answer: file)
        #expect(throws: Failure.self) { try results.last?.get() }
        #expect(app.text(file) == "old")
        #expect(DummyBackend.Documents.saveDialogs.isEmpty)

        await run([item("Note", "exported")], answer: file)
        #expect(try results.last?.get() == [file])
        #expect(app.text(file) == "exported")
        #expect(DummyBackend.Documents.saveDialogs.last?.defaultFileName == "Note.txt")
        await run([item("Note", "x")], answer: nil)
        #expect(cancelled == 1)
        #expect(results.count == 2)

        _ = try app.file("Untitled.txt", "mine")
        await run([item("Untitled", "1"), item("Untitled 2", "2")], answer: app.folder)
        #expect(app.text(try app.file("Untitled.txt")) == "mine")
        #expect(app.names() == ["Untitled 2 2.txt", "Untitled 2.txt", "Untitled.txt", "out.txt"])
    }

    @Test("The importer hands over the file once and turns its flag off")
    func importer() async throws {
        let app = try await App.start()
        let file = try app.file("a.txt", "x")
        DummyBackend.Documents.answers = [file]
        var isPresented = true
        var results: [URL] = []
        let node = ViewGraphHelpers.committedNode(
            for: Text("a").fileImporter(
                isPresented: Binding(get: { isPresented }, set: { isPresented = $0 }),
                allowedContentTypes: [.plainText]
            ) { result in
                if let url = try? result.get() { results.append(url) }
            }
        )
        await wait("the flag to go off") { !isPresented }
        #expect(results == [file])
        #expect(DummyBackend.Documents.openDialogs.count == 1)
        _ = node
    }
}
