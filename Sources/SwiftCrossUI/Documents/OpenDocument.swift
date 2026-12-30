import DebugFeatures
import Foundation

/// An open document without its view type, for the app as a whole: the menus, quitting, the background.
/// 不帶 view 型別的已開啟文件，供整個 app 使用：選單、結束程式、進入背景。
@MainActor
protocol AnyOpenDocument: AnyObject, Sendable {
    var fileURL: URL? { get }
    var environment: EnvironmentValues? { get }
    /// Asks what to do with unsaved changes, if there are any. `false` keeps the document open.
    /// 有尚未儲存的變更時，詢問如何處理。`false` 代表文件保持開啟。
    func confirmClose() async -> Bool
    func save(as newFile: Bool, startingIn folder: URL?) async -> Bool
    func saveBeforeSuspension() async
    func bringToFront()
    /// The user asked to close the window; `true` lets it close now. 使用者要求關閉視窗;`true` 代表現在就可以關。
    func closeRequested() -> Bool
    /// The user chose Save in a question the system asked. 使用者在系統提出的詢問中選了「儲存」。
    func saveAndClose()
}

/// One open document: its value, where it came from, what of it is on the disk, and its window.
/// 一份開啟中的文件：它的值、來源、磁碟上已有的內容，以及它的視窗。
@MainActor
final class OpenDocument<Content: View>: AnyOpenDocument {
    /// What the window can ask of the platform. Set once the window exists. 視窗能向平台要求的事；視窗存在後設定。
    struct Host {
        var refresh: @MainActor () -> Void
        var close: @MainActor () -> Void
        /// Takes back what the platform was told about the document. 收回告訴平台的文件資訊。
        var closed: @MainActor () -> Void
        var bringToFront: @MainActor () -> Void
        var environment: @MainActor () -> EnvironmentValues
    }

    let kind: DocumentKind<Content>
    let configuration: URLDocumentConfiguration
    private(set) var handle: DocumentHandle<Content>?
    var host: Host?

    /// Changed since it was last written or read. 自上次寫出或讀入之後是否變更過。
    private(set) var isChanged = false
    private var changedDuringSave = false
    private var isWatching = false
    private var isAsking = false
    private var isCloseApproved = false
    private var saving: Task<Bool, any Error>?
    /// The document as it is on the disk, in a folder of our own: what "changed" is measured against.
    /// 磁碟上那份文件的內容，放在我們自己的資料夾：判斷「有變更」的基準。
    private var baseline: URL?
    private var stagingFolders: [URL] = []

    var fileURL: URL? { configuration.fileURL }
    var environment: EnvironmentValues? { host?.environment() }

    init(kind: DocumentKind<Content>, configuration: URLDocumentConfiguration) {
        self.kind = kind
        self.configuration = configuration
    }

    // MARK: Contents 內容

    /// Makes an empty document at once, where the kind can. 立即建立空文件(種類做得到時)。
    func makeNow() -> Bool {
        guard let makeNow = kind.makeNow else { return false }
        start(with: makeNow(configuration))
        Task { await self.takeBaseline() }
        return true
    }

    /// Makes the document, reading `url` when there is one. 建立文件；有 `url` 時讀入它。
    func load(from url: URL?) async throws {
        var file: DocumentKind<Content>.File?
        if let url {
            guard let type = kind.readableContentTypes.type(of: url) ?? kind.readableContentTypes.first else {
                throw DocumentError.unreadableType(url)
            }
            file = .init(url: url, contentType: type)
            configuration.fileURL = url
            configuration.lastContentModificationDate = DocumentFiles.modificationDate(of: url)
        }
        do {
            let handle = try await kind.make(configuration, file)
            start(with: handle)
        } catch {
            configuration.fileURL = nil
            throw error
        }
        await takeBaseline()
    }

    private func start(with handle: DocumentHandle<Content>) {
        self.handle = handle
        watch()
    }

    private func watch() {
        guard let handle, !isWatching, let type = contentType(for: fileURL) else { return }
        isWatching = true
        handle.whenChanged(type) { [weak self] in
            guard let self else { return }
            self.isWatching = false
            self.isChanged = true
            self.changedDuringSave = true
            self.isCloseApproved = false
            // A value document tells nobody else that it changed, so the window is updated here (P62, 2026-10-01).
            // Later, because this runs inside the editor's own event handler. A value's box calls again on each edit;
            // an observable document's views follow it by themselves.
            // 值型別的文件不會告訴別人自己變了，因此在此更新視窗(P62,2026-10-01)。延後執行，因為這是在編輯器自己的事件處理中。
            self.host?.refresh()
        }
    }

    private func contentType(for url: URL?) -> ContentType? {
        url.flatMap { kind.writableContentTypes.type(of: $0) } ?? kind.writableContentTypes.first
    }

