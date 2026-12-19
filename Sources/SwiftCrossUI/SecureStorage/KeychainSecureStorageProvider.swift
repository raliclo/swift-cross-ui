#if canImport(Security)
    import Foundation
    import Security

    /// The Keychain, for iOS and macOS: one `kSecClassGenericPassword` item per
    /// key, `kSecAttrService` the service and `kSecAttrAccount` the key. Shared
    /// by UIKitBackend, AppKitBackend and GtkBackend on macOS.
    ///
    /// **Which keychain on macOS.** The data-protection keychain
    /// (`kSecUseDataProtectionKeychain`, the iOS-style one) needs the app to be
    /// signed with `keychain-access-groups` or an application identifier, which
    /// are restricted entitlements: they need a provisioning profile, so only an
    /// app signed with an Apple-issued identity has them. Measured 2026-12-19 on
    /// macOS 27: without them `SecItemAdd` returns `errSecMissingEntitlement`
    /// (-34018), and an ad-hoc signed binary GIVEN either entitlement is killed at
    /// launch (SIGKILL, exit 137) before any code runs. So an ad-hoc or unsigned
    /// binary -- every test app built here and in CI, any app run with
    /// `swift run` -- uses the file (login) keychain, and a provisioned app the
    /// data-protection keychain. The choice is made once, from the process's own
    /// entitlements, before any call -- not by retrying after a failure -- and it
    /// is in ``keychainKind``. iOS has only the data-protection keychain; there
    /// items are `kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly`.
    ///
    /// **A rebuilt ad-hoc app cannot read what the previous build stored.** The
    /// file keychain ties an item to the code signature of the app that wrote it,
    /// and an ad-hoc signature is a hash of the binary, so every rebuild is a
    /// different app to the keychain. Measured 2026-12-19: build A stores, build B
    /// (same source with one string changed, same identifier) reads and gets
    /// `errSecAuthFailed` (-25293), thrown as ``SecureStorageError/accessDenied(_:)``;
    /// a stable self-signed certificate behaves the same (the item's partition is
    /// the cdhash unless the signer is an Apple-issued team). What B CAN do, because
    /// items written by an ad-hoc app are given an access list open to any
    /// application (``adHocItemsOpenToAnyApp``): replace the value (`set`), read
    /// back its own value, and `remove` -- so sign-in and sign-out keep working,
    /// and the user signs in once again after a rebuild. Without that access list
    /// B could neither delete (`errSecInvalidOwnerEdit`, -25244) nor read what it
    /// replaced. An app signed with a Developer ID or Apple Development identity
    /// keeps the same designated requirement across rebuilds and reads its items.
    ///
    /// **The keychain never prompts.** On macOS, a call that would show a
    /// keychain dialog (unlock, "allow access") would block the calling thread
    /// until the user answered -- measured: a read by a re-signed binary hung
    /// until killed, and `kSecUseAuthenticationUIFail` did not prevent it. User
    /// interaction is turned off around every file-keychain call
    /// (`SecKeychainSetUserInteractionAllowed`), so such a call fails at once
    /// with a ``SecureStorageError`` instead.
    ///
    /// iOS 與 macOS 的 Keychain:每個 key 一個 `kSecClassGenericPassword` 項目,`kSecAttrService` 是 service、
    /// `kSecAttrAccount` 是 key。由 UIKitBackend、AppKitBackend 與 macOS 上的 GtkBackend 共用。
    ///
    /// **macOS 上用哪一個 keychain。** data-protection keychain 需要 `keychain-access-groups` 或 application identifier,
    /// 這兩者是受限的 entitlement:需要 provisioning profile,只有以 Apple 簽發之身分簽署的 app 才有。2026-12-19 在 macOS 27
    /// 實測：沒有它們時 `SecItemAdd` 回傳 -34018;ad-hoc 簽署的執行檔一旦**帶上**其中任何一個 entitlement,啟動時就被
    /// 殺掉(SIGKILL,exit 137),一行程式都沒跑。所以 ad-hoc 或未簽署的執行檔——這裡與 CI 建出的每支測試 app、用
    /// `swift run` 執行的 app——用檔案式(login)keychain,有 provisioning 的 app 用 data-protection keychain。這個選擇在任何
    /// 呼叫之前、依行程自己的 entitlement 決定一次——不是失敗後重試——記在 ``keychainKind``。iOS 只有 data-protection
    /// keychain,項目為 `kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly`。
    ///
    /// **重新建置的 ad-hoc app 讀不到前一個建置存的值。** 檔案式 keychain 把項目綁在寫入它的 app 的簽章上，而 ad-hoc 簽章是
    /// 執行檔的雜湊，所以每次重建在 keychain 眼中都是另一個 app。2026-12-19 實測：建置 A 存入，建置 B(同一份原始碼改一個字串、
    /// 同一個 identifier)讀取得到 -25293,以 `accessDenied` 丟出；穩定的自簽憑證結果相同(簽署者不是 Apple 簽發的 team 時，
    /// 項目的 partition 是 cdhash)。B **做得到**的事——因為 ad-hoc app 寫入的項目帶有對任何 app 開放的存取清單
    /// (``adHocItemsOpenToAnyApp``)——是取代值(`set`)、讀回自己的值，以及 `remove`,所以登入與登出照常可用，重建後使用者
    /// 再登入一次即可。沒有那份存取清單時,B 既不能刪除(-25244)也讀不到自己取代的值。以 Developer ID 或 Apple Development
    /// 身分簽署的 app 在重建後 designated requirement 不變，讀得到自己的項目。
    ///
    /// **keychain 從不跳出詢問。** 在 macOS 上，一個會顯示 keychain 對話框(解鎖、「允許存取」)的呼叫會卡住呼叫的執行緒直到
    /// 使用者回應——實測：重新簽章的執行檔讀取時一直卡到被殺掉,`kSecUseAuthenticationUIFail` 也擋不住。每個檔案式 keychain
    /// 呼叫前後都關閉使用者互動，所以這類呼叫會立刻以 ``SecureStorageError`` 失敗。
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

        /// Whether items this process adds to the file keychain get an access list
        /// open to any application: true for an ad-hoc signed or unsigned process,
        /// whose signature changes with every rebuild; see the type's documentation.
        /// 本行程加入檔案式 keychain 的項目，是否帶有對任何 app 開放的存取清單:ad-hoc 簽署或未簽署的行程為 true
        /// (其簽章每次重建都會變);見型別說明。
        public let adHocItemsOpenToAnyApp: Bool

        public init() {
            keychainKind = Self.processKeychainKind
            adHocItemsOpenToAnyApp = keychainKind == .file && Self.processIsAdHoc
        }

        /// Uses `kind`, whatever the process is signed with.
        /// 不論行程如何簽署，都使用 `kind`。
        public init(keychainKind kind: KeychainKind) {
            keychainKind = kind
            adHocItemsOpenToAnyApp = kind == .file && Self.processIsAdHoc
        }

        static let processKeychainKind: KeychainKind = {
            #if os(macOS)
                return hasDataProtectionEntitlement() ? .dataProtection : .file
            #else
                return .dataProtection
            #endif
        }()

        static let processIsAdHoc: Bool = {
            #if os(macOS)
                var code: SecCode?
                guard SecCodeCopySelf([], &code) == errSecSuccess, let code else { return true }
                var staticCode: SecStaticCode?
                guard SecCodeCopyStaticCode(code, [], &staticCode) == errSecSuccess, let staticCode else {
                    return true
                }
                var information: CFDictionary?
                let status = SecCodeCopySigningInformation(
                    staticCode, SecCSFlags(rawValue: kSecCSSigningInformation), &information)
                guard status == errSecSuccess, let information = information as? [String: Any] else {
                    return true
                }
                let flags = (information[kSecCodeInfoFlags as String] as? NSNumber)?.uint32Value ?? 0
                let adHoc = SecCodeSignatureFlags.adhoc.rawValue
                return flags & adHoc != 0 || information[kSecCodeInfoTeamIdentifier as String] == nil
            #else
                return false
            #endif
        }()

        #if os(macOS)
            /// Whether this process is signed with an entitlement that the
            /// data-protection keychain accepts.
            /// 本行程是否以 data-protection keychain 接受的 entitlement 簽署。
            static func hasDataProtectionEntitlement() -> Bool {
                guard let task = SecTaskCreateFromSelf(nil) else { return false }
                for entitlement in ["com.apple.application-identifier", "keychain-access-groups"] {
                    if SecTaskCopyValueForEntitlement(task, entitlement as CFString, nil) != nil {
                        return true
                    }
                }
                return false
            }

            /// Serialises the process-wide interaction switch.
            /// 讓整個行程共用的互動開關一次只被一個呼叫切換。
            static let interactionLock = NSLock()
        #endif

        /// Runs `body` with keychain user interaction off (macOS file keychain).
        /// 在關閉 keychain 使用者互動的情況下執行 `body`(macOS 檔案式 keychain)。
        func withoutPrompts<T>(_ body: () -> T) -> T {
            #if os(macOS)
                guard keychainKind == .file else { return body() }
                Self.interactionLock.lock()
                defer { Self.interactionLock.unlock() }
                var previous: DarwinBoolean = true
                _ = SecKeychainGetUserInteractionAllowed(&previous)
                _ = SecKeychainSetUserInteractionAllowed(false)
                defer { _ = SecKeychainSetUserInteractionAllowed(previous.boolValue) }
                return body()
            #else
                return body()
            #endif
        }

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
            let kind: SecureStorageError.Kind
            switch status {
                case errSecInteractionNotAllowed:
                    kind = .locked
                case errSecAuthFailed, errSecInvalidOwnerEdit, errSecMissingEntitlement, errSecUserCanceled:
                    kind = .accessDenied
                case errSecNoSuchKeychain, errSecNotAvailable, errSecNoDefaultKeychain:
                    kind = .storeUnavailable
                default:
                    kind = .failed
            }
            var text = message
            if kind == .accessDenied && adHocItemsOpenToAnyApp && status == errSecAuthFailed {
                text += " -- the item was written by a differently signed build (an ad-hoc signature changes"
                    + " with every rebuild); set a new value or remove it"
            }
            return .system(
                kind,
                store: "Keychain (\(keychainKind.rawValue))",
                operation: operation,
                code: "OSStatus \(status)",
                message: text
            )
        }

        #if os(macOS)
            /// An access list open to any application, for an ad-hoc process's items.
            /// 對任何 app 開放的存取清單，供 ad-hoc 行程的項目使用。
            func openAccess(label: String) -> SecAccess? {
                var access: SecAccess?
                guard SecAccessCreate(label as CFString, nil, &access) == errSecSuccess, let access else {
                    return nil
                }
                let lists = SecAccessCopyMatchingACLList(access, kSecACLAuthorizationDecrypt) as? [SecACL] ?? []
                for acl in lists {
                    _ = SecACLSetContents(acl, nil, label as CFString, [])
                }
                return access
            }
        #endif

        public func setSecret(_ data: Data, service: String, key: String) throws {
            let query = baseQuery(service: service, key: key)
            let update: [CFString: Any] = [kSecValueData: data]
            let status = withoutPrompts { SecItemUpdate(query as CFDictionary, update as CFDictionary) }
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
                    #if os(macOS)
                        if adHocItemsOpenToAnyApp, let access = openAccess(label: "\(service) \(key)") {
                            add[kSecAttrAccess] = access
                        }
                    #endif
                    let addStatus = withoutPrompts { SecItemAdd(add as CFDictionary, nil) }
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
            let status = withoutPrompts { SecItemCopyMatching(query as CFDictionary, &result) }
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
            let query = baseQuery(service: service, key: key)
            let status = withoutPrompts { SecItemDelete(query as CFDictionary) }
            guard status == errSecSuccess || status == errSecItemNotFound else {
                throw failure("SecItemDelete", status)
            }
        }
    }
#endif
