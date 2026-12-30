import Foundation
import Observation

/// Where a document is stored. A ``DocumentGroup`` makes one for each document and keeps it up to date; a view that
/// reads it is updated when the document is saved somewhere else.
///
/// 文件存放在哪裡。``DocumentGroup`` 為每份文件建立一個並保持最新；讀取它的 view 會在文件改存到別處時更新。
@MainActor
@Observable
public final class URLDocumentConfiguration {
    /// The document's file, or `nil` before the first save. 文件的檔案；第一次儲存之前為 `nil`。
    public var fileURL: URL?

    /// When the file last changed, as of the last time the document was read or written.
    ///
    /// A file with another date was changed by something else: saving asks before it replaces that.
    /// 上次讀取或寫入文件時，檔案的修改時間。檔案的時間若不同，代表被別的東西改過：儲存時會先詢問才取代。
    public var lastContentModificationDate: Date?

    /// How this document was created. 這份文件是如何建立的。
    public let creationSource: DocumentCreationSource?

    init(fileURL: URL? = nil, creationSource: DocumentCreationSource? = nil) {
        self.fileURL = fileURL
        self.creationSource = creationSource
    }

    #if canImport(Darwin)
        /// For an app that reads or writes parts of the document by itself.
        /// 供自行讀寫文件某些部分的 app 使用。
        public func makeFileCoordinator() -> sending NSFileCoordinator {
            NSFileCoordinator(filePresenter: nil)
        }
    #endif
}

extension URLDocumentConfiguration: @MainActor CustomStringConvertible {
    public var description: String {
        "URLDocumentConfiguration(fileURL: \(fileURL?.path ?? "nil"))"
    }
}

extension URLDocumentConfiguration: Hashable {
    nonisolated public static func == (lhs: URLDocumentConfiguration, rhs: URLDocumentConfiguration) -> Bool {
        lhs === rhs
    }

    nonisolated public func hash(into hasher: inout Hasher) {
        hasher.combine(ObjectIdentifier(self))
    }
}

/// What the editor of a ``FileDocument`` is given: the document, where it is stored, and whether it can be edited.
/// ``FileDocument`` 的編輯器得到的東西：文件、存放位置，以及是否可編輯。
@MainActor
public struct FileDocumentConfiguration<Document: FileDocument> {
    @Binding public var document: Document
    /// The document's file, or `nil` before the first save. 文件的檔案；第一次儲存之前為 `nil`。
    public var fileURL: URL?
    /// `false` in a group made with `viewing:`. 以 `viewing:` 建立的 group 中為 `false`。
    public var isEditable: Bool
}
