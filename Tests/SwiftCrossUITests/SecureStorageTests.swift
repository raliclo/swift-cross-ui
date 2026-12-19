import DummyBackend
import Foundation
#if canImport(Security)
    import Security
#endif
import Testing

@_spi(Backends) @testable import SwiftCrossUI

#if canImport(GtkBackend) && os(Linux)
    @testable import GtkBackend
#endif

// SecureStorage's host-testable parts: the public API over a provider, the `@SecureStored`
// wrapper over DummyBackend's in-memory store, and -- with SCUI_SECURE_STORE_TESTS=1, which
// CI sets -- the real store of the host: the Keychain on macOS and the Secret Service
// (libsecret, gnome-keyring in CI) on Linux. Off by default so `swift test` on a developer's
// machine does not write into that person's keychain.
//
// SecureStorage 可在主機上測試的部分：在 provider 之上的公開 API、在 DummyBackend 記憶體存放區之上的
// `@SecureStored`,以及——設了 SCUI_SECURE_STORE_TESTS=1 時(CI 有設)——主機真正的存放區:macOS 的 Keychain
// 與 Linux 的 Secret Service(libsecret,CI 中是 gnome-keyring)。預設關閉，好讓開發者機器上的 `swift test`
// 不會寫進那個人的 keychain。

let secureStoreTestsEnabled = ProcessInfo.processInfo.environment["SCUI_SECURE_STORE_TESTS"] == "1"

/// Store, read back, replace, remove: what every provider must do.
/// 存入、讀回、取代、移除：每個 provider 都必須做到的事。
func exerciseSecureStorage(_ storage: SecureStorage) throws {
    let key = "token"
    try storage.remove(key)
    #expect(try storage.data(for: key) == nil)

    try storage.set("first \u{5BC6}\u{78BC}", for: key)
    #expect(try storage.string(for: key) == "first \u{5BC6}\u{78BC}")

    try storage.set("second", for: key)
    #expect(try storage.string(for: key) == "second")

    let bytes = Data((0...255).map { UInt8($0) })
    try storage.set(bytes, for: "bytes")
    #expect(try storage.data(for: "bytes") == bytes)

    try storage.remove(key)
    try storage.remove("bytes")
    #expect(try storage.data(for: key) == nil)
    #expect(try storage.data(for: "bytes") == nil)
    // Removing what is not there is not an error. / 移除不存在的東西不算錯誤。
    try storage.remove(key)
}

@Suite("SecureStorage")
struct SecureStorageTests {
    @Test("Store, read back, replace and remove, in memory")
    func inMemoryRoundTrip() throws {
        try exerciseSecureStorage(
            SecureStorage(service: "tests", provider: InMemorySecureStorageProvider())
        )
    }

    @Test("Services do not see each other's values")
    func servicesAreSeparate() throws {
        let provider = InMemorySecureStorageProvider()
        let first = SecureStorage(service: "dev.example.first", provider: provider)
        let second = SecureStorage(service: "dev.example.second", provider: provider)
        try first.set("one", for: "token")
        #expect(try second.data(for: "token") == nil)
        try second.set("two", for: "token")
        #expect(try first.string(for: "token") == "one")
    }

