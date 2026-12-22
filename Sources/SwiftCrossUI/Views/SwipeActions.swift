/// One piece of the content given to
/// ``View/swipeActions(edge:allowsFullSwipe:content:)``, as found by walking it.
///
/// Swipe actions are drawn by the platform (UIKit, AppKit) or by SwiftCrossUI's
/// own strip of buttons, so the content is read rather than rendered: a
/// ``Button`` gives its action, role and label, a ``Label`` its title and symbol.
///
/// - Warning: This is an implementation detail and is subject to be changed or
///   removed at any time.
///
/// 交給 ``View/swipeActions(edge:allowsFullSwipe:content:)`` 的內容中的一個片段，由走訪取得。滑動動作由平台
/// (UIKit、AppKit)或 SwiftCrossUI 自己的按鈕條繪製，所以內容是被讀取而不是被渲染的：``Button`` 提供動作、role 與
/// label,``Label`` 提供標題與符號。
public struct SwipeActionElement {
    indirect enum Kind {
        case text(String)
        case symbol(SystemSymbol)
        case button(
            label: [SwipeActionElement],
            role: ButtonRole?,
            action: @MainActor @Sendable () -> Void
        )
        case modifiedEnvironment(
            [SwipeActionElement],
            (EnvironmentValues) -> EnvironmentValues
        )
    }

    var kind: Kind

    init(_ kind: Kind) {
        self.kind = kind
    }

    /// The buttons in `elements`, in order, with the tint and the enabled state
    /// their environment gives them. Anything that is not a button is skipped, as
    /// SwiftUI does.
    /// `elements` 中的按鈕，依序排列，並帶有其環境所給的 tint 與啟用狀態。不是按鈕的東西會被略過，與 SwiftUI 相同。
    @MainActor
    static func resolve(
        _ elements: [SwipeActionElement],
        in environment: EnvironmentValues
    ) -> [ResolvedSwipeAction] {
        elements.flatMap { element -> [ResolvedSwipeAction] in
            switch element.kind {
                case .text, .symbol:
                    return []
                case .modifiedEnvironment(let inner, let modification):
                    return resolve(inner, in: modification(environment))
                case .button(let label, let role, let action):
                    var title = ""
                    var symbol: SystemSymbol?
                    collectLabel(label, title: &title, symbol: &symbol)
                    return [
                        ResolvedSwipeAction(
                            title: title,
                            symbol: symbol,
                            role: role,
                            environment: environment,
                            action: action
                        )
                    ]
            }
        }
    }

    private static func collectLabel(
        _ elements: [SwipeActionElement],
        title: inout String,
        symbol: inout SystemSymbol?
    ) {
        for element in elements {
            switch element.kind {
                case .text(let string):
                    title += title.isEmpty ? string : " " + string
                case .symbol(let found):
                    symbol = symbol ?? found
                case .modifiedEnvironment(let inner, _):
                    collectLabel(inner, title: &title, symbol: &symbol)
                case .button:
                    break
            }
        }
    }
}

/// One button revealed by swiping a list row.
/// 滑動一個清單列所露出的一個按鈕。
public struct ResolvedSwipeAction: Sendable {
    /// The label's text. Empty when the label is only a symbol.
    /// label 的文字。label 只有符號時為空字串。
    public var title: String
    /// The label's symbol, when it has one. / label 的符號(如果有)。
    public var symbol: SystemSymbol?
    public var role: ButtonRole?
    /// The button's colour: the ``View/tint(_:)`` around it, else red for a
    /// destructive button and grey for any other -- SwiftUI's defaults. A disabled
    /// button is grey.
    /// 按鈕的顏色：外圍的 ``View/tint(_:)``;沒有時，destructive 為紅色、其餘為灰色——SwiftUI 的預設。停用的按鈕為灰色。
    public var fill: Color.Resolved
    /// Whether the button does anything when it is chosen. / 按鈕被選中時是否有作用。
    public var isEnabled: Bool

    private var action: @MainActor @Sendable () -> Void

    @MainActor
    init(
        title: String,
        symbol: SystemSymbol?,
        role: ButtonRole?,
        environment: EnvironmentValues,
        action: @escaping @MainActor @Sendable () -> Void
    ) {
        self.title = title
        self.symbol = symbol
        self.role = role
        isEnabled = environment.isEnabled
        let color: Color =
            environment.isEnabled
            ? environment.tint ?? (role == .destructive ? .red : .gray) : .gray
        fill = color.resolve(in: environment)
        self.action = action
    }

