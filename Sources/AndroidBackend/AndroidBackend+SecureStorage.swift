import AndroidKit
import Foundation
import SwiftJava
@_spi(Backends) import SwiftCrossUI

// SecureStorage on Android: a non-exportable AES-256-GCM key in Android Keystore seals each
// value, and the sealed bytes (a 12-byte IV, then ciphertext and tag) are a file in the app's
// no-backup directory, one per key. The key never leaves the Keystore (on most devices, the
// TEE or StrongBox), so the files are useless off the device and to another app; uninstalling
// removes both. Called from Swift through swift-java (plan-android-jni.md section 2) -- no
// Kotlin class.
//
// Android 上的 SecureStorage:Android Keystore 中一把不可匯出的 AES-256-GCM key 封裝每個值，封裝後的位元組
// (12 位元組 IV,之後是密文與 tag)存成 app no-backup 目錄下的檔案，每個 key 一個。key 從不離開 Keystore
// (多數裝置上是 TEE 或 StrongBox),所以這些檔案離開裝置或換一個 app 就沒有用；解除安裝會兩者一起移除。經由
// swift-java 從 Swift 呼叫(plan-android-jni.md 第 2 節)——沒有 Kotlin 類別。

@JavaInterface("java.security.Key")
struct JavaSecurityKey {}

// KeyGenerator.generateKey() is declared to return javax.crypto.SecretKey, and JNI looks the
// method up by that exact signature: returning java.security.Key here made the lookup fail with
// NoSuchMethodError on the emulator (CI run 50421317194). The result is cast to Key afterwards.
// KeyGenerator.generateKey() 宣告的回傳型別是 javax.crypto.SecretKey,JNI 依這個確切簽名找方法：這裡若寫
// java.security.Key,模擬器上查找會以 NoSuchMethodError 失敗(CI run 50421317194)。結果之後再轉成 Key。
@JavaInterface("javax.crypto.SecretKey")
struct JavaSecretKey {}

@JavaInterface("java.security.spec.AlgorithmParameterSpec")
struct JavaAlgorithmParameterSpec {}

@JavaInterface("java.security.KeyStore$LoadStoreParameter")
struct JavaKeyStoreLoadStoreParameter {}

@JavaClass("java.security.KeyStore")
class JavaKeyStore: JavaObject {
    @JavaMethod
    func load(_ parameter: JavaKeyStoreLoadStoreParameter?) throws

    @JavaMethod
    func containsAlias(_ alias: String) throws -> Bool

    @JavaMethod
    func getKey(_ alias: String, _ password: [UInt16]) throws -> JavaSecurityKey?
}

extension JavaClass where JavaClass_T == JavaKeyStore {
    @JavaStaticMethod
    func getInstance(_ type: String) throws -> JavaKeyStore?
}

@JavaClass("javax.crypto.KeyGenerator")
class JavaKeyGenerator: JavaObject {
    @JavaMethod("init")
    func initialize(_ parameters: JavaAlgorithmParameterSpec?) throws

    @JavaMethod
    func generateKey() throws -> JavaSecretKey?
}

extension JavaClass where JavaClass_T == JavaKeyGenerator {
    @JavaStaticMethod
    func getInstance(_ algorithm: String, _ provider: String) throws -> JavaKeyGenerator?
}

@JavaClass("android.security.keystore.KeyGenParameterSpec$Builder")
class JavaKeyGenParameterSpecBuilder: JavaObject {
    @JavaMethod
    @_nonoverride convenience init(_ alias: String, _ purposes: Int32, environment: JNIEnvironment? = nil)

    @JavaMethod
    func setBlockModes(_ modes: [String]) -> JavaKeyGenParameterSpecBuilder?

    @JavaMethod
    func setEncryptionPaddings(_ paddings: [String]) -> JavaKeyGenParameterSpecBuilder?

    @JavaMethod
    func setKeySize(_ size: Int32) -> JavaKeyGenParameterSpecBuilder?

    @JavaMethod
    func build() -> JavaKeyGenParameterSpec?
}

@JavaClass(
    "android.security.keystore.KeyGenParameterSpec",
    implements: JavaAlgorithmParameterSpec.self
)
class JavaKeyGenParameterSpec: JavaObject {}

