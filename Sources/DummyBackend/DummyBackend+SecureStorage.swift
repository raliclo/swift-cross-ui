@_spi(Backends) import SwiftCrossUI

// In memory, one store per process: DummyBackend runs tests, which must not reach the
// machine's real keychain. / 記憶體中，每個行程一份:DummyBackend 用來跑測試，不可碰到機器上真正的 keychain。
private let dummySecureStorageProvider = InMemorySecureStorageProvider()

extension DummyBackend: BackendFeatures.SecureStorage {
    public var secureStorageProvider: any SecureStorageProvider {
        dummySecureStorageProvider
    }
}
