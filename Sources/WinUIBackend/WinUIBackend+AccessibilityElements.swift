import CWinRT
import CWindowsAccessibility
import ucrt
@_spi(Backends) import SwiftCrossUI
@_spi(WinRTInternal) import WinUI
@_spi(WinRTInternal) @_spi(WinRTImplements) @preconcurrency import WindowsFoundation

extension WinUIBackend: BackendFeatures.AccessibilityElements {
    public func createAccessibilityElement(wrapping child: Widget) -> Widget {
        if child is AccessibilityElementCanvas { return child }
        let element = AccessibilityElementCanvas()
        insert(child, into: element, at: 0)
        setPosition(ofChildAt: 0, in: element, to: .zero)
        return element
    }

    public func updateAccessibilityElement(_ element: Widget, to properties: AccessibilityElementProperties) {
        (element as! AccessibilityElementCanvas).update(properties)
    }
}

/// The element of a view with accessibility modifiers. A Canvas has no automation peer, so this one makes its own, and
/// what the app did not say is read from the views inside when UI Automation asks.
///
/// UI Automation (`uiautomationclient.h`, SDK 26100) has no property for `playsSound`, `startsMediaSession`,
/// `allowsDirectInteraction`, `causesPageTurn` and `isSummaryElement`, no list of named actions and no rotor. Each named
/// action, and each step of an adjustable element, is a button inside the element, as a spinner's two are. A rotor is two
/// buttons more, which move the keyboard focus to the entry: Narrator follows it, and UI Automation gives a provider no
/// other way to move a reader. `FlowsTo` would need every entry found, and so scrolled to, before anybody asks, and
/// `ICustomNavigationProvider` changes the order everything is read in, not where to go next in one list.
///
/// 帶有無障礙 modifier 的 view 的元素。Canvas 沒有 automation peer,因此這個類別自行建立；app 沒有說明的部分，在 UI Automation 詢問時從內部的 view 讀出。
/// UI Automation(`uiautomationclient.h`,SDK 26100)對 `playsSound`、`startsMediaSession`、`allowsDirectInteraction`、`causesPageTurn` 與
/// `isSummaryElement` 沒有屬性，沒有具名動作的清單，也沒有 rotor。每個具名動作，以及可調整元素的每個步驟，都是元素內的一顆按鈕，如同 spinner 的兩顆。
/// rotor 是另外兩顆按鈕，把鍵盤焦點移到那一站：朗讀程式會跟隨焦點，而 UI Automation 沒有給 provider 其他移動閱讀器的方法。`FlowsTo` 必須在任何人詢問之前就找到每一站，也就會先捲動到每一站;
/// `ICustomNavigationProvider` 改變的是所有內容的閱讀順序，而不是某一份清單中的下一站。
final class AccessibilityElementCanvas: WinUI.Canvas {
    @MainActor fileprivate var properties = AccessibilityElementProperties()
    @MainActor private weak var peer: AccessibilityElementPeer?
    @MainActor private var announced: String?
    @MainActor private let rotorActions = AccessibilityRotorActions()

    @MainActor func update(_ properties: AccessibilityElementProperties) {
        self.properties = properties
        rotorActions.rotors = properties.rotors
        guard properties.traits(base: []).contains(.updatesFrequently) else { return }
        let label = label
        if let announced, announced != label { try? peer?.raiseAutomationEvent(.liveRegionChanged) }
        announced = label
    }

    override func onCreateAutomationPeer() throws -> WinUI.AutomationPeer! {
        let new = AccessibilityElementPeer(owner: self)
        nonisolated(unsafe) let element = self
        nonisolated(unsafe) let made = new
        MainActor.assumeIsolated { element.peer = made }
        return new
    }

    // MARK: What is inside / 內容

    fileprivate struct Item {
        var element: WinUI.UIElement
        var traits: AccessibilityTraits = []
        var label: String?
        var press: (@MainActor () -> Bool)?
    }

