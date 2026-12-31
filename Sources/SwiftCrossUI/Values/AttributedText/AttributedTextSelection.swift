import Foundation

/// The selection of a ``TextEditor`` that edits an `AttributedString`, as SwiftUI's `AttributedTextSelection`.
///
/// A selection made from indices belongs to the text the indices came from. One the editor made, or one that went
/// through ``Foundation/AttributedString/transform(updating:body:)``, keeps its place in the characters instead and can
/// be asked about any later version of the text; a place past the end is the end.
///
/// 編輯 `AttributedString` 的 ``TextEditor`` 的選取，同 SwiftUI 的 `AttributedTextSelection`。以索引建立的選取屬於索引所來自的那段文字;
/// 由編輯器建立、或經過 ``Foundation/AttributedString/transform(updating:body:)`` 的選取則記住它在字元中的位置，可以用來詢問之後任何版本的
/// 文字;超出結尾的位置就是結尾。
public struct AttributedTextSelection: Equatable, Sendable {
    /// Where the selection is in a text. / 選取在文字中的位置。
    public enum Indices: Equatable, Sendable {
        /// A caret. / 插入點。
        case insertionPoint(AttributedString.Index)
        /// Selected characters. / 選取的字元。
        case ranges(RangeSet<AttributedString.Index>)
    }

    enum Storage: Equatable, Sendable {
        /// Nothing chosen yet: the editor leaves its caret where it is.
        /// 尚未選擇：編輯器讓插入點留在原處。
        case unspecified
        case indices(Indices)
        /// UTF-16 offsets, in order; one empty range is a caret. / UTF-16 位移，依序;單一空範圍即插入點。
        case offsets([Range<Int>])
    }

    var storage: Storage
    var explicitTypingAttributes: AttributeContainer?

    init(storage: Storage, typingAttributes: AttributeContainer? = nil) {
        self.storage = storage
        explicitTypingAttributes = typingAttributes
    }

    /// A selection that leaves the caret where the editor has it. / 讓插入點留在編輯器原處的選取。
    public init() {
        self.init(storage: .unspecified)
    }

    /// A caret, and optionally the attributes the next typed character gets.
    /// 插入點，以及(可選)下一個輸入字元的屬性。
    public init(insertionPoint: AttributedString.Index, typingAttributes: AttributeContainer? = nil) {
        self.init(storage: .indices(.insertionPoint(insertionPoint)), typingAttributes: typingAttributes)
    }

    /// Selected characters. An editor whose control selects one range shows the first.
    /// 選取的字元。控制項只能選取一段範圍的編輯器會顯示第一段。
    public init(ranges: RangeSet<AttributedString.Index>) {
        self.init(storage: .indices(.ranges(ranges)))
    }

    /// Selected characters. / 選取的字元。
    public init(range: Range<AttributedString.Index>) {
        self.init(
            storage: .indices(range.isEmpty ? .insertionPoint(range.lowerBound) : .ranges(RangeSet(range)))
        )
    }

    /// The selection's place in `text`. Indices that do not belong to `text` give its end.
    /// 選取在 `text` 中的位置。不屬於 `text` 的索引得到它的結尾。
    public func indices(in text: AttributedString) -> Indices {
        let ranges = ranges(in: text)
        if ranges.count == 1, ranges[0].isEmpty { return .insertionPoint(ranges[0].lowerBound) }
        return .ranges(RangeSet(ranges))
    }

    /// The attributes the next typed character gets: the ones set on the selection, or the ones the text around it
    /// passes on. / 下一個輸入字元的屬性：設定在選取上的屬性，或由周圍文字延續的屬性。
    public func typingAttributes(in text: AttributedString) -> AttributeContainer {
        explicitTypingAttributes ?? text.attributesPassedOn(at: ranges(in: text)[0])
    }

    /// The attributes in the selection: one container per run of selected text, or the typing attributes of a caret.
    /// 選取中的屬性：每段選取文字一個容器，插入點則為輸入屬性。
    public func attributes(in text: AttributedString) -> Attributes<AttributedString> {
        let ranges = ranges(in: text).filter { !$0.isEmpty }
        guard !ranges.isEmpty else { return Attributes(containers: [typingAttributes(in: text)]) }
        return Attributes(containers: ranges.flatMap { range in text[range].runs.map(\.attributes) })
    }

    /// The attributes in a selection. / 選取中的屬性。
    public struct Attributes<Base>: Sequence {
        let containers: [AttributeContainer]

        public func makeIterator() -> IndexingIterator<[AttributeContainer]> {
            containers.makeIterator()
        }

        /// One attribute's value in every run. / 每一段中某個屬性的值。
        public subscript<K: AttributedStringKey>(_: K.Type) -> [K.Value?] where K.Value: Sendable {
            containers.map { $0[K.self] }
        }

        /// One attribute's value in every run. / 每一段中某個屬性的值。
        public subscript<K: AttributedStringKey>(
            keyPath: KeyPath<AttributeDynamicLookup, K>
        ) -> [K.Value?] where K.Value: Sendable {
            self[K.self]
        }
    }

    // MARK: Places / 位置

