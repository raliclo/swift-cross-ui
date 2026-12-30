import Foundation
import Observation

/// A scene that gives each open document a window of its own.
///
/// ```swift
/// var body: some Scene {
///     DocumentGroup { note in
///         NoteEditor(note: note)
///     } makeDocument: { configuration, context in
///         Note()
///     }
/// }
/// ```
///
/// `Note` is an `@Observable` class that conforms to ``Document``. A ``FileDocument``, the older kind, is a value, and
/// its editor receives a binding.
///
/// **What it does.** At launch it opens one untitled document, or, in a group that only views, a window that asks for
/// a file. The File menu has New, Open…, Save and Save As…, which are also `newDocument()`, `openDocument()` and
/// `saveDocument()` in the environment. Opening and saving go through the system's own dialogs. A document with unsaved
/// changes is marked in its title bar, and closing its window or quitting asks: Save, Don't Save or Cancel. On iOS and
/// Android, where the system ends an app without asking, a document that has a file is saved when the app leaves the
/// screen. A file that is already open is brought to the front, not opened twice, and one that something else
/// changed is not replaced without asking.
///
/// **What it does not do.** It keeps no versions, does not reopen the documents of the last session, and on iOS and
/// Android does not keep an untitled document that was never saved when the system ends the app.
///
/// 一個「讓每份開啟的文件各自擁有一個視窗」的 scene。`Note` 是符合 ``Document`` 的 `@Observable` class;較舊的 ``FileDocument`` 是值型別，其編輯器收到 binding。
///
/// **它做什麼。** 啟動時開啟一份未命名文件；只供檢視的 group 則開啟一個請使用者選檔案的視窗。File 選單有 New、Open…、Save 與 Save As…,在
/// environment 中即 `newDocument()`、`openDocument()` 與 `saveDocument()`。開啟與儲存都經由系統自己的對話框。有未儲存變更的文件會在標題列標記，
/// 關閉視窗或結束程式時會詢問:Save、Don't Save 或 Cancel。iOS 與 Android 的系統不詢問就會結束 app,因此 app 離開畫面時會儲存已有檔案的文件。
/// 已開啟的檔案會被帶到最前面，不會開第二次；被別的東西改過的檔案，未經詢問不會被取代。
///
/// **它不做什麼。** 不保留版本、不重新開啟上次的文件；在 iOS 與 Android 上，系統結束 app 時不會保留從未儲存過的未命名文件。
public struct DocumentGroup<Document, Content: View>: Scene {
    public typealias Node = DocumentGroupNode<Document, Content>

    let kind: DocumentKind<Content>
}

extension DocumentGroup where Document: SwiftCrossUI.Document & Observable, Document.Reader.Source == URL,
    Document.Writer.Destination == URL
{
    /// Creates a group whose documents can be edited.
    ///
    /// - Parameters:
    ///   - allowCreating: Whether there is a "New"; without it the group only opens files.
    ///   - editor: The view for one document.
    ///   - makeDocument: Makes an empty document. When there is a file, it is then read into it.
    ///
    /// 建立一個文件可供編輯的 group。`allowCreating`:是否有「新增」;沒有時只能開啟檔案。`makeDocument`:建立空文件；有檔案時，隨後把它讀進去。
    @MainActor
    public init(
        allowCreating: Bool = true,
        @ViewBuilder editor: @escaping (_ document: Document) -> Content,
        makeDocument: @escaping @MainActor (
            _ configuration: URLDocumentConfiguration, _ context: DocumentCreationContext
        ) async throws -> Document
    ) {
        kind = .editor(allowsCreating: allowCreating, make: makeDocument, content: editor)
    }
}

extension DocumentGroup where Document: ReadableDocument & Observable, Document.Reader.Source == URL {
    /// Creates a group whose documents are only shown. 建立一個文件只供檢視的 group。
    @MainActor
    public init(
        @ViewBuilder viewer: @escaping (_ document: Document) -> Content,
        makeReadableDocument: @escaping @MainActor (
            _ configuration: URLDocumentConfiguration, _ context: DocumentCreationContext
        ) async throws -> Document
    ) {
        kind = .viewer(make: makeReadableDocument, content: viewer)
    }
}

