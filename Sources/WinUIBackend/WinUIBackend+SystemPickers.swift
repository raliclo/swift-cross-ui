@_spi(Backends) import SwiftCrossUI
import WinSDK

// The photo and contact pickers, shared with GtkBackend on Windows. See WindowsFilePicker and
// WindowsContactPicker.
// 照片與聯絡人選擇器，與 Windows 上的 GtkBackend 共用。見 WindowsFilePicker 與 WindowsContactPicker。
extension WinUIBackend: BackendFeatures.PhotoPickers, BackendFeatures.ContactPickers {
    public func presentPhotoPicker(
        _ request: PhotoPickerRequest,
        window: Window?,
        onPresented: @escaping @MainActor (SystemPickerPresentation) -> Void,
        onFinished: @escaping @MainActor (Result<[PhotosPickerItem], SystemPickerError>) -> Void
    ) {
        WindowsFilePicker.presentPhotos(
            request, window: window?.getHWND().map { UnsafeMutableRawPointer($0) },
            onPresented: onPresented, onFinished: onFinished)
    }

    public func presentContactPicker(
        _ request: ContactPickerRequest,
        window: Window?,
        onPresented: @escaping @MainActor (SystemPickerPresentation) -> Void,
        onFinished: @escaping @MainActor (Result<[Contact], SystemPickerError>) -> Void
    ) {
        WindowsContactPicker.present(
            request, window: window?.getHWND().map { UnsafeMutableRawPointer($0) },
            onPresented: onPresented, onFinished: onFinished)
    }
}
