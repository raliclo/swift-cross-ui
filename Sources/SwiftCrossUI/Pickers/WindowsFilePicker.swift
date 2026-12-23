#if os(Windows)
    import Foundation
    import WindowsDeviceServices

    /// The file dialog of Windows as a picker of photos and contact files, shared by
    /// WinUIBackend and GtkBackend. See `WindowsDeviceServices/file_picker.c`.
    /// 以 Windows 的檔案對話框選擇照片與聯絡人檔案，由 WinUIBackend 與 GtkBackend 共用。見 `WindowsDeviceServices/file_picker.c`。
    @MainActor
    @_spi(Backends) public final class WindowsFilePicker {
        private static let service = "IFileOpenDialog"

        private let onFinished: @MainActor (Result<[String], SystemPickerError>) -> Void
        private var handle: OpaquePointer?
        private var isFinished = false

        private init(_ onFinished: @escaping @MainActor (Result<[String], SystemPickerError>) -> Void) {
            self.onFinished = onFinished
        }

        /// Photos, for `BackendFeatures.PhotoPickers`. 照片，供 `BackendFeatures.PhotoPickers` 使用。
        public static func presentPhotos(
            _ request: PhotoPickerRequest,
            window: UnsafeMutableRawPointer?,
            onPresented: @escaping @MainActor (SystemPickerPresentation) -> Void,
            onFinished: @escaping @MainActor (Result<[PhotosPickerItem], SystemPickerError>) -> Void
        ) {
            let (photos, videos) = (
                request.filter.contains(.images), request.filter.contains(.videos)
            )
            let kind = photos && videos ? "Photos and videos" : photos ? "Photos" : "Videos"
            let one = photos && videos ? "a photo or video" : photos ? "a photo" : "a video"
            present(
                folder: SCUI_WIN_FILES_PICTURES,
                title: request.maxSelectionCount == 1 ? "Choose \(one)" : "Choose \(kind.lowercased())",
                kind: kind,
                extensions: request.filter.fileExtensions,
                maximum: request.maxSelectionCount,
                window: window,
                onPresented: onPresented,
                onFinished: { onFinished($0.map { $0.map(PhotosPickerItem.init(file:)) }) }
            )
        }

        static func present(
            folder: Int,
            title: String,
            kind: String,
            extensions: [String],
            maximum: Int?,
            window: UnsafeMutableRawPointer?,
            onPresented: @escaping @MainActor (SystemPickerPresentation) -> Void,
            onFinished: @escaping @MainActor (Result<[URL], SystemPickerError>) -> Void
        ) {
            open(
                folder: folder, title: title, kind: kind,
                pattern: extensions.map { "*.\($0)" }.joined(separator: ";"),
                maximum: maximum, window: window, onPresented: onPresented
            ) { onFinished($0.map { $0.map { URL(fileURLWithPath: $0) } }) }
        }

        /// A list of `names`; the result is the chosen ones' places in it.
        /// `names` 的清單；結果是被選中者在其中的位置。
        static func presentList(
            _ names: [String],
            title: String,
            multiple: Bool,
            window: UnsafeMutableRawPointer?,
            onPresented: @escaping @MainActor (SystemPickerPresentation) -> Void,
            onFinished: @escaping @MainActor (Result<[Int], SystemPickerError>) -> Void
        ) {
            open(
                folder: SCUI_WIN_FILES_LIST, title: title, kind: "",
                // A line each; an empty one would be skipped. / 一行一個；空的一行會被略過。
                pattern: names.map { name in
                    name.isEmpty ? "?" : name.split(whereSeparator: \.isNewline).joined(separator: " ")
                }.joined(separator: "\n"),
                maximum: multiple ? nil : 1, window: window, onPresented: onPresented
            ) { onFinished($0.map { $0.compactMap { Int($0) } }) }
        }

        private static func open(
            folder: Int,
            title: String,
            kind: String,
            pattern: String,
            maximum: Int?,
            window: UnsafeMutableRawPointer?,
            onPresented: @escaping @MainActor (SystemPickerPresentation) -> Void,
            onFinished: @escaping @MainActor (Result<[String], SystemPickerError>) -> Void
        ) {
            let picker = WindowsFilePicker(onFinished)
            // Released with the last callback: `finished` comes once. / 隨最後一個 callback 釋放:`finished` 只來一次。
            let context = Unmanaged.passRetained(picker).toOpaque()
            func wide(_ string: String) -> [UInt16] { Array(string.utf16) + [0] }

            picker.handle = scui_win_files_present(
                window, Int32(folder), wide(title), wide(kind),
                wide(pattern),
                Int32(clamping: maximum ?? 0),
                wide("At most \(maximum ?? 0) can be chosen."),
                { @Sendable context, status, call, text in
                    let call = call.map { String(cString: $0) } ?? ""
                    let text = text.map { String(cString: $0) } ?? ""
                    let address = UInt(bitPattern: context)
                    DispatchQueue.main.async {
                        MainActor.assumeIsolated {
                            guard let pointer = UnsafeRawPointer(bitPattern: address) else { return }
                            Unmanaged<WindowsFilePicker>.fromOpaque(pointer).takeRetainedValue()
                                .finished(status, call, text)
                        }
                    }
                },
                context
            )
            guard let handle = picker.handle else {
                Unmanaged<WindowsFilePicker>.fromOpaque(context).release()
                picker.end(.failure(.failed(report("CreateThread", "it could not start"))))
                return
            }
            Task { @MainActor in
                var evidence = [CChar](repeating: 0, count: 160)
                for _ in 0..<200 where !picker.isFinished {
                    if scui_win_files_shown(handle, &evidence, Int32(evidence.count)) != 0 {
                        let evidence = evidence.withUnsafeBufferPointer { String(cString: $0.baseAddress!) }
                        onPresented(
                            SystemPickerPresentation(
                                service: folder == SCUI_WIN_FILES_LIST ? "a list" : service, evidence: evidence
                            ) {
                                if let handle = picker.handle { scui_win_files_dismiss(handle) }
                            })
                        return
                    }
                    try? await Task.sleep(nanoseconds: 100_000_000)
                }
            }
        }

        private static func report(_ call: String, _ answer: String) -> DeviceServiceReport {
            DeviceServiceReport(service: service, call: call, answer: answer)
        }

        private func finished(_ status: Int32, _ call: String, _ text: String) {
            switch status {
                case 1:
                    end(.success(text.split(whereSeparator: \.isNewline).map(String.init)))
                case 0: end(.success([]))
                default: end(.failure(.failed(Self.report(call, text))))
            }
        }

        private func end(_ result: Result<[String], SystemPickerError>) {
            guard !isFinished else { return }
            isFinished = true
            if let handle { scui_win_files_release(handle) }
            handle = nil
            onFinished(result)
        }
    }
#endif
