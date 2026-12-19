@_spi(Backends) import SwiftCrossUI

// The Keychain, shared with GtkBackend on macOS: a store follows the OS, not the UI toolkit
// (plan-android-jni.md section 6). See KeychainSecureStorageProvider for which keychain an
// unsigned or ad-hoc signed app gets.
// Keychain,與 macOS 上的 GtkBackend 共用：存放區跟著作業系統，而不是 UI toolkit(plan-android-jni.md 第 6 節)。
// 未簽署或 ad-hoc 簽署的 app 用哪一個 keychain,見 KeychainSecureStorageProvider。
extension AppKitBackend: BackendFeatures.SecureStorage {
    public var secureStorageProvider: any SecureStorageProvider {
        KeychainSecureStorageProvider()
    }
}
