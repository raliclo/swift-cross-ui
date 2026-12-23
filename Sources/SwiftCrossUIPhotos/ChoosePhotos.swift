@_spi(Backends) import SwiftCrossUI

/// Opens the operating system's photo picker; see
/// ``EnvironmentValues/choosePhotos``. 開啟作業系統的照片選擇器；見 ``EnvironmentValues/choosePhotos``。
@MainActor
public struct ChoosePhotosAction {
    let backend: any BaseAppBackend
    let window: Any?

    /// Shows the picker and returns what the user chose; empty when it was
    /// closed without choosing. Throws ``SystemPickerError`` when it could not be
    /// used. Cancelling the task closes it.
    ///
    /// - Parameters:
    ///   - maxSelectionCount: 1 unless given; `nil` for as many as the system allows.
    ///   - filter: Photos, videos, or either.
    ///   - onPresented: Called when the picker is on screen.
    ///
    /// 顯示選擇器並回傳使用者的選擇；未選擇就關閉時為空。無法使用時丟出 ``SystemPickerError``。取消 task 會關閉它。`maxSelectionCount`
    /// 未指定時為 1,`nil` 表示系統允許的最多數量;`filter` 為照片、影片或兩者皆可;`onPresented` 在選擇器出現於畫面上時呼叫。
    public func callAsFunction(
        maxSelectionCount: Int? = 1,
        matching filter: PhotosPickerFilter = .images,
        onPresented: (@MainActor (SystemPickerPresentation) -> Void)? = nil
    ) async throws -> [PhotosPickerItem] {
        let request = PhotoPickerRequest(maxSelectionCount: maxSelectionCount, filter: filter)
        return try await SystemPicker.run(onPresented: onPresented) { onPresented, onFinished in
            present(request, onPresented: onPresented, onFinished: onFinished)
        }
    }

    private func present(
        _ request: PhotoPickerRequest,
        onPresented: @escaping @MainActor (SystemPickerPresentation) -> Void,
        onFinished: @escaping @MainActor (Result<[PhotosPickerItem], SystemPickerError>) -> Void
    ) {
        func present<Backend: BackendFeatures.PhotoPickers>(_ backend: Backend) {
            backend.presentPhotoPicker(
                request, window: window as? Backend.Window,
                onPresented: onPresented, onFinished: onFinished)
        }
        if let backend = backend as? any BackendFeatures.PhotoPickers {
            present(backend)
        } else {
            #if os(macOS) || os(iOS) || os(visionOS)
                ApplePhotoPicker.present(
                    request, over: backend, window: window,
                    onPresented: onPresented, onFinished: onFinished)
            #elseif os(tvOS)
                onFinished(
                    .failure(
                        .unavailable(
                            DeviceServiceReport(
                                service: "PhotosUI", call: "PHPickerViewController",
                                answer: "not on tvOS"))))
            #else
                onFinished(.failure(.unsupported(backend: "\(type(of: backend))")))
            #endif
        }
    }
}

extension EnvironmentValues {
    /// Lets the user choose photos or videos from code; ``PhotosPicker`` is the
    /// button that does it. The app sees only what was chosen and needs no
    /// permission and no usage string.
    ///
    /// ```swift
    /// import SwiftCrossUIPhotos
    ///
    /// @Environment(\.choosePhotos) var choosePhotos
    /// ...
    /// for item in try await choosePhotos(maxSelectionCount: 3) {
    ///     let file = try await item.loadFile()
    /// }
    /// ```
    ///
    /// | OS | Service |
    /// | --- | --- |
    /// | iOS, macOS (AppKit and GTK) | `PHPickerViewController` |
    /// | Android | the photo picker, `MediaStore.ACTION_PICK_IMAGES` |
    /// | Windows (WinUI and GTK) | the file dialog, `IFileOpenDialog`, on Pictures with thumbnails |
    /// | Linux (GTK) | the desktop portal's `FileChooser`, else `GtkFileDialog`, on Pictures |
    ///
    /// 讓使用者選擇照片或影片;``PhotosPicker`` 是做這件事的按鈕。app 只看得到被選中的項目，不需要權限，也不需要用途說明。各系統的服務見上表。
    @MainActor
    public var choosePhotos: ChoosePhotosAction {
        ChoosePhotosAction(backend: backend, window: window)
    }
}
