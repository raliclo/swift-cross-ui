/// Options for 'open file' dialogs.
public struct OpenDialogOptions {
    /// The selection mode to use on backends that can only select one kind of
    /// item per dialog.
    public enum SingleKindSelectionMode: Equatable {
        /// Select files.
        case files
        /// Select directories (folders).
        case directories
    }

    /// Whether to allow selecting files.
    public var allowSelectingFiles: Bool
    /// Whether to allow selecting directories (folders).
    public var allowSelectingDirectories: Bool
    /// Whether to allow multiple selections. If `false`, the user can only
    /// select one item.
    public var allowMultipleSelections: Bool
    /// Whether the app will write to the file chosen. The URL then stands for the user's own file; without it iOS may
    /// hand out a copy. A platform that always gives the file itself has nothing to do.
    /// app 是否會寫入所選的檔案。為 `true` 時，URL 代表使用者自己的檔案；否則 iOS 可能給的是副本。一律給出檔案本身的平台無須處理。
    public var opensInPlace: Bool = false

    /// The mode to use on backends that can only select files or directories,
    /// but not both in the same dialog.
    ///
    /// When both files and directories are enabled, files are preferred to
    /// preserve the behavior of existing GTK and WinUI backends.
    public var singleKindSelectionMode: SingleKindSelectionMode {
        if allowSelectingFiles {
            return .files
        } else if allowSelectingDirectories {
            return .directories
        } else {
            preconditionFailure("Open dialogs must allow selecting files or directories")
        }
    }
}
