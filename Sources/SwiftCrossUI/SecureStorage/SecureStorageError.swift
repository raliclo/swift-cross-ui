import Foundation

/// Why a ``SecureStorage`` call failed. ``SecureStorage`` 呼叫失敗的原因。
///
/// A read that finds nothing is not an error: ``SecureStorage/data(for:)``
/// returns `nil` for that, and only for that. Every other outcome of asking
/// the store -- locked, refusing this app, not there at all -- throws one of
/// the cases below, so an app can tell "never signed in" from "could not look".
///
/// 讀不到東西不是錯誤:``SecureStorage/data(for:)`` 為此回傳 `nil`,而且只為此回傳 `nil`。向存放區詢問的
/// 其他所有結果——被鎖住、拒絕這個 app、根本不存在——都丟出下列其中一種，所以 app 分得出「從沒登入過」與
/// 「沒辦法查」。
public enum SecureStorageError: Error, CustomStringConvertible, Equatable {
    /// The key was empty. key 是空的。
    case emptyKey
    /// The stored value is not UTF-8 text. 存放的值不是 UTF-8 文字。
    case notUTF8(key: String)
    /// The store is there but locked and would have to ask the user to unlock
    /// it: a locked keychain (`errSecInteractionNotAllowed`), a locked Secret
    /// Service collection (`SECRET_ERROR_IS_LOCKED`). Nothing is shown to the
    /// user; the call fails instead.
    /// 存放區存在但被鎖住，必須請使用者解鎖：鎖住的 keychain、鎖住的 Secret Service collection。不會對使用者顯示任何東西；
    /// 改為讓呼叫失敗。
    case locked(SystemError)
    /// The store refuses this app: a keychain item whose access list does not
    /// include this build (`errSecAuthFailed`, `errSecInvalidOwnerEdit` -- on
    /// macOS an ad-hoc signed app rebuilt since it stored the value), a missing
    /// entitlement (`errSecMissingEntitlement`), `ERROR_ACCESS_DENIED`, a D-Bus
    /// access denial.
    /// 存放區拒絕這個 app:存取清單不含此建置的 keychain 項目(macOS 上，存值之後重新建置過的 ad-hoc 簽署 app)、缺少
    /// entitlement、`ERROR_ACCESS_DENIED`、D-Bus 拒絕存取。
    case accessDenied(SystemError)
    /// There is no store to ask: no Secret Service on the session bus, no
    /// session bus, libsecret not installed, no keychain, no logon session for
    /// Credential Manager (`ERROR_NO_SUCH_LOGON_SESSION`).
    /// 沒有存放區可問:session bus 上沒有 Secret Service、沒有 session bus、沒裝 libsecret、沒有 keychain、Credential Manager
    /// 沒有登入工作階段。
    case storeUnavailable(SystemError)
    /// Any other failure of the store, with its own code and text.
    /// 存放區的其他任何失敗，附上它自己的代碼與說明。
    case failed(SystemError)
    /// The backend in use has no secure store: only backends outside the
    /// shipped five (Curses, LVGL, Qt) can say this.
    /// 使用中的 backend 沒有安全存放區：只有已發布的五個 backend 以外的(Curses、LVGL、Qt)會如此回報。
    case unavailable(backend: String)

    /// What the operating system's store said. 作業系統的存放區說了什麼。
    public struct SystemError: Sendable, Equatable, CustomStringConvertible {
        /// "Keychain (file keychain)", "Credential Manager", "Secret Service (libsecret)", "Android Keystore".
        public var store: String
        /// The call that failed, e.g. `SecItemCopyMatching`. 失敗的呼叫。
        public var operation: String
        /// The store's own status: an `OSStatus`, a Win32 error, a GError domain
        /// and code, a Java exception class. 存放區自己的狀態碼。
        public var code: String
        /// The store's own text. 存放區自己的說明。
        public var message: String

        public init(store: String, operation: String, code: String, message: String) {
            self.store = store
            self.operation = operation
            self.code = code
            self.message = message
        }

        public var description: String {
            "\(store) \(operation) (\(code)): \(message)"
        }
    }

    /// Which of the system cases a failure is. 一個失敗屬於哪一種系統錯誤。
    public enum Kind: Sendable {
        case locked, accessDenied, storeUnavailable, failed
    }

    /// The error for `kind`. / `kind` 的錯誤。
    public static func system(
        _ kind: Kind = .failed, store: String, operation: String, code: String, message: String
    ) -> SecureStorageError {
        let error = SystemError(store: store, operation: operation, code: code, message: message)
        switch kind {
            case .locked: return .locked(error)
            case .accessDenied: return .accessDenied(error)
            case .storeUnavailable: return .storeUnavailable(error)
            case .failed: return .failed(error)
        }
    }

    /// The store's own error, for the system cases. 系統錯誤時，存放區自己的錯誤。
    public var systemError: SystemError? {
        switch self {
            case .locked(let error), .accessDenied(let error), .storeUnavailable(let error),
                .failed(let error):
                error
            default:
                nil
        }
    }

    public var description: String {
        switch self {
            case .emptyKey:
                "secure storage: the key is empty"
            case .notUTF8(let key):
                "secure storage: the value for '\(key)' is not UTF-8"
            case .locked(let error):
                "secure storage: locked -- \(error)"
            case .accessDenied(let error):
                "secure storage: access denied -- \(error)"
            case .storeUnavailable(let error):
                "secure storage: no store -- \(error)"
            case .failed(let error):
                "secure storage: failed -- \(error)"
            case .unavailable(let backend):
                "secure storage: \(backend) has no secure store"
        }
    }
}