@JavaClass("javax.crypto.spec.GCMParameterSpec", implements: JavaAlgorithmParameterSpec.self)
class JavaGCMParameterSpec: JavaObject {
    @JavaMethod
    @_nonoverride convenience init(_ tagLength: Int32, _ iv: [Int8], environment: JNIEnvironment? = nil)
}

@JavaClass("javax.crypto.Cipher")
class JavaCipher: JavaObject {
    @JavaMethod("init")
    func initialize(_ mode: Int32, _ key: JavaSecurityKey?) throws

    @JavaMethod("init")
    func initialize(_ mode: Int32, _ key: JavaSecurityKey?, _ parameters: JavaAlgorithmParameterSpec?) throws

    @JavaMethod
    func getIV() -> [Int8]

    @JavaMethod
    func doFinal(_ input: [Int8]) throws -> [Int8]
}

extension JavaClass where JavaClass_T == JavaCipher {
    @JavaStaticMethod
    func getInstance(_ transformation: String) throws -> JavaCipher?
}

/// Android Keystore sealing files in the app's no-backup directory: AndroidBackend's
/// store. See the comment at the top of this file.
/// Android Keystore 封裝 app no-backup 目錄下的檔案:AndroidBackend 的存放區。見本檔開頭的說明。
public struct AndroidKeystoreSecureStorageProvider: SecureStorageProvider {
    /// `<no-backup files dir>/scui-secure-storage`. / `<no-backup 檔案目錄>/scui-secure-storage`。
    public let directory: URL

    static let keystore = "AndroidKeyStore"
    static let transformation = "AES/GCM/NoPadding"
    // KeyProperties.PURPOSE_ENCRYPT | PURPOSE_DECRYPT, KEY_ALGORITHM_AES, BLOCK_MODE_GCM,
    // ENCRYPTION_PADDING_NONE: public constants, fixed since API 23.
    // KeyProperties 的公開常數，自 API 23 起不變。
    static let purposes: Int32 = 1 | 2
    // Cipher.ENCRYPT_MODE, Cipher.DECRYPT_MODE.
    static let encryptMode: Int32 = 1
    static let decryptMode: Int32 = 2
    static let lock = NSLock()

    public init(directory: URL) {
        self.directory = directory
    }

    /// One Keystore key per service, so two apps -- or two services in one app -- never
    /// share a key. / 每個 service 一把 Keystore key,兩個 app(或一個 app 中的兩個 service)不會共用 key。
    static func alias(service: String) -> String {
        "dev.swiftcrossui.SecureStorage/\(service)"
    }

    func file(service: String, key: String) -> URL {
        directory
            .appendingPathComponent(Self.hex(service), isDirectory: true)
            .appendingPathComponent(Self.hex(key), isDirectory: false)
    }

    /// Hex, so any service or key is a valid file name. / 轉成十六進位，任何 service 或 key 都是合法檔名。
    static func hex(_ string: String) -> String {
        string.utf8.map { String(format: "%02x", $0) }.joined()
    }

    static func failure(_ operation: String, _ error: any Error) -> SecureStorageError {
        if let error = error as? SecureStorageError { return error }
        // The Java exception is in the text: a key that needs the user to unlock the device
        // is locked; one invalidated (lock screen removed, biometrics changed) refuses us.
        // Java 例外在文字裡：需要使用者解鎖裝置的 key 是 locked;已失效的 key(移除螢幕鎖、更換生物辨識)則拒絕存取。
        let text = "\(error)"
        let kind: SecureStorageError.Kind =
            text.contains("UserNotAuthenticatedException") ? .locked
            : text.contains("KeyPermanentlyInvalidatedException") ? .accessDenied : .failed
        return .system(
            kind,
            store: "Android Keystore",
            operation: operation,
            code: "\(type(of: error))",
            message: text
        )
    }

    /// The service's key, made on first use. / 該 service 的 key,第一次使用時建立。
    static func key(service: String, create: Bool) throws -> JavaSecurityKey? {
        let name = alias(service: service)
        guard let store = try JavaClass<JavaKeyStore>().getInstance(keystore) else {
            throw SecureStorageError.system(
                store: "Android Keystore", operation: "KeyStore.getInstance",
                code: "null", message: "no \(keystore) provider")
        }
        try store.load(nil)
        if try store.containsAlias(name) {
            return try store.getKey(name, [])
        }
        guard create else { return nil }
        guard
            let spec = JavaKeyGenParameterSpecBuilder(name, purposes)
                .setBlockModes(["GCM"])?
                .setEncryptionPaddings(["NoPadding"])?
                .setKeySize(256)?
                .build(),
            let generator = try JavaClass<JavaKeyGenerator>().getInstance("AES", keystore)
        else {
            throw SecureStorageError.system(
                store: "Android Keystore", operation: "KeyGenerator",
                code: "null", message: "could not make the key generator for \(name)")
        }
        try generator.initialize(spec.as(JavaAlgorithmParameterSpec.self))
        return try generator.generateKey()?.as(JavaSecurityKey.self)
    }