    @MainActor fileprivate static func items(in element: WinUI.UIElement) -> [Item] {
        guard element.visibility == .visible, (try? AutomationProperties.getAccessibilityView(element)) != .raw else { return [] }
        let name = (try? AutomationProperties.getName(element)).flatMap { $0.isEmpty ? nil : $0 }
        if let canvas = element as? AccessibilityElementCanvas, !canvas.keepsChildren {
            return [Item(element: canvas, traits: canvas.traits, label: canvas.label, press: { canvas.press() })]
        }
        if let block = element as? WinUI.TextBlock {
            let label = name ?? block.text
            return label.isEmpty ? [] : [Item(element: block, traits: .isStaticText, label: label)]
        }
        if element is WinUI.Image { return [Item(element: element, traits: .isImage, label: name)] }
        if element is WinUI.ButtonBase {
            return [Item(element: element, traits: element is WinUI.ToggleButton ? [] : .isButton, label: name, press: { scuiPressButton(element) })]
        }
        if element is WinUI.Control, !(element is WinUI.ContentControl) {
            return [Item(element: element, label: name)]
        }
        return scuiChildren(of: element).flatMap { items(in: $0) }
    }

    @MainActor private var content: [Item] {
        guard properties.readsContent else { return [] }
        return scuiChildren(of: self).flatMap { Self.items(in: $0) }
    }

    @MainActor fileprivate var keepsChildren: Bool { properties.keepsChildren(count: content.count) }

    @MainActor fileprivate var sole: Item? {
        let content = content
        return content.count == 1 ? content[0] : nil
    }

    @MainActor private var buttons: [Item] {
        let content = content
        guard content.count > 1, !properties.keepsChildren(count: content.count) else { return [] }
        return content.filter { $0.traits.contains(.isButton) }
    }

    // MARK: What it is / 它是什麼

    @MainActor fileprivate var traits: AccessibilityTraits {
        properties.traits(base: buttons.isEmpty ? sole?.traits ?? [] : .isButton)
    }

    @MainActor fileprivate var label: String? {
        if let name = try? AutomationProperties.getName(self), !name.isEmpty { return name }
        guard properties.readsContent, !keepsChildren else { return nil }
        let others = buttons.dropFirst().map(\.element)
        let labels = content.filter { item in !others.contains { $0 === item.element } }.compactMap(\.label).filter { !$0.isEmpty }
        return labels.isEmpty ? nil : labels.joined(separator: ", ")
    }

    /// The peer of a control inside that this element stands for, such as a slider. 這個元素所代表的內部控制項(例如滑桿)的 peer。
    @MainActor fileprivate var solePeer: WinUI.AutomationPeer? {
        guard let sole, sole.element is WinUI.Control, !sole.traits.contains(.isButton) else { return nil }
        return try? sole.element.onCreateAutomationPeer()
    }

    @MainActor fileprivate var controlType: WinUI.AutomationControlType {
        let traits = traits
        if traits.contains(.isHeader) { return .text }
        if traits.contains(.isLink) { return .hyperlink }
        if traits.contains(.isSearchField) { return .edit }
        if traits.contains(.isTabBar) { return .tab }
        if !traits.isDisjoint(with: [.isButton, .isKeyboardKey, .isToggle]) { return .button }
        if traits.contains(.isImage) { return .image }
        if keepsChildren { return .group }
        if let solePeer, let type = try? solePeer.getAutomationControlType() { return type }
        return properties.adjust == nil ? .text : .spinner
    }

    // MARK: What it does / 它能做什麼

    @MainActor fileprivate var canPress: Bool {
        properties.action(.default) != nil || !buttons.isEmpty || sole?.press != nil
    }

    @MainActor @discardableResult fileprivate func press() -> Bool {
        if let action = properties.action(.default) {
            action()
            return true
        }
        return (sole ?? buttons.first)?.press?() ?? false
    }

    @MainActor fileprivate var namedActions: [(name: String, perform: @MainActor () -> Void)] {
        var actions = properties.listedActions(except: [.default]).map { action in (name: action.kind.name, perform: action.perform as @MainActor () -> Void) }
        for button in buttons { actions.append((name: button.label ?? "", perform: { _ = button.press?() })) }
        if let adjust = properties.adjust {
            actions.append((name: "Increment", perform: { adjust(.increment) }))
            actions.append((name: "Decrement", perform: { adjust(.decrement) }))
        }
        for (index, name) in rotorActions.names.enumerated() {
            actions.append((name: name, perform: { [weak self] in self?.runRotorAction(index) }))
        }
        return actions
    }

    @MainActor private func runRotorAction(_ action: Int) {
        let found = rotorActions.step(action) { widget -> Item? in
            let widget: WinUI.FrameworkElement = widget.into()
            return Self.items(in: widget).first
        }
        guard let found else { return }
        if !Self.moveFocus(to: found.element.element) {
            // Said at least, by the element the action is on. 至少由動作所在的元素說出來。
            try? peer?.raiseNotificationEvent(.other, .importantMostRecent, found.element.label ?? "", "scui-rotor")
        }
    }