    @Test("An empty key and a non-UTF-8 value throw")
    func errors() throws {
        let storage = SecureStorage(service: "tests", provider: InMemorySecureStorageProvider())
        #expect(throws: SecureStorageError.emptyKey) { try storage.set("x", for: "") }
        try storage.set(Data([0xFF, 0xFE]), for: "binary")
        #expect(throws: SecureStorageError.notUTF8(key: "binary")) {
            _ = try storage.string(for: "binary")
        }
    }

    @Test("A backend outside the shipped five reports unavailable, it does not crash")
    func unavailableProvider() {
        let storage = SecureStorage(
            service: "tests", provider: UnavailableSecureStorageProvider(backend: "CursesBackend")
        )
        #expect(throws: SecureStorageError.unavailable(backend: "CursesBackend")) {
            _ = try storage.data(for: "token")
        }
    }

    @Test("SecureStorable: nil removes, bytes and text convert")
    func storable() {
        #expect(String?.none.secureStorageData == nil)
        #expect("abc".secureStorageData == Data("abc".utf8))
        #expect(String?.fromSecureStorage(nil) == .some(nil))
        #expect(String?.fromSecureStorage(Data("abc".utf8)) == .some("abc"))
        #expect(String.fromSecureStorage(Data([0xFF])) == nil)
    }

    @Test("DummyBackend gives the environment its in-memory store")
    @MainActor
    func environmentFromBackend() throws {
        let environment = EnvironmentValues(backend: DummyBackend())
        #expect(environment.secureStorage.provider is InMemorySecureStorageProvider)
        try exerciseSecureStorage(environment.secureStorage)
    }

    @Test("@SecureStored writes through to the store and nil removes the value")
    @MainActor
    func secureStoredWrapper() throws {
        let storage = SecureStorage(service: "wrapper-tests", provider: InMemorySecureStorageProvider())
        let property = SecureStored<String?>("token", storage: storage)
        property.update(with: EnvironmentValues(backend: DummyBackend()), previousValue: nil)
        #expect(property.wrappedValue == nil)

        property.wrappedValue = "abc"
        #expect(try storage.string(for: "token") == "abc")

        // A second property on the same key, as in a second launch, reads the stored value.
        // 同一個 key 上的第二個屬性(如同第二次啟動)讀到存放的值。
        let again = SecureStored<String?>("token", storage: storage)
        again.update(with: EnvironmentValues(backend: DummyBackend()), previousValue: nil)
        #expect(again.wrappedValue == "abc")

        again.wrappedValue = nil
        #expect(try storage.data(for: "token") == nil)
    }

    @Test("@SecureStored without a storage takes the environment's")
    @MainActor
    func secureStoredFromEnvironment() throws {
        let environment = EnvironmentValues(backend: DummyBackend())
        let property = SecureStored<String>(wrappedValue: "default", "environment-token")
        property.update(with: environment, previousValue: nil)
        #expect(property.wrappedValue == "default")
        property.wrappedValue = "set"
        #expect(try environment.secureStorage.string(for: "environment-token") == "set")
        try environment.secureStorage.remove("environment-token")
    }

    #if os(macOS)
        @Test(
            "The Keychain stores, reads back and removes (SCUI_SECURE_STORE_TESTS=1)",
            .enabled(if: secureStoreTestsEnabled)
        )
        func keychain() throws {
            let provider = KeychainSecureStorageProvider()
            // An unsigned test runner has no application identifier, so it gets the file
            // keychain. / 未簽署的測試執行檔沒有 application identifier,所以拿到檔案式 keychain。
            #expect(provider.keychainKind == .file)
            try exerciseSecureStorage(
                SecureStorage(service: "dev.swiftcrossui.tests.\(UUID().uuidString)", provider: provider)
            )
        }

        @Test("Keychain statuses become distinguishable errors; ad-hoc detection agrees with codesign")
        func keychainErrorKinds() {
            let provider = KeychainSecureStorageProvider()
            // Whether the process is ad-hoc depends on who runs the tests: a SwiftPM-built runner is
            // ad-hoc or linker-signed, while the runner on the CI image carries a team identifier
            // (CI run 50455148379). So the answer is checked against codesign's own reading of the
            // running executable, and items are opened only for an ad-hoc process.
            // 行程是否為 ad-hoc 取決於誰執行測試:SwiftPM 建出的執行檔是 ad-hoc 或連結器簽署，而 CI 映像上的執行檔帶有
            // team identifier(CI run 50455148379)。所以答案以 codesign 對執行中執行檔的判讀來核對，只有 ad-hoc
            // 行程才開放項目。
            let codesign = Process()
            codesign.executableURL = URL(fileURLWithPath: "/usr/bin/codesign")
            codesign.arguments = ["-dv", Bundle.main.executablePath ?? CommandLine.arguments[0]]
            let output = Pipe()
            codesign.standardOutput = output
            codesign.standardError = output
            try? codesign.run()
            let reading = String(decoding: output.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
            codesign.waitUntilExit()
            let adHoc = reading.contains("adhoc") || reading.contains("TeamIdentifier=not set")
                || reading.contains("not signed at all")
            #expect(provider.adHocItemsOpenToAnyApp == (provider.keychainKind == .file && adHoc), "\(reading)")
            func kind(_ status: OSStatus) -> String {
                switch provider.failure("op", status) {
                    case .locked: "locked"
                    case .accessDenied: "accessDenied"
                    case .storeUnavailable: "storeUnavailable"
                    case .failed: "failed"
                    default: "other"
                }
            }
            #expect(kind(errSecInteractionNotAllowed) == "locked")
            #expect(kind(errSecAuthFailed) == "accessDenied")
            #expect(kind(errSecInvalidOwnerEdit) == "accessDenied")
            #expect(kind(errSecMissingEntitlement) == "accessDenied")
            #expect(kind(errSecNoSuchKeychain) == "storeUnavailable")
            #expect(kind(errSecParam) == "failed")
            #expect(provider.failure("op", errSecAuthFailed).systemError?.code == "OSStatus -25293")
        }
    #endif

    #if canImport(GtkBackend) && os(Linux)
        @Test(
            "The Secret Service stores, reads back and removes (SCUI_SECURE_STORE_TESTS=1)",
            .enabled(if: secureStoreTestsEnabled)
        )
        func secretService() throws {
            try exerciseSecureStorage(
                SecureStorage(
                    service: "dev.swiftcrossui.tests.\(UUID().uuidString)",
                    provider: LibsecretSecureStorageProvider()
                )
            )
        }
    #endif
}
