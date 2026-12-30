/// Goes through the entries of one rotor for a backend, remembering which native element each entry led to: a platform asks
/// "what comes after this element", and looking every entry up to find it would scroll to each of them.
/// 為 backend 逐一走過某個 rotor 的各站，並記住每一站通往哪個原生元素：平台問的是「這個元素之後是哪一個」，若為此查詢每一站，就會捲動到每一站。
@MainActor
@_spi(Backends)
public final class AccessibilityRotorSearch {
    public var rotor: AccessibilityElementProperties.Rotor
    private var reached: [ObjectIdentifier: Int] = [:]

    public init(_ rotor: AccessibilityElementProperties.Rotor) {
        self.rotor = rotor
    }

    /// The next entry that is there, after `current`, or the first one when `current` is not an entry.
    /// `current` 之後下一個存在的站；`current` 不是任何一站時為第一站。
    public func next<Element: AnyObject>(
        after current: AnyObject?,
        forward: Bool,
        element: (AnyWidget) -> Element?
    ) -> (label: String, element: Element)? {
        let count = rotor.entries.count
        let start = current.flatMap { reached[ObjectIdentifier($0)] } ?? (forward ? -1 : count)
        var index = start + (forward ? 1 : -1)
        while index >= 0, index < count {
            if let widget = rotor.entries[index].target(), let found = element(widget) {
                reached[ObjectIdentifier(found)] = index
                return (rotor.entries[index].label, found)
            }
            index += forward ? 1 : -1
        }
        return nil
    }
}

/// The rotors of one element where the platform has no rotor: two actions each, "Flagged: next" and "Flagged: previous".
/// The backend lists ``names`` among the element's actions and, when one runs, moves the screen reader to where
/// ``step(_:from:element:)`` leads. A rotor stops at its ends, as VoiceOver's does.
/// 平台沒有 rotor 時，一個元素的 rotor:每個 rotor 各有兩個動作,「Flagged: next」與「Flagged: previous」。backend 把 ``names`` 列入元素的動作，並在其中之一執行時，把螢幕閱讀器移到
/// ``step(_:from:element:)`` 所指之處。rotor 到兩端為止，與 VoiceOver 的相同。
@MainActor
@_spi(Backends)
public final class AccessibilityRotorActions {
    public var rotors: [AccessibilityElementProperties.Rotor] = []
    /// The entry each rotor reached last, by the rotor's name. 每個 rotor 最後抵達的站，以 rotor 的名稱為鍵。
    private var places: [String: (index: Int, label: String)] = [:]

    public nonisolated init() {}

    public var names: [String] { rotors.flatMap { ["\($0.name): next", "\($0.name): previous"] } }

    /// Runs the action at `action` in ``names``: the entry it leads to that is there, or `nil` past the last one.
    ///
    /// - Parameter entry: The entry the action was run on, if the reader is on one; otherwise the rotor goes on from where it was.
    ///
    /// 執行 ``names`` 中第 `action` 個動作：所通往且存在的站，超過最後一站時為 `nil`。`entry` 為動作執行時閱讀器所在的站(若在某一站上);否則從 rotor 上次的位置繼續。
    public func step<Element>(
        _ action: Int, from entry: Int? = nil, element: (AnyWidget) -> Element?
    ) -> (entry: Int, element: Element)? {
        guard action >= 0, rotors.indices.contains(action / 2) else { return nil }
        let rotor = rotors[action / 2]
        let forward = action % 2 == 0
        var place = entry
        if place == nil, let last = places[rotor.name] {
            let isThere = rotor.entries.indices.contains(last.index) && rotor.entries[last.index].label == last.label
            place = isThere ? last.index : rotor.entries.firstIndex { $0.label == last.label }
        }
        var index = (place ?? (forward ? -1 : rotor.entries.count)) + (forward ? 1 : -1)
        while rotor.entries.indices.contains(index) {
            if let widget = rotor.entries[index].target(), let found = element(widget) {
                places[rotor.name] = (index, rotor.entries[index].label)
                return (index, found)
            }
            index += forward ? 1 : -1
        }
        return nil
    }
}

#if os(macOS)
    import AppKit

    extension AccessibilitySystemRotor {
        /// The rotor of NSAccessibility, for AppKitBackend and for GtkBackend on a Mac. NSAccessibility 的 rotor,供 AppKitBackend 與 Mac 上的 GtkBackend 使用。
        @_spi(Backends) public var appKitType: NSAccessibilityCustomRotor.RotorType {
            switch kind {
                case .links(true): .visitedLink
                case .links: .link
                case .headings(.h1): .headingLevel1
                case .headings(.h2): .headingLevel2
                case .headings(.h3): .headingLevel3
                case .headings(.h4): .headingLevel4
                case .headings(.h5): .headingLevel5
                case .headings(.h6): .headingLevel6
                case .headings: .heading
                case .boldText: .boldText
                case .italicText: .italicText
                case .underlineText: .underlinedText
                case .misspelledWords: .misspelledWord
                case .images: .image
                case .textFields: .textField
                case .tables: .table
                case .lists: .list
                case .landmarks: .landmark
            }
        }
    }
#endif