    // MARK: Unsaved changes 尚未儲存的變更

    /// Writes the document as it is now into a folder of our own. 把文件此刻的內容寫進我們自己的資料夾。
    private func stage(named name: String, as type: ContentType) async throws -> URL {
        guard let write = handle?.write else { throw DocumentError.system("This document can only be read.") }
        let folder = try DocumentFiles.makeStagingFolder()
        stagingFolders.append(folder)
        let staged = folder.appendingPathComponent(name)
        do {
            try await write(staged, type)
            guard FileManager.default.fileExists(atPath: staged.path) else {
                throw DocumentError.system("The document's writer wrote nothing.")
            }
        } catch {
            discard(staged)
            throw error
        }
        return staged
    }

    private func discard(_ staged: URL) {
        let folder = staged.deletingLastPathComponent()
        stagingFolders.removeAll { $0 == folder }
        try? FileManager.default.removeItem(at: folder)
    }

    private func takeBaseline() async {
        guard handle?.write != nil, let type = contentType(for: fileURL) else { return }
        if let staged = try? await stage(named: suggestedName, as: type) {
            replaceBaseline(with: staged)
        }
    }

    private func replaceBaseline(with staged: URL?) {
        if let baseline { discard(baseline) }
        baseline = staged
    }

    /// Whether closing would lose something. Compares what would be written now with what was, so that a change which
    /// nothing reported still counts and one that was taken back does not.
    /// 關閉是否會損失內容。比較現在會寫出的內容與已寫出的內容：沒有任何回報的變更仍然算數，已改回來的則不算。
    func hasUnsavedChanges() async -> Bool {
        guard handle?.write != nil, let type = contentType(for: fileURL) else { return false }
        guard let baseline else { return isChanged }
        // A document that cannot be written now is one the user should hear about before it goes.
        // 現在寫不出來的文件，應該在消失之前讓使用者知道。
        guard let staged = try? await stage(named: suggestedName, as: type) else { return true }
        defer { discard(staged) }
        return !DocumentFiles.haveSameContents(baseline, staged)
    }

    // MARK: Saving 儲存

    var displayName: String {
        fileURL?.lastPathComponent ?? "Untitled"
    }

    private var suggestedName: String {
        if let fileURL { return fileURL.lastPathComponent }
        guard let suffix = kind.writableContentTypes.first?.fileExtensions.first else { return displayName }
        return "\(displayName).\(suffix)"
    }

    /// Saves and tells the user when that fails. `false` when it failed or the user changed their mind.
    /// 儲存，失敗時告訴使用者。失敗或使用者改變主意時為 `false`。
    func save(as newFile: Bool, startingIn folder: URL?) async -> Bool {
        do {
            return try await performSave(as: newFile, startingIn: folder)
        } catch {
            logger.warning(
                "could not save document",
                metadata: ["url": "\(fileURL?.path ?? "untitled")", "error": "\(error)"]
            )
            await tell("“\(displayName)” could not be saved.", "\(error.documentDescription)\n\nYour changes are still here.")
            return false
        }
    }

    /// One save at a time: a second waits for the first. 一次只儲存一次：第二次會等第一次完成。
    private func performSave(as newFile: Bool, startingIn folder: URL?) async throws -> Bool {
        while let saving { _ = try? await saving.value }
        let task = Task { try await self.saveNow(as: newFile, startingIn: folder) }
        saving = task
        defer { saving = nil }
        return try await task.value
    }

    private func saveNow(as newFile: Bool, startingIn folder: URL?) async throws -> Bool {
        guard handle?.write != nil, var type = contentType(for: newFile ? nil : fileURL) else {
            throw DocumentError.system("This document can only be read.")
        }
        if !newFile, let fileURL, wasChangedOnDisk(fileURL) {
            let choice = await ask(
                "“\(displayName)” was changed by another app.",
                "Saving replaces those changes with yours.",
                ["Save Anyway", "Cancel"]
            )
            guard choice == 0 else { return false }
        }

        // What changes from here on is not in the snapshot. 從這裡開始的變更不在 snapshot 之中。
        changedDuringSave = false
        watch()
        var staged = try await stage(named: suggestedName, as: type)
        do {
            var destination = newFile ? nil : fileURL
            if destination == nil {
                destination = await host?.environment().chooseFileSaveDestination.callAsFunction(
                    initialDirectory: folder,
                    defaultFileName: suggestedName,
                    allowedContentTypes: kind.writableContentTypes,
                    contents: staged
                )
                guard let destination else {
                    discard(staged)
                    return false
                }
                if let chosen = kind.writableContentTypes.type(of: destination),
                   chosen.fileExtensions != type.fileExtensions
                {
                    // The user chose another of the document's types. 使用者選了文件的另一種型別。
                    type = chosen
                    let other = try await stage(named: destination.lastPathComponent, as: type)
                    discard(staged)
                    staged = other
                }
            }
            guard let destination else { return false }
            try await DocumentFiles.install(staged, at: destination)
            if destination == fileURL {
                // Ours, even if the step below fails: not a change by something else. 即使下一步失敗，這也是我們寫的，不是別的東西改的。
                configuration.lastContentModificationDate = DocumentFiles.modificationDate(of: destination)
            }
            // The file written may stand in for the document (Android); it is not saved until the document holds it.
            // 寫出的檔案可能只是文件的代用檔(Android);要文件確實存好才算存檔。
            if let writeBack = host?.environment().backend as? any BackendFeatures.FileWriteBack {
                try writeBack.commitWrite(to: destination)
            }
            configuration.fileURL = destination
            configuration.lastContentModificationDate = DocumentFiles.modificationDate(of: destination)
        } catch {
            discard(staged)
            isChanged = true
            host?.refresh()
            throw error
        }
        replaceBaseline(with: staged)
        isChanged = changedDuringSave
        host?.refresh()
        return true
    }