    /// Also to one that does not take the focus, such as a text: it is a tab stop for as long as it has it, as
    /// `tabindex="-1"` lets one be on the web. 也能移到不接受焦點的元素，例如文字：它只在持有焦點期間是 tab stop,如同網頁上的 `tabindex="-1"`。
    @MainActor private static func moveFocus(to element: WinUI.UIElement) -> Bool {
        if (try? element.focus(.programmatic)) == true { return true }
        guard !element.isTabStop else { return false }
        element.isTabStop = true
        guard (try? element.focus(.programmatic)) == true else {
            element.isTabStop = false
            return false
        }
        nonisolated(unsafe) var handler: EventCleanup?
        handler = element.lostFocus.addHandler { sender, _ in
            (sender as? WinUI.UIElement)?.isTabStop = false
            handler?.dispose()
            handler = nil
        }
        return true
    }
}

/// Answers UI Automation for an `AccessibilityElementCanvas`. It is a FrameworkElementAutomationPeer underneath, which
/// swift-winui does not project, so the frame, the parent and the kept children are XAML's own.
/// 為 `AccessibilityElementCanvas` 回答 UI Automation。底層是 swift-winui 沒有投影的 FrameworkElementAutomationPeer,因此 frame、父節點與保留的子節點都由 XAML 自己提供。
final class AccessibilityElementPeer: WinUI.AutomationPeer {
    private weak var element: AccessibilityElementCanvas?
    private var actionPeers: [AccessibilityActionPeer] = []

    init(owner: AccessibilityElementCanvas) {
        element = owner
        super.init(composing: __IMPL_Microsoft_UI_Xaml_Automation_Peers.AutomationPeerBridge.Composable.self) { base, inner in
            let ownerABI: UnsafeMutablePointer<__x_ABI_CMicrosoft_CUI_CXaml_CIFrameworkElement>? = owner._getABI()
            let baseABI = base?.toIInspectableABI { UnsafeMutableRawPointer($0) }
            var innerRaw: UnsafeMutableRawPointer?
            // swiftlint:disable force_try
            let value = try! ComPtrs.initialize(to: C_IInspectable.self) { value in
                try CHECKED(scui_element_peer_create(ownerABI, baseABI, &innerRaw, &value))
            }
            // From `inner`, not `value`: an aggregated object's `value` asks the outer object, this one, which cannot
            // answer before `inner` is stored on it. It trapped there, and COM turned that into RPC_E_SERVERFAULT.
            // 取自 `inner` 而非 `value`:被聚合物件的 `value` 會去詢問外層物件，也就是這一個，而它在 `inner` 存入之前無法回答。先前就在那裡 trap,COM 則把它變成
            // RPC_E_SERVERFAULT。
            _ = value
            let pointer = ComPtrs.initialize(to: C_IInspectable.self) { $0 = innerRaw }!
            inner = WindowsFoundation.IInspectable(pointer)
            return try! pointer.queryInterface()
            // swiftlint:enable force_try
        }
    }

    /// UI Automation asks on the window's thread, which is the main one. UI Automation 在視窗的執行緒(即主執行緒)上詢問。
    private func main<T>(_ fallback: T, _ body: @MainActor (AccessibilityElementCanvas) throws -> T) -> T {
        nonisolated(unsafe) let element = element
        nonisolated(unsafe) var result = fallback
        MainActor.assumeIsolated {
            if let element, let value = try? body(element) { result = value }
        }
        return result
    }

    override func getNameCore() throws -> String { main("") { $0.label ?? "" } }
    override func getAutomationControlTypeCore() throws -> AutomationControlType { main(.text) { $0.controlType } }
    override func getClassNameCore() throws -> String { "" }
    override func isDialogCore() throws -> Bool { main(false) { $0.traits.contains(.isModal) } }
    override func getLiveSettingCore() throws -> AutomationLiveSetting {
        main(.off) { $0.traits.contains(.updatesFrequently) ? .polite : .off }
    }

    override func getHeadingLevelCore() throws -> AutomationHeadingLevel {
        main(.none) { element in
            guard element.traits.contains(.isHeader) else { return .none }
            return switch element.properties.headingLevel {
                case .h1: .level1
                case .h2: .level2
                case .h3: .level3
                case .h4: .level4
                case .h5: .level5
                case .h6: .level6
                default: .none
            }
        }
    }

