import AndroidKit
import Foundation
import SwiftJava

@_spi(Backends) import SwiftCrossUI

/// Document windows on Android (`Kotlin/DocumentWindows.kt`).
///
/// A window after the first is an activity that Back finishes, so Back asks first. The first window is not closed by
/// Back, which sends the app to the background, and nothing else on Android asks before it ends an app: the documents
/// are saved when the app leaves the screen.
///
/// Android 上的文件視窗(`Kotlin/DocumentWindows.kt`)。第一個之後的視窗是「返回」會結束的 activity,因此返回會先詢問。第一個視窗不會被返回關閉，
/// 返回只是把 app 送到背景；而 Android 上沒有其他東西會在結束 app 之前詢問：因此文件在 app 離開畫面時儲存。
extension AndroidBackend: BackendFeatures.DocumentWindows {
    public nonisolated var unsavedDocumentMark: String? { "• " }

    private static var documentWindows: JavaClass<ScuiDocumentWindows>? {
        guard let windows = try? JavaClass<ScuiDocumentWindows>() else {
            log("ScuiDocumentWindows is missing from the APK; documents are not saved in the background")
            return nil
        }
        return windows
    }

    public func setCloseRequestHandler(
        ofWindow window: Window,
        to handler: @escaping @MainActor () -> Bool,
        saveAndClose: @escaping @MainActor () -> Void
    ) {
        guard let token = window.token, let windows = Self.documentWindows else { return }
        windows.setCloseRequest(token, SwiftAction(environment: Self.env) {
            if handler() { windows.letThrough() }
        })
    }

    /// Android shows neither a file nor a mark of its own; the mark is in the title.
    /// Android 不會自行顯示檔案或標記；標記在標題裡。
    public func setDocument(ofWindow window: Window, fileURL: Foundation.URL?, hasUnsavedChanges: Bool) {}

    /// Android has no Quit; `setSuspensionHandler` runs before the system can end the app.
    /// Android 沒有「結束程式」；`setSuspensionHandler` 會在系統可以結束 app 之前執行。
    public func setQuitRequestHandler(
        _ handler: @escaping @MainActor (_ reply: @escaping @MainActor (Bool) -> Void) -> Void
    ) {}

    public func setSuspensionHandler(_ handler: @escaping @MainActor () async -> Void) {
        Self.documentWindows?.setSuspension(Self.activity, SwiftAction(environment: Self.env) {
            Task { await handler() }
        })
    }
}

/// See Kotlin/DocumentWindows.kt. 見 Kotlin/DocumentWindows.kt。
@JavaClass("dev.swiftcrossui.androidbackend.ScuiDocumentWindows")
class ScuiDocumentWindows: JavaObject {}

extension JavaClass<ScuiDocumentWindows> {
    @JavaStaticMethod
    func setCloseRequest(_ token: String, _ action: SwiftAction?)

    @JavaStaticMethod
    func letThrough()

    @JavaStaticMethod
    func setSuspension(_ activity: Activity?, _ action: SwiftAction?)
}
