extension BackendFeatures {
    /// Backend methods for the operating system's photo picker, used by
    /// `PhotosPicker` and `EnvironmentValues.choosePhotos` of the module
    /// SwiftCrossUIPhotos.
    ///
    /// AndroidBackend, WinUIBackend and GtkBackend (Windows, Linux) implement it.
    /// On Apple's systems that module presents `PHPickerViewController` itself,
    /// whatever the backend, so that an app without it does not link PhotosUI.
    ///
    /// 作業系統照片選擇器的 backend 方法，由 SwiftCrossUIPhotos 模組的 `PhotosPicker` 與 `EnvironmentValues.choosePhotos` 使用。
    /// AndroidBackend、WinUIBackend 與 GtkBackend(Windows、Linux)實作它。在 Apple 的系統上，不論 backend 為何，都由該模組自己呈現
    /// `PHPickerViewController`,所以沒有用到它的 app 不會連結 PhotosUI。
    @MainActor
    public protocol PhotoPickers: Core {
        /// - Parameters:
        ///   - onPresented: Called at most once, when the system shows that the
        ///     picker is up; not merely after asking for it.
        ///   - onFinished: Called once, last. No items: closed without choosing.
        ///
        /// `onPresented` 在系統顯示選擇器已出現時呼叫，至多一次，而不只是提出要求之後。`onFinished` 最後呼叫一次；沒有項目表示未選擇就關閉。
        func presentPhotoPicker(
            _ request: PhotoPickerRequest,
            window: Window?,
            onPresented: @escaping @MainActor (SystemPickerPresentation) -> Void,
            onFinished: @escaping @MainActor (Result<[PhotosPickerItem], SystemPickerError>) -> Void
        )
    }

    /// Backend methods for choosing contacts, used by
    /// `EnvironmentValues.chooseContacts` of the module SwiftCrossUIContacts.
    ///
    /// Implemented by the same backends as ``PhotoPickers``, and on Apple's systems
    /// by that module, for the same reason.
    ///
    /// 選擇聯絡人的 backend 方法，由 SwiftCrossUIContacts 模組的 `EnvironmentValues.chooseContacts` 使用。實作它的 backend 與
    /// ``PhotoPickers`` 相同;在 Apple 的系統上也基於同樣理由由該模組實作。
    @MainActor
    public protocol ContactPickers: Core {
        /// `onPresented` and `onFinished` as in ``PhotoPickers``.
        /// `onPresented` 與 `onFinished` 同 ``PhotoPickers``。
        func presentContactPicker(
            _ request: ContactPickerRequest,
            window: Window?,
            onPresented: @escaping @MainActor (SystemPickerPresentation) -> Void,
            onFinished: @escaping @MainActor (Result<[Contact], SystemPickerError>) -> Void
        )
    }

    /// The `NSWindow` behind a window of a backend that does not use AppKit's
    /// type itself: GtkBackend on macOS. The picker modules present over it.
    /// 自己不使用 AppKit 型別的 backend 其視窗背後的 `NSWindow`:macOS 上的 GtkBackend。選擇器模組在它之上呈現。
    @MainActor
    public protocol MacWindows: Core {
        /// `nil` before the window is on screen. 視窗出現在畫面上之前為 `nil`。
        func macWindow(of window: Window) -> AnyObject?
    }
}
