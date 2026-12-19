@_spi(Backends) import SwiftCrossUI

// The Keychain (the data-protection keychain; iOS has no other), items
// kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly. See KeychainSecureStorageProvider.
// Keychain(data-protection keychain;iOS 沒有別的),項目為 kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly。
// 見 KeychainSecureStorageProvider。
extension UIKitBackend: BackendFeatures.SecureStorage {
    public var secureStorageProvider: any SecureStorageProvider {
        KeychainSecureStorageProvider()
    }
}
