import Foundation

extension View {
    /// Saves a copy of a document where the user chooses, with the system's own dialog, while `isPresented` is `true`.
    ///
    /// The document is written as it is when the dialog opens. A write that fails leaves the file that was there as it
    /// was, and `onCompletion` gets the error.
    ///
    /// 在 `isPresented` 為 `true` 時，以系統自己的對話框，把文件的副本存到使用者選擇的位置。寫出的是對話框開啟時的文件。寫入失敗時，原有的檔案維持原樣，
    /// `onCompletion` 會收到錯誤。
    ///
    /// - Parameters:
    ///   - contentType: What to write it as; the first of the document's types when `nil`.
    ///     以何種型別寫出；`nil` 時為文件的第一個型別。
    ///   - defaultFilename: The name the dialog starts with. 對話框一開始的檔名。
    ///   - onCancellation: Runs when the user chooses nothing. 使用者沒有選擇時執行。
    public func fileExporter<D: WritableDocument>(
        isPresented: Binding<Bool>,
        document: D?,
        contentType: ContentType? = nil,
        defaultFilename: String? = nil,
        onCompletion: @escaping (Result<URL, any Error>) -> Void,
        onCancellation: (() -> Void)? = nil
    ) -> some View where D.Writer.Destination == URL {
        FileDialogHost(content: self, isPresented: isPresented) { environment in
            guard let document else { return }
            let type = contentType ?? D.writableContentTypes.first
            await DocumentExport(environment: environment).export(
                [
                    .init(name: defaultFilename ?? "Untitled", type: type) { url, type in
                        try await writeDocument(document, to: url, as: type)
                    },
                ],
                onCompletion: { onCompletion($0.map { $0[0] }) },
                onCancellation: onCancellation
            )
        }
    }

    /// Saves copies of several documents. The user chooses one folder for them, or, on Android, a place for each.
    ///
    /// They are named "Untitled", "Untitled 2" and so on, and a file that is already in the folder keeps its name and
    /// contents: the new one takes the next number.
    ///
    /// 儲存數份文件的副本。使用者為它們選擇一個資料夾；在 Android 上則為每份各選一個位置。檔名為「Untitled」、「Untitled 2」等；資料夾中既有的檔案保留其名稱與內容，
    /// 新檔案改用下一個號碼。
    public func fileExporter<C: Collection>(
        isPresented: Binding<Bool>,
        documents: C,
        contentTypes: [ContentType] = [],
        onCompletion: @escaping (Result<[URL], any Error>) -> Void,
        onCancellation: (() -> Void)? = nil
    ) -> some View where C.Element: WritableDocument, C.Element.Writer.Destination == URL {
        FileDialogHost(content: self, isPresented: isPresented) { environment in
            let type = contentTypes.first ?? C.Element.writableContentTypes.first
            await DocumentExport(environment: environment).export(
                documents.enumerated().map { index, document in
                    .init(name: index == 0 ? "Untitled" : "Untitled \(index + 1)", type: type) { url, type in
                        try await writeDocument(document, to: url, as: type)
                    }
                },
                onCompletion: onCompletion,
                onCancellation: onCancellation
            )
        }
    }

    /// Saves a copy of a ``FileDocument``. 儲存一份 ``FileDocument`` 的副本。
    public func fileExporter<D: FileDocument>(
        isPresented: Binding<Bool>,
        document: D?,
        contentType: ContentType? = nil,
        defaultFilename: String? = nil,
        onCompletion: @escaping (Result<URL, any Error>) -> Void,
        onCancellation: (() -> Void)? = nil
    ) -> some View {
        FileDialogHost(content: self, isPresented: isPresented) { environment in
            guard let document else { return }
            await DocumentExport(environment: environment).export(
                [
                    .init(
                        name: defaultFilename ?? "Untitled", type: contentType ?? D.writableContentTypes.first
                    ) { url, _ in
                        try document.data().write(to: url)
                    },
                ],
                onCompletion: { onCompletion($0.map { $0[0] }) },
                onCancellation: onCancellation
            )
        }
    }
}

