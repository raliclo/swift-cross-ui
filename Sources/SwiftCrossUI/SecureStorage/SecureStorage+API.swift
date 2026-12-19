import Foundation

/// Secrets an app keeps across launches -- a login token, a refresh token, a
/// password -- in the operating system's secure store rather than in
/// ``AppStorage``'s plain file.
///
/// Read it from the environment, or through ``SecureStored``:
///
/// ```swift
/// @Environment(\.secureStorage) var secureStorage
/// ...
/// try secureStorage.set("token-value", for: "login-token")
/// let token = try secureStorage.string(for: "login-token")
/// try secureStorage.remove("login-token")
/// ```
///
/// Values are kept per app: ``service`` is the app's identifier (see
/// ``SecureStorage/defaultService``), so two apps using the same key do not
/// see each other's value. Where the value lives depends on the operating
/// system, not on the UI toolkit -- macOS uses the Keychain under AppKit and
/// under GTK alike:
///
/// | OS | Store |
/// | --- | --- |
/// | iOS, macOS | Keychain, `kSecClassGenericPassword` |
/// | Android | a non-exportable AES-GCM key in Android Keystore, sealing files in app-private storage |
/// | Windows | Credential Manager, `CRED_TYPE_GENERIC` |
/// | Linux | the Secret Service (gnome-keyring, KWallet) through libsecret |
///
/// Every call can throw: a store can be locked, missing (a Linux session with
/// no Secret Service) or refuse the caller. The error says which.
///
/// 應用程式跨啟動保存的祕密——登入 token、refresh token、密碼——放在作業系統的安全存放區，而不是
/// ``AppStorage`` 的一般檔案。
///
/// 從 environment 取得，或經由 ``SecureStored``。值以 app 為單位保存:``service`` 是 app 的識別碼
/// (見 ``SecureStorage/defaultService``),所以兩個 app 用同一個 key 也看不到彼此的值。值存在哪裡取決於
/// 作業系統，而不是 UI toolkit——macOS 不論 AppKit 或 GTK 都用 Keychain。每個呼叫都可能丟出錯誤：存放區
/// 可能被鎖住、不存在(沒有 Secret Service 的 Linux session)或拒絕呼叫者；錯誤會說明是哪一種。
public struct SecureStorage: Sendable {
    /// The namespace the values are kept under: the app's identifier unless
    /// given. 值所在的命名空間：未指定時為 app 的識別碼。
    public let service: String

    /// Where the values go. 值存放之處。
    public let provider: any SecureStorageProvider

    /// A secure storage keeping its values under `service` in `provider`.
    /// 在 `provider` 中以 `service` 保存值的安全存放區。
    public init(service: String, provider: any SecureStorageProvider) {
        self.service = service
        self.provider = provider
    }

    /// Stores `data` for `key`, replacing any value already there.
    /// 為 `key` 存入 `data`,取代既有的值。
    public func set(_ data: Data, for key: String) throws {
        try Self.validate(key)
        try provider.setSecret(data, service: service, key: key)
    }

    /// The value stored for `key`, or `nil` when there is none.
    /// `key` 所存的值；沒有時為 `nil`。
    public func data(for key: String) throws -> Data? {
        try Self.validate(key)
        return try provider.secret(service: service, key: key)
    }

    /// Removes the value stored for `key`. Removing a key that has no value is
    /// not an error. 移除 `key` 所存的值；移除不存在的 key 不算錯誤。
    public func remove(_ key: String) throws {
        try Self.validate(key)
        try provider.removeSecret(service: service, key: key)
    }

    /// Stores `string`, as UTF-8, for `key`. 以 UTF-8 為 `key` 存入 `string`。
    public func set(_ string: String, for key: String) throws {
        try set(Data(string.utf8), for: key)
    }

    /// The value stored for `key` as a UTF-8 string, or `nil` when there is
    /// none. A value that is not UTF-8 throws ``SecureStorageError/notUTF8(key:)``.
    /// `key` 所存的值(UTF-8 字串);沒有時為 `nil`。不是 UTF-8 的值丟出 `notUTF8`。
    public func string(for key: String) throws -> String? {
        guard let data = try data(for: key) else { return nil }
        guard let string = String(data: data, encoding: .utf8) else {
            throw SecureStorageError.notUTF8(key: key)
        }
        return string
    }

    static func validate(_ key: String) throws {
        if key.isEmpty {
            throw SecureStorageError.emptyKey
        }
    }

    /// The service an app's values are kept under unless it names one: the
    /// Swift Bundler identifier, else the bundle identifier, else the
    /// executable's name (a SwiftPM executable has neither). Android's backend
    /// passes the package name instead.
    ///
    /// 未指定時 app 的值所在的 service:Swift Bundler 的識別碼，其次是 bundle identifier,再其次是執行檔
    /// 名稱(SwiftPM 執行檔兩者都沒有)。Android 的 backend 改傳 package name。
    @MainActor
    public static var defaultService: String {
        if let identifier = swiftBundlerAppMetadata?.identifier, !identifier.isEmpty {
            return identifier
        }
        if let identifier = Bundle.main.bundleIdentifier, !identifier.isEmpty {
            return identifier
        }
        return ProcessInfo.processInfo.processName
    }
}