    override func getHelpTextCore() throws -> String {
        let said = try super.getHelpTextCore()
        guard said.isEmpty else { return said }
        return main("") { element in try element.sole.map { try AutomationProperties.getHelpText($0.element) } ?? "" }
    }

    override func getItemStatusCore() throws -> String {
        let said = try super.getItemStatusCore()
        guard said.isEmpty else { return said }
        return main("") { element in try element.sole.map { try AutomationProperties.getItemStatus($0.element) } ?? "" }
    }

    override func getChildrenCore() throws -> AnyIVector<AutomationPeer?>! {
        var children: [AutomationPeer?] = []
        if main(false, { $0.keepsChildren }), let kept = try super.getChildrenCore() {
            children = (0..<kept.size).map { kept.getAt($0) }
        }
        let names = main([]) { $0.namedActions.map(\.name) }
        if names != actionPeers.map(\.name) {
            actionPeers = names.indices.map { AccessibilityActionPeer(names[$0], index: $0, of: self) }
            for peer in actionPeers { try peer.setParent(self) }
        }
        return AccessibilityPeerList(children + actionPeers)
    }

    override func getPatternCore(_ pattern: PatternInterface) throws -> Any! {
        let provider: AccessibilityPatternProvider? = main(nil) { element in
            let traits = element.traits
            let isToggle = traits.contains(.isToggle)
            switch pattern {
                case .invoke where element.canPress && !isToggle, .toggle where isToggle,
                    .selectionItem where traits.contains(.isSelected):
                    return AccessibilityPatternProvider(
                        perform: { [weak element] in element?.press() },
                        state: { [weak element] in element?.traits.contains(.isSelected) ?? false }
                    )
                case .value where element.properties.adjust != nil:
                    return AccessibilityPatternProvider(
                        perform: {}, state: { false },
                        value: { [weak element] in element.flatMap { try? AutomationProperties.getItemStatus($0) } }
                    )
                default: return nil
            }
        }
        if let provider { return provider.object }
        nonisolated(unsafe) let inside = main(nil) { $0.solePeer }
        if let inside, let result = try inside.getPattern(pattern) { return result }
        return try super.getPatternCore(pattern)
    }

    fileprivate func perform(actionAt index: Int, named name: String) {
        main(()) { element in
            let actions = element.namedActions
            if actions.indices.contains(index), actions[index].name == name { actions[index].perform() }
        }
    }
}

/// A named action, as a button inside its element. 具名動作，以其元素內的一顆按鈕呈現。
final class AccessibilityActionPeer: WinUI.AutomationPeer {
    let name: String
    private let index: Int
    private weak var parent: AccessibilityElementPeer?

    init(_ name: String, index: Int, of parent: AccessibilityElementPeer) {
        self.name = name
        self.index = index
        self.parent = parent
        super.init()
    }

    override func getNameCore() throws -> String { name }
    override func getAutomationControlTypeCore() throws -> AutomationControlType { .button }
    override func getClassNameCore() throws -> String { "" }
    override func getBoundingRectangleCore() throws -> Rect { try parent?.getBoundingRectangle() ?? Rect() }
    override func isControlElementCore() throws -> Bool { true }
    override func isContentElementCore() throws -> Bool { true }
    override func isEnabledCore() throws -> Bool { true }
    override func isOffscreenCore() throws -> Bool { false }

    override func getPatternCore(_ pattern: PatternInterface) throws -> Any! {
        guard pattern == .invoke else { return nil }
        let index = index
        let name = name
        nonisolated(unsafe) weak var parent = parent
        return AccessibilityPatternProvider(
            perform: { parent?.perform(actionAt: index, named: name) }, state: { false }
        ).object
    }
}

/// The closures behind one provider object of `CWindowsAccessibility`. `CWindowsAccessibility` 的一個 provider 物件背後的 closure。
private final class AccessibilityPatternProvider {
    private let perform: @MainActor () -> Void
    private let state: @MainActor () -> Bool
    private let value: @MainActor () -> String?

    init(
        perform: @escaping @MainActor () -> Void, state: @escaping @MainActor () -> Bool,
        value: @escaping @MainActor () -> String? = { nil }
    ) {
        self.perform = perform
        self.state = state
        self.value = value
    }

