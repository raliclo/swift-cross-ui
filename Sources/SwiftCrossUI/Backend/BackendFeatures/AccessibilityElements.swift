extension BackendFeatures {
    /// Elements of the accessibility tree that a view describes itself: traits, a heading level, what becomes of its
    /// children, actions and rotors.
    ///
    /// **The element is a widget of its own around the view.** On AppKit, WinUI and UIKit the widget of a text or a
    /// container cannot be given another role or other actions; a widget the backend made for this purpose can. The
    /// views in it are read for what the app did not say -- label, value, hint, whether it is a button -- and are taken out
    /// of the tree, unless ``AccessibilityElementProperties/keepsChildren(count:)`` says they stay.
    ///
    /// Where each part goes / 各部分的對應位置:
    ///
    /// | | AppKit | UIKit | Android | GTK (AT-SPI) | UI Automation (WinUI) |
    /// | --- | --- | --- | --- | --- | --- |
    /// | role | `accessibilityRole` | `accessibilityTraits` | `className`, `isHeading` | `accessible-role` | ControlType |
    /// | level | `AXValue` of an `AXHeading` | heading level in the label | role description | `LEVEL` | HeadingLevel |
    /// | selected | `isAccessibilitySelected` | `.selected` | `isSelected` | `SELECTED` | SelectionItem |
    /// | modal | `isAccessibilityModal` | `accessibilityViewIsModal` | the rest leaves the tree | `MODAL` | IsDialog |
    /// | default action | press | `accessibilityActivate` | `ACTION_CLICK` | an action | Invoke |
    /// | named action | custom action | custom action | custom action | an action | a button inside |
    /// | adjust | increment, decrement | the same | scroll forward, backward | two actions | two buttons inside |
    /// | rotor | custom rotor | custom rotor | two actions, accessibility focus | two actions, focus | two buttons inside, focus |
    ///
    /// Where there is no rotor an app can make, each one is two actions, "Flagged: next" and "Flagged: previous", which take
    /// the screen reader to the entry; see ``AccessibilityRotorActions``.
    /// 在沒有 app 可自訂的 rotor 的平台上，每個 rotor 是兩個動作,「Flagged: next」與「Flagged: previous」,把螢幕閱讀器帶到那一站；見 ``AccessibilityRotorActions``。
    ///
    /// GTK reaches AT-SPI by itself. On macOS and Windows it needs AccessKit, which the usual builds leave out; there
    /// GtkBackend shows its own tree to NSAccessibility (as AppKit's column) and UI Automation.
    /// GTK 本身即可觸及 AT-SPI。在 macOS 與 Windows 上它需要 AccessKit,而常見的建置並未包含；此時 GtkBackend 自行把樹呈現給 NSAccessibility(同 AppKit 欄)與 UI Automation。
    ///
    /// Conformance-checked like ``Accessibility``; all five shipped backends conform.
    ///
    /// view 自行描述的無障礙樹元素：特徵、標題層級、子元件的處理方式、動作與 rotor。**元素是包在 view 外的一個獨立 widget。**在 AppKit、WinUI 與 UIKit 上，文字
    /// 或容器的 widget 無法換成別的角色或動作；backend 為此建立的 widget 可以。app 沒有說明的部分(標籤、值、提示、是否為按鈕)從其中的 view 讀出，而那些
    /// view 會離開樹，除非 ``AccessibilityElementProperties/keepsChildren(count:)`` 說要留下。與 ``Accessibility`` 相同，以 conformance 檢查;
    /// 五個已發布的 backend 全都 conform。
    @MainActor
    public protocol AccessibilityElements: Accessibility {
        /// A widget that holds `child` at its origin and is an accessibility element; `child` itself when it is one already,
        /// so a chain of modifiers makes one element.
        /// 一個在原點放置 `child`、且本身是無障礙元素的 widget;`child` 已經是時就回傳它本身，因此一串 modifier 只產生一個元素。
        func createAccessibilityElement(wrapping child: Widget) -> Widget

        /// Describes an element made by ``createAccessibilityElement(wrapping:)``. Called on every commit, since the actions
        /// are new closures each time. 描述由 ``createAccessibilityElement(wrapping:)`` 建立的元素。每次 commit 都會呼叫，因為動作每次都是新的 closure。
        func updateAccessibilityElement(_ element: Widget, to properties: AccessibilityElementProperties)
    }
}