/// Where a ``SecureStorage`` keeps its values: one per operating system, shared
/// by every backend on it. Each call is synchronous and may be made from any
/// thread.
///
/// ``SecureStorage`` 保存值之處：每個作業系統一份，由該系統上的所有 backend 共用。每個呼叫都是同步的，
/// 可以在任何執行緒上進行。
public protocol SecureStorageProvider: Sendable {
    /// Stores `data` for `key` under `service`, replacing any value already
    /// there. 在 `service` 下為 `key` 存入 `data`,取代既有的值。
    func setSecret(_ data: Data, service: String, key: String) throws
    /// The value for `key` under `service`, or `nil` when there is none.
    /// `service` 下 `key` 的值；沒有時為 `nil`。
    func secret(service: String, key: String) throws -> Data?
    /// Removes the value for `key` under `service`; no value is not an error.
    /// 移除 `service` 下 `key` 的值；沒有值不算錯誤。
    func removeSecret(service: String, key: String) throws
}

/// Why a ``SecureStorage`` call failed. ``SecureStorage`` 呼叫失敗的原因。
public enum SecureStorageError: Error, CustomStringConvertible, Equatable {
    /// The key was empty. key 是空的。
    case emptyKey
    /// The stored value is not UTF-8 text. 存放的值不是 UTF-8 文字。
    case notUTF8(key: String)
    /// The operating system's store refused the call; `code` is its own status
    /// (`OSStatus`, a Win32 error, a GError code or a Java exception's class),
    /// `message` its text. 作業系統的存放區拒絕了呼叫;`code` 是它自己的狀態碼，`message` 是它的說明。
    case system(store: String, operation: String, code: String, message: String)
    /// The backend in use has no secure store: only backends outside the
    /// shipped five (Curses, LVGL, Qt) can say this.
    /// 使用中的 backend 沒有安全存放區：只有已發布的五個 backend 以外的(Curses、LVGL、Qt)會如此回報。
    case unavailable(backend: String)

    public var description: String {
        switch self {
            case .emptyKey:
                "secure storage: the key is empty"
            case .notUTF8(let key):
                "secure storage: the value for '\(key)' is not UTF-8"
            case .system(let store, let operation, let code, let message):
                "secure storage: \(store) \(operation) failed (\(code)): \(message)"
            case .unavailable(let backend):
                "secure storage: \(backend) has no secure store"
        }
    }
}

/// Keeps values in memory, for the lifetime of the process: DummyBackend's
/// store, and the one for tests. Not secure and not persistent -- do not use it
/// in an app.
///
/// 把值保存在記憶體中，存活到行程結束:DummyBackend 與測試用的存放區。既不安全也不持久——不要在 app 中使用。
public final class InMemorySecureStorageProvider: SecureStorageProvider, @unchecked Sendable {
    private let lock = NSLock()
    private var values: [String: [String: Data]] = [:]

    public init() {}

    public func setSecret(_ data: Data, service: String, key: String) throws {
        lock.lock()
        defer { lock.unlock() }
        values[service, default: [:]][key] = data
    }

    public func secret(service: String, key: String) throws -> Data? {
        lock.lock()
        defer { lock.unlock() }
        return values[service]?[key]
    }

    public func removeSecret(service: String, key: String) throws {
        lock.lock()
        defer { lock.unlock() }
        values[service]?[key] = nil
    }
}

/// The provider for a backend without a secure store (Curses, LVGL, Qt): every
/// call throws ``SecureStorageError/unavailable(backend:)``. The shipped five
/// backends never use it (CLAUDE.md).
///
/// 沒有安全存放區之 backend(Curses、LVGL、Qt)的 provider:每個呼叫都丟出 `unavailable`。已發布的五個
/// backend 從不使用它(CLAUDE.md)。
struct UnavailableSecureStorageProvider: SecureStorageProvider {
    var backend: String

    func setSecret(_ data: Data, service: String, key: String) throws {
        throw SecureStorageError.unavailable(backend: backend)
    }

    func secret(service: String, key: String) throws -> Data? {
        throw SecureStorageError.unavailable(backend: backend)
    }

    func removeSecret(service: String, key: String) throws {
        throw SecureStorageError.unavailable(backend: backend)
    }
}

extension EnvironmentValues {
    /// The app's secure storage: the backend's store, under the app's
    /// identifier. See ``SecureStorage``.
    /// app 的安全存放區：backend 的存放區，以 app 的識別碼為 service。見 ``SecureStorage``。
    @MainActor
    public var secureStorage: SecureStorage {
        Self.secureStorage(for: backend)
    }

    @MainActor
    static func secureStorage(for backend: any BaseAppBackend) -> SecureStorage {
        if let backend = backend as? any BackendFeatures.SecureStorage {
            return SecureStorage(
                service: backend.secureStorageService,
                provider: backend.secureStorageProvider
            )
        }
        return SecureStorage(
            service: SecureStorage.defaultService,
            provider: UnavailableSecureStorageProvider(backend: "\(type(of: backend))")
        )
    }
}