    /// The object UI Automation calls; it keeps this one alive. UI Automation 所呼叫的物件；它讓這個物件存活。
    var object: WindowsFoundation.IInspectable? {
        let raw = scui_pattern_provider_create(
            Unmanaged.passRetained(self).toOpaque(),
            { context, _ in
                nonisolated(unsafe) let me = Unmanaged<AccessibilityPatternProvider>.fromOpaque(context!).takeUnretainedValue()
                MainActor.assumeIsolated { me.perform() }
            },
            { context in
                nonisolated(unsafe) let me = Unmanaged<AccessibilityPatternProvider>.fromOpaque(context!).takeUnretainedValue()
                return MainActor.assumeIsolated { me.state() ? 1 : 0 }
            },
            { context in
                nonisolated(unsafe) let me = Unmanaged<AccessibilityPatternProvider>.fromOpaque(context!).takeUnretainedValue()
                nonisolated(unsafe) var copy: UnsafeMutablePointer<CChar>?
                MainActor.assumeIsolated { copy = me.value().flatMap { strdup($0) } }
                return copy
            },
            { context in Unmanaged<AccessibilityPatternProvider>.fromOpaque(context!).release() }
        )
        return ComPtrs.initialize(to: C_IInspectable.self) { $0 = raw }.map { WindowsFoundation.IInspectable($0) }
    }
}

/// Peers that can say where each of them is. XAML finds the next sibling with `IndexOf`, and swift-winui's
/// `Array.toVector()` answers that nothing is there, so UI Automation saw only the first child of every element.
/// 能說出各 peer 位置的清單。XAML 以 `IndexOf` 尋找下一個同層項目，而 swift-winui 的 `Array.toVector()` 一律回答找不到，因此 UI Automation 先前只看得到每個元素的第一個子節點。
private final class AccessibilityPeerList: IVector {
    typealias T = WinUI.AutomationPeer?
    typealias Element = WinUI.AutomationPeer?

    private var peers: [WinUI.AutomationPeer?]

    init(_ peers: [WinUI.AutomationPeer?]) { self.peers = peers }

    var size: UInt32 { UInt32(peers.count) }
    func getAt(_ index: UInt32) -> WinUI.AutomationPeer? { index < size ? peers[Int(index)] : nil }

    func indexOf(_ value: WinUI.AutomationPeer?, _ index: inout UInt32) -> Bool {
        guard let value, let found = peers.firstIndex(where: { $0.map { Self.isSame($0, value) } ?? false }) else { return false }
        index = UInt32(found)
        return true
    }

    private static func isSame(_ one: WinUI.AutomationPeer, _ other: WinUI.AutomationPeer) -> Bool {
        if one === other { return true }
        let first: UnsafeMutablePointer<C_IInspectable>? = one._getABI()
        let second: UnsafeMutablePointer<C_IInspectable>? = other._getABI()
        return scui_same_object(first, second) != 0
    }

    func getMany(_ startIndex: UInt32, _ items: inout [WinUI.AutomationPeer?]) -> UInt32 {
        let found = peers.dropFirst(Int(startIndex)).prefix(items.count)
        for (offset, peer) in found.enumerated() { items[offset] = peer }
        return UInt32(found.count)
    }

    func first() -> AnyIIterator<WinUI.AutomationPeer?>? { peers.toVector().first() }
    func getView() -> AnyIVectorView<WinUI.AutomationPeer?>? { peers.toVector().getView() }
    func setAt(_ index: UInt32, _ value: WinUI.AutomationPeer?) { peers[Int(index)] = value }
    func insertAt(_ index: UInt32, _ value: WinUI.AutomationPeer?) { peers.insert(value, at: Int(index)) }
    func removeAt(_ index: UInt32) { peers.remove(at: Int(index)) }
    func append(_ value: WinUI.AutomationPeer?) { peers.append(value) }
    func removeAtEnd() { _ = peers.popLast() }
    func clear() { peers = [] }
    func replaceAll(_ items: [WinUI.AutomationPeer?]) { peers = items }
    func queryInterface(_ iid: WindowsFoundation.IID) -> IUnknownRef? { nil }

    // Collection's part, here and not from WindowsFoundation's extension: with its subscript the Swift 6.4.3 compiler for
    // Windows stops with "SIL verification failed: public/package/shared function must have a body".
    // Collection 的部分，寫在這裡而不用 WindowsFoundation 的 extension:使用其 subscript 時，Windows 版 Swift 6.4.3 編譯器會以上述的 SIL 驗證失敗中止。
    var startIndex: Int { 0 }
    var endIndex: Int { peers.count }
    var count: Int { peers.count }
    func index(after i: Int) -> Int { i + 1 }
    subscript(position: Int) -> WinUI.AutomationPeer? {
        get { peers[position] }
        set { peers[position] = newValue }
    }
}
