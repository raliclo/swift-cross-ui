import Foundation

#if canImport(Darwin)
    import Synchronization
#else
    import Mutex
#endif

private let secureStoredPublisherCache: Mutex<[String: Publisher]> = Mutex([:])

/// A value a ``SecureStored`` property can hold: text, bytes, or an optional of
/// either, where `nil` means "no value stored".
/// ``SecureStored`` 屬性可以持有的值：文字、位元組，或兩者的 optional;`nil` 代表「沒有存放的值」。
public protocol SecureStorable: Sendable {
    /// The bytes to store, or `nil` to remove the stored value.
    /// 要存放的位元組;`nil` 代表移除存放的值。
    var secureStorageData: Data? { get }
    /// The value for stored bytes, or `nil` when they are not one. `data` is
    /// `nil` when nothing is stored.
    /// 由存放的位元組得到的值，無法轉換時為 `nil`。沒有存放任何東西時 `data` 為 `nil`。
    static func fromSecureStorage(_ data: Data?) -> Self?
}

extension String: SecureStorable {
    public var secureStorageData: Data? { Data(utf8) }

    public static func fromSecureStorage(_ data: Data?) -> String? {
        data.flatMap { String(data: $0, encoding: .utf8) }
    }
}

extension Data: SecureStorable {
    public var secureStorageData: Data? { self }

    public static func fromSecureStorage(_ data: Data?) -> Data? { data }
}

extension Optional: SecureStorable where Wrapped: SecureStorable {
    public var secureStorageData: Data? { self?.secureStorageData }

    public static func fromSecureStorage(_ data: Data?) -> Wrapped?? {
        guard let data else { return .some(nil) }
        return Wrapped.fromSecureStorage(data).map { .some($0) }
    }
}

/// Like ``AppStorage``, but kept in the operating system's secure store
/// (``SecureStorage``) instead of a plain file: for a login token and the like.
///
/// ```swift
/// struct LoginView: View {
///     @SecureStored("login-token") var token: String?
///
///     var body: some View {
///         if let token { Text("Signed in") } else { Button("Sign in") { token = "..." } }
///     }
/// }
/// ```
///
/// Setting an optional to `nil` removes the stored value. A store that refuses
/// a read gives the default value, and one that refuses a write keeps the old
/// value; both are logged with the store's own error. Call ``SecureStorage``
/// directly where the error matters to the app.
///
/// 與 ``AppStorage`` 相同，但存在作業系統的安全存放區(``SecureStorage``),而不是一般檔案：用於登入
/// token 之類。把 optional 設為 `nil` 會移除存放的值。存放區拒絕讀取時給出預設值，拒絕寫入時保留舊值；
/// 兩者都會連同存放區自己的錯誤記入 log。錯誤對 app 有意義時，直接呼叫 ``SecureStorage``。
@propertyWrapper
public struct SecureStored<Value: SecureStorable>: ObservableProperty {
    private final class Storage: StateStorageProtocol {
        let key: String
        let defaultValue: Value
        var storage: SecureStorage?
        var downstreamObservation: Cancellable?
        /// The value last read or written, so a body does not reach the store
        /// on every evaluation. 最後讀到或寫入的值，避免每次求值 body 都去存放區。
        var cached: Value?

        init(key: String, defaultValue: Value, storage: SecureStorage?) {
            self.key = key
            self.defaultValue = defaultValue
            self.storage = storage
        }

        lazy var didChange: Publisher = {
            secureStoredPublisherCache.withLock { cache in
                let cacheKey = "\(storage?.service ?? "")\u{0}\(key)"
                if let publisher = cache[cacheKey] { return publisher }
                let publisher = Publisher()
                cache[cacheKey] = publisher
                return publisher
            }
        }()

        var value: Value {
            get {
                if let cached { return cached }
                guard let storage else { return defaultValue }
                do {
                    let data = try storage.data(for: key)
                    guard let value = Value.fromSecureStorage(data) else {
                        if data != nil {
                            logger.warning(
                                "'@SecureStored' value is not of the property's type; using the default",
                                metadata: ["key": "\(key)", "type": "\(Value.self)"]
                            )
                        }
                        cached = defaultValue
                        return defaultValue
                    }
                    cached = value
                    return value
                } catch {
                    logger.warning(
                        "'@SecureStored' read failed; using the default",
                        metadata: ["key": "\(key)", "error": "\(error)"]
                    )
                    return defaultValue
                }
            }
            set {
                guard let storage else {
                    logger.warning(
                        "'@SecureStored' set before SwiftCrossUI gave it an environment; not stored",
                        metadata: ["key": "\(key)"]
                    )
                    return
                }
                do {
                    if let data = newValue.secureStorageData {
                        try storage.set(data, for: key)
                    } else {
                        try storage.remove(key)
                    }
                    cached = newValue
                } catch {
                    logger.warning(
                        "'@SecureStored' write failed; the stored value is unchanged",
                        metadata: ["key": "\(key)", "error": "\(error)"]
                    )
                }
            }
        }
    }

    private let implementation: StateImpl<Storage>
    private var storage: Storage { implementation.storage }

    public var didChange: Publisher { storage.didChange }

    public var wrappedValue: Value {
        get { implementation.wrappedValue }
        nonmutating set { implementation.wrappedValue = newValue }
    }

    public var projectedValue: Binding<Value> { implementation.projectedValue }

    /// A value kept under `key`, `defaultValue` when nothing is stored. With no
    /// `storage`, the environment's ``EnvironmentValues/secureStorage``.
    /// 以 `key` 保存的值，沒有存放任何東西時為 `defaultValue`。未給 `storage` 時用 environment 的
    /// `secureStorage`。
    public init(wrappedValue defaultValue: Value, _ key: String, storage: SecureStorage? = nil) {
        implementation = StateImpl(
            initialStorage: Storage(key: key, defaultValue: defaultValue, storage: storage)
        )
    }

    /// An optional value kept under `key`, `nil` when nothing is stored.
    /// 以 `key` 保存的 optional 值，沒有存放任何東西時為 `nil`。
    public init(_ key: String, storage: SecureStorage? = nil) where Value: ExpressibleByNilLiteral {
        self.init(wrappedValue: nil, key, storage: storage)
    }

    public func update(with environment: EnvironmentValues, previousValue: SecureStored<Value>?) {
        implementation.update(with: environment, previousValue: previousValue?.implementation)
        // Keep a storage given to the initializer. / 保留初始化時給的 storage。
        if storage.storage == nil {
            // Views are updated on the main thread; the environment only crosses into the
            // closure that runs there. / view 在主執行緒上更新;environment 只進入在那裡執行的 closure。
            nonisolated(unsafe) let environment = environment
            storage.storage = MainActor.assumeIsolated { environment.secureStorage }
        }
    }
}
