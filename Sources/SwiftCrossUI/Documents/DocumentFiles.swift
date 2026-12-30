import Foundation

#if canImport(Glibc)
    import Glibc
#elseif canImport(Musl)
    import Musl
#elseif canImport(Android)
    import Android
#elseif os(Windows)
    import WinSDK
#endif

/// Puts finished documents in place.
///
/// Three steps, so that no failure on the way can cost the user a file. The document is written to a staging folder of
/// our own. It is copied beside the user's file under another name and flushed to the disk. Then the system swaps the
/// two in one step: `replaceItemAt` on Apple platforms, `rename` on Linux and Android, `ReplaceFileW` on Windows.
/// Whoever opens the file sees the old document or the new one, never a part.
///
/// 把寫好的文件放到定位。分三步，讓途中任何失敗都不會損失使用者的檔案。文件先寫到我們自己的暫存資料夾；再以另一個名字複製到使用者檔案旁邊並
/// 寫入磁碟；最後由系統一步對調:Apple 平台用 `replaceItemAt`,Linux 與 Android 用 `rename`,Windows 用 `ReplaceFileW`。任何人打開檔案時
/// 看到的不是舊文件就是新文件，不會是半份。
enum DocumentFiles {
    /// A new folder of our own for documents on their way. 給處理中文件使用的、我們自己的新資料夾。
    static func makeStagingFolder() throws -> URL {
        let folder = FileManager.default.temporaryDirectory
            .appendingPathComponent("scui-document-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        return folder
    }

    /// Whether two files, or two folders, hold the same. 兩個檔案(或兩個資料夾)的內容是否相同。
    static func haveSameContents(_ first: URL, _ second: URL) -> Bool {
        FileManager.default.contentsEqual(atPath: first.path, andPath: second.path)
    }

    static func modificationDate(of url: URL) -> Date? {
        let attributes = try? FileManager.default.attributesOfItem(
            atPath: url.resolvingSymlinksInPath().path
        )
        return attributes?[.modificationDate] as? Date
    }

    /// Copies `staged` to `destination`, in place of what is there. Throws with the old file as it was.
    /// 把 `staged` 複製到 `destination`,取代原有內容。擲出錯誤時，舊檔案維持原樣。
    @concurrent static func install(_ staged: URL, at destination: URL) async throws {
        // A link keeps pointing at the document; it is not replaced by one. 連結會繼續指向文件，不會被文件取代。
        let target = destination.resolvingSymlinksInPath()
        // iOS's export has put the document there already. iOS 的匯出已經把文件放到那裡。
        if haveSameContents(staged, target) { return }
        #if canImport(Darwin)
            // Other apps and iCloud take part in a coordinated write. 協調寫入讓其他 app 與 iCloud 一起配合。
            var coordinationError: NSError?
            var result: Result<Void, any Error> = .success(())
            NSFileCoordinator(filePresenter: nil)
                .coordinate(writingItemAt: target, options: .forReplacing, error: &coordinationError) { url in
                    result = Result { try replace(url, with: staged) }
                }
            if let coordinationError { throw coordinationError }
            try result.get()
        #else
            try replace(target, with: staged)
        #endif
    }

    static func replace(_ target: URL, with staged: URL) throws {
        let manager = FileManager.default
        var isFolder: ObjCBool = false
        let exists = manager.fileExists(atPath: target.path, isDirectory: &isFolder)
        // A rename asks for the folder's permission only, and would replace a locked file without a word.
        // rename 只看資料夾的權限，會無聲無息地取代被鎖定的檔案。
        if exists, !manager.isWritableFile(atPath: target.path) {
            throw DocumentError.notWritable(target)
        }

        do {
            let copy = try makeCopy(of: staged, beside: target, keepingPermissions: exists)
            do {
                try swap(copy, into: target, exists: exists, isFolder: isFolder.boolValue)
            } catch {
                try? manager.removeItem(at: copy)
                throw error
            }
        } catch {
            // The app may have been given this one file and not its folder. A folder that is open failed for
            // another reason, a full disk for one, and then the file is left alone.
            // app 可能只取得這一個檔案的權限，而沒有資料夾的權限。資料夾可以寫入時，失敗是別的原因(例如磁碟已滿),此時不碰檔案。
            guard exists, !isFolder.boolValue,
                  !manager.isWritableFile(atPath: target.deletingLastPathComponent().path)
            else { throw error }
            try overwrite(target, with: staged)
        }
    }

    /// The new file next to the old, whole and on the disk. 在舊檔案旁邊的新檔案，完整且已寫入磁碟。
    private static func makeCopy(of staged: URL, beside target: URL, keepingPermissions: Bool) throws -> URL {
        let manager = FileManager.default
        #if canImport(Darwin)
            let folder = try manager.url(
                for: .itemReplacementDirectory, in: .userDomainMask, appropriateFor: target, create: true
            )
            let copy = folder.appendingPathComponent(target.lastPathComponent)
        #else
            let copy = target.deletingLastPathComponent()
                .appendingPathComponent(".\(UUID().uuidString.prefix(8))-\(target.lastPathComponent)")
        #endif
        do {
            try manager.copyItem(at: staged, to: copy)
            #if !os(Windows) && !canImport(Darwin)
                // Darwin's replaceItemAt and Windows' ReplaceFileW keep them by themselves.
                // Darwin 的 replaceItemAt 與 Windows 的 ReplaceFileW 會自行保留權限。
                if keepingPermissions,
                   let mode = try manager.attributesOfItem(atPath: target.path)[.posixPermissions]
                {
                    try manager.setAttributes([.posixPermissions: mode], ofItemAtPath: copy.path)
                }
            #endif
            var isFolder: ObjCBool = false
            if manager.fileExists(atPath: copy.path, isDirectory: &isFolder), !isFolder.boolValue {
                let handle = try FileHandle(forUpdating: copy)
                defer { try? handle.close() }
                try handle.synchronize()
            }
        } catch {
            try? manager.removeItem(at: copy)
            throw error
        }
        return copy
    }

    #if canImport(Darwin)
        private static func swap(_ copy: URL, into target: URL, exists: Bool, isFolder: Bool) throws {
            defer { try? FileManager.default.removeItem(at: copy.deletingLastPathComponent()) }
            _ = try FileManager.default.replaceItemAt(target, withItemAt: copy)
        }
    #elseif os(Windows)
        private static func swap(_ copy: URL, into target: URL, exists: Bool, isFolder: Bool) throws {
            if isFolder {
                try swapFolders(copy, into: target)
                return
            }
            func path(_ url: URL) -> [WCHAR] {
                Array(url.withUnsafeFileSystemRepresentation { String(cString: $0!) }
                    .replacingOccurrences(of: "/", with: "\\").utf16) + [0]
            }
            let (from, to) = (path(copy), path(target))
            // ReplaceFileW keeps the file's permissions and streams; some network drives lack it.
            // ReplaceFileW 會保留檔案的權限與 stream;某些網路磁碟沒有它。
            if exists, ReplaceFileW(to, from, nil, DWORD(REPLACEFILE_IGNORE_MERGE_ERRORS), nil, nil) { return }
            guard MoveFileExW(from, to, DWORD(MOVEFILE_REPLACE_EXISTING | MOVEFILE_WRITE_THROUGH)) else {
                throw DocumentError.system("Windows could not replace the file (error \(GetLastError())).")
            }
        }
    #else
        private static func swap(_ copy: URL, into target: URL, exists: Bool, isFolder: Bool) throws {
            if isFolder {
                try swapFolders(copy, into: target)
                return
            }
            guard rename(copy.path, target.path) == 0 else {
                throw DocumentError.system(String(cString: strerror(errno)))
            }
        }
    #endif

    #if !canImport(Darwin)
        /// A folder cannot be renamed over one that holds something: the old one steps aside first and comes back if
        /// the new one does not get there. / 資料夾無法改名蓋過非空的資料夾：舊的先讓開，新的沒有到位時再回來。
        private static func swapFolders(_ copy: URL, into target: URL) throws {
            let manager = FileManager.default
            let old = target.deletingLastPathComponent()
                .appendingPathComponent(".\(UUID().uuidString.prefix(8))-old-\(target.lastPathComponent)")
            try manager.moveItem(at: target, to: old)
            do {
                try manager.moveItem(at: copy, to: target)
            } catch {
                do {
                    try manager.moveItem(at: old, to: target)
                } catch let second {
                    throw DocumentError.notRestored(target, backup: old, reason: "\(error); \(second)")
                }
                throw error
            }
            try? manager.removeItem(at: old)
        }
    #endif

    /// Writes into the file itself, the only way left where its folder is closed to the app. What it held is kept until
    /// the write is done, and put back if it fails.
    /// 直接寫進檔案本身：當 app 無法使用其資料夾時，這是唯一的方法。原有內容會保留到寫入完成，失敗時放回去。
    static func overwrite(_ target: URL, with staged: URL) throws {
        let folder = try makeStagingFolder()
        let backup = folder.appendingPathComponent(target.lastPathComponent)
        try FileManager.default.copyItem(at: target, to: backup)
        do {
            try pour(staged, into: target)
        } catch {
            do {
                try pour(backup, into: target)
            } catch let second {
                throw DocumentError.notRestored(target, backup: backup, reason: "\(error); \(second)")
            }
            try? FileManager.default.removeItem(at: folder)
            throw error
        }
        try? FileManager.default.removeItem(at: folder)
    }

    private static func pour(_ source: URL, into target: URL) throws {
        let input = try FileHandle(forReadingFrom: source)
        defer { try? input.close() }
        let output = try FileHandle(forWritingTo: target)
        defer { try? output.close() }
        try output.truncate(atOffset: 0)
        while let chunk = try input.read(upToCount: 1 << 16), !chunk.isEmpty {
            try output.write(contentsOf: chunk)
        }
        try output.synchronize()
    }
}
