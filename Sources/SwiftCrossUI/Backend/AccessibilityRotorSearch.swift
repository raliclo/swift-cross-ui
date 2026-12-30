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