    private func wasChangedOnDisk(_ url: URL) -> Bool {
        guard let known = configuration.lastContentModificationDate,
              let current = DocumentFiles.modificationDate(of: url)
        else { return false }
        return abs(current.timeIntervalSince(known)) > 0.001
    }

    /// The system may end the app without asking, as phones do: a document that has a file goes there now. One that
    /// was never saved has no place to go, and one that something else changed needs an answer first.
    /// 系統可能不詢問就結束 app(手機即是如此):已有檔案的文件現在就存回去。從未儲存過的沒有去處，被別的東西改過的則要先詢問。
    func saveBeforeSuspension() async {
        guard let fileURL, !isAsking, saving == nil, !wasChangedOnDisk(fileURL) else { return }
        guard await hasUnsavedChanges(), saving == nil else { return }
        do {
            _ = try await performSave(as: false, startingIn: nil)
        } catch {
            logger.warning(
                "could not save the document before the app was suspended",
                metadata: ["url": "\(fileURL.path)", "error": "\(error)"]
            )
        }
    }

    // MARK: Closing 關閉

    func closeRequested() -> Bool {
        trace("the user closes the window", "approved: \(isCloseApproved), asking: \(isAsking), saving: \(saving != nil)")
        if isCloseApproved || handle?.write == nil { return true }
        Task {
            guard await self.confirmClose() else { return }
            self.isCloseApproved = true
            self.host?.close()
        }
        return false
    }

    func saveAndClose() {
        Task {
            guard await self.save(as: false, startingIn: nil), !self.isChanged else { return }
            self.isCloseApproved = true
            self.host?.close()
        }
    }

    func confirmClose() async -> Bool {
        guard !isAsking else { return false }
        isAsking = true
        defer { isAsking = false }
        while let saving { _ = try? await saving.value }
        guard await hasUnsavedChanges() else { return true }
        trace("asks about the changes")
        host?.bringToFront()
        let choice = await ask(
            "Save the changes to “\(displayName)”?",
            "They are lost if you do not save them.",
            ["Save", "Don’t Save", "Cancel"]
        )
        trace("the user answers", "\(choice)")
        switch choice {
            case 0: return await save(as: false, startingIn: nil) && !isChanged
            case 1: return true
            default: return false
        }
    }

    /// A line on standard error in debug builds, with the time. 除錯建置時在標準錯誤輸出一行，附上時間。
    private func trace(_ event: String, _ details: @autoclosure () -> String = "") {
        DebugFeatures.log("document “\(displayName)” \(Date()): \(event) \(details())")
    }

    /// The window is gone. 視窗已不在。
    func closed() {
        for folder in stagingFolders { try? FileManager.default.removeItem(at: folder) }
        stagingFolders = []
        baseline = nil
        host = nil
    }

    func bringToFront() { host?.bringToFront() }

    // MARK: Talking to the user 與使用者對話

    private func ask(_ title: String, _ message: String, _ choices: [String]) async -> Int {
        guard let host else { return choices.count - 1 }
        return await host.environment().presentAlert(title, message: message, choices: choices)
    }

    private func tell(_ title: String, _ message: String) async {
        _ = await ask(title, message, ["OK"])
    }
}

extension Error {
    /// The error in words for the user, not Swift's description of the value.
    /// 給使用者看的錯誤說明，而不是 Swift 對該值的描述。
    var documentDescription: String {
        if let error = self as? DocumentError { return error.description }
        return (self as? any LocalizedError)?.errorDescription ?? (self as NSError).localizedDescription
    }
}
