import Foundation

/// The steps of a text's undo history: what Undo and Redo move through.
///
/// Every change is a step, except that a run of single characters typed or
/// erased within a second of each other is one. It holds no widget: GtkBackend
/// keeps one for each text input, and WinUIBackend for each attributed text editor.
///
/// 一段文字的復原歷史中的各步:Undo 與 Redo 就在其間移動。每次變更是一步，只有彼此相隔不到一秒、一次一個字元的
/// 輸入或刪除算同一步。它不持有任何 widget:GtkBackend 為每個文字輸入、WinUIBackend 為每個帶屬性的文字編輯器各保存一份。
@_spi(Backends) public struct TextUndoSteps {
    public private(set) var steps: [String]
    public private(set) var index = 0
    private var lastChange = Date.distantPast
    private var lastWasTyping = false
    /// The first value set from the app is where the history starts, not a step.
    /// app 第一次設定的值是歷史的起點，不是一步。
    private var hasBaseline = false

    public init(_ text: String) {
        steps = [text]
    }

    public var current: String { steps[index] }

    public mutating func record(_ text: String, fromApp: Bool = false, at now: Date = Date()) {
        guard text != steps[index] else { return }
        if fromApp, !hasBaseline {
            hasBaseline = true
            steps = [text]
            index = 0
            return
        }
        hasBaseline = true
        let typing = abs(text.count - steps[index].count) == 1
        if typing, lastWasTyping, index == steps.count - 1, index > 0,
           now.timeIntervalSince(lastChange) < 1
        {
            steps[index] = text
        } else {
            steps.removeSubrange((index + 1)...)
            steps.append(text)
            index += 1
        }
        lastWasTyping = typing
        lastChange = now
    }

    /// The text one step back, or nil at the start.
    /// 往回一步的文字;已在起點時為 nil。
    public mutating func undo() -> String? {
        guard index > 0 else { return nil }
        index -= 1
        lastWasTyping = false
        return steps[index]
    }

    /// The text one step forward, or nil at the end.
    /// 往前一步的文字;已在終點時為 nil。
    public mutating func redo() -> String? {
        guard index < steps.count - 1 else { return nil }
        index += 1
        lastWasTyping = false
        return steps[index]
    }
}
