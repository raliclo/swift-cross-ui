import Foundation
import Observation

/// One document with its type taken away: what a window needs of it.
/// 去掉型別的一份文件：視窗需要它的哪些部分。
@MainActor
struct DocumentHandle<Content: View> {
    /// The app's view of the document. app 為文件提供的 view。
    var content: @MainActor () -> Content
    /// Writes the document to a new, empty place. `nil` for a document that is only read.
    /// 把文件寫到一個全新的空位置。只供讀取的文件為 `nil`。
    var write: (@MainActor (URL, ContentType) async throws -> Void)?
    /// Calls back once, after the next change to the document. 在文件下一次變更之後回呼一次。
    var whenChanged: @MainActor (ContentType, @escaping @MainActor () -> Void) -> Void
}

/// What a ``DocumentGroup`` knows about its kind of document. ``DocumentGroup`` 對其文件種類所知的一切。
@MainActor
struct DocumentKind<Content: View> {
    /// A file to read, and as what. 要讀取的檔案，以及以何種型別讀取。
    struct File {
        var url: URL
        var contentType: ContentType
    }

    var readableContentTypes: [ContentType]
    var writableContentTypes: [ContentType]
    var allowsCreating: Bool
    /// Makes a document, from `file` when there is one. 建立文件；有 `file` 時由它讀入。
    var make: @MainActor (
        _ configuration: URLDocumentConfiguration, _ file: File?
    ) async throws -> DocumentHandle<Content>
    /// Makes an empty document at once, for kinds that can. 立即建立空文件，供做得到的種類使用。
    var makeNow: (@MainActor (URLDocumentConfiguration) -> DocumentHandle<Content>)?
}

extension DocumentKind {
    /// Holds a ``FileDocument``, a value, so that the window and the editor share one.
    ///
    /// A class because the window's content closure captures it and writes through it. A struct would be copied into
    /// that closure, and the edit would land in the copy: the document on screen would change and the one being saved
    /// would not.
    /// 存放 ``FileDocument`` 這個值，讓視窗與編輯器共用同一份。使用 class,因為視窗的內容 closure 會捕捉它並透過它寫入；若是 struct,
    /// 編輯會落在複製品上：螢幕上的文件變了，被儲存的那一份卻沒有。
    @MainActor
    private final class Box<Value> {
        var value: Value
        var changed: (@MainActor () -> Void)?

        init(_ value: Value) { self.value = value }
    }

    @MainActor
    private static func handle<Value: FileDocument>(
        for value: Value,
        configuration: URLDocumentConfiguration,
        isEditable: Bool,
        content: @escaping (FileDocumentConfiguration<Value>) -> Content
    ) -> DocumentHandle<Content> {
        let box = Box(value)
        var write: (@MainActor (URL, ContentType) async throws -> Void)?
        if isEditable {
            write = { url, _ in try box.value.data().write(to: url) }
        }
        return DocumentHandle(
            content: {
                content(
                    FileDocumentConfiguration(
                        document: Binding(
                            get: { box.value },
                            set: { newValue in
                                guard isEditable else { return }
                                box.value = newValue
                                box.changed?()
                            }
                        ),
                        fileURL: configuration.fileURL,
                        isEditable: isEditable
                    )
                )
            },
            write: write,
            whenChanged: { _, changed in box.changed = changed }
        )
    }

    static func fileDocument<Value: FileDocument>(
        new: (@MainActor () -> Value)?,
        content: @escaping (FileDocumentConfiguration<Value>) -> Content
    ) -> DocumentKind {
        var makeNow: (@MainActor (URLDocumentConfiguration) -> DocumentHandle<Content>)?
        if let new {
            makeNow = { configuration in
                handle(for: new(), configuration: configuration, isEditable: true, content: content)
            }
        }
        return DocumentKind(
            readableContentTypes: Value.readableContentTypes,
            writableContentTypes: new == nil ? [] : Value.writableContentTypes,
            allowsCreating: new != nil,
            make: { configuration, file in
                let value: Value
                if let file {
                    value = try Value(data: await readData(from: file.url))
                } else {
                    value = new?() ?? Value()
                }
                return handle(
                    for: value, configuration: configuration, isEditable: new != nil, content: content
                )
            },
            makeNow: makeNow
        )
    }

