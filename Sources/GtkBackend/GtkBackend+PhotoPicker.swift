#if !os(macOS)
    import CGtk
    import Foundation
    import Gtk
    import GtkCHelpers
    @_spi(Backends) import SwiftCrossUI

    // The photo picker follows the OS, not GTK (plan-android-jni.md section 6). On macOS the module
    // SwiftCrossUIPhotos presents Apple's itself, so this file is empty there. On Windows it is the file
    // dialog shared with WinUIBackend, on Linux and WSL GtkFileDialog, see gtk_photos.c.
    // 照片選擇器跟著作業系統，而不是 GTK(plan-android-jni.md 第 6 節)。macOS 上由 SwiftCrossUIPhotos 模組自己呈現 Apple 的選擇器，所以本檔在
    // 那裡是空的。Windows 上是與 WinUIBackend 共用的檔案對話框,Linux 與 WSL 上是 GtkFileDialog,見 gtk_photos.c。
    extension GtkBackend: BackendFeatures.PhotoPickers {
        public func presentPhotoPicker(
            _ request: PhotoPickerRequest,
            window: Window?,
            onPresented: @escaping @MainActor (SystemPickerPresentation) -> Void,
            onFinished: @escaping @MainActor (Result<[PhotosPickerItem], SystemPickerError>) -> Void
        ) {
            #if os(Windows)
                WindowsFilePicker.presentPhotos(
                    request, window: window.flatMap { scui_window_hwnd($0.widgetPointer) },
                    onPresented: onPresented, onFinished: onFinished)
            #else
                let (photos, videos) = (
                    request.filter.contains(.images), request.filter.contains(.videos)
                )
                let kind = photos && videos ? "Photos and videos" : photos ? "Photos" : "Videos"
                let one = photos && videos ? "a photo or video" : photos ? "a photo" : "a video"
                LinuxPicker.presentFiles(
                    folder: SCUI_FILES_PICTURES,
                    title: "Choose " + (request.maxSelectionCount == 1 ? one : kind.lowercased()),
                    kind: kind,
                    mimeTypes: request.filter.mimeTypes,
                    maximum: request.maxSelectionCount,
                    window: window,
                    onPresented: onPresented
                ) { onFinished($0.map { $0.map(PhotosPickerItem.init(file:)) }) }
            #endif
        }
    }

    #if !os(Windows)
        /// One picker of gtk_photos.c or gtk_contacts.c. 一個 gtk_photos.c 或 gtk_contacts.c 的選擇器。
        @MainActor
        final class LinuxPicker {
            enum Answer {
                case chosen(String)
                case cancelled
                case absent(DeviceServiceReport)
                case failed(DeviceServiceReport)
            }

            private let onPresented: @MainActor (SystemPickerPresentation) -> Void
            private let onFinished: @MainActor (Answer) -> Void
            /// Closes what is open. 關閉目前開啟的選擇器。
            var dismiss: (@MainActor () -> Void)?

            init(
                onPresented: @escaping @MainActor (SystemPickerPresentation) -> Void,
                onFinished: @escaping @MainActor (Answer) -> Void
            ) {
                self.onPresented = onPresented
                self.onFinished = onFinished
            }

            /// Released by the finished callback, which comes once. 由只來一次的 finished callback 釋放。
            var context: UnsafeMutableRawPointer { Unmanaged.passRetained(self).toOpaque() }

            static let presented: scui_picker_presented = { context, service, evidence in
                let service = service.map { String(cString: $0) } ?? ""
                let evidence = evidence.map { String(cString: $0) } ?? ""
                let address = UInt(bitPattern: context)
                MainActor.assumeIsolated {
                    guard let pointer = UnsafeRawPointer(bitPattern: address) else { return }
                    let picker = Unmanaged<LinuxPicker>.fromOpaque(pointer).takeUnretainedValue()
                    picker.onPresented(
                        SystemPickerPresentation(service: service, evidence: evidence) {
                            picker.dismiss?()
                        })
                }
            }

            static let finished: scui_picker_finished = { context, status, service, call, text in
                let report = DeviceServiceReport(
                    service: service.map { String(cString: $0) } ?? "",
                    call: call.map { String(cString: $0) } ?? "",
                    answer: text.map { String(cString: $0) } ?? "")
                let address = UInt(bitPattern: context)
                MainActor.assumeIsolated {
                    guard let pointer = UnsafeRawPointer(bitPattern: address) else { return }
                    let picker = Unmanaged<LinuxPicker>.fromOpaque(pointer).takeRetainedValue()
                    picker.dismiss = nil
                    switch status {
                        case 1: picker.onFinished(.chosen(report.answer))
                        case 0: picker.onFinished(.cancelled)
                        case -2: picker.onFinished(.absent(report))
                        default: picker.onFinished(.failed(report))
                    }
                }
            }

            static func withStrings<Result>(
                _ strings: [String], _ body: (UnsafePointer<UnsafePointer<CChar>?>) -> Result
            ) -> Result {
                let copies = strings.map { strdup($0) }
                defer { copies.forEach { free($0) } }
                return (copies.map { UnsafePointer($0) } + [nil]).withUnsafeBufferPointer {
                    body($0.baseAddress!)
                }
            }

            static func presentFiles(
                folder: Int,
                title: String,
                kind: String,
                mimeTypes: [String],
                maximum: Int?,
                window: GtkBackend.Window?,
                onPresented: @escaping @MainActor (SystemPickerPresentation) -> Void,
                onFinished: @escaping @MainActor (Result<[URL], SystemPickerError>) -> Void
            ) {
                let picker = LinuxPicker(onPresented: onPresented) { answer in
                    switch answer {
                        case .chosen(let uris):
                            // A portal can hand out a URI that is no path. / portal 可能給出不是路徑的 URI。
                            let files = uris.split(whereSeparator: \.isNewline)
                                .compactMap { URL(string: String($0)) }
                            onFinished(.success(files))
                        case .cancelled: onFinished(.success([]))
                        case .absent(let report): onFinished(.failure(.unavailable(report)))
                        case .failed(let report): onFinished(.failure(.failed(report)))
                    }
                }
                let handle = withStrings(mimeTypes) { types in
                    scui_file_picker_present(
                        window.map {
                            UnsafeMutableRawPointer($0.widgetPointer)
                                .assumingMemoryBound(to: GtkWindow.self)
                        },
                        Int32(folder), title, kind, types, Int32(clamping: maximum ?? 0),
                        presented, finished, picker.context)
                }
                if let handle {
                    picker.dismiss = { scui_file_picker_dismiss(handle) }
                }
            }
        }
    #endif
#endif
