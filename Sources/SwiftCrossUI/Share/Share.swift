import Foundation

/// One thing to share. 要分享的一樣東西。
public enum ShareItem: Hashable, Sendable {
    /// A web link, or -- when it is a file URL -- a file.
    /// 網頁連結；若是 file URL 則為檔案。
    case url(URL)
    /// Text. 文字。
    case text(String)

    /// Whether this is a file. 是否為檔案。
    public var isFile: Bool {
        if case .url(let url) = self { return url.isFileURL }
        return false
    }
}

/// A type ``ShareLink`` and ``ShareAction`` can share: `URL` and `String`.
///
/// SwiftUI asks for `Transferable`, which exists only on Apple platforms.
///
/// ``ShareLink`` 與 ``ShareAction`` 能分享的型別:`URL` 與 `String`。SwiftUI 要求的是 `Transferable`,它只存在於
/// Apple 平台。
public protocol Shareable {
    var shareItem: ShareItem { get }
}

extension URL: Shareable {
    public var shareItem: ShareItem { .url(self) }
}

extension String: Shareable {
    public var shareItem: ShareItem { .text(self) }
}

extension ShareItem: Shareable {
    public var shareItem: ShareItem { self }
}

/// What a backend's share sheet is opened with. 開啟 backend 分享表單時帶的內容。
public struct ShareRequest: Equatable, Sendable {
    public var items: [ShareItem]
    /// For targets that have one, such as mail. 供有主旨的目標使用，例如郵件。
    public var subject: String?
    /// Text to go with the items. 與項目一起送出的文字。
    public var message: String?

    public init(items: [ShareItem], subject: String? = nil, message: String? = nil) {
        self.items = items
        self.subject = subject
        self.message = message
    }

    /// The message and every text item, a line each; `nil` when there is none.
    /// 訊息與每個文字項目，各佔一行；都沒有時為 `nil`。
    @_spi(Backends)
    public var text: String? {
        let texts = [message].compactMap { $0 } + items.compactMap { item in
            if case .text(let text) = item { text } else { nil }
        }
        return texts.isEmpty ? nil : texts.joined(separator: "\n")
    }

    /// The items that are links and not files. 是連結而非檔案的項目。
    @_spi(Backends)
    public var links: [URL] {
        items.compactMap { item in
            if case .url(let url) = item, !url.isFileURL { url } else { nil }
        }
    }

    @_spi(Backends)
    public var files: [URL] {
        items.compactMap { item in
            if case .url(let url) = item, url.isFileURL { url } else { nil }
        }
    }

    /// A title for systems that show one: the subject, else the first item.
    /// 給會顯示標題的系統：主旨，否則為第一個項目。
    @_spi(Backends)
    public var title: String {
        if let subject, !subject.isEmpty { return subject }
        switch items.first {
            case .url(let url): return url.isFileURL ? url.lastPathComponent : url.absoluteString
            case .text(let text): return String(text.prefix(80))
            case nil: return ""
        }
    }
}

/// How a share sheet ended. 分享表單如何結束。
public enum ShareResult: Equatable, Sendable {
    /// A target was chosen; its name, where the system says it.
    /// 選了一個目標；系統有說時為其名稱。
    case completed(target: String?)
    /// Closed without choosing one. 未選擇就關閉。
    case cancelled
    /// Closed, and the system does not say whether a target was chosen. Android
    /// always answers this. 已關閉，而系統不說是否選了目標。Android 一律如此回答。
    case closed
}

/// A share sheet that is on screen. 已在畫面上的分享表單。
@MainActor
public struct SharePresentation {
    /// The system's service, e.g. "UIActivityViewController". 系統的服務。
    public let service: String
    /// How it is known that the sheet appeared and took the items.
    /// 如何得知表單出現了，而且取走了項目。
    public let evidence: String
    /// The items as the system received them. 系統所收到的項目。
    public let items: [String]
    /// The targets offered, where the system says. 提供的目標；系統有說時才有。
    public let targets: [String]
    /// Closes the sheet. 關閉表單。
    public let dismiss: @MainActor () -> Void