/// Everything the modifiers around one view say about its accessibility element.
/// 一個 view 外的各個 modifier 對其無障礙元素所說的一切。
public struct AccessibilityElementProperties: Sendable {
    public struct Action: Sendable {
        public var kind: AccessibilityActionKind
        public var perform: @MainActor @Sendable () -> Void
    }

    public struct Rotor: Sendable {
        public struct Entry: Sendable {
            public var label: String
            /// The widget to go to, brought on screen first; `nil` when it is not there. 要前往的 widget,會先讓它出現在畫面上；不存在時為 `nil`。
            public var target: @MainActor @Sendable () -> AnyWidget?
        }

        /// Empty for a system rotor. 系統 rotor 則為空字串。
        public var label: String
        public var system: AccessibilitySystemRotor?
        public var entries: [Entry]

        var name: String { system?.name ?? label }
    }

    public var addedTraits: AccessibilityTraits = []
    public var removedTraits: AccessibilityTraits = []
    public var headingLevel: AccessibilityHeadingLevel?
    public var childBehavior: AccessibilityChildBehavior?
    public var actions: [Action] = []
    public var adjust: (@MainActor @Sendable (AccessibilityAdjustmentDirection) -> Void)?
    public var rotors: [Rotor] = []

    public init() {}

    /// The traits of the element, given those its content has on its own. With a default action and nothing else to be, it
    /// is a button, as SwiftUI's is. As in SwiftUI too, a heading level alone does not make a header.
    /// 元素的特徵，`base` 為其內容本來就有的特徵。有預設動作而沒有其他角色時就是按鈕，與 SwiftUI 相同。標題層級本身不會使它成為標題，也與 SwiftUI 相同。
    public func traits(base: AccessibilityTraits) -> AccessibilityTraits {
        var traits = base.union(addedTraits)
        let roles: AccessibilityTraits = [
            .isHeader, .isLink, .isSearchField, .isImage, .isKeyboardKey, .isToggle, .isTabBar,
        ]
        if action(.default) != nil, traits.isDisjoint(with: roles) { traits.insert(.isButton) }
        return traits.subtracting(removedTraits)
    }

    /// Whether the elements inside stay in the tree. Without `accessibilityElement(children:)` several of them do --
    /// a modifier alone never hides a control -- and a single one becomes this element.
    /// 其中的元素是否留在樹上。沒有 `accessibilityElement(children:)` 時，多個元素會留下(單靠 modifier 絕不會藏起控制項),只有一個時則成為這個元素。
    public func keepsChildren(count: Int) -> Bool {
        childBehavior.map { $0 == .contain } ?? (count > 1)
    }

    /// Whether the element reads anything from its content: a `.contain` element is a group, even round a single button.
    /// 元素是否從內容讀取任何東西：`.contain` 的元素是群組，即使其中只有一顆按鈕。
    public var readsContent: Bool { childBehavior == nil || childBehavior == .combine }

    public func action(_ kind: AccessibilityActionKind) -> (@MainActor @Sendable () -> Void)? {
        actions.last { $0.kind == kind }?.perform
    }

    /// The actions a list shows by name: all but those in `gestures`, which the platform has its own way for.
    /// 以名稱列出的動作：除了 `gestures` 之外的全部，後者在該平台有自己的觸發方式。
    public func listedActions(except gestures: Set<AccessibilityActionKind>) -> [Action] {
        actions.filter { !gestures.contains($0.kind) }
    }

    /// What `outer`, a modifier around this one, makes of it: the outer one wins, and named actions and rotors add up.
    /// 外層 modifier `outer` 作用後的結果：外層優先，具名動作與 rotor 則累加。
    func adding(_ outer: AccessibilityElementProperties) -> AccessibilityElementProperties {
        var result = self
        result.addedTraits = addedTraits.subtracting(outer.removedTraits).union(outer.addedTraits)
        result.removedTraits = removedTraits.subtracting(outer.addedTraits).union(outer.removedTraits)
        result.headingLevel = outer.headingLevel ?? headingLevel
        result.childBehavior = outer.childBehavior ?? childBehavior
        result.actions =
            actions.filter { inner in
                inner.kind.isNamed || !outer.actions.contains { $0.kind == inner.kind }
            } + outer.actions
        result.adjust = outer.adjust ?? adjust
        result.rotors = rotors + outer.rotors
        return result
    }
}
