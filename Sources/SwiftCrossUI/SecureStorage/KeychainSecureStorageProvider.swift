#if canImport(Security)
    import Foundation
    import Security

    /// The Keychain, for iOS and macOS: one `kSecClassGenericPassword` item per
    /// key, `kSecAttrService` the service and `kSecAttrAccount` the key. Shared
    /// by UIKitBackend, AppKitBackend and GtkBackend on macOS.
    ///
    /// **Which keychain on macOS.** The data-protection keychain (the iOS-style
    /// one, `kSecUseDataProtectionKeychain`) needs the app to be signed with an
    /// application identifier; an ad-hoc or unsigned binary -- every test app
    /// built here and in CI, and any app run with `swift run` -- gets
    /// `errSecMissingEntitlement` (-34018) from it. Such a binary uses the file
    /// (login) keychain, which is what it can reach; a signed app uses the
    /// data-protection keychain. The choice is made once, from the process's own
    /// entitlements, before any call -- not by retrying after a failure -- and
    /// it is in ``keychainKind``. iOS has only the data-protection keychain.
    ///
    /// Items are `kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly` in the
    /// data-protection keychain: readable once the device has been unlocked
    /// after boot, and never restored to another device from a backup.
    ///
    /// iOS 與 macOS 的 Keychain:每個 key 一個 `kSecClassGenericPassword` 項目,`kSecAttrService` 是
    /// service、`kSecAttrAccount` 是 key。由 UIKitBackend、AppKitBackend 與 macOS 上的 GtkBackend 共用。
    ///
    /// **macOS 上用哪一個 keychain。** data-protection keychain(iOS 式的那一個)需要 app 以
    /// application identifier 簽署；ad-hoc 或未簽署的執行檔——這裡與 CI 建出的每支測試 app,以及用
    /// `swift run` 執行的 app——會得到 `errSecMissingEntitlement`(-34018)。這類執行檔改用檔案式(login)
    /// keychain,那是它能用的；有簽署的 app 用 data-protection keychain。這個選擇在任何呼叫之前、依行程自己的
    /// entitlement 決定一次——不是失敗後重試——並記在 ``keychainKind``。iOS 只有 data-protection keychain。
    ///
    /// data-protection keychain 中的項目是 `kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly`:開機後裝置
    /// 解鎖過一次即可讀取，且不會經由備份還原到另一台裝置。
    public struct KeychainSecureStorageProvider: SecureStorageProvider {
        /// The keychain a process uses. 行程所用的 keychain。
        public enum KeychainKind: String, Sendable {
            /// The data-protection keychain. data-protection keychain。
            case dataProtection = "data-protection keychain"
            /// macOS's file-based (login) keychain. macOS 的檔案式(login)keychain。
            case file = "file keychain"
        }

        /// The keychain this process uses; see the type's documentation.
        /// 本行程所用的 keychain;見型別說明。
        public let keychainKind: KeychainKind

        public init() {
            keychainKind = Self.processKeychainKind
        }

        /// Uses `kind`, whatever the process is signed with.
        /// 不論行程如何簽署，都使用 `kind`。
        public init(keychainKind kind: KeychainKind) {
            keychainKind = kind
        }

        static let processKeychainKind: KeychainKind = {
            #if os(macOS)
                return hasApplicationIdentifier() ? .dataProtection : .file
            #else
                return .dataProtection
            #endif
        }()

        #if os(macOS)
            /// Whether this process is signed with an application identifier,
            /// which the data-protection keychain requires.
            /// 本行程是否以 application identifier 簽署——data-protection keychain 需要它。
            static func hasApplicationIdentifier() -> Bool {
                guard let task = SecTaskCreateFromSelf(nil) else { return false }
                for entitlement in ["com.apple.application-identifier", "keychain-access-groups"] {
                    if SecTaskCopyValueForEntitlement(task, entitlement as CFString, nil) != nil {
                        return true
                    }
                }
                return false
            }
        #endif

        func baseQuery(service: String, key: String) -> [CFString: Any] {
            var query: [CFString: Any] = [
                kSecClass: kSecClassGenericPassword,
                kSecAttrService: service,
                kSecAttrAccount: key,
            ]
            #if os(macOS)
                if keychainKind == .dataProtection {
                    query[kSecUseDataProtectionKeychain] = true
                }
            #endif
            return query
        }

        func failure(_ operation: String, _ status: OSStatus) -> SecureStorageError {
            let message = SecCopyErrorMessageString(status, nil) as String? ?? "OSStatus \(status)"
            return .system(
                store: "Keychain (\(keychainKind.rawValue))",
                operation: operation,
                code: "OSStatus \(status)",
                message: message
            )
        }

        public func setSecret(_ data: Data, service: String, key: String) throws {
            let query = baseQuery(service: service, key: key)
            let update: [CFString: Any] = [kSecValueData: data]
            let status = SecItemUpdate(query as CFDictionary, update as CFDictionary)
            switch status {
                case errSecSuccess:
                    return
                case errSecItemNotFound:
                    var add = query
                    add[kSecValueData] = data
                    add[kSecAttrLabel] = "\(service) \(key)"
                    if keychainKind == .dataProtection {
                        add[kSecAttrAccessible] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
                    }
                    let addStatus = SecItemAdd(add as CFDictionary, nil)
                    guard addStatus == errSecSuccess else {
                        throw failure("SecItemAdd", addStatus)
                    }
                default:
                    throw failure("SecItemUpdate", status)
            }
        }

        public func secret(service: String, key: String) throws -> Data? {
            var query = baseQuery(service: service, key: key)
            query[kSecReturnData] = true
            query[kSecMatchLimit] = kSecMatchLimitOne
            var result: CFTypeRef?
            let status = SecItemCopyMatching(query as CFDictionary, &result)
            switch status {
                case errSecSuccess:
                    guard let data = result as? Data else {
                        throw failure("SecItemCopyMatching (no data in the item)", status)
                    }
                    return data
                case errSecItemNotFound:
                    return nil
                default:
                    throw failure("SecItemCopyMatching", status)
            }
        }

        public func removeSecret(service: String, key: String) throws {
            let status = SecItemDelete(baseQuery(service: service, key: key) as CFDictionary)
            guard status == errSecSuccess || status == errSecItemNotFound else {
                throw failure("SecItemDelete", status)
            }
        }
    }
#endif
