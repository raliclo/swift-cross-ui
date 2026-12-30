import Foundation

/// Why a document could not be opened or saved. The user reads the description.
/// 文件無法開啟或儲存的原因。描述是給使用者看的。
public enum DocumentError: Error, CustomStringConvertible, LocalizedError {
    /// No `DocumentGroup` in the app reads this file. app 中沒有任何 `DocumentGroup` 能讀取這個檔案。
    case unreadableType(URL)
    /// The file is locked or belongs to someone else. 檔案被鎖定，或屬於別人。
    case notWritable(URL)
    /// Something else changed the file since the document was read. 讀取文件之後，檔案被別的東西改過。
    case changedOnDisk(URL)
    /// The file could neither be written nor put back; its old contents are at `backup`.
    /// 檔案既無法寫入也無法復原；原本的內容在 `backup`。
    case notRestored(URL, backup: URL, reason: String)
    /// The system said no. 系統拒絕。
    case system(String)

    public var description: String {
        switch self {
            case .unreadableType(let url): "This app cannot open “\(url.lastPathComponent)”."
            case .notWritable(let url): "“\(url.lastPathComponent)” cannot be changed."
            case .changedOnDisk(let url): "“\(url.lastPathComponent)” was changed by another app."
            case .notRestored(let url, let backup, let reason):
                "“\(url.lastPathComponent)” could not be written (\(reason)). What it held is kept at \(backup.path)."
            case .system(let reason): reason
        }
    }

    public var errorDescription: String? { description }
}