    @_spi(Backends)
    public init(
        service: String,
        evidence: String,
        items: [String],
        targets: [String] = [],
        dismiss: @escaping @MainActor () -> Void
    ) {
        self.service = service
        self.evidence = evidence
        self.items = items
        self.targets = targets
        self.dismiss = dismiss
    }
}

/// Why nothing was shared. 沒有分享的原因。
public enum ShareError: Error, Equatable, CustomStringConvertible {
    /// There was nothing in the request. 要求裡沒有東西。
    case nothingToShare
    /// A file to share does not exist or cannot be read. 要分享的檔案不存在或無法讀取。
    case unreadableFile(URL)
    /// The operating system has no share service, and what it answered when
    /// asked. 作業系統沒有分享服務，以及詢問時它的回答。
    case unavailable(service: String, answer: String)
    /// The share service failed. 分享服務失敗。
    case failed(service: String, answer: String)
    /// The backend in use has no share sheet: only backends outside the
    /// shipped five (Curses, LVGL, Qt) say this.
    /// 使用中的 backend 沒有分享表單：只有已發布的五個以外的 backend 會如此回報。
    case unsupported(backend: String)

    public var description: String {
        switch self {
            case .nothingToShare: "nothing to share"
            case .unreadableFile(let url): "cannot read \(url.path) to share it"
            case .unavailable(let service, let answer): "no share service -- \(service): \(answer)"
            case .failed(let service, let answer): "sharing failed -- \(service): \(answer)"
            case .unsupported(let backend): "\(backend) has no share sheet"
        }
    }
}

/// What happens to a share sheet, for ``View/onShareEvent(perform:)``.
/// 分享表單發生的事，供 ``View/onShareEvent(perform:)`` 使用。
public enum ShareEvent {
    case presented(SharePresentation)
    case finished(Result<ShareResult, ShareError>)
}

/// Opens the operating system's share sheet; see ``EnvironmentValues/share``.
/// 開啟作業系統的分享表單；見 ``EnvironmentValues/share``。
@MainActor
public struct ShareAction {
    let backend: any BaseAppBackend
    let window: Any?

    /// Shares `items` and returns how the sheet ended. Cancelling the task
    /// closes the sheet.
    ///
    /// - Parameters:
    ///   - items: What to share: `URL`s (a file URL shares the file) and `String`s.
    ///   - subject: For targets that have one, such as mail.
    ///   - message: Text to go with the items.
    ///   - onPresented: Called when the sheet is on screen.
    ///
    /// 分享 `items`,回傳表單如何結束。取消 task 會關閉表單。`onPresented` 在表單出現於畫面上時呼叫。
    @discardableResult
    public func callAsFunction(
        _ items: any Shareable...,
        subject: String? = nil,
        message: String? = nil,
        onPresented: (@MainActor (SharePresentation) -> Void)? = nil
    ) async throws -> ShareResult {
        try await self(
            items: items, subject: subject, message: message, onPresented: onPresented)
    }

