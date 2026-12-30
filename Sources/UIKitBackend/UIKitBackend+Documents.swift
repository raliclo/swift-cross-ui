import UIKit
@_spi(Backends) import SwiftCrossUI

/// Document windows on iOS.
///
/// iOS puts no title bar on a window, so nothing is marked. On an iPad the user can close a window, and iOS 27 lets the
/// scene say what to ask first (`UISceneClosureConfirmation`): the system shows the question, with a Save button that
/// saves and closes. An iPhone's window cannot be closed, but iOS ends an app in the background without asking, so the
/// documents are saved when the app leaves the screen, in the time `beginBackgroundTask` gives.
///
/// iOS 上的文件視窗。iOS 的視窗沒有標題列，因此不做標記。iPad 的使用者可以關閉視窗，而 iOS 27 讓 scene 指定關閉前要問什麼
/// (`UISceneClosureConfirmation`):由系統顯示詢問，其中的 Save 按鈕會儲存並關閉。iPhone 的視窗無法關閉，但 iOS 會不詢問就結束背景中的 app,
/// 因此在 app 離開畫面時、於 `beginBackgroundTask` 給予的時間內儲存文件。
extension UIKitBackend: BackendFeatures.DocumentWindows {
    public nonisolated var unsavedDocumentMark: String? { nil }

    private final class Closing {
        let saveAndClose: @MainActor () -> Void
        init(_ saveAndClose: @escaping @MainActor () -> Void) { self.saveAndClose = saveAndClose }
    }

    private static let closings = NSMapTable<UIWindow, Closing>.weakToStrongObjects()
    private static var suspensionObserver: (any NSObjectProtocol)?

    public func setCloseRequestHandler(
        ofWindow window: Window,
        to handler: @escaping @MainActor () -> Bool,
        saveAndClose: @escaping @MainActor () -> Void
    ) {
        Self.closings.setObject(Closing(saveAndClose), forKey: window)
    }

    public func setDocument(ofWindow window: Window, fileURL: URL?, hasUnsavedChanges: Bool) {
        #if !os(tvOS) && !os(visionOS)
            guard UIApplication.shared.supportsMultipleScenes, let scene = window.windowScene else { return }
            guard hasUnsavedChanges else {
                scene.closureConfirmation = nil
                return
            }
            let name = fileURL?.lastPathComponent ?? "Untitled"
            scene.closureConfirmation = UISceneClosureConfirmation(
                title: "Save the changes to “\(name)”?",
                message: "They are lost if you do not save them.",
                actions: [
                    UIAlertAction(title: "Save", style: .default) { [weak window] _ in
                        MainActor.assumeIsolated {
                            guard let window else { return }
                            Self.closings.object(forKey: window)?.saveAndClose()
                        }
                    },
                    UIAlertAction(title: "Don’t Save", style: .destructive),
                    UIAlertAction(title: "Cancel", style: .cancel),
                ]
            )
        #endif
    }

    /// iOS has no Quit: the system ends an app it has suspended, or the user swipes it away, and neither asks.
    /// `setSuspensionHandler` runs before both.
    /// iOS 沒有「結束程式」：由系統結束已暫停的 app,或由使用者滑掉它，兩者都不詢問。`setSuspensionHandler` 會在兩者之前執行。
    public func setQuitRequestHandler(
        _ handler: @escaping @MainActor (_ reply: @escaping @MainActor (Bool) -> Void) -> Void
    ) {}

    public func setSuspensionHandler(_ handler: @escaping @MainActor () async -> Void) {
        if let observer = Self.suspensionObserver { NotificationCenter.default.removeObserver(observer) }
        Self.suspensionObserver = NotificationCenter.default.addObserver(
            forName: UIApplication.didEnterBackgroundNotification, object: nil, queue: .main
        ) { _ in
            MainActor.assumeIsolated {
                let application = UIApplication.shared
                var task = UIBackgroundTaskIdentifier.invalid
                func finish() {
                    guard task != .invalid else { return }
                    application.endBackgroundTask(task)
                    task = .invalid
                }
                task = application.beginBackgroundTask(withName: "Save documents") {
                    MainActor.assumeIsolated { finish() }
                }
                Task {
                    await handler()
                    finish()
                }
            }
        }
    }
}
