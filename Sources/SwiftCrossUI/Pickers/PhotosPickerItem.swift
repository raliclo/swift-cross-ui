import Foundation

/// What a photo picker offers, as SwiftUI's `PHPickerFilter`.
/// 照片選擇器提供哪些項目，與 SwiftUI 的 `PHPickerFilter` 相同。
public struct PhotosPickerFilter: OptionSet, Hashable, Sendable {
    public let rawValue: Int

    public init(rawValue: Int) {
        self.rawValue = rawValue
    }

    public static let images = PhotosPickerFilter(rawValue: 1)
    public static let videos = PhotosPickerFilter(rawValue: 2)

    /// Items any of `filters` lets through. 符合 `filters` 任何一項的項目。
    public static func any(of filters: [PhotosPickerFilter]) -> PhotosPickerFilter {
        filters.reduce([]) { $0.union($1) }
    }

    /// MIME patterns, for Android and Linux. 供 Android 與 Linux 使用的 MIME 樣式。
    @_spi(Backends)
    public var mimeTypes: [String] {
        (contains(.images) ? ["image/*"] : []) + (contains(.videos) ? ["video/*"] : [])
    }

    /// For file dialogs that match by extension (Windows). 供依副檔名比對的檔案對話框使用(Windows)。
    @_spi(Backends)
    public var fileExtensions: [String] {
        let images = [
            "jpg", "jpeg", "jpe", "jfif", "png", "gif", "heic", "heif", "hif", "webp", "avif", "bmp", "dib",
            "tif", "tiff", "ico", "svg", "jxl", "jxr", "dng", "cr2", "cr3", "nef", "arw", "orf", "rw2", "raf",
        ]
        let videos = [
            "mp4", "m4v", "mov", "qt", "avi", "mkv", "webm", "wmv", "asf", "3gp", "3g2", "mpg", "mpeg",
            "m2ts", "mts", "ogv",
        ]
        return (contains(.images) ? images : []) + (contains(.videos) ? videos : [])
    }
}

/// What a backend's photo picker is opened with. 開啟 backend 照片選擇器時帶的內容。
public struct PhotoPickerRequest: Equatable, Sendable {
    /// At least 1; `nil` for no limit. 至少為 1;`nil` 表示沒有上限。
    public var maxSelectionCount: Int?
    /// Not empty. 不是空的。
    public var filter: PhotosPickerFilter

    @_spi(Backends)
    public init(maxSelectionCount: Int?, filter: PhotosPickerFilter) {
        self.maxSelectionCount = maxSelectionCount.map { max($0, 1) }
        self.filter = filter.isEmpty ? [.images, .videos] : filter
    }
}

/// A photo or video the user chose, as SwiftUI's `PhotosPickerItem`. The app may
/// read this one item and nothing else of the library.
///
/// ```swift
/// for item in items {
///     let file = try await item.loadFile()
/// }
/// ```
///
/// Nothing is read until one of the `load` calls: an item can be in the cloud,
/// or be larger than fits in memory.
///
/// 使用者所選的照片或影片，與 SwiftUI 的 `PhotosPickerItem` 相同。app 只能讀這一個項目，讀不到圖庫的其他內容。在呼叫任何 `load` 之前不會讀取
/// 任何東西：項目可能在雲端，也可能大到放不進記憶體。
public struct PhotosPickerItem: Hashable, Sendable, Identifiable, CustomStringConvertible {
    public let id: UUID
    /// The file's name, where the system says it. 檔案名稱；系統有說時才有。
    public let suggestedName: String?
    /// The formats the item can be read in, the original first.
    /// 此項目可以讀取的格式，原始格式在最前面。
    public let supportedContentTypes: [ContentType]
    private let load: @Sendable () async throws -> URL
    private let isCopy: Bool

    /// `load` returns a file the app can read, and runs again for each call.
    /// `isCopy`: each call makes a new file, which is removed once its bytes were read.
    /// `load` 回傳 app 能讀取的檔案，每次呼叫都會再執行一次。`isCopy`:每次呼叫都產生新檔案，讀出位元組後即移除。
    @_spi(Backends)
    public init(
        suggestedName: String?,
        supportedContentTypes: [ContentType],
        isCopy: Bool,
        load: @escaping @Sendable () async throws -> URL
    ) {
        self.id = UUID()
        self.suggestedName = suggestedName
        self.supportedContentTypes = supportedContentTypes
        self.load = load
        self.isCopy = isCopy
    }

    /// A file already on this computer. 已在這台電腦上的檔案。
    @_spi(Backends)
    public init(file: URL) {
        self.init(
            suggestedName: file.lastPathComponent,
            supportedContentTypes: [Self.contentType(fileExtension: file.pathExtension)],
            isCopy: false
        ) { file }
    }

    /// The type for an extension, and for a MIME type where the system says one.
    /// 副檔名對應的型別；系統有說 MIME type 時一併帶入。
    @_spi(Backends)
    public static func contentType(fileExtension: String, mimeType: String? = nil) -> ContentType {
        let fileExtension = fileExtension.lowercased()
        let isVideo = PhotosPickerFilter.videos.fileExtensions.contains(fileExtension)
        let subtype: String
        switch fileExtension {
            case "jpg", "jpeg", "jpe", "jfif": subtype = "jpeg"
            case "tif", "tiff": subtype = "tiff"
            case "svg": subtype = "svg+xml"
            case "mov", "qt": subtype = "quicktime"
            case "m4v": subtype = "mp4"
            default: subtype = fileExtension
        }
        return ContentType(
            name: fileExtension.uppercased(),
            mimeTypes: [mimeType ?? "\(isVideo ? "video" : "image")/\(subtype)"],
            fileExtensions: fileExtension.isEmpty ? [] : [fileExtension]
        )
    }

    /// A file with the item's original bytes. On a phone, and on macOS, it is a
    /// copy in the app's temporary folder, which the app may move or delete; on
    /// Windows and Linux it is the file the user chose: copy it before changing it.
    ///
    /// 內容為此項目原始位元組的檔案。在手機與 macOS 上是 app 暫存資料夾中的複本，app 可以搬移或刪除；在 Windows 與 Linux 上就是使用者所選的
    /// 那個檔案：要更改之前請先複製。
    public func loadFile() async throws -> URL {
        try await load()
    }

    /// The item's bytes. A video or a very large photo is better read from
    /// ``loadFile()``. 此項目的位元組。影片或非常大的照片最好以 ``loadFile()`` 讀取。
    public func loadData() async throws -> Data {
        let file = try await load()
        return try await Task.detached { [isCopy] in
            let data = try Data(contentsOf: file, options: .mappedIfSafe)
            // The mapping outlives the name. / 即使檔名移除，mapping 仍然有效。
            if isCopy { try? FileManager.default.removeItem(at: file) }
            return data
        }.value
    }

    /// SwiftUI's spelling of ``loadData()``. ``loadData()`` 在 SwiftUI 中的寫法。
    public func loadTransferable(type: Data.Type) async throws -> Data? {
        try await loadData()
    }

    public static func == (left: PhotosPickerItem, right: PhotosPickerItem) -> Bool {
        left.id == right.id
    }

    public func hash(into hasher: inout Hasher) {
        hasher.combine(id)
    }

    public var description: String {
        "\(suggestedName ?? "unnamed") (\(supportedContentTypes.flatMap(\.mimeTypes).joined(separator: ", ")))"
    }
}
