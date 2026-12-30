/// What an element is and how it behaves, for a screen reader: SwiftUI's `AccessibilityTraits`.
///
/// Each platform has its own words for these. A backend maps a trait to a role, a state or a flag of its accessibility
/// API; `BackendFeatures.AccessibilityElements` says where each one goes.
///
/// 對螢幕閱讀器而言，一個元素是什麼、如何運作：即 SwiftUI 的 `AccessibilityTraits`。各平台有自己的說法；backend 把特徵對應到其無障礙 API 的角色、狀態或
/// 旗標，對應位置見 `BackendFeatures.AccessibilityElements`。
public struct AccessibilityTraits: OptionSet, Sendable, Hashable {
    public let rawValue: UInt32

    public init(rawValue: UInt32) {
        self.rawValue = rawValue
    }

    /// The element is a button. 這個元素是按鈕。
    public static let isButton = AccessibilityTraits(rawValue: 1 << 0)
    /// The element is a header that divides content into sections. 這個元素是把內容分段的標題。
    public static let isHeader = AccessibilityTraits(rawValue: 1 << 1)
    /// The element is currently selected. 這個元素目前被選取。
    public static let isSelected = AccessibilityTraits(rawValue: 1 << 2)
    /// The element is a link. 這個元素是連結。
    public static let isLink = AccessibilityTraits(rawValue: 1 << 3)
    /// The element is a search field. 這個元素是搜尋欄位。
    public static let isSearchField = AccessibilityTraits(rawValue: 1 << 4)
    /// The element is an image. 這個元素是圖片。
    public static let isImage = AccessibilityTraits(rawValue: 1 << 5)
    /// The element plays its own sound when activated. 這個元素啟動時會播放自己的聲音。
    public static let playsSound = AccessibilityTraits(rawValue: 1 << 6)
    /// The element is a key of a keyboard. 這個元素是鍵盤上的按鍵。
    public static let isKeyboardKey = AccessibilityTraits(rawValue: 1 << 7)
    /// The element is text that cannot change. 這個元素是不會改變的文字。
    public static let isStaticText = AccessibilityTraits(rawValue: 1 << 8)
    /// The element sums up the app's state when it starts. 這個元素在 app 啟動時提供其狀態的摘要。
    public static let isSummaryElement = AccessibilityTraits(rawValue: 1 << 9)
    /// The element changes its label or value often. 這個元素經常改變標籤或值。
    public static let updatesFrequently = AccessibilityTraits(rawValue: 1 << 10)
    /// The element starts a media session when activated. 這個元素啟動時會開始媒體播放。
    public static let startsMediaSession = AccessibilityTraits(rawValue: 1 << 11)
    /// The element takes touches directly while a screen reader runs. 螢幕閱讀器執行時，這個元素仍直接接收觸控。
    public static let allowsDirectInteraction = AccessibilityTraits(rawValue: 1 << 12)
    /// The element turns the page when it has been read. 這個元素讀完時會翻頁。
    public static let causesPageTurn = AccessibilityTraits(rawValue: 1 << 13)
    /// What is outside the element cannot be reached while it is shown. 這個元素顯示時，其外的內容無法抵達。
    public static let isModal = AccessibilityTraits(rawValue: 1 << 14)
    /// The element is a toggle. 這個元素是開關。
    public static let isToggle = AccessibilityTraits(rawValue: 1 << 15)
    /// The element is a tab bar. 這個元素是分頁列。
    public static let isTabBar = AccessibilityTraits(rawValue: 1 << 16)
}

/// The level of a heading, `h1` being the highest: SwiftUI's `AccessibilityHeadingLevel`.
/// 標題的層級,`h1` 最高：即 SwiftUI 的 `AccessibilityHeadingLevel`。
public enum AccessibilityHeadingLevel: UInt, Sendable, Hashable {
    /// A heading without a level. 沒有層級的標題。
    case unspecified
    case h1
    case h2
    case h3
    case h4
    case h5
    case h6
}

/// What an accessibility element does with the elements inside it: SwiftUI's `AccessibilityChildBehavior`.
/// 一個無障礙元素如何處理其中的元素：即 SwiftUI 的 `AccessibilityChildBehavior`。
public struct AccessibilityChildBehavior: Hashable, Sendable {
    private var name: String

    /// The children are not elements, and nothing of them is used. 子元件不是元素，也不使用它們的任何內容。
    public static let ignore = AccessibilityChildBehavior(name: "ignore")
    /// The children stay elements of their own, inside this one. 子元件仍是各自的元素，位於這個元素之內。
    public static let contain = AccessibilityChildBehavior(name: "contain")
    /// The children become one element: their labels are joined with commas, their buttons are its named actions, and
    /// activating it presses the first button, whose label it also has.
    /// 子元件合為一個元素：標籤以逗號串接，其中的按鈕成為它的具名動作；啟動它會按下第一個按鈕，標籤也包含該按鈕的標籤。
    public static let combine = AccessibilityChildBehavior(name: "combine")
}

/// Which action of an element: SwiftUI's `AccessibilityActionKind`.
///
/// SwiftUI has `magicTap` on iOS only, and `delete` and `showMenu` on macOS only. Here every backend offers all of
/// them: one without a gesture for a kind lists the action by its name.
///
/// 元素的哪一個動作：即 SwiftUI 的 `AccessibilityActionKind`。SwiftUI 的 `magicTap` 只在 iOS,`delete` 與 `showMenu` 只在 macOS;此處每個
/// backend 都提供全部：沒有對應手勢的 backend 以名稱列出該動作。
public struct AccessibilityActionKind: Hashable, Sendable {
    /// What a list of actions shows for it. 動作清單中顯示的文字。
    public let name: String
    /// Whether the app chose the name, `init(named:)`. 名稱是否由 app 指定，即 `init(named:)`。
    public let isNamed: Bool

    private init(name: String, isNamed: Bool) {
        self.name = name
        self.isNamed = isNamed
    }

    /// What activating the element does. 啟動該元素時的動作。
    public static let `default` = AccessibilityActionKind(name: "Activate", isNamed: false)
    /// Leaves or closes what is shown. 離開或關閉目前顯示的內容。
    public static let escape = AccessibilityActionKind(name: "Dismiss", isNamed: false)
    /// The app's most important action. app 最重要的動作。
    public static let magicTap = AccessibilityActionKind(name: "Magic Tap", isNamed: false)
    /// Deletes the element. 刪除該元素。
    public static let delete = AccessibilityActionKind(name: "Delete", isNamed: false)
    /// Shows the element's menu. 顯示該元素的選單。
    public static let showMenu = AccessibilityActionKind(name: "Show Menu", isNamed: false)

    /// An action with a name of its own. 具有自訂名稱的動作。
    public init(named name: Text) {
        self.init(name: name.string, isNamed: true)
    }
}

/// Which way an adjustable element is moved: SwiftUI's `AccessibilityAdjustmentDirection`.
/// 可調整的元素往哪個方向調整：即 SwiftUI 的 `AccessibilityAdjustmentDirection`。
public enum AccessibilityAdjustmentDirection: Sendable, Hashable {
    case increment
    case decrement
}
