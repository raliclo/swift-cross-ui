import Foundation
@_spi(Backends) import SwiftCrossUI

/// `BackendFeatures.DocumentWindows` and the file dialogs for tests: a test presses the close button, quits, and answers
/// the dialogs.
/// 給測試用的 `BackendFeatures.DocumentWindows` 與檔案對話框：由測試按下關閉按鈕、結束程式，以及回答對話框。
extension DummyBackend: BackendFeatures.DocumentWindows, BackendFeatures.FileDialogs {
    /// What the backend was told, shared like `Alert.shown`. backend 被告知的事項，與 `Alert.shown` 一樣是共用的。
    @MainActor
    public enum Documents {
        public struct State {
            public var fileURL: URL?
            public var hasUnsavedChanges: Bool
        }

        public static var windows: [(window: Window, mayClose: @MainActor () -> Bool)] = []
        public static var states: [ObjectIdentifier: State] = [:]
        public static var quit: (@MainActor (_ reply: @escaping @MainActor (Bool) -> Void) -> Void)?
        public static var suspend: (@MainActor () async -> Void)?
        /// What the next dialogs answer; `nil` cancels, and so does having no answer left.
        /// 接下來的對話框所給的回答；`nil` 代表取消，沒有回答可用時也是。
        public static var answers: [URL?] = []
        public static var saveDialogs: [SaveDialogOptions] = []
        public static var openDialogs: [OpenDialogOptions] = []

        public static func reset() {
            windows = []
            states = [:]
            answers = []
            saveDialogs = []
            openDialogs = []
        }

        /// The user presses the window's close button. 使用者按下視窗的關閉按鈕。
        public static func pressClose(_ window: Window) {
            guard windows.first(where: { $0.window === window })?.mayClose() ?? true else { return }
            window.closeHandler?()
        }
    }

    public nonisolated var unsavedDocumentMark: String? { "*" }

    public func setCloseRequestHandler(
        ofWindow window: Window, to handler: @escaping @MainActor () -> Bool,
        saveAndClose: @escaping @MainActor () -> Void
    ) {
        Documents.windows.append((window, handler))
    }

    public func setDocument(ofWindow window: Window, fileURL: URL?, hasUnsavedChanges: Bool) {
        Documents.states[ObjectIdentifier(window)] = .init(fileURL: fileURL, hasUnsavedChanges: hasUnsavedChanges)
    }

    public func setQuitRequestHandler(
        _ handler: @escaping @MainActor (_ reply: @escaping @MainActor (Bool) -> Void) -> Void
    ) {
        Documents.quit = handler
    }

    public func setSuspensionHandler(_ handler: @escaping @MainActor () async -> Void) {
        Documents.suspend = handler
    }

    public func showOpenDialog(
        fileDialogOptions: FileDialogOptions,
        openDialogOptions: OpenDialogOptions,
        window: Window?,
        resultHandler handleResult: @escaping (DialogResult<[URL]>) -> Void
    ) {
        Documents.openDialogs.append(openDialogOptions)
        let answer = Documents.answers.isEmpty ? nil : Documents.answers.removeFirst()
        handleResult(answer.map { .success([$0]) } ?? .cancelled)
    }

    public func showSaveDialog(
        fileDialogOptions: FileDialogOptions,
        saveDialogOptions: SaveDialogOptions,
        window: Window?,
        resultHandler handleResult: @escaping (DialogResult<URL>) -> Void
    ) {
        Documents.saveDialogs.append(saveDialogOptions)
        let answer = Documents.answers.isEmpty ? nil : Documents.answers.removeFirst()
        handleResult(answer.map { .success($0) } ?? .cancelled)
    }
}
