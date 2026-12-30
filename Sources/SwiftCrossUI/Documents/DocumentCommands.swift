import Foundation

/// Joins documents to the platform: the close button, quitting, the background, the title bar and the File menu.
/// 把文件與平台接起來：關閉按鈕、結束程式、進入背景、標題列與 File 選單。
@MainActor
enum DocumentCommands {
    private static func with(
        _ backend: any BaseAppBackend, _ use: (any BackendFeatures.DocumentWindows) -> Void
    ) {
        guard let backend = backend as? any BackendFeatures.DocumentWindows else {
            logger.warnOnce("\(type(of: backend)) does not ask before closing a document with unsaved changes")
            return
        }
        use(backend)
    }

    /// Connects the app's documents to quitting and to the background, and puts their items in the File menu.
    /// 把 app 的文件接到結束程式與進入背景，並把它們的項目放進 File 選單。
    static func connect(_ registry: DocumentRegistry, to backend: any BaseAppBackend) {
        WindowOpeners.documents = registry
        with(backend) { backend in
            backend.setQuitRequestHandler { reply in
                let documents = registry.documents
                guard !documents.isEmpty else {
                    reply(true)
                    return
                }
                Task {
                    for document in documents {
                        guard await document.confirmClose() else {
                            reply(false)
                            return
                        }
                    }
                    reply(true)
                }
            }
            backend.setSuspensionHandler {
                for document in registry.documents {
                    await document.saveBeforeSuspension()
                }
            }
        }
    }

    /// Opens a file the system hands the app -- from the Finder, the Files app, a double click -- when a document
    /// group reads its type. / 開啟系統交給 app 的檔案(來自 Finder、「檔案」app 或連按兩下),前提是有文件 group 能讀取其型別。
    static func receive(_ url: URL) -> Bool {
        guard url.isFileURL, let registry = WindowOpeners.documents, let environment = registry.frontEnvironment,
              registry.readableContentTypes.type(of: url) != nil
        else { return false }
        #if canImport(Darwin)
            _ = url.startAccessingSecurityScopedResource()
        #endif
        environment.openDocument(url)
        return true
    }

    static func askBeforeClosing(
        _ window: Any, _ backend: any BaseAppBackend, _ document: any AnyOpenDocument
    ) {
        func install<Backend: BackendFeatures.DocumentWindows>(_ backend: Backend) {
            guard let window = window as? Backend.Window else { return }
            backend.setCloseRequestHandler(
                ofWindow: window, to: { [weak document] in document?.closeRequested() ?? true },
                saveAndClose: { [weak document] in document?.saveAndClose() }
            )
        }
        with(backend) { install($0) }
    }

    static func show(_ url: URL?, isChanged: Bool, in window: Any, _ backend: any BaseAppBackend) {
        func show<Backend: BackendFeatures.DocumentWindows>(_ backend: Backend) {
            guard let window = window as? Backend.Window else { return }
            backend.setDocument(ofWindow: window, fileURL: url, hasUnsavedChanges: isChanged)
        }
        with(backend) { show($0) }
    }

    static func close(_ window: Any, _ backend: any BaseAppBackend) {
        func close<Backend: BackendFeatures.WindowClosing>(_ backend: Backend) {
            guard let window = window as? Backend.Window else { return }
            backend.close(window: window)
        }
        guard let backend = backend as? any BackendFeatures.WindowClosing else {
            logger.warnOnce("\(type(of: backend)) doesn't support closing windows")
            return
        }
        close(backend)
    }

    /// New, Open…, Save and Save As… for the File menu. `isNewFirst` when no window group has Command-N.
    /// File 選單的 New、Open…、Save 與 Save As…。沒有 window group 使用 Command-N 時 `isNewFirst` 為 true。
    static func menuItems(
        for registry: DocumentRegistry, isNewFirst: Bool
    ) -> [CommandGroupPlacement: [ResolvedMenu.Item]] {
        guard !registry.groups.isEmpty else { return [:] }
        func item(
            _ label: String, _ key: KeyEquivalent?, _ modifiers: EventModifiers = .command,
            _ action: @escaping @MainActor () -> Void
        ) -> ResolvedMenu.Item {
            guard let key else { return .button(label, action) }
            return .modifiedEnvironment(.button(label, action)) {
                $0.with(\.keyboardShortcut, KeyboardShortcut(key, modifiers: modifiers))
            }
        }
        var first: [ResolvedMenu.Item] = []
        if registry.groups.contains(where: { $0.new != nil }) {
            first.append(item(isNewFirst ? "New" : "New Document", isNewFirst ? "n" : nil) {
                registry.new(nil)
            })
        }
        first.append(item("Open…", "o") {
            guard let environment = registry.frontEnvironment else { return }
            Task { await environment.openDocument() }
        })
        var result: [CommandGroupPlacement: [ResolvedMenu.Item]] = [.newItem: first]
        if registry.groups.contains(where: { !$0.writableContentTypes.isEmpty }) {
            result[.saveItem] = [
                item("Save", "s") {
                    guard let document = registry.front else { return }
                    Task { _ = await document.save(as: false, startingIn: nil) }
                },
                item("Save As…", "s", [.command, .shift]) {
                    guard let document = registry.front else { return }
                    Task { _ = await document.save(as: true, startingIn: nil) }
                },
            ]
        }
        return result
    }
}