extension DocumentGroup where Document: FileDocument {
    /// Creates a group for a value document, whose editor receives the document and where it is stored.
    /// 為值型別的文件建立 group,編輯器會收到文件與其存放位置。
    @MainActor
    public init(
        newDocument: @escaping @autoclosure () -> Document,
        @ViewBuilder editor: @escaping (FileDocumentConfiguration<Document>) -> Content
    ) {
        kind = .fileDocument(new: { newDocument() }, content: editor)
    }

    /// Creates a group for a value document.
    ///
    /// - Parameters:
    ///   - newDocument: An empty document, for "New". An `@autoclosure` so each
    ///     new window gets its own value rather than every window sharing the
    ///     one that was written at the call site.
    ///   - editor: The view for one document. Writing through the binding is what marks the document changed.
    ///
    /// 為值型別的文件建立 group。`newDocument` 是「新增」用的空文件，以 `@autoclosure` 讓每個新視窗得到自己的值。透過 binding 寫入就會把文件標記為已修改。
    @MainActor
    @_disfavoredOverload
    public init(
        newDocument: @escaping @autoclosure () -> Document,
        @ViewBuilder editor: @escaping (Binding<Document>) -> Content
    ) {
        kind = .fileDocument(new: { newDocument() }) { editor($0.$document) }
    }

    /// Creates a group that only shows value documents. 建立一個只供檢視值型別文件的 group。
    @MainActor
    public init(
        viewing documentType: Document.Type,
        @ViewBuilder viewer: @escaping (FileDocumentConfiguration<Document>) -> Content
    ) {
        kind = .fileDocument(new: nil, content: viewer)
    }
}

/// A window that shows one document.
///
/// Internal, and a `WindowingScene` only so it can be handed to
/// ``WindowReference`` -- which is the piece that already knows how to build a
/// window, lay it out, apply chrome and tear it down. Writing a second one of
/// those for documents would be a copy that drifts.
///
/// 一個顯示單一文件的視窗。
///
/// 它是 internal 的，而之所以是 `WindowingScene`，只是為了能交給 ``WindowReference``——那才是已經
/// 懂得如何建立視窗、排版、套用外框並拆除它的那一塊。為文件另寫一份，等於複製一份出來讓它日後漂移。
struct DocumentWindowScene<Content: View>: WindowingScene {
    /// Required by `Scene` and never instantiated.
    ///
    /// This type never enters a scene graph: ``DocumentGroupNode`` builds and
    /// drives the `WindowReference`s itself, and this is only the value that
    /// reference is handed. `Scene` still demands a node type, so there is one,
    /// and it does nothing rather than pretending to.
    ///
    /// 由 `Scene` 要求，而且永遠不會被實例化。
    ///
    /// 這個型別從不進入 scene graph：``DocumentGroupNode`` 自己建立並驅動那些 `WindowReference`，
    /// 而此處只是交給該 reference 的那個值。`Scene` 仍然要求一個 node 型別，因此這裡有一個——
    /// 而它什麼都不做，而不是假裝在做什麼。
    typealias Node = DocumentWindowSceneNode<Content>

    var title: String
    var content: () -> Content
}

/// The node ``DocumentWindowScene`` names and nobody creates.
/// ``DocumentWindowScene`` 所指名、而沒有人會建立的那個節點。
final class DocumentWindowSceneNode<Content: View>: SceneGraphNode {
    typealias NodeScene = DocumentWindowScene<Content>

    init<Backend: BaseAppBackend>(
        from scene: DocumentWindowScene<Content>,
        backend: Backend,
        environment: EnvironmentValues
    ) {}

    func updateNode(
        _ newScene: DocumentWindowScene<Content>?,
        environment: EnvironmentValues
    ) -> SceneNodeUpdateResult {
        .leafScene()
    }

    func update<Backend: BaseAppBackend>(
        backend: Backend,
        environment: EnvironmentValues
    ) {}
}

/// The ``SceneGraphNode`` corresponding to a ``DocumentGroup``.
public final class DocumentGroupNode<Document, Content: View>: SceneGraphNode {
    public typealias NodeScene = DocumentGroup<Document, Content>
    private typealias Window = WindowReference<DocumentWindowScene<DocumentWindowContent<Content>>>

    private var scene: DocumentGroup<Document, Content>
    private var environment: EnvironmentValues
    private var windows: [ObjectIdentifier: (document: OpenDocument<Content>, window: Window)] = [:]
    /// Makes the window of a document; set by `init`, which knows the backend. 建立文件的視窗；由知道 backend 的 `init` 設定。
    private var openWindow: (@MainActor (OpenDocument<Content>) -> Void)?

