#if os(Windows)
    import Foundation
    import WinSDK

    /// Windows Credential Manager: one `CRED_TYPE_GENERIC` credential per key,
    /// named `<service>/<key>`, persisted for this user on this machine
    /// (`CRED_PERSIST_LOCAL_MACHINE`). Shared by WinUIBackend and GtkBackend on
    /// Windows. The value is the credential blob, at most
    /// `CRED_MAX_CREDENTIAL_BLOB_SIZE` (2560) bytes -- a larger value throws
    /// rather than being cut.
    ///
    /// Windows Credential Manager:每個 key 一個 `CRED_TYPE_GENERIC` 憑證，名稱為 `<service>/<key>`,
    /// 為本機的這位使用者保存(`CRED_PERSIST_LOCAL_MACHINE`)。由 Windows 上的 WinUIBackend 與 GtkBackend
    /// 共用。值是憑證的 blob,最多 `CRED_MAX_CREDENTIAL_BLOB_SIZE`(2560)位元組——更大的值會丟出錯誤，
    /// 而不是被截斷。
    public struct CredentialManagerSecureStorageProvider: SecureStorageProvider {
        /// The largest value Credential Manager keeps. Credential Manager 能保存的最大值。
        public static let maximumValueSize = 5 * 512

        public init() {}

        static func targetName(service: String, key: String) -> String {
            "\(service)/\(key)"
        }

        func failure(_ operation: String, _ error: DWORD) -> SecureStorageError {
            // No logon session: a service or a session without a loaded user profile has no
            // credential store. / 沒有登入工作階段：服務或沒有載入使用者設定檔的工作階段沒有憑證存放區。
            let kind: SecureStorageError.Kind
            switch error {
                case DWORD(ERROR_NO_SUCH_LOGON_SESSION): kind = .storeUnavailable
                case DWORD(ERROR_ACCESS_DENIED): kind = .accessDenied
                default: kind = .failed
            }
            return .system(
                kind,
                store: "Credential Manager",
                operation: operation,
                code: "Win32 error \(error)",
                message: Self.message(for: error)
            )
        }

        static func message(for error: DWORD) -> String {
            var buffer: LPWSTR?
            let length = withUnsafeMutablePointer(to: &buffer) { pointer in
                pointer.withMemoryRebound(to: WCHAR.self, capacity: 1) { raw in
                    FormatMessageW(
                        DWORD(FORMAT_MESSAGE_ALLOCATE_BUFFER | FORMAT_MESSAGE_FROM_SYSTEM
                            | FORMAT_MESSAGE_IGNORE_INSERTS),
                        nil, error, 0, raw, 0, nil
                    )
                }
            }
            guard length > 0, let buffer else { return "error \(error)" }
            defer { _ = LocalFree(buffer) }
            return String(decodingCString: buffer, as: UTF16.self)
                .trimmingCharacters(in: .whitespacesAndNewlines)
        }

        public func setSecret(_ data: Data, service: String, key: String) throws {
            guard data.count <= Self.maximumValueSize else {
                throw SecureStorageError.system(
                    store: "Credential Manager",
                    operation: "CredWriteW",
                    code: "size",
                    message: "\(data.count) bytes is more than the \(Self.maximumValueSize) a credential holds"
                )
            }
            var target = Array(Self.targetName(service: service, key: key).utf16) + [0]
            var user = Array(service.utf16) + [0]
            var bytes = [UInt8](data)
            let ok = target.withUnsafeMutableBufferPointer { target in
                user.withUnsafeMutableBufferPointer { user in
                    bytes.withUnsafeMutableBufferPointer { bytes in
                        var credential = CREDENTIALW()
                        credential.`Type` = DWORD(CRED_TYPE_GENERIC)
                        credential.TargetName = target.baseAddress
                        credential.UserName = user.baseAddress
                        credential.CredentialBlobSize = DWORD(bytes.count)
                        credential.CredentialBlob = bytes.baseAddress
                        credential.Persist = DWORD(CRED_PERSIST_LOCAL_MACHINE)
                        return CredWriteW(&credential, 0).boolValue
                    }
                }
            }
            if !ok {
                throw failure("CredWriteW", GetLastError())
            }
        }

        public func secret(service: String, key: String) throws -> Data? {
            let target = Array(Self.targetName(service: service, key: key).utf16) + [0]
            var credential: PCREDENTIALW?
            let ok = target.withUnsafeBufferPointer {
                CredReadW($0.baseAddress, DWORD(CRED_TYPE_GENERIC), 0, &credential).boolValue
            }
            guard ok, let credential else {
                let error = GetLastError()
                if error == DWORD(ERROR_NOT_FOUND) { return nil }
                throw failure("CredReadW", error)
            }
            defer { CredFree(credential) }
            let size = Int(credential.pointee.CredentialBlobSize)
            guard size > 0, let blob = credential.pointee.CredentialBlob else {
                return Data()
            }
            return Data(bytes: blob, count: size)
        }

        public func removeSecret(service: String, key: String) throws {
            let target = Array(Self.targetName(service: service, key: key).utf16) + [0]
            let ok = target.withUnsafeBufferPointer {
                CredDeleteW($0.baseAddress, DWORD(CRED_TYPE_GENERIC), 0).boolValue
            }
            if !ok {
                let error = GetLastError()
                if error == DWORD(ERROR_NOT_FOUND) { return }
                throw failure("CredDeleteW", error)
            }
        }
    }
#endif
