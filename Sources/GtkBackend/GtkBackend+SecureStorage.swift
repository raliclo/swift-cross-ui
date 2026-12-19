import Foundation
import GtkCHelpers
@_spi(Backends) import SwiftCrossUI

// SecureStorage for GtkBackend follows the OS it runs on, not GTK (plan-android-jni.md
// section 6): the Keychain on macOS (shared with AppKitBackend), Credential Manager on
// Windows (shared with WinUIBackend), and the Secret Service through libsecret on Linux
// and WSL.
// GtkBackend 的 SecureStorage 跟著它所在的作業系統，而不是 GTK(plan-android-jni.md 第 6 節):macOS 上是
// Keychain(與 AppKitBackend 共用),Windows 上是 Credential Manager(與 WinUIBackend 共用),Linux 與 WSL 上
// 是經由 libsecret 的 Secret Service。
extension GtkBackend: BackendFeatures.SecureStorage {
    public var secureStorageProvider: any SecureStorageProvider {
        #if os(Windows)
            CredentialManagerSecureStorageProvider()
        #elseif canImport(Security)
            KeychainSecureStorageProvider()
        #else
            LibsecretSecureStorageProvider()
        #endif
    }
}

#if !os(Windows) && !canImport(Security)
    /// The Secret Service (gnome-keyring, KWallet, KeePassXC) through libsecret:
    /// GtkBackend's store on Linux and WSL. Values are stored as base64 text, one
    /// item per key with the attributes `service` and `key`; see
    /// `Sources/GtkCHelpers/gtk_secret_storage.c`. A session without a Secret
    /// Service (no D-Bus session bus, or no keyring daemon on it) throws the
    /// error libsecret gives, as does a machine without libsecret.
    ///
    /// 經由 libsecret 使用 Secret Service(gnome-keyring、KWallet、KeePassXC):GtkBackend 在 Linux 與 WSL 上的
    /// 存放區。值以 base64 文字存放，每個 key 一個項目，帶 `service` 與 `key` 兩個屬性；見
    /// `Sources/GtkCHelpers/gtk_secret_storage.c`。沒有 Secret Service 的 session(沒有 D-Bus session bus,
    /// 或上面沒有 keyring daemon)會丟出 libsecret 給的錯誤，沒有 libsecret 的機器也一樣。
    public struct LibsecretSecureStorageProvider: SecureStorageProvider {
        public init() {}

        /// The error for a negative status of gtk_secret_storage.c (see its header).
        /// gtk_secret_storage.c 負值狀態對應的錯誤(見其標頭)。
        static func failure(
            _ operation: String, _ status: Int32, _ message: UnsafeMutablePointer<CChar>?
        ) -> SecureStorageError {
            let kind: SecureStorageError.Kind
            switch status {
                case -2: kind = .storeUnavailable
                case -3: kind = .locked
                case -4: kind = .accessDenied
                default: kind = .failed
            }
            defer { scui_secret_free(message) }
            return .system(
                kind,
                store: "Secret Service (libsecret)",
                operation: operation,
                code: "status \(status)",
                message: message.map { String(cString: $0) } ?? "no message"
            )
        }

        public func setSecret(_ data: Data, service: String, key: String) throws {
            var message: UnsafeMutablePointer<CChar>?
            let status = scui_secret_store(
                service, key, "\(service) \(key)", data.base64EncodedString(), &message
            )
            if status != 1 {
                throw Self.failure("store", status, message)
            }
        }

        public func secret(service: String, key: String) throws -> Data? {
            var value: UnsafeMutablePointer<CChar>?
            var message: UnsafeMutablePointer<CChar>?
            let status = scui_secret_lookup(service, key, &value, &message)
            switch status {
                case 1:
                    defer { scui_secret_free(value) }
                    let text = value.map { String(cString: $0) } ?? ""
                    guard let data = Data(base64Encoded: text) else {
                        throw SecureStorageError.system(
                            store: "Secret Service (libsecret)",
                            operation: "lookup",
                            code: "format",
                            message: "the item for '\(key)' is not base64; it was not written by SecureStorage"
                        )
                    }
                    return data
                case 0:
                    return nil
                default:
                    throw Self.failure("lookup", status, message)
            }
        }

        public func removeSecret(service: String, key: String) throws {
            var message: UnsafeMutablePointer<CChar>?
            let status = scui_secret_clear(service, key, &message)
            if status != 1 {
                throw Self.failure("clear", status, message)
            }
        }
    }
#endif
