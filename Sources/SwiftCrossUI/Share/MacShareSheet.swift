#if os(macOS)
    import AppKit

    /// The share sheet of macOS, `NSSharingServicePicker`, shared by
    /// AppKitBackend and GtkBackend.
    ///
    /// The picker says it is up by asking its delegate about the services it is
    /// about to list; that call carries the items as AppKit holds them. The
    /// popover it lists them in is a new visible window of this app, which is
    /// checked too: `show` returns nothing and does not block (macOS 27.3,
    /// 2026-12-22).
    ///
    /// macOS 的分享表單 `NSSharingServicePicker`,由 AppKitBackend 與 GtkBackend 共用。picker 向 delegate 詢問即將列出的
    /// 服務，藉此表示它已出現；該呼叫帶著 AppKit 所持有的項目。列出服務的 popover 是此 app 的一個新的可見視窗，也一併
    /// 檢查:`show` 不回傳任何東西，也不會卡住(macOS 27.3,2026-12-22)。
    @MainActor
    public final class MacShareSheet: NSObject, @preconcurrency NSSharingServicePickerDelegate {
        /// Alive from `present` to the end; the picker holds its delegate weakly.
        /// 從 `present` 活到結束；picker 只弱引用它的 delegate。
        private static var open: Set<MacShareSheet> = []

        private static let service = "NSSharingServicePicker"

        private let picker: NSSharingServicePicker
        private let subject: String?
        private let onPresented: @MainActor (SharePresentation) -> Void
        private let onFinished: @MainActor (Result<ShareResult, ShareError>) -> Void
        private var isPresented = false

        /// Opens the picker pointing at `rect` of `view`.
        /// 開啟 picker,指向 `view` 的 `rect`。
        public static func present(
            _ request: ShareRequest,
            relativeTo rect: NSRect,
            of view: NSView,
            onPresented: @escaping @MainActor (SharePresentation) -> Void,
            onFinished: @escaping @MainActor (Result<ShareResult, ShareError>) -> Void
        ) {
            guard view.window?.isVisible == true else {
                onFinished(.failure(.failed(service: service, answer: "the window is not on screen")))
                return
            }
            let sheet = MacShareSheet(request, onPresented, onFinished)
            open.insert(sheet)
            let before = Set(NSApplication.shared.windows.filter(\.isVisible).map(\.windowNumber))
            sheet.picker.show(relativeTo: rect, of: view, preferredEdge: .minY)
            sheet.waitForWindow(besides: before)
        }

        private init(
            _ request: ShareRequest,
            _ onPresented: @escaping @MainActor (SharePresentation) -> Void,
            _ onFinished: @escaping @MainActor (Result<ShareResult, ShareError>) -> Void
        ) {
            var items: [Any] = request.items.map { item in
                switch item {
                    case .url(let url): url
                    case .text(let text): text
                }
            }
            if let message = request.message {
                items.append(message)
            }
            self.picker = NSSharingServicePicker(items: items)
            self.subject = request.subject
            self.onPresented = onPresented
            self.onFinished = onFinished
            super.init()
            picker.delegate = self
        }

        private var received: (items: [String], services: [String])?

        public func sharingServicePicker(
            _ sharingServicePicker: NSSharingServicePicker,
            sharingServicesForItems items: [Any],
            proposedSharingServices proposedServices: [NSSharingService]
        ) -> [NSSharingService] {
            // Asked more than once, a later time with no items. / 會問不只一次，之後的一次沒有項目。
            if received == nil, !items.isEmpty {
                received = (
                    items.map { ($0 as? URL)?.absoluteString ?? "\($0)" },
                    proposedServices.map(\.title)
                )
            }
            if let subject {
                for service in proposedServices { service.subject = subject }
            }
            return proposedServices
        }

        public func sharingServicePicker(
            _ sharingServicePicker: NSSharingServicePicker,
            didChoose service: NSSharingService?
        ) {
            finish(.success(service.map { .completed(target: $0.title) } ?? .cancelled))
        }

        private func finish(_ result: Result<ShareResult, ShareError>) {
            guard Self.open.remove(self) != nil else { return }
            onFinished(result)
        }

        /// The popover animates in after `show` returns: look for up to 5 s.
        /// popover 在 `show` 回傳之後才動畫出現：最多找 5 秒。
        private func waitForWindow(besides before: Set<Int>, attempt: Int = 0) {
            guard Self.open.contains(self), !isPresented else { return }
            let new = NSApplication.shared.windows.first {
                $0.isVisible && !before.contains($0.windowNumber)
            }
            if let new, let received {
                isPresented = true
                onPresented(
                    SharePresentation(
                        service: Self.service,
                        evidence: "\(type(of: new)) \(Int(new.frame.width))x\(Int(new.frame.height))"
                            + " is on screen, the delegate was asked for services",
                        items: received.items,
                        targets: received.services,
                        dismiss: { [picker] in picker.close() }
                    ))
                return
            }
            guard attempt < 100 else {
                picker.close()
                finish(
                    .failure(
                        .failed(
                            service: Self.service,
                            answer: received == nil
                                ? "the delegate was never asked for services"
                                : "no window appeared")))
                return
            }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) {
                MainActor.assumeIsolated { self.waitForWindow(besides: before, attempt: attempt + 1) }
            }
        }
    }
#endif
