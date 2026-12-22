@_spi(Backends) import SwiftCrossUI
import UIKit

// UIActivityViewController. It is up when its presentation finished and its view is in a window; the
// items go in as UIActivityItemSource, which UIKit asks for them, so what it took is known too.
// UIActivityViewController。呈現完成且其 view 位於視窗中，就表示它已出現；項目以 UIActivityItemSource 交入，由 UIKit 來要，
// 所以也知道它取走了什麼。
extension UIKitBackend: BackendFeatures.ShareSheets {
    public func presentShareSheet(
        _ request: ShareRequest,
        relativeTo anchor: Widget?,
        window: Window?,
        onPresented: @escaping @MainActor (SharePresentation) -> Void,
        onFinished: @escaping @MainActor (Result<ShareResult, ShareError>) -> Void
    ) {
        #if os(tvOS)
            onFinished(
                .failure(
                    .unavailable(
                        service: "UIActivityViewController", answer: "tvOS has no such class")))
        #else
            let service = "UIActivityViewController"
            guard let window = window ?? Self.mainWindow, let root = window.rootViewController else {
                onFinished(
                    .failure(.failed(service: service, answer: "no window to present it in")))
                return
            }
            var items = request.items
            if let message = request.message { items.append(.text(message)) }
            let sources = items.map { ShareItemSource($0, subject: request.subject) }
            let sheet = ObservedActivityController(
                activityItems: sources, applicationActivities: nil)

            var isFinished = false
            func finish(_ result: Result<ShareResult, ShareError>) {
                guard !isFinished else { return }
                isFinished = true
                onFinished(result)
            }
            sheet.completionWithItemsHandler = { activity, completed, _, error in
                if let error {
                    finish(.failure(.failed(service: service, answer: "\(error)")))
                } else {
                    finish(.success(completed ? .completed(target: activity?.rawValue) : .cancelled))
                }
            }
            sheet.didAppear = { [weak sheet] in
                guard let sheet, let view = sheet.viewIfLoaded, view.window != nil else { return }
                onPresented(
                    SharePresentation(
                        service: service,
                        evidence: "viewDidAppear at \(Int(view.bounds.width))x"
                            + "\(Int(view.bounds.height)) in the window",
                        items: sources.filter(\.wasAsked).map(\.text),
                        dismiss: { [weak sheet] in
                            // A dismissal from code does not call the completion handler.
                            // 以程式關閉時不會呼叫 completion handler。
                            guard let presenter = sheet?.presentingViewController else { return }
                            presenter.dismiss(animated: true) { finish(.success(.cancelled)) }
                        }
                    ))
            }
            // iPad shows it as a popover, which must point at something. / iPad 以 popover 顯示，必須指向某物。
            if let popover = sheet.popoverPresentationController {
                let view: UIView = anchor?.view ?? root.view
                popover.sourceView = view
                popover.sourceRect =
                    anchor != nil
                    ? view.bounds
                    : CGRect(x: view.bounds.midX, y: view.bounds.midY, width: 1, height: 1)
            }
            Self.presentOnTop(sheet, in: window)
            DispatchQueue.main.asyncAfter(deadline: .now() + 15) {
                MainActor.assumeIsolated {
                    if !sheet.hasAppeared {
                        finish(.failure(.failed(service: service, answer: "it never appeared")))
                    }
                }
            }
        #endif
    }
}

#if !os(tvOS)
    /// Says when it is really on screen. 在真正出現於畫面上時告知。
    private final class ObservedActivityController: UIActivityViewController {
        var didAppear: (() -> Void)?
        private(set) var hasAppeared = false

        override func viewDidAppear(_ animated: Bool) {
            super.viewDidAppear(animated)
            guard !hasAppeared else { return }
            hasAppeared = true
            didAppear?()
        }
    }

    private final class ShareItemSource: NSObject, UIActivityItemSource {
        private let item: Any
        private let subject: String?
        let text: String
        private(set) var wasAsked = false

        init(_ item: ShareItem, subject: String?) {
            switch item {
                case .url(let url): (self.item, self.text) = (url, url.absoluteString)
                case .text(let text): (self.item, self.text) = (text, text)
            }
            self.subject = subject
        }

        func activityViewControllerPlaceholderItem(
            _ activityViewController: UIActivityViewController
        ) -> Any {
            wasAsked = true
            return item
        }

        func activityViewController(
            _ activityViewController: UIActivityViewController,
            itemForActivityType activityType: UIActivity.ActivityType?
        ) -> Any? {
            wasAsked = true
            return item
        }

        func activityViewController(
            _ activityViewController: UIActivityViewController,
            subjectForActivityType activityType: UIActivity.ActivityType?
        ) -> String {
            subject ?? ""
        }
    }
#endif
