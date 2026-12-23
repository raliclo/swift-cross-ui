#if os(macOS)
    import AppKit

    /// Shows a system picker over a window, for the picker modules. Here and not
    /// in one of them because both need it; it links nothing but AppKit.
    /// 在視窗之上顯示系統選擇器，供選擇器模組使用。放在這裡而不是其中一個模組，因為兩者都需要；它只連結 AppKit。
    @MainActor
    @_spi(Backends) public final class ApplePickerPresenter {
        private var sheet: NSWindow?
        private weak var parent: NSWindow?

        public init() {}

        /// The `NSWindow` of `window`, whatever the backend. 不論 backend 為何,`window` 的 `NSWindow`。
        public static func window(_ window: Any?, of backend: any BaseAppBackend) -> NSWindow? {
            func macWindow<Backend: BackendFeatures.MacWindows>(_ backend: Backend) -> NSWindow? {
                (window as? Backend.Window).flatMap { backend.macWindow(of: $0) } as? NSWindow
            }
            let found =
                window as? NSWindow
                ?? (backend as? any BackendFeatures.MacWindows).flatMap { macWindow($0) }
                ?? NSApplication.shared.mainWindow
            return found?.isVisible == true ? found : nil
        }

        /// As a sheet of `window`. 作為 `window` 的 sheet。
        public func present(
            _ controller: NSViewController,
            over backend: any BaseAppBackend,
            window: Any?,
            shown: @escaping @MainActor (String) -> Void,
            closedByUser: @escaping @MainActor () -> Void,
            failed: @escaping @MainActor (String) -> Void
        ) {
            guard let parent = Self.window(window, of: backend) else {
                failed("the app has no window on screen")
                return
            }
            let sheet = NSWindow(contentViewController: controller)
            sheet.setContentSize(NSSize(width: 760, height: 540))
            self.sheet = sheet
            self.parent = parent
            parent.beginSheet(sheet) { _ in closedByUser() }
            Task { @MainActor in
                // The sheet animates in. / sheet 以動畫出現。
                for _ in 0..<100 where !(sheet.isVisible && parent.attachedSheet === sheet) {
                    try? await Task.sleep(nanoseconds: 50_000_000)
                }
                guard self.sheet === sheet else { return }
                if sheet.isVisible {
                    shown("a sheet of \(Int(sheet.frame.width))x\(Int(sheet.frame.height)) is on screen")
                } else {
                    failed("the sheet is not on screen after 5 s")
                }
            }
        }

        public func close(then done: @escaping @MainActor () -> Void) {
            if let sheet {
                self.sheet = nil
                parent?.endSheet(sheet)
            }
            done()
        }
    }
#elseif os(iOS) || os(visionOS)
    import UIKit

    /// Presents a system picker over whatever the window shows, and hears it
    /// swiped away; for the picker modules.
    /// 在視窗目前顯示的內容之上呈現系統選擇器，並得知它被滑掉；供選擇器模組使用。
    @MainActor
    @_spi(Backends) public final class ApplePickerPresenter: NSObject, UIAdaptivePresentationControllerDelegate {
        private weak var controller: UIViewController?
        private var closedByUser: (@MainActor () -> Void)?

        public func present(
            _ controller: UIViewController,
            over backend: any BaseAppBackend,
            window: Any?,
            shown: @escaping @MainActor (String) -> Void,
            closedByUser: @escaping @MainActor () -> Void,
            failed: @escaping @MainActor (String) -> Void
        ) {
            let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
            guard
                let window = window as? UIWindow ?? scenes.flatMap(\.windows).first(where: \.isKeyWindow),
                var top = window.rootViewController
            else {
                failed("no window to present it in")
                return
            }
            while let next = top.presentedViewController, !next.isBeingDismissed { top = next }
            // Another sheet is closing or opening; UIKit refuses to present meanwhile.
            // 另一個 sheet 正在關閉或開啟；這期間 UIKit 會拒絕呈現。
            if let coordinator = top.transitionCoordinator {
                coordinator.animate(alongsideTransition: nil) { _ in
                    MainActor.assumeIsolated {
                        self.present(
                            controller, over: backend, window: window,
                            shown: shown, closedByUser: closedByUser, failed: failed)
                    }
                }
                return
            }
            self.controller = controller
            self.closedByUser = closedByUser
            var isShown = false
            top.present(controller, animated: true) {
                guard let view = controller.viewIfLoaded, view.window != nil else { return }
                isShown = true
                shown("presented at \(Int(view.bounds.width))x\(Int(view.bounds.height)) in the window")
            }
            controller.presentationController?.delegate = self
            Task { @MainActor in
                try? await Task.sleep(nanoseconds: 15_000_000_000)
                if !isShown { failed("it never appeared") }
            }
        }

        public func presentationControllerDidDismiss(_ presentationController: UIPresentationController) {
            closedByUser?()
        }

        public func close(then done: @escaping @MainActor () -> Void) {
            guard let controller, let presenting = controller.presentingViewController,
                !controller.isBeingDismissed
            else {
                done()
                return
            }
            presenting.dismiss(animated: true) { done() }
        }
    }
#endif
