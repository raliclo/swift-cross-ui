/// A rotor the system has a name for: SwiftUI's `AccessibilitySystemRotor`.
/// 系統已有名稱的 rotor:即 SwiftUI 的 `AccessibilitySystemRotor`。
public struct AccessibilitySystemRotor: Hashable, Sendable {
    package enum Kind: Hashable, Sendable {
        case links(visited: Bool?)
        case headings(AccessibilityHeadingLevel?)
        case boldText, italicText, underlineText, misspelledWords
        case images, textFields, tables, lists, landmarks
    }

    package var kind: Kind

    /// What the actions that stand for it are called where there is no rotor. 在沒有 rotor 的平台上，代表它的動作所用的名稱。
    package var name: String {
        switch kind {
            case .links(true): "Visited links"
            case .links: "Links"
            case .headings(let level?) where level != .unspecified: "Level \(level.rawValue) headings"
            case .headings: "Headings"
            case .boldText: "Bold text"
            case .italicText: "Italic text"
            case .underlineText: "Underlined text"
            case .misspelledWords: "Misspelled words"
            case .images: "Images"
            case .textFields: "Text fields"
            case .tables: "Tables"
            case .lists: "Lists"
            case .landmarks: "Landmarks"
        }
    }

    public static func links(visited: Bool) -> AccessibilitySystemRotor {
        AccessibilitySystemRotor(kind: .links(visited: visited))
    }
    public static var links: AccessibilitySystemRotor { AccessibilitySystemRotor(kind: .links(visited: nil)) }
    public static func headings(level: AccessibilityHeadingLevel) -> AccessibilitySystemRotor {
        AccessibilitySystemRotor(kind: .headings(level))
    }
    public static var headings: AccessibilitySystemRotor { AccessibilitySystemRotor(kind: .headings(nil)) }
    public static var boldText: AccessibilitySystemRotor { AccessibilitySystemRotor(kind: .boldText) }
    public static var italicText: AccessibilitySystemRotor { AccessibilitySystemRotor(kind: .italicText) }
    public static var underlineText: AccessibilitySystemRotor { AccessibilitySystemRotor(kind: .underlineText) }
    public static var misspelledWords: AccessibilitySystemRotor { AccessibilitySystemRotor(kind: .misspelledWords) }
    public static var images: AccessibilitySystemRotor { AccessibilitySystemRotor(kind: .images) }
    public static var textFields: AccessibilitySystemRotor { AccessibilitySystemRotor(kind: .textFields) }
    public static var tables: AccessibilitySystemRotor { AccessibilitySystemRotor(kind: .tables) }
    public static var lists: AccessibilitySystemRotor { AccessibilitySystemRotor(kind: .lists) }
    public static var landmarks: AccessibilitySystemRotor { AccessibilitySystemRotor(kind: .landmarks) }
}

/// One stop of a rotor: the view with the same ``View/id(_:)``. SwiftUI's `AccessibilityRotorEntry`.
/// rotor 的一站：具有相同 ``View/id(_:)`` 的 view。即 SwiftUI 的 `AccessibilityRotorEntry`。
public struct AccessibilityRotorEntry: Sendable {
    package var label: String
    nonisolated(unsafe) package var id: AnyHashable
    package var prepare: @MainActor @Sendable () -> Void

    /// - Parameters:
    ///   - label: What the rotor says for this stop. / rotor 為這一站所說的文字。
    ///   - id: The `id` of the view to go to. / 要前往的 view 的 `id`。
    ///   - prepare: Runs before the view is looked for, to bring it on screen. / 在尋找該 view 之前執行，用來讓它出現在畫面上。
    public init(
        _ label: String,
        id: some Hashable,
        prepare: @escaping @MainActor @Sendable () -> Void = {}
    ) {
        self.label = label
        self.id = AnyHashable(id)
        self.prepare = prepare
    }
}

/// Builds the entries of a rotor. 建構 rotor 的各站。
@resultBuilder
public enum AccessibilityRotorEntryBuilder {
    public static func buildExpression(_ entry: AccessibilityRotorEntry) -> [AccessibilityRotorEntry] { [entry] }
    public static func buildBlock(_ parts: [AccessibilityRotorEntry]...) -> [AccessibilityRotorEntry] { parts.flatMap { $0 } }
    public static func buildOptional(_ part: [AccessibilityRotorEntry]?) -> [AccessibilityRotorEntry] { part ?? [] }
    public static func buildEither(first part: [AccessibilityRotorEntry]) -> [AccessibilityRotorEntry] { part }
    public static func buildEither(second part: [AccessibilityRotorEntry]) -> [AccessibilityRotorEntry] { part }
    public static func buildArray(_ parts: [[AccessibilityRotorEntry]]) -> [AccessibilityRotorEntry] { parts.flatMap { $0 } }
}