    /// The selected ranges in `text`, at least one; a caret is one empty range.
    /// `text` 中選取的範圍，至少一段;插入點是一段空範圍。
    func ranges(in text: AttributedString) -> [Range<AttributedString.Index>] {
        let end = text.endIndex..<text.endIndex
        switch storage {
            case .unspecified:
                return [end]
            case .offsets(let offsets):
                let ranges = offsets.map { text.range(utf16: $0) }
                let selected = ranges.filter { !$0.isEmpty }
                return selected.isEmpty ? [ranges.first ?? end] : selected
            case .indices(.insertionPoint(let index)):
                return index.isValid(within: text) ? [index..<index] : [end]
            case .indices(.ranges(let set)):
                let ranges = set.ranges.filter { $0.isValid(within: text) }
                return ranges.isEmpty ? [end] : ranges
        }
    }

    func offsets(in text: AttributedString) -> [Range<Int>] {
        if case .offsets(let offsets) = storage {
            let count = text.utf16.count
            if let last = offsets.last, last.upperBound <= count { return offsets }
        }
        return ranges(in: text).map { text.utf16Range(of: $0) }
    }
}

extension AttributedString {
    /// Changes the text and moves `selection` with the characters it holds. Typing attributes set on the selection stay.
    /// 變更文字，並讓 `selection` 跟著它所含的字元移動。設定在選取上的輸入屬性會保留。
    public mutating func transform<E: Error>(
        updating selection: inout AttributedTextSelection,
        body: (inout AttributedString) throws(E) -> Void
    ) throws(E) {
        guard selection.storage != .unspecified else {
            try body(&self)
            return
        }
        var ranges = selection.ranges(in: self)
        try transform(updating: &ranges, body: body)
        selection.storage = .offsets(ranges.isEmpty ? [utf16.count..<utf16.count] : ranges.map { utf16Range(of: $0) })
    }

    /// The selected text. / 選取的文字。
    public subscript(selection: AttributedTextSelection) -> DiscontiguousAttributedSubstring {
        self[RangeSet(selection.ranges(in: self))]
    }

    /// Changes the attributes of the selected text, one run at a time; for a caret, the attributes of what is typed
    /// next. / 逐段變更選取文字的屬性;插入點則變更接下來輸入內容的屬性。
    public mutating func transformAttributes<E: Error>(
        in selection: inout AttributedTextSelection,
        body: (inout AttributeContainer) throws(E) -> Void
    ) throws(E) {
        let ranges = selection.ranges(in: self)
        let offsets = ranges.map { utf16Range(of: $0) }
        if ranges.allSatisfy(\.isEmpty) {
            var attributes = selection.typingAttributes(in: self)
            try body(&attributes)
            selection = AttributedTextSelection(storage: .offsets(offsets), typingAttributes: attributes)
            return
        }
        // By offset: changing attributes may invalidate the indices of the runs still to come.
        // 以位移處理：變更屬性可能使後續各段的索引失效。
        for range in ranges {
            for run in self[range].runs.map({ (utf16Range(of: $0.range), $0.attributes) }) {
                var attributes = run.1
                try body(&attributes)
                if attributes != run.1 { self[self.range(utf16: run.0)].setAttributes(attributes) }
            }
        }
        selection = AttributedTextSelection(storage: .offsets(offsets))
    }

    /// Replaces the selected text with characters that take its typing attributes, and puts the caret after them.
    /// 以沿用其輸入屬性的字元取代選取的文字，並把插入點放到其後。
    public mutating func replaceSelection(
        _ selection: inout AttributedTextSelection,
        withCharacters newCharacters: some Collection<Character>
    ) {
        let attributes = selection.typingAttributes(in: self)
        replaceSelection(&selection, with: AttributedString(String(newCharacters), attributes: attributes))
    }

    /// Replaces the selected text, and puts the caret after the new text. / 取代選取的文字，並把插入點放到新文字之後。
    public mutating func replaceSelection(
        _ selection: inout AttributedTextSelection,
        with newContent: some AttributedStringProtocol
    ) {
        let offsets = selection.offsets(in: self)
        for offset in offsets.dropFirst().reversed() { removeSubrange(range(utf16: offset)) }
        let new = AttributedString(newContent[newContent.startIndex..<newContent.endIndex])
        replaceSubrange(range(utf16: offsets[0]), with: new)
        let caret = offsets[0].lowerBound + new.utf16.count
        selection = AttributedTextSelection(storage: .offsets([caret..<caret]))
    }
}

// MARK: - Offsets / 位移

extension AttributedString {
    func index(utf16 offset: Int) -> Index {
        utf16.index(startIndex, offsetBy: max(0, offset), limitedBy: endIndex) ?? endIndex
    }

    func range(utf16 offsets: Range<Int>) -> Range<Index> {
        let start = index(utf16: offsets.lowerBound)
        return start..<(utf16.index(start, offsetBy: offsets.count, limitedBy: endIndex) ?? endIndex)
    }

    func utf16Range(of range: Range<Index>) -> Range<Int> {
        let start = utf16.distance(from: startIndex, to: range.lowerBound)
        return start..<(start + utf16.distance(from: range.lowerBound, to: range.upperBound))
    }

    /// What text put in place of `range` takes on: the first replaced character's attributes, else the preceding
    /// character's, else the following one's; without the attributes that say added text does not get them.
    /// 取代 `range` 的文字會沿用的屬性：第一個被取代字元的屬性，否則前一個字元的，再否則後一個字元的;不含聲明「新增文字不沿用」的屬性。
    func attributesPassedOn(at range: Range<Index>) -> AttributeContainer {
        guard startIndex < endIndex else { return AttributeContainer() }
        let source: Index
        if !range.isEmpty || range.lowerBound == startIndex {
            source = range.lowerBound
        } else {
            source = characters.index(before: range.lowerBound)
        }
        return runs[source].attributes.filter(inheritedByAddedText: true)
    }
}