    public init<Backend: BaseAppBackend>(
        from scene: DocumentGroup<Document, Content>,
        backend: Backend,
        environment: EnvironmentValues
    ) {
        self.scene = scene
        self.environment = environment
        openWindow = { [weak self] document in self?.makeWindow(for: document, backend: backend) }
        register(with: environment)
        DocumentCommands.connect(environment.documentRegistry, to: backend)

        SceneLaunch.register(environment.defaultLaunchBehavior, opensAlone: true) { [self] in
            if self.scene.kind.allowsCreating {
                self.openNew(source: nil)
            } else {
                // A group that cannot make a document shows where to choose one.
                // 無法建立文件的 group 會顯示讓人選擇檔案的視窗。
                self.openWindow?(
                    OpenDocument(kind: self.scene.kind, configuration: URLDocumentConfiguration())
                )
            }
        }
    }

    public func updateNode(
        _ newScene: NodeScene?,
        environment: EnvironmentValues
    ) -> SceneNodeUpdateResult {
        if let newScene {
            self.scene = newScene
        }

        return .leafScene()
    }

    public func update<Backend: BaseAppBackend>(
        backend: Backend,
        environment: EnvironmentValues
    ) {
        self.environment = environment
        register(with: environment)
        for (document, window) in windows.values {
            window.update(windowScene(for: document, backend: backend), backend: backend, environment: environment)
        }
    }

    /// Installed on every update rather than once, for the reason `SettingsNode` records: the closures use `scene`,
    /// which is replaced whenever the app's body is recomputed.
    /// 每次更新都重新安裝，而非只安裝一次，理由與 `SettingsNode` 所記載的相同：這些 closure 使用 `scene`,而它會在 app 的 body 重新計算時被替換。
    private func register(with environment: EnvironmentValues) {
        environment.documentRegistry.baseEnvironment = environment
        var new: (@MainActor (DocumentCreationSource?) -> Void)?
        if scene.kind.allowsCreating {
            new = { [weak self] source in self?.openNew(source: source) }
        }
        environment.documentRegistry.register(
            DocumentRegistry.Group(
                key: ObjectIdentifier(self),
                readableContentTypes: scene.kind.readableContentTypes,
                writableContentTypes: scene.kind.writableContentTypes,
                new: new,
                open: { [weak self] url in
                    guard let self else { return }
                    try await self.openFile(url)
                }
            )
        )
    }

    private func openNew(source: DocumentCreationSource?) {
        let document = OpenDocument(
            kind: scene.kind, configuration: URLDocumentConfiguration(creationSource: source)
        )
        // The window comes first: with no window at all, GTK ends the app before a document is made.
        // 視窗先出現：完全沒有視窗時,GTK 會在文件建立之前就結束 app。
        let isReady = document.makeNow()
        openWindow?(document)
        guard !isReady else { return }
        Task {
            do {
                try await document.load(from: nil)
                document.host?.refresh()
            } catch {
                logger.warning("could not create a document", metadata: ["error": "\(error)"])
                await self.report("A new document could not be created.", error, over: document)
            }
        }
    }

    private func openFile(_ url: URL) async throws {
        let path = url.resolvingSymlinksInPath().standardizedFileURL.path
        if let open = windows.values.first(where: {
            $0.document.fileURL?.resolvingSymlinksInPath().standardizedFileURL.path == path
        }) {
            open.document.bringToFront()
            return
        }
        let document = OpenDocument(kind: scene.kind, configuration: URLDocumentConfiguration())
        try await document.load(from: url)
        openWindow?(document)
    }

    /// Reads a file into the window that asked for one. 把檔案讀進那個要求選檔的視窗。
    private func choose(for document: OpenDocument<Content>) async {
        guard let environment = document.host?.environment() else { return }
        guard let url = await environment.openDocument.chooseFile() else { return }
        do {
            try await document.load(from: url)
            document.host?.refresh()
        } catch {
            logger.warning("could not open document", metadata: ["url": "\(url.path)", "error": "\(error)"])
            await report("“\(url.lastPathComponent)” could not be opened.", error, over: document)
        }
    }

    private func report(_ title: String, _ error: any Error, over document: OpenDocument<Content>) async {
        guard let environment = document.host?.environment() else { return }
        _ = await environment.presentAlert(title, message: error.documentDescription, choices: ["OK"])
    }

