#if os(macOS)
    import AppKit
    import Contacts
    import ContactsUI
    @_spi(Backends) import SwiftCrossUI

    /// `CNContactPicker`, a popover of macOS, whatever the backend. It runs in a
    /// process of its own, so the app needs no permission.
    ///
    /// It has no several-at-once mode. For several, a picker that closes with a
    /// choice is opened again, until it is closed without one.
    ///
    /// `CNContactPicker`,macOS 的 popover,不論 backend 為何。它在自己的行程中執行，所以 app 不需要權限。它沒有一次選多個的模式：
    /// 需要多個時，選擇器若因選擇而關閉就再次開啟，直到沒有選擇就關閉為止。
    @MainActor
    final class AppleContactPicker: NSObject, CNContactPickerDelegate {
        private static let service = "CNContactPicker"
        /// Alive from `present` to the end; the picker holds its delegate weakly.
        /// 從 `present` 活到結束；picker 只弱引用它的 delegate。
        private static var open: Set<AppleContactPicker> = []

        private let picker = CNContactPicker()
        private let request: ContactPickerRequest
        private let onFinished: @MainActor (Result<[Contact], SystemPickerError>) -> Void
        private var chosen: [Contact] = []
        private var lastChoice: Date?
        private weak var view: NSView?

        private init(
            _ request: ContactPickerRequest,
            onFinished: @escaping @MainActor (Result<[Contact], SystemPickerError>) -> Void
        ) {
            self.request = request
            self.onFinished = onFinished
        }

        static func present(
            _ request: ContactPickerRequest,
            over backend: any BaseAppBackend,
            window: Any?,
            onPresented: @escaping @MainActor (SystemPickerPresentation) -> Void,
            onFinished: @escaping @MainActor (Result<[Contact], SystemPickerError>) -> Void
        ) {
            func failed(_ answer: String) -> SystemPickerError {
                .failed(DeviceServiceReport(service: service, call: "showRelative(to:of:)", answer: answer))
            }
            guard let view = ApplePickerPresenter.window(window, of: backend)?.contentView else {
                onFinished(.failure(failed("the app has no window on screen")))
                return
            }
            let picker = AppleContactPicker(request, onFinished: onFinished)
            open.insert(picker)
            picker.picker.delegate = picker
            let before = Set(NSApplication.shared.windows.filter(\.isVisible).map(\.windowNumber))
            picker.view = view
            picker.show()
            Task { @MainActor in
                // The popover is a new window of this app. / popover 是這個 app 的一個新視窗。
                for _ in 0..<100 {
                    guard open.contains(picker) else { return }
                    if let new = NSApplication.shared.windows.first(where: {
                        $0.isVisible && !before.contains($0.windowNumber)
                    }) {
                        onPresented(
                            SystemPickerPresentation(
                                service: service,
                                evidence: "\(type(of: new)) \(Int(new.frame.width))x"
                                    + "\(Int(new.frame.height)) is on screen"
                            ) {
                                picker.chosen = []
                                picker.finish(nil)
                            })
                        return
                    }
                    try? await Task.sleep(nanoseconds: 50_000_000)
                }
                picker.finish(failed("no window appeared in 5 s"))
            }
        }

        /// From the middle of the window. 從視窗中央。
        private func show() {
            guard let view, view.window != nil else {
                finish(nil)
                return
            }
            picker.showRelative(
                to: NSRect(x: view.bounds.midX, y: view.bounds.midY, width: 1, height: 1),
                of: view, preferredEdge: .minY)
        }

        private func finish(_ error: SystemPickerError?) {
            guard Self.open.remove(self) != nil else { return }
            picker.delegate = nil
            picker.close()
            onFinished(error.map { .failure($0) } ?? .success(chosen))
        }

        nonisolated func contactPicker(_ picker: CNContactPicker, didSelect contact: CNContact) {
            let contact = Contact(contact)
            MainActor.assumeIsolated {
                if !chosen.contains(where: { $0.identifier == contact.identifier }) {
                    chosen.append(contact)
                }
                lastChoice = Date()
                if !request.allowsMultipleSelection { finish(nil) }
            }
        }

        nonisolated func contactPickerDidClose(_ picker: CNContactPicker) {
            MainActor.assumeIsolated {
                // Closed by the choice itself, not by the user. / 是因選擇本身而關閉，而不是使用者關閉的。
                let closedByChoice = lastChoice.map { Date().timeIntervalSince($0) < 1 } ?? false
                lastChoice = nil
                guard closedByChoice else {
                    finish(nil)
                    return
                }
                DispatchQueue.main.async {
                    MainActor.assumeIsolated { self.show() }
                }
            }
        }
    }
#endif
