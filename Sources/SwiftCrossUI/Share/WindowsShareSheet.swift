#if os(Windows)
    import Foundation
    import WindowsDeviceServices

    /// The Windows share UI, `DataTransferManager`, shared by WinUIBackend and
    /// GtkBackend. See `WindowsDeviceServices/share.c`.
    ///
    /// Windows says the UI took the content by raising `DataRequested`. It has no
    /// call that closes the UI, which closes when another window is activated;
    /// dismissing activates the app's window, and a dismissal that Windows does
    /// not confirm with `ShareCanceled` ends as ``ShareResult/closed``.
    ///
    /// Windows 的分享 UI `DataTransferManager`,由 WinUIBackend 與 GtkBackend 共用。見 `WindowsDeviceServices/share.c`。
    /// Windows 以引發 `DataRequested` 表示 UI 取走了內容。它沒有關閉 UI 的呼叫，另一個視窗啟用時 UI 就關閉；因此關閉的
    /// 做法是啟用 app 的視窗，而 Windows 沒有以 `ShareCanceled` 確認的關閉，結果是 ``ShareResult/closed``。
    @MainActor
    public final class WindowsShareSheet {
        private static let service = "DataTransferManager"

        private let request: ShareRequest
        private let onPresented: @MainActor (SharePresentation) -> Void
        private let onFinished: @MainActor (Result<ShareResult, ShareError>) -> Void
        private var handle: OpaquePointer?
        private var isPresented = false
        private var isFinished = false

        private init(
            _ request: ShareRequest,
            _ onPresented: @escaping @MainActor (SharePresentation) -> Void,
            _ onFinished: @escaping @MainActor (Result<ShareResult, ShareError>) -> Void
        ) {
            self.request = request
            self.onPresented = onPresented
            self.onFinished = onFinished
        }

        /// Opens the share UI for `window`, an `HWND`. 為 `window`(HWND)開啟分享 UI。
        public static func present(
            _ request: ShareRequest,
            window: UnsafeMutableRawPointer,
            onPresented: @escaping @MainActor (SharePresentation) -> Void,
            onFinished: @escaping @MainActor (Result<ShareResult, ShareError>) -> Void
        ) {
            let sheet = WindowsShareSheet(request, onPresented, onFinished)
            // Released with the last callback: `finished` comes once. / 隨最後一個 callback 釋放:`finished` 只來一次。
            let context = Unmanaged.passRetained(sheet).toOpaque()

            func wide(_ string: String?) -> UnsafeMutablePointer<UInt16>? {
                guard let string else { return nil }
                let units = Array(string.utf16) + [0]
                let copy = UnsafeMutablePointer<UInt16>.allocate(capacity: units.count)
                copy.initialize(from: units, count: units.count)
                return copy
            }
            // One package holds one link; more go in as text. / 一個 package 只有一個連結；其餘以文字放入。
            let links = request.links.map(\.absoluteString)
            let text = ([request.text].compactMap { $0 } + links.dropFirst()).joined(separator: "\n")
            let strings = [
                wide(request.title), wide(request.message), wide(text.isEmpty ? nil : text),
                wide(links.first),
            ]
            let files = request.files.map { file in
                wide(file.path.replacingOccurrences(of: "/", with: "\\"))
            }
            defer { for string in strings + files { string?.deallocate() } }
            var paths = files.map { UnsafePointer($0) }

            sheet.handle = scui_win_share_present(
                window, strings[0], strings[1], strings[2], strings[3], &paths, Int32(files.count),
                { context, evidence in
                    let evidence = evidence.map { String(cString: $0) } ?? ""
                    WindowsShareSheet.onMain(context) { $0.presented(evidence) }
                },
                { context, status, text in
                    let text = text.map { String(cString: $0) } ?? ""
                    WindowsShareSheet.onMain(context) { sheet in
                        sheet.finished(status: status, text: text)
                        Unmanaged.passUnretained(sheet).release()
                    }
                },
                context
            )
            DispatchQueue.main.asyncAfter(deadline: .now() + 10) {
                MainActor.assumeIsolated {
                    guard !sheet.isPresented else { return }
                    sheet.end(
                        .failure(
                            .failed(
                                service: service,
                                answer: "the share UI never asked for the content (DataRequested)")))
                }
            }
        }

        private nonisolated static func onMain(
            _ context: UnsafeMutableRawPointer?,
            _ body: @escaping @MainActor @Sendable (WindowsShareSheet) -> Void
        ) {
            let address = UInt(bitPattern: context)
            DispatchQueue.main.async {
                MainActor.assumeIsolated {
                    guard let pointer = UnsafeMutableRawPointer(bitPattern: address) else { return }
                    body(Unmanaged<WindowsShareSheet>.fromOpaque(pointer).takeUnretainedValue())
                }
            }
        }

        private func presented(_ evidence: String) {
            guard !isPresented, !isFinished else { return }
            isPresented = true
            onPresented(
                SharePresentation(
                    service: Self.service,
                    evidence: evidence,
                    items: request.items.map { item in
                        switch item {
                            case .url(let url): url.absoluteString
                            case .text(let text): text
                        }
                    },
                    dismiss: { self.dismiss() }
                ))
        }

        private func dismiss() {
            guard let handle, !isFinished else { return }
            scui_win_share_dismiss(handle)
            DispatchQueue.main.asyncAfter(deadline: .now() + 3) {
                MainActor.assumeIsolated { self.end(.success(.closed)) }
            }
        }

        private func finished(status: Int32, text: String) {
            switch Int(status) {
                case SCUI_WIN_SHARE_COMPLETED:
                    end(.success(.completed(target: text.isEmpty ? nil : text)))
                case SCUI_WIN_SHARE_CANCELED:
                    end(.success(.cancelled))
                case SCUI_WIN_SHARE_UNSUPPORTED:
                    end(.failure(.unavailable(service: Self.service, answer: text)))
                default:
                    end(.failure(.failed(service: Self.service, answer: text)))
            }
        }

        private func end(_ result: Result<ShareResult, ShareError>) {
            guard !isFinished else { return }
            isFinished = true
            if let handle { scui_win_share_release(handle) }
            handle = nil
            onFinished(result)
        }
    }
#endif
