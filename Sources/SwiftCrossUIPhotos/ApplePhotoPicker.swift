#if os(macOS) || os(iOS) || os(visionOS)
    import Foundation
    import PhotosUI
    @_spi(Backends) import SwiftCrossUI
    import UniformTypeIdentifiers

    /// The photo picker of iOS and macOS, whatever the backend:
    /// `PHPickerViewController`. It runs in a process of its own, so the app needs
    /// no permission and no usage string, and gets the chosen items only.
    ///
    /// iOS 與 macOS 的照片選擇器，不論 backend 為何:`PHPickerViewController`。它在自己的行程中執行，所以 app 不需要權限與用途說明，也只會
    /// 得到被選中的項目。
    @MainActor
    final class ApplePhotoPicker: NSObject, PHPickerViewControllerDelegate {
        private static let service = "PHPickerViewController"
        /// Alive from `present` to the end; the picker holds its delegate weakly.
        /// 從 `present` 活到結束；picker 只弱引用它的 delegate。
        private static var open: Set<ApplePhotoPicker> = []

        private let picker: PHPickerViewController
        private let onFinished: @MainActor (Result<[PhotosPickerItem], SystemPickerError>) -> Void
        private var presenter = ApplePickerPresenter()

        private init(
            _ request: PhotoPickerRequest,
            onFinished: @escaping @MainActor (Result<[PhotosPickerItem], SystemPickerError>) -> Void
        ) {
            var configuration = PHPickerConfiguration()
            configuration.selectionLimit = request.maxSelectionCount ?? 0  // 0: no limit / 沒有上限
            configuration.filter = .any(
                of: (request.filter.contains(.images) ? [.images] : [])
                    + (request.filter.contains(.videos) ? [.videos] : []))
            // The original file, not a converted one. / 原始檔案，而不是轉換過的。
            configuration.preferredAssetRepresentationMode = .current
            picker = PHPickerViewController(configuration: configuration)
            self.onFinished = onFinished
            super.init()
            picker.delegate = self
        }

        static func present(
            _ request: PhotoPickerRequest,
            over backend: any BaseAppBackend,
            window: Any?,
            onPresented: @escaping @MainActor (SystemPickerPresentation) -> Void,
            onFinished: @escaping @MainActor (Result<[PhotosPickerItem], SystemPickerError>) -> Void
        ) {
            let picker = ApplePhotoPicker(request, onFinished: onFinished)
            open.insert(picker)
            picker.presenter.present(
                picker.picker, over: backend, window: window,
                shown: { [weak picker] evidence in
                    onPresented(
                        SystemPickerPresentation(service: service, evidence: evidence) {
                            picker?.finish(.success([]))
                        })
                },
                closedByUser: { [weak picker] in picker?.finish(.success([])) },
                failed: { [weak picker] answer in
                    picker?.finish(
                        .failure(
                            .failed(
                                DeviceServiceReport(service: service, call: "present", answer: answer))))
                }
            )
        }

        private func finish(_ result: Result<[PhotosPickerItem], SystemPickerError>) {
            guard Self.open.remove(self) != nil else { return }
            presenter.close { self.onFinished(result) }
        }

        nonisolated func picker(
            _ picker: PHPickerViewController, didFinishPicking results: [PHPickerResult]
        ) {
            let items = results.map(Self.item)
            MainActor.assumeIsolated {
                finish(.success(items))
            }
        }

        private nonisolated static func item(_ result: PHPickerResult) -> PhotosPickerItem {
            let provider = SendableItemProvider(provider: result.itemProvider)
            let types = result.itemProvider.registeredTypeIdentifiers.compactMap { UTType($0) }
                .filter { $0.conforms(to: .image) || $0.conforms(to: .movie) }
            let type = types.first ?? .item
            return PhotosPickerItem(
                suggestedName: result.itemProvider.suggestedName,
                supportedContentTypes: types.map { type in
                    PhotosPickerItem.contentType(
                        fileExtension: type.preferredFilenameExtension ?? "",
                        mimeType: type.preferredMIMEType)
                },
                isCopy: true
            ) {
                try await provider.file(type)
            }
        }
    }

    /// `NSItemProvider` may be used from any thread, and is not marked so.
    /// `NSItemProvider` 可以在任何執行緒上使用，只是沒有如此標示。
    private struct SendableItemProvider: @unchecked Sendable {
        let provider: NSItemProvider

        /// The file is Photos' own and gone when the handler returns, so it is cloned.
        /// 檔案屬於 Photos,handler 回傳後就消失，所以複製一份。
        func file(_ type: UTType) async throws -> URL {
            try await withCheckedThrowingContinuation { continuation in
                _ = provider.loadFileRepresentation(forTypeIdentifier: type.identifier) { file, error in
                    guard let file else {
                        continuation.resume(
                            throwing: SystemPickerError.failed(
                                DeviceServiceReport(
                                    service: "NSItemProvider",
                                    call: "loadFileRepresentation(\(type.identifier))",
                                    answer: error.map { "\($0)" } ?? "no file")))
                        return
                    }
                    continuation.resume(
                        with: Result {
                            let folder = FileManager.default.temporaryDirectory
                                .appendingPathComponent("scui-photos/\(UUID().uuidString)", isDirectory: true)
                            try FileManager.default.createDirectory(
                                at: folder, withIntermediateDirectories: true)
                            let copy = folder.appendingPathComponent(file.lastPathComponent)
                            try FileManager.default.copyItem(at: file, to: copy)
                            return copy
                        })
                }
            }
        }
    }
#endif