    /// Runs the button's action, unless the button is disabled.
    /// 執行按鈕的動作，除非按鈕被停用。
    @MainActor
    public func perform() {
        guard isEnabled else { return }
        action()
    }
}

/// What one ``View/swipeActions(edge:allowsFullSwipe:content:)`` asked for.
/// 一次 ``View/swipeActions(edge:allowsFullSwipe:content:)`` 所要求的內容。
public struct SwipeActionGroup: Sendable {
    public var edge: HorizontalEdge
    public var allowsFullSwipe: Bool
    public var actions: [ResolvedSwipeAction]
}

/// The swipe actions of one edge of one row.
/// 某一列某一側的滑動動作。
public struct SwipeActionsConfiguration: Sendable {
    /// In the order they were declared; the first sits at the row's outer edge.
    /// 依宣告順序；第一個位於列的最外側。
    public var actions: [ResolvedSwipeAction]
    /// Whether swiping all the way across performs the first action.
    /// 一路滑到底是否執行第一個動作。
    public var allowsFullSwipe: Bool

    /// The actions `groups` put on `edge`, or `nil` when there are none. Two
    /// modifiers on the same edge add up, and the first decides about full swipes.
    /// `groups` 放在 `edge` 上的動作，沒有時為 `nil`。同一側的兩個 modifier 會相加，由第一個決定是否允許滑到底。
    public init?(_ groups: [SwipeActionGroup], edge: HorizontalEdge) {
        let groups = groups.filter { $0.edge == edge }
        let actions = groups.flatMap(\.actions)
        guard let first = groups.first, !actions.isEmpty else { return nil }
        self.actions = actions
        self.allowsFullSwipe = first.allowsFullSwipe
    }
}

extension View {
    /// Adds buttons that are revealed by swiping this ``List`` row sideways.
    ///
    /// ```swift
    /// List(messages, selection: $selection) { message in
    ///     Text(message.subject)
    ///         .swipeActions {
    ///             Button("Delete", role: .destructive) { delete(message) }
    ///             Button("Flag") { flag(message) }.tint(.orange)
    ///         }
    ///         .swipeActions(edge: .leading, allowsFullSwipe: false) {
    ///             Button("Pin") { pin(message) }.tint(.blue)
    ///         }
    /// }
    /// ```
    ///
    /// The first button sits at the row's outer edge. A button's colour is its
    /// ``View/tint(_:)``, else red for ``ButtonRole/destructive`` and grey
    /// otherwise. Apply the modifier to the row's content inside a ``List``;
    /// elsewhere it does nothing, as in SwiftUI.
    ///
    /// iOS and macOS show the platform's own row actions. On GTK, Windows and
    /// Android, whose lists have none, the row is dragged with a finger or the
    /// mouse and the buttons are drawn by SwiftCrossUI.
    ///
    /// 為這個 ``List`` 列加上「往旁邊滑動時露出」的按鈕。
    ///
    /// 第一個按鈕位於列的最外側。按鈕的顏色是它的 ``View/tint(_:)``;沒有時,``ButtonRole/destructive`` 為紅色、其餘為灰色。
    /// 請套用在 ``List`` 中的列內容上；用在別處沒有作用，與 SwiftUI 相同。
    ///
    /// iOS 與 macOS 顯示平台自己的列動作。GTK、Windows 與 Android 的清單沒有這種功能，由手指或滑鼠拖動該列，按鈕由
    /// SwiftCrossUI 繪製。
    ///
    /// - Parameters:
    ///   - edge: The edge of the row the buttons are on.
    ///   - allowsFullSwipe: Whether swiping all the way across performs the first
    ///     button's action.
    ///   - content: The buttons.
    public func swipeActions<T: View>(
        edge: HorizontalEdge = .trailing,
        allowsFullSwipe: Bool = true,
        @ViewBuilder content: () -> T
    ) -> some View {
        let elements = content()._asSwipeActions
        return PreferenceModifier(self) { preferences, environment in
            preferences.with(
                \.swipeActions,
                preferences.swipeActions + [
                    SwipeActionGroup(
                        edge: edge,
                        allowsFullSwipe: allowsFullSwipe,
                        actions: SwipeActionElement.resolve(elements, in: environment)
                    )
                ]
            )
        }
    }
}
