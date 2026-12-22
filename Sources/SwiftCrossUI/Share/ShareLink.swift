import Foundation

/// A button that opens the operating system's share sheet with an item, as
/// SwiftUI's `ShareLink`.
///
/// ```swift
/// ShareLink(item: URL(string: "https://example.com")!)
/// ShareLink("Export", item: fileURL, subject: Text("Report"))
/// ```
///
/// The items are `URL`s -- a file URL shares the file -- and `String`s. What
/// opens on each system is in the table at ``EnvironmentValues/share``.
/// ``View/onShareEvent(perform:)`` hears the sheet open and end.
///
/// Different from SwiftUI: no `Transferable` items and no `SharePreview`, and
/// the default label is the words "Share…" without the system's icon, because
/// the symbol table (`testapp/plan/symbol-table-v1.md`) has none that every
/// backend can draw.
///
/// 以一個項目開啟作業系統分享表單的按鈕，與 SwiftUI 的 `ShareLink` 相同。項目是 `URL`(file URL 會分享該檔案)與
/// `String`。各系統開啟的是什麼，見 ``EnvironmentValues/share`` 的表。``View/onShareEvent(perform:)`` 會得知表單開啟與
/// 結束。與 SwiftUI 不同：沒有 `Transferable` 項目與 `SharePreview`,而且預設標籤只有「Share…」文字、沒有系統圖示，因為
/// 符號表裡沒有每個 backend 都能畫的分享圖示。
public struct ShareLink<Label: View>: View {
    @Environment(\.share) private var share
    @Environment(\.shareObserver) private var observer
    @State private var anchor = ShareAnchor()

    private let request: ShareRequest
    private let label: Label

    /// Shares `item`; the label is any view. 分享 `item`;標籤是任意 view。
    public init(
        item: some Shareable,
        subject: Text? = nil,
        message: Text? = nil,
        @ViewBuilder label: () -> Label
    ) {
        self.init(items: [item], subject: subject, message: message, label: label)
    }

    /// Shares every element of `items`. 分享 `items` 的每個元素。
    public init<Items: Collection>(
        items: Items,
        subject: Text? = nil,
        message: Text? = nil,
        @ViewBuilder label: () -> Label
    ) where Items.Element: Shareable {
        self.init(items.map(\.shareItem), subject, message, label: label())
    }

    private init(_ items: [ShareItem], _ subject: Text?, _ message: Text?, label: Label) {
        self.request = ShareRequest(
            items: items, subject: subject?.string, message: message?.string)
        self.label = label
    }

    public var body: some View {
        // Locals, because Button's action is @Sendable and `self` is not.
        // 用區域變數，因為 Button 的動作是 @Sendable,而 `self` 不是。
        let (share, observer) = (UncheckedSendable(wrappedValue: self.share), self.observer)
        let (anchor, request, label) = (self.anchor, self.request, self.label)
        return InspectView(
            child: Button {
                share.wrappedValue.present(request, anchor: anchor.widget) { event in
                    if case .finished(.failure(let error)) = event {
                        logger.error("ShareLink: \(error)")
                    }
                    observer?(event)
                }
            } label: {
                label
            },
            inspectionPoints: .afterUpdate,
            action: { (widget: Any) in anchor.widget = widget }
        )
    }
}

/// The link's widget, which a popover sheet (macOS, iPad) points at.
/// 連結的 widget,popover 形式的表單(macOS、iPad)會指向它。
@MainActor
final class ShareAnchor: ObservableObject {
    var widget: Any?
    nonisolated init() {}
}

/// The label of a ``ShareLink`` that was given none. 未指定標籤之 ``ShareLink`` 的標籤。
public struct DefaultShareLinkLabel: View {
    let title: Text

    public var body: some View { title }
}

extension ShareLink where Label == DefaultShareLinkLabel {
    /// Shares `item` from a button titled "Share…". 以標題為「Share…」的按鈕分享 `item`。
    public init(item: some Shareable, subject: Text? = nil, message: Text? = nil) {
        self.init(Text("Share…"), item: item, subject: subject, message: message)
    }

    /// Shares `items` from a button titled "Share…". 以標題為「Share…」的按鈕分享 `items`。
    public init<Items: Collection>(
        items: Items, subject: Text? = nil, message: Text? = nil
    ) where Items.Element: Shareable {
        self.init(Text("Share…"), items: items, subject: subject, message: message)
    }

    public init(
        _ title: String, item: some Shareable, subject: Text? = nil, message: Text? = nil
    ) {
        self.init(Text(title), item: item, subject: subject, message: message)
    }

    public init(
        _ title: Text, item: some Shareable, subject: Text? = nil, message: Text? = nil
    ) {
        self.init([item.shareItem], subject, message, label: DefaultShareLinkLabel(title: title))
    }

    public init<Items: Collection>(
        _ title: String, items: Items, subject: Text? = nil, message: Text? = nil
    ) where Items.Element: Shareable {
        self.init(Text(title), items: items, subject: subject, message: message)
    }

    public init<Items: Collection>(
        _ title: Text, items: Items, subject: Text? = nil, message: Text? = nil
    ) where Items.Element: Shareable {
        self.init(
            items.map(\.shareItem), subject, message, label: DefaultShareLinkLabel(title: title))
    }
}