    private func windowScene<Backend: BaseAppBackend>(
        for document: OpenDocument<Content>,
        backend: Backend
    ) -> DocumentWindowScene<DocumentWindowContent<Content>> {
        let mark = document.isChanged
            ? (backend as? any BackendFeatures.DocumentWindows)?.unsavedDocumentMark ?? "" : ""
        return DocumentWindowScene(
            title: mark + document.displayName,
            content: { [weak self] in
                DocumentWindowContent(
                    document: document,
                    choose: { Task { await self?.choose(for: document) } }
                )
            }
        )
    }

    private func makeWindow<Backend: BaseAppBackend>(for document: OpenDocument<Content>, backend: Backend) {
        let id = ObjectIdentifier(document)
        let reference = Window(
            scene: windowScene(for: document, backend: backend),
            backend: backend,
            environment: environment,
            onClose: { [weak self] in
                document.host?.closed()
                self?.environment.documentRegistry.remove(document)
                self?.windows[id] = nil
                document.closed()
            },
            // The id a backend restores a window's frame by. Per DOCUMENT rather
            // than per document group: two open files should not fight over one
            // remembered frame, and a file reopened later lands where it was.
            // backend 用來還原視窗框的 id。以**文件**為單位而非以 document group 為單位：兩個開啟的
            // 檔案不該爭奪同一個被記住的框，而一個稍後重新開啟的檔案應該落在它原來的位置。
            id: document.fileURL?.path ?? "swiftcrossui.document.\(UUID().uuidString)"
        )
        windows[id] = (document, reference)
        environment.documentRegistry.add(document)

        document.host = OpenDocument.Host(
            refresh: { [weak self, weak reference] in
                backend.runInMainThread {
                    guard let self, let reference, self.windows[id] != nil else { return }
                    DocumentCommands.show(document.fileURL, isChanged: document.isChanged, in: reference.window, backend)
                    reference.update(
                        self.windowScene(for: document, backend: backend),
                        backend: backend,
                        environment: self.environment
                    )
                }
            },
            close: { [weak reference] in
                guard let window = reference?.window else { return }
                DocumentCommands.close(window, backend)
            },
            closed: { [weak reference] in
                guard let window = reference?.window else { return }
                DocumentCommands.show(nil, isChanged: false, in: window, backend)
            },
            bringToFront: { [weak reference] in
                guard let window = reference?.window as? Backend.Window else { return }
                backend.activate(window: window)
            },
            environment: { [weak self, weak reference] in
                (self?.environment ?? EnvironmentValues(backend: backend)).with(\.window, reference?.window)
            }
        )
        // Before the first update, which shows the window: Android hands these to the activity it starts.
        // 在會顯示視窗的第一次更新之前:Android 把這些交給它所啟動的 activity。
        DocumentCommands.askBeforeClosing(reference.window, backend, document)
        reference.update(nil, backend: backend, environment: environment)
        DocumentCommands.show(document.fileURL, isChanged: document.isChanged, in: reference.window, backend)
    }
}

/// What a document window shows: the app's view, or, until there is a document, why there is none.
/// 文件視窗所顯示的內容:app 的 view;還沒有文件時，則說明原因。
struct DocumentWindowContent<Content: View>: View {
    var document: OpenDocument<Content>
    var choose: @MainActor () -> Void

    var body: some View {
        if let handle = document.handle {
            DocumentEditorHost(content: handle.content(), document: document)
        } else if document.kind.allowsCreating {
            ProgressView()
        } else {
            Button("Open…") { choose() }.padding(40)
        }
    }
}

/// The app's view of a document, with that document in its environment -- which is how ``SaveDocumentAction`` knows
/// what to save, and the menus which document is in front.
/// app 為文件提供的 view,environment 中帶著該文件——``SaveDocumentAction`` 靠它知道要存什麼，選單靠它知道哪份文件在最前面。
struct DocumentEditorHost<Content: View>: View {
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.self) private var environment

    var content: Content
    var document: any AnyOpenDocument

    var body: some View {
        content
            .environment(\.openedDocument, UncheckedSendable(wrappedValue: document))
            .onChange(of: scenePhase, initial: true) {
                if scenePhase == .active {
                    environment.documentRegistry.front = document
                }
            }
    }
}
