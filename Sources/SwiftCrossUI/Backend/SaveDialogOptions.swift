import Foundation

/// Options for 'save file' dialogs.
public struct SaveDialogOptions {
    /// The placeholder label for the file name field. If `nil`, the label is
    /// set to a backend-specific value.
    public var nameFieldLabel: String?
    /// The default file name. If `nil`, the file name will typically be empty,
    /// but can be any backend-specific value.
    public var defaultFileName: String?
    /// The finished file, for a dialog that puts the file in place itself (iOS). The app still writes the destination
    /// afterwards, so a dialog that only asks for a name can ignore this.
    /// 已寫好的檔案，供會自行放置檔案的對話框(iOS)使用。app 之後仍會寫入目的地，因此只詢問檔名的對話框可以忽略它。
    public var contents: URL? = nil
}
