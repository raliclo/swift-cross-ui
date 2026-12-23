@_spi(Backends) import SwiftCrossUI

// Records the request; the picker is "open" until a test answers it.
// 記錄要求；選擇器在測試回答之前都算「開啟」。
extension DummyBackend: BackendFeatures.PhotoPickers, BackendFeatures.ContactPickers {
    public func presentPhotoPicker(
        _ request: PhotoPickerRequest,
        window: Window?,
        onPresented: @escaping @MainActor (SystemPickerPresentation) -> Void,
        onFinished: @escaping @MainActor (Result<[PhotosPickerItem], SystemPickerError>) -> Void
    ) {
        photoPickers.append((request, onFinished))
        onPresented(
            SystemPickerPresentation(service: "DummyBackend", evidence: "recorded") {
                onFinished(.success([]))
            })
    }

    public func presentContactPicker(
        _ request: ContactPickerRequest,
        window: Window?,
        onPresented: @escaping @MainActor (SystemPickerPresentation) -> Void,
        onFinished: @escaping @MainActor (Result<[Contact], SystemPickerError>) -> Void
    ) {
        contactPickers.append((request, onFinished))
        onPresented(
            SystemPickerPresentation(service: "DummyBackend", evidence: "recorded") {
                onFinished(.success([]))
            })
    }
}
