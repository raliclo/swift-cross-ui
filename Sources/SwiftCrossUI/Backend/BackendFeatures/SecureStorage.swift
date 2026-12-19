import Foundation

extension BackendFeatures {
    /// Backend access to the operating system's secure store.
    ///
    /// Used by ``EnvironmentValues/secureStorage`` and ``SecureStored``. The
    /// store follows the operating system, not the UI toolkit, so a backend
    /// usually returns the provider shared by every backend on its OS:
    /// ``KeychainSecureStorageProvider`` on Apple platforms (AppKit, UIKit and
    /// GTK on macOS), ``CredentialManagerSecureStorageProvider`` on Windows
    /// (WinUI and GTK), libsecret on Linux (GTK) and Android Keystore on
    /// Android. All five shipped backends implement it (CLAUDE.md).
    ///
    /// 讓 backend 提供作業系統的安全存放區。由 ``EnvironmentValues/secureStorage`` 與 ``SecureStored``
    /// 使用。存放區跟著作業系統，而不是 UI toolkit,所以 backend 通常回傳該系統上所有 backend 共用的
    /// provider:Apple 平台是 Keychain(AppKit、UIKit 與 macOS 上的 GTK),Windows 是 Credential
    /// Manager(WinUI 與 GTK),Linux 是 libsecret(GTK),Android 是 Android Keystore。已發布的五個
    /// backend 全部實作(CLAUDE.md)。
    @MainActor
    public protocol SecureStorage: Core {
        /// The provider values are kept in. 保存值的 provider。
        var secureStorageProvider: any SecureStorageProvider { get }

        /// The service, or namespace, an app's values are kept under. Defaults
        /// to ``SwiftCrossUI/SecureStorage/defaultService``.
        /// app 的值所在的 service(命名空間)。預設為 `SecureStorage.defaultService`。
        var secureStorageService: String { get }
    }
}

extension BackendFeatures.SecureStorage {
    public var secureStorageService: String {
        SwiftCrossUI.SecureStorage.defaultService
    }
}
