import Foundation

/// A document that is read from a file and written back to one.
///
/// ```swift
/// @Observable final class Note: Document {
///     static let readableContentTypes = [ContentType.plainText]
///     var text = ""
///
///     func reader(configuration: sending ReadConfiguration) -> sending NoteReader { NoteReader() }
///     func apply(snapshot: sending String, previous: sending String?) async throws { text = snapshot }
///     func writer(configuration: sending WriteConfiguration) -> sending NoteWriter { NoteWriter() }
///     func snapshot(contentType: ContentType) async throws -> sending String { text }
/// }
/// ```
///
/// The names and signatures are those of SwiftUI in the iOS 27 SDK, with ``ContentType`` where SwiftUI has `UTType`.
///
/// 能從檔案讀入、並寫回檔案的文件。名稱與簽章與 iOS 27 SDK 的 SwiftUI 相同,SwiftUI 用 `UTType` 之處這裡是 ``ContentType``。
public protocol Document: ReadableDocument, WritableDocument {}

/// Reads what is in a file, away from the main actor.
///
/// The snapshot it returns is handed to ``ReadableDocument/apply(snapshot:previous:)`` on the main actor.
///
/// 在 main actor 之外讀取檔案的內容。回傳的 snapshot 會在 main actor 上交給 ``ReadableDocument/apply(snapshot:previous:)``。
public protocol DocumentReader<Snapshot>: SendableMetatype {
    associatedtype Snapshot
    associatedtype Source = URL

    @concurrent func read(
        from source: sending Source,
        progress: consuming Subprogress
    ) async throws -> sending Snapshot
}

/// Writes a snapshot to a file, away from the main actor.
///
/// **`destination` is never the user's file.** It is a new, empty place beside nothing the user has; what was written
/// there takes the file's place only after `write` has returned, so a `write` that throws half way costs nothing.
///
/// 在 main actor 之外把 snapshot 寫入檔案。**`destination` 絕不是使用者的檔案**,而是一個全新的空位置；`write` 返回之後，寫在那裡的內容才會取代
/// 使用者的檔案，所以寫到一半擲出錯誤的 `write` 不會造成任何損失。
public protocol DocumentWriter<Snapshot>: SendableMetatype {
    associatedtype Snapshot
    associatedtype Destination = URL

    /// - Parameter previous: The snapshot that was written last, when it is still at hand. SwiftCrossUI always passes
    ///   `nil`: write the whole document. / 上次寫出的 snapshot,若仍保有的話。SwiftCrossUI 一律傳 `nil`:請寫出整份文件。
    @concurrent func write(
        snapshot: sending Snapshot,
        to destination: sending Destination,
        previous: sending Snapshot?,
        progress: consuming Subprogress
    ) async throws
}

/// A document that can be read from a file. On its own, what a ``DocumentGroup`` with a viewer shows.
/// 能從檔案讀入的文件。單獨使用時，即帶有 viewer 的 ``DocumentGroup`` 所顯示的文件。
public protocol ReadableDocument: AnyObject {
    associatedtype Reader: DocumentReader
    typealias ReadConfiguration = DocumentReadConfiguration

    /// The content types this document can be read from. 這份文件可以從哪些內容型別讀入。
    static var readableContentTypes: [ContentType] { get }

    func reader(configuration: sending ReadConfiguration) -> sending Reader

    /// Takes over what the reader read. 接收 reader 讀到的內容。
    @MainActor func apply(
        snapshot: sending Reader.Snapshot,
        previous: sending Reader.Snapshot?
    ) async throws
}

/// A document that can be written to a file. 能寫入檔案的文件。
public protocol WritableDocument: AnyObject {
    associatedtype Writer: DocumentWriter
    typealias WriteConfiguration = DocumentWriteConfiguration

    /// The content types this document can be written to, the preferred one first.
    /// 這份文件可以寫成哪些內容型別，偏好的在前。
    static var writableContentTypes: [ContentType] { get }

    func writer(configuration: sending WriteConfiguration) -> sending Writer

    /// The document as it is now, for the writer.
    ///
    /// Also how unsaved changes are found: what this reads is observed, and a change to it marks the document.
    /// 文件此刻的內容，交給 writer。尚未儲存的變更也由此得知：這裡讀到的屬性會被觀察，一有變更就把文件標記為已修改。
    @MainActor func snapshot(contentType: ContentType) async throws -> sending Writer.Snapshot
}

extension ReadableDocument where Self: WritableDocument {
    public static var writableContentTypes: [ContentType] { readableContentTypes }
}

/// What a document is read as. 以何種型別讀取文件。
public struct DocumentReadConfiguration {
    public let contentType: ContentType
}

/// What a document is written as. 以何種型別寫出文件。
public struct DocumentWriteConfiguration {
    public let contentType: ContentType
}

/// How a document came to be made. 文件是如何被建立的。
public struct DocumentCreationContext: Sendable, Hashable {
    /// The way of creating it that the app offered and the user chose, or `nil` for a plain "New" and for a file.
    /// 使用者所選、由 app 提供的建立方式；一般的「新增」與開啟檔案時為 `nil`。
    public let creationSource: DocumentCreationSource?
}

/// A way of creating a document, named by the app: a template, a scan.
/// 由 app 命名的一種建立文件的方式：範本、掃描等。
public struct DocumentCreationSource: Sendable, Hashable {
    let id: String

    public init(id: String) {
        self.id = id
    }
}