/// Writes documents to our own folder, asks where they go, and puts them there.
/// 把文件寫到我們自己的資料夾，詢問要放到哪裡，然後放過去。
@MainActor
struct DocumentExport {
    struct Item {
        var name: String
        var type: ContentType?
        var write: @MainActor (URL, ContentType) async throws -> Void

        /// The name with the type's extension, unless it has one of them. 加上型別副檔名的檔名；已帶有其中一個時不加。
        var fileName: String {
            guard let type, let suffix = type.fileExtensions.first,
                  !type.matches(URL(fileURLWithPath: "/\(name)"))
            else { return name }
            return "\(name).\(suffix)"
        }
    }

    var environment: EnvironmentValues

    func export(
        _ items: [Item],
        onCompletion: (Result<[URL], any Error>) -> Void,
        onCancellation: (() -> Void)?
    ) async {
        guard !items.isEmpty else { return }
        do {
            let folder = try DocumentFiles.makeStagingFolder()
            defer { try? FileManager.default.removeItem(at: folder) }
            var staged: [(item: Item, url: URL)] = []
            for (index, item) in items.enumerated() {
                guard let type = item.type else {
                    throw DocumentError.system("The document has no content type to write.")
                }
                let own = folder.appendingPathComponent("\(index)", isDirectory: true)
                try FileManager.default.createDirectory(at: own, withIntermediateDirectories: true)
                let url = own.appendingPathComponent(item.fileName)
                try await item.write(url, type)
                staged.append((item, url))
            }
            let writeBack = environment.backend as? any BackendFeatures.FileWriteBack
            guard staged.count > 1, writeBack == nil else {
                // One document, or a system whose folders a plain write does not reach: a save dialog each.
                // 只有一份文件，或該系統的資料夾無法以一般寫入抵達：每份各用一個儲存對話框。
                var written: [URL] = []
                for (item, url) in staged {
                    let destination = await environment.chooseFileSaveDestination.callAsFunction(
                        initialDirectory: environment.fileDialogDefaultDirectory,
                        defaultFileName: item.fileName,
                        allowedContentTypes: item.type.map { [$0] } ?? [],
                        contents: url
                    )
                    guard let destination else {
                        if written.isEmpty { onCancellation?() } else { onCompletion(.success(written)) }
                        return
                    }
                    try await DocumentFiles.install(url, at: destination)
                    try writeBack?.commitWrite(to: destination)
                    written.append(destination)
                }
                onCompletion(.success(written))
                return
            }
            let chosen = await environment.chooseFile(
                title: "Export", defaultButtonLabel: "Export",
                initialDirectory: environment.fileDialogDefaultDirectory,
                allowSelectingFiles: false, allowSelectingDirectories: true,
                opensInPlace: true
            )
            guard let chosen else {
                onCancellation?()
                return
            }
            var written: [URL] = []
            for (_, url) in staged {
                let destination = Self.freeName(url.lastPathComponent, in: chosen)
                try await DocumentFiles.install(url, at: destination)
                written.append(destination)
            }
            onCompletion(.success(written))
        } catch {
            onCompletion(.failure(error))
        }
    }

    /// `name` in `folder`, with a number when that is taken. `folder` 中的 `name`;已被使用時加上號碼。
    static func freeName(_ name: String, in folder: URL) -> URL {
        let wanted = folder.appendingPathComponent(name)
        guard FileManager.default.fileExists(atPath: wanted.path) else { return wanted }
        let suffix = wanted.pathExtension.isEmpty ? "" : ".\(wanted.pathExtension)"
        let stem = wanted.deletingPathExtension().lastPathComponent
        var number = 2
        while true {
            let next = folder.appendingPathComponent("\(stem) \(number)\(suffix)")
            if !FileManager.default.fileExists(atPath: next.path) { return next }
            number += 1
        }
    }
}
