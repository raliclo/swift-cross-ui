@_spi(Backends) import SwiftCrossUI

// Credential Manager, shared with GtkBackend on Windows: a store follows the OS, not the UI
// toolkit (plan-android-jni.md section 6). See CredentialManagerSecureStorageProvider.
// Credential Manager,與 Windows 上的 GtkBackend 共用：存放區跟著作業系統，而不是 UI toolkit
// (plan-android-jni.md 第 6 節)。見 CredentialManagerSecureStorageProvider。
extension WinUIBackend: BackendFeatures.SecureStorage {
    public var secureStorageProvider: any SecureStorageProvider {
        CredentialManagerSecureStorageProvider()
    }
}