    public func setSecret(_ data: Data, service: String, key: String) throws {
        Self.lock.lock()
        defer { Self.lock.unlock() }
        do {
            guard
                let secretKey = try Self.key(service: service, create: true),
                let cipher = try JavaClass<JavaCipher>().getInstance(Self.transformation)
            else {
                throw SecureStorageError.system(
                    store: "Android Keystore", operation: "Cipher.getInstance",
                    code: "null", message: "no key or cipher for \(service)")
            }
            // The Keystore chooses the IV (it refuses a caller's IV for encryption by
            // default); it is stored in front of the ciphertext.
            // IV 由 Keystore 選擇(預設拒絕呼叫者提供加密用的 IV),存放在密文前面。
            try cipher.initialize(Self.encryptMode, secretKey)
            let iv = cipher.getIV()
            let sealed = try cipher.doFinal(data.map { Int8(bitPattern: $0) })
            let bytes = (iv + sealed).map { UInt8(bitPattern: $0) }
            let url = file(service: service, key: key)
            try FileManager.default.createDirectory(
                at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try Data([UInt8(iv.count)] + bytes).write(to: url, options: .atomic)
        } catch {
            throw Self.failure("seal", error)
        }
    }

    public func secret(service: String, key: String) throws -> Data? {
        Self.lock.lock()
        defer { Self.lock.unlock() }
        let url = file(service: service, key: key)
        guard FileManager.default.fileExists(atPath: url.path) else { return nil }
        do {
            let stored = [UInt8](try Data(contentsOf: url))
            guard let ivLength = stored.first.map(Int.init), stored.count > 1 + ivLength else {
                throw SecureStorageError.system(
                    store: "Android Keystore", operation: "open",
                    code: "format", message: "\(url.lastPathComponent) is too short")
            }
            let iv = stored[1..<(1 + ivLength)].map { Int8(bitPattern: $0) }
            let sealed = stored[(1 + ivLength)...].map { Int8(bitPattern: $0) }
            guard
                let secretKey = try Self.key(service: service, create: false),
                let cipher = try JavaClass<JavaCipher>().getInstance(Self.transformation)
            else {
                // The file outlived its key (app data restored without the Keystore):
                // it can never be opened. / 檔案比它的 key 活得久(還原了 app 資料，但 Keystore 沒有):永遠打不開。
                throw SecureStorageError.system(
                    store: "Android Keystore", operation: "open",
                    code: "no key", message: "the key for \(service) is gone; the value cannot be read")
            }
            let parameters = JavaGCMParameterSpec(128, iv)
            try cipher.initialize(
                Self.decryptMode, secretKey, parameters.as(JavaAlgorithmParameterSpec.self))
            let opened = try cipher.doFinal(sealed)
            return Data(opened.map { UInt8(bitPattern: $0) })
        } catch {
            throw Self.failure("open", error)
        }
    }

    public func removeSecret(service: String, key: String) throws {
        Self.lock.lock()
        defer { Self.lock.unlock() }
        let url = file(service: service, key: key)
        guard FileManager.default.fileExists(atPath: url.path) else { return }
        do {
            try FileManager.default.removeItem(at: url)
        } catch {
            throw Self.failure("remove", error)
        }
    }
}

extension AndroidBackend: BackendFeatures.SecureStorage {
    public var secureStorageProvider: any SecureStorageProvider {
        let base = Self.activity.getNoBackupFilesDir().getAbsolutePath()
        return AndroidKeystoreSecureStorageProvider(
            directory: URL(fileURLWithPath: base).appendingPathComponent(
                "scui-secure-storage", isDirectory: true)
        )
    }

    /// The package name: unique per installed app on Android.
    /// package name:在 Android 上每個已安裝的 app 都不同。
    public var secureStorageService: String {
        Self.activity.getPackageName()
    }
}