    private static func readData(from url: URL) async throws -> Data {
        try await Task.detached { try Data(contentsOf: url) }.value
    }

    /// What the app's `makeDocument` closure looks like. app 的 `makeDocument` closure 的樣子。
    typealias Make<Value> = @MainActor (
        _ configuration: URLDocumentConfiguration, _ context: DocumentCreationContext
    ) async throws -> Value

    /// Makes a document and reads the file into it, when there is one.
    ///
    /// 建立文件；有檔案時把它讀進去。
    @MainActor
    private static func read<Value: ReadableDocument>(
        _ make: Make<Value>, _ configuration: URLDocumentConfiguration, _ file: File?
    ) async throws -> Value where Value.Reader.Source == URL {
        let document = try await make(
            configuration, DocumentCreationContext(creationSource: configuration.creationSource)
        )
        if let file {
            let reader = document.reader(
                configuration: DocumentReadConfiguration(contentType: file.contentType)
            )
            let progress = ProgressManager(totalCount: 1)
            let snapshot = try await reader.read(
                from: file.url, progress: progress.subprogress(assigningCount: 1)
            )
            try await document.apply(snapshot: snapshot, previous: nil)
        }
        return document
    }

    static func viewer<Value: ReadableDocument>(
        make: @escaping Make<Value>,
        content: @escaping (Value) -> Content
    ) -> DocumentKind where Value.Reader.Source == URL {
        DocumentKind(
            readableContentTypes: Value.readableContentTypes,
            writableContentTypes: [],
            allowsCreating: false,
            make: { configuration, file in
                let document = try await read(make, configuration, file)
                return DocumentHandle(
                    content: { content(document) }, write: nil, whenChanged: { _, _ in }
                )
            }
        )
    }

    static func editor<Value: Document & Observable>(
        allowsCreating: Bool,
        make: @escaping Make<Value>,
        content: @escaping (Value) -> Content
    ) -> DocumentKind where Value.Reader.Source == URL, Value.Writer.Destination == URL {
        DocumentKind(
            readableContentTypes: Value.readableContentTypes,
            writableContentTypes: Value.writableContentTypes,
            allowsCreating: allowsCreating,
            make: { configuration, file in
                let document = try await read(make, configuration, file)
                return DocumentHandle(
                    content: { content(document) },
                    write: { url, contentType in
                        try await writeDocument(document, to: url, as: contentType)
                    },
                    whenChanged: { contentType, changed in
                        // The snapshot starts at once, inside the tracking, so what it reads before it first waits is
                        // observed. A document that waits first is found out when its window closes, by its bytes.
                        // snapshot 在追蹤之中立即開始，因此它第一次等待之前所讀的都會被觀察。一開始就等待的文件，則在關閉視窗時
                        // 以位元組比對得知。
                        withObservationTracking {
                            _ = Task.immediate { @MainActor in
                                _ = try? await document.snapshot(contentType: contentType)
                            }
                        } onChange: {
                            Task { @MainActor in changed() }
                        }
                    }
                )
            }
        )
    }
}

/// Writes a document through its own writer. 經由文件自己的 writer 寫出文件。
@MainActor
func writeDocument<Value: WritableDocument>(
    _ document: Value, to url: URL, as contentType: ContentType
) async throws where Value.Writer.Destination == URL {
    let snapshot = try await document.snapshot(contentType: contentType)
    let writer = document.writer(configuration: DocumentWriteConfiguration(contentType: contentType))
    let progress = ProgressManager(totalCount: 1)
    try await writer.write(
        snapshot: snapshot, to: url, previous: nil, progress: progress.subprogress(assigningCount: 1)
    )
}

extension ContentType {
    /// Whether a file of this name can be of this type. 這個名稱的檔案是否可能屬於此型別。
    func matches(_ url: URL) -> Bool {
        let name = url.pathExtension.lowercased()
        return (fileExtensions + conformingFileExtensions).contains { $0.lowercased() == name }
    }
}

extension [ContentType] {
    /// The type a file has by its name, an exact extension before a conforming one.
    /// 依檔名判斷的檔案型別，完全相符的副檔名優先於從屬型別的副檔名。
    func type(of url: URL) -> ContentType? {
        let name = url.pathExtension.lowercased()
        return first { $0.fileExtensions.contains { $0.lowercased() == name } }
            ?? first { $0.matches(url) }
    }
}
