import Foundation

/// Opens a new, empty document in its own window.
@MainActor
public struct NewDocumentAction {
    let environment: EnvironmentValues

    /// - Parameters:
    ///   - contentType: What kind of document, for an app with several ``DocumentGroup``s.
    ///     有數個 ``DocumentGroup`` 的 app 用它指定文件種類。
    ///   - source: Handed to `makeDocument` in its context: a template, a scan.
    ///     放在 context 中交給 `makeDocument`,例如範本或掃描。
    public func callAsFunction(
        contentType: ContentType? = nil, source: DocumentCreationSource? = nil
    ) {
        // Warned about rather than ignored when no `DocumentGroup` makes documents (`DocumentRegistry.new`): a menu
        // item that changes nothing on screen reads like a broken one.
        // 沒有 `DocumentGroup` 能建立文件時會發出警告(`DocumentRegistry.new`)而非忽略：畫面毫無變化的選單項目看起來就像壞掉了。
        environment.documentRegistry.new(contentType, source: source)
    }
}

/// Opens an existing document in its own window. A document that is already open comes to the front instead.
/// 在自己的視窗中開啟既有的文件。已經開啟的文件則改為帶到最前面。
@MainActor
public struct OpenDocumentAction {
    let environment: EnvironmentValues

    /// Asks which files to open, with the system's own dialog, and opens them.
    ///
    /// The way to open a document for editing: the file chosen is the one that is saved. (`chooseFile` hands out a copy
    /// on iOS.)
    /// 以系統自己的對話框詢問要開啟哪個檔案，然後開啟它。要編輯文件時應使用此方法：選到的檔案就是之後儲存的檔案(`chooseFile` 在 iOS 上給的是副本)。
    public func callAsFunction() async {
        guard let url = await chooseFile() else { return }
        await open(url)
    }

    /// Opens the file at this URL.
    ///
    /// Takes a URL rather than presenting the dialog itself. Choosing a file and
    /// opening one are separate acts: an app that restores its last session, or
    /// opens a file handed to it by the system, has a URL and no dialog to show.
    ///
    /// The user is told when the file cannot be opened.
    ///
    /// 收下一個 URL，而不是自己去呈現對話框。「選一個檔案」與「開啟一個檔案」是兩件事：一個會還原
    /// 上次工作階段、或開啟系統交給它的檔案的 app，手上有 URL 而沒有對話框要顯示。檔案開不起來時會告訴使用者。
    public func callAsFunction(_ url: URL) {
        Task { await open(url) }
    }

    /// Opens the file at this URL and throws when it cannot. 開啟位於這個 URL 的檔案，無法開啟時擲出錯誤。
    public func callAsFunction(at url: URL) async throws {
        guard let group = environment.documentRegistry.group(for: url) else {
            logger.warning(
                "openDocument(_:) called but no 'DocumentGroup' scene is in the app's body",
                metadata: ["url": "\(url.path)"]
            )
            throw DocumentError.unreadableType(url)
        }
        try await group.open(url)
    }

    private func open(_ url: URL) async {
        do {
            try await self(at: url)
        } catch {
            // Told rather than swallowed. A file that is not what it
            // claims to be is ordinary, and an open that silently does
            // nothing is indistinguishable from a menu item that is broken.
            // 告知而非吞掉。「一個檔案並不是它所宣稱的東西」是常態，而一次「靜默地什麼都沒做」的
            // 開啟，與一個壞掉的選單項目無從分辨。
            logger.warning(
                "could not open document",
                metadata: ["url": "\(url.path)", "error": "\(error)"]
            )
            _ = await environment.presentAlert(
                "“\(url.lastPathComponent)” could not be opened.",
                message: error.documentDescription,
                choices: ["OK"]
            )
        }
    }

    func chooseFile() async -> URL? {
        await environment.chooseFile(
            initialDirectory: environment.fileDialogDefaultDirectory,
            allowedContentTypes: readableContentTypes,
            opensInPlace: true
        )
    }

    /// What the `DocumentGroup`'s document can read: the
    /// `allowedContentTypes` for the open dialog that comes before this call.
    /// `DocumentGroup` 的文件能讀取的型別：在這個呼叫之前的那個開啟對話框所用的
    /// `allowedContentTypes`。
    public var readableContentTypes: [ContentType] {
        environment.documentRegistry.readableContentTypes
    }

    /// What the document can write: the `allowedContentTypes` for a save dialog.
    /// 文件能寫出的型別：儲存對話框的 `allowedContentTypes`。
    public var writableContentTypes: [ContentType] {
        environment.documentRegistry.writableContentTypes
    }
}

/// Saves the document of the window this environment belongs to.
///
/// To the file it was opened from, or -- untitled, or `saveAs: true` -- to
/// wherever the save dialog returns, offering the document's
/// `writableContentTypes`. The window then takes the file's name.
///
/// The document is written to a file of our own first and takes the user's file's place in one step, so a save that
/// fails leaves the file as it was. The user is told, and the document keeps its changes.
///
/// 儲存此 environment 所屬視窗的文件：存回它被開啟的檔案；未命名、或 `saveAs: true` 時，存到儲存對話框回傳的位置，
/// 並提供文件的 `writableContentTypes`。之後視窗改用該檔名。文件先寫到我們自己的檔案，再一步取代使用者的檔案，因此失敗的儲存會讓檔案維持原樣；
/// 使用者會得到通知，文件的變更也仍然保留。
@MainActor
public struct SaveDocumentAction {
    let environment: EnvironmentValues

    /// - Parameters:
    ///   - saveAs: Ask where to save even when the document has a file.
    ///   - initialDirectory: Where the save dialog starts, when one is shown.
    ///   - saveAs:即使文件已有檔案也詢問存檔位置。
    ///   - initialDirectory:顯示儲存對話框時，它從哪個目錄開始。
    /// - Returns: Whether the document was written. `false` when the dialog
    ///   was cancelled, when the write failed (the user was told), or outside a
    ///   document window (logged).
    /// - Returns:文件是否已寫出。對話框被取消、寫入失敗(已告知使用者)或不在文件視窗中(有記錄)時為 `false`。
    @discardableResult
    public func callAsFunction(saveAs: Bool = false, initialDirectory: URL? = nil) async -> Bool {
        guard let document = environment.openedDocument.wrappedValue else {
            logger.warning("saveDocument() called outside a DocumentGroup window")
            return false
        }
        return await document.save(
            as: saveAs, startingIn: initialDirectory ?? environment.fileDialogDefaultDirectory
        )
    }
}