    /// The same, for items in an array. 同上，項目以陣列給定。
    @discardableResult
    public func callAsFunction(
        items: [any Shareable],
        subject: String? = nil,
        message: String? = nil,
        onPresented: (@MainActor (SharePresentation) -> Void)? = nil
    ) async throws -> ShareResult {
        let request = ShareRequest(
            items: items.map(\.shareItem), subject: subject, message: message)
        let sheet = OpenShareSheet()
        return try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { continuation in
                present(request, anchor: nil) { event in
                    switch event {
                        case .presented(let presentation):
                            sheet.dismiss = presentation.dismiss
                            onPresented?(presentation)
                            if sheet.isCancelled { presentation.dismiss() }
                        case .finished(let result):
                            sheet.dismiss = nil
                            continuation.resume(with: result)
                    }
                }
            }
        } onCancel: {
            Task { @MainActor in
                sheet.isCancelled = true
                sheet.dismiss?()
            }
        }
    }

    /// `anchor` is the widget the sheet points at, where it points at one.
    /// `anchor` 是表單所指向的 widget(會指向某物的平台才使用)。
    func present(
        _ request: ShareRequest,
        anchor: Any?,
        onEvent: @escaping @MainActor (ShareEvent) -> Void
    ) {
        guard !request.items.isEmpty else {
            onEvent(.finished(.failure(.nothingToShare)))
            return
        }
        // Checked here, once for every system: each reacts differently to a missing file,
        // and some show a sheet that then fails in the target.
        // 在這裡為每個系統統一檢查：各系統對不存在的檔案反應不同，有些會先顯示表單，再於目標中失敗。
        for file in request.files where !FileManager.default.isReadableFile(atPath: file.path) {
            onEvent(.finished(.failure(.unreadableFile(file))))
            return
        }
        guard let backend = backend as? any BackendFeatures.ShareSheets else {
            logger.warnOnce("\(type(of: backend)) has no share sheet")
            onEvent(.finished(.failure(.unsupported(backend: "\(type(of: backend))"))))
            return
        }
        func present<Backend: BackendFeatures.ShareSheets>(_ backend: Backend) {
            backend.presentShareSheet(
                request,
                relativeTo: anchor as? Backend.Widget,
                window: window as? Backend.Window,
                onPresented: { onEvent(.presented($0)) },
                onFinished: { onEvent(.finished($0)) }
            )
        }
        present(backend)
    }
}

@MainActor
private final class OpenShareSheet {
    var dismiss: (@MainActor () -> Void)?
    var isCancelled = false
    nonisolated init() {}
}

private struct ShareObserverKey: EnvironmentKey {
    static var defaultValue: (@MainActor (ShareEvent) -> Void)? { nil }
}

extension EnvironmentValues {
    /// Opens the operating system's share sheet from code; ``ShareLink`` is the
    /// button that does it.
    ///
    /// ```swift
    /// @Environment(\.share) var share
    /// ...
    /// let result = try await share(url, subject: "Report")
    /// ```
    ///
    /// | OS | Service |
    /// | --- | --- |
    /// | iOS | `UIActivityViewController` |
    /// | macOS (AppKit and GTK) | `NSSharingServicePicker` |
    /// | Android | `Intent.createChooser(ACTION_SEND)`, a file through `FileProvider` with a read grant |
    /// | Windows (WinUI and GTK) | `DataTransferManager` |
    /// | Linux (GTK) | a sheet of the session's own targets: copy, mail, the apps that open the item |
    ///
    /// 從程式碼開啟作業系統的分享表單;``ShareLink`` 是做這件事的按鈕。各系統的服務見上表。Linux 沒有分享服務，因此表單
    /// 列出該工作階段自己的目標：複製、郵件、能開啟該項目的 app。
    @MainActor
    public var share: ShareAction {
        ShareAction(backend: backend, window: window)
    }

    var shareObserver: (@MainActor (ShareEvent) -> Void)? {
        get { self[ShareObserverKey.self] }
        set { self[ShareObserverKey.self] = newValue }
    }
}

extension View {
    /// Calls `action` when a ``ShareLink`` inside this view opens its sheet and
    /// when the sheet ends. Not in SwiftUI, whose `ShareLink` says neither.
    /// 此 view 內的 ``ShareLink`` 開啟表單與表單結束時呼叫 `action`。SwiftUI 沒有這個，它的 `ShareLink` 兩者都不說。
    public func onShareEvent(
        perform action: @escaping @MainActor (ShareEvent) -> Void
    ) -> some View {
        environment(\.shareObserver, action)
    }
}
