import Foundation

/// What the app's ``DocumentGroup``s offer to the rest of the app, and the documents that are open.
///
/// The same shape as ``SettingsRegistry`` and for the same reason: the scene
/// that OWNS the documents and the view or command that asks for a new one are
/// in different parts of the tree, and the environment only travels downwards.
///
/// Not `@MainActor`, because `EnvironmentValues` builds its defaults in a
/// nonisolated context and rejects a main-actor-isolated one outright -- the
/// error ``SettingsRegistry`` records. It is only ever touched
/// during scene and view updates, which are already on the main actor.
///
/// app 的各個 ``DocumentGroup`` 提供給其餘部分的東西，以及目前開啟的文件。
///
/// 形狀與 ``SettingsRegistry`` 相同，理由也相同：**擁有**那些文件的 scene，與「要求開一份新文件」的
/// view 或命令，位於樹的不同部分，而 environment 只會往下走。
///
/// 不標 `@MainActor`：`EnvironmentValues` 是在 nonisolated 情境中建構它的預設值，會直接拒絕一個以
/// main actor 隔離的值——那正是 ``SettingsRegistry`` 所記載的錯誤。它只會在 scene 與 view 的更新期間被碰到，而那些本來就在 main actor 上。
public final class DocumentRegistry: @unchecked Sendable {
    /// One ``DocumentGroup``. 一個 ``DocumentGroup``。
    struct Group {
        var key: ObjectIdentifier
        var readableContentTypes: [ContentType]
        var writableContentTypes: [ContentType]
        /// Opens a new, empty document in its own window. 在自己的視窗中開啟一份新的空白文件。
        var new: (@MainActor (DocumentCreationSource?) -> Void)?
        /// Opens the file at this URL in its own window. 在自己的視窗中開啟位於這個 URL 的檔案。
        var open: @MainActor (URL) async throws -> Void
    }

    /// In the order of the app's body. 依 app body 中的順序。
    private(set) var groups: [Group] = []
    private(set) var documents: [any AnyOpenDocument] = []
    /// The document of the window in front. 最前面視窗的文件。
    weak var front: (any AnyOpenDocument)?
    /// The environment for a dialog that a menu item shows: that of the front document, else the app's.
    /// 選單項目顯示對話框時所用的 environment:最前面文件的，否則為 app 的。
    @MainActor
    var frontEnvironment: EnvironmentValues? { front?.environment ?? baseEnvironment }
    var baseEnvironment: EnvironmentValues?

    public init() {}

    func register(_ group: Group) {
        if let index = groups.firstIndex(where: { $0.key == group.key }) {
            groups[index] = group
        } else {
            groups.append(group)
        }
    }

    func add(_ document: any AnyOpenDocument) {
        documents.append(document)
        if front == nil { front = document }
    }

    func remove(_ document: any AnyOpenDocument) {
        documents.removeAll { $0 === document }
        if front === document { front = documents.last }
    }

    /// Every type some group reads, for the open dialog. 任一 group 能讀取的所有型別，供開啟對話框使用。
    var readableContentTypes: [ContentType] { groups.flatMap(\.readableContentTypes) }
    var writableContentTypes: [ContentType] { groups.flatMap(\.writableContentTypes) }

    /// The group for a file: one that names its extension before one that also takes it, else the first.
    /// 檔案所屬的 group:明列其副檔名者優先於也接受它者，否則為第一個。
    func group(for url: URL) -> Group? {
        let name = url.pathExtension.lowercased()
        return groups.first { group in
            group.readableContentTypes.contains { $0.fileExtensions.contains { $0.lowercased() == name } }
        } ?? groups.first { $0.readableContentTypes.type(of: url) != nil } ?? groups.first
    }

    @MainActor
    func new(_ contentType: ContentType?, source: DocumentCreationSource? = nil) {
        let creating = groups.filter { $0.new != nil }
        let wanted = contentType.flatMap { type in
            creating.first { group in
                group.writableContentTypes.contains { $0.fileExtensions == type.fileExtensions }
            }
        }
        guard let new = (wanted ?? creating.first)?.new else {
            logger.warning("newDocument() called but no 'DocumentGroup' scene in the app's body makes documents")
            return
        }
        new(source)
    }
}
