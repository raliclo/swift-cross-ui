import Foundation

/// Reads an action file into ``InputAction`` values.
///
/// The format is in this module's README: RFC 4180 CSV, one header row, nine
/// columns `action,x,y,origin,button,key,micros,note,platform`, plus an
/// optional tenth, `target`, read only by `focus`.
public enum ActionFile {
    public static func load(contentsOf url: URL) throws -> [InputAction] {
        let text = try String(contentsOf: url, encoding: .utf8)
        return try parse(text)
    }

    public static func parse(
        _ text: String,
        platform: ActionFilePlatform = .current
    ) throws -> [InputAction] {
        // Split on `isNewline` rather than the literal "\n". Swift treats
        // "\r\n" as a single extended grapheme cluster, so it is one Character
        // and it is not equal to "\n" -- a CRLF file split on the literal
        // returns one enormous element and every row silently disappears.
        //
        // `omittingEmptySubsequences: false` because the offset is the line
        // number reported in errors. Dropping blank lines shifted every number
        // after the first one, so an error on line 4 was reported as line 3 --
        // caught by the test that puts a blank line above a bad row, which is
        // what that test is for.
        let lines = text.split(omittingEmptySubsequences: false, whereSeparator: \.isNewline)

        var actions: [InputAction] = []
        for (offset, line) in lines.enumerated() {
            let number = offset + 1
            let trimmed = line.trimmingCharacters(in: .whitespaces)

            if trimmed.isEmpty || trimmed.hasPrefix("#") { continue }

            let fields = splitCSVRow(String(line))
            // The header, recognised by its first field rather than by being
            // first: a file that starts with a comment would otherwise have its
            // header treated as data.
            if fields.first == "action" { continue }

            guard let action = try parseRow(fields, line: number, platform: platform)
            else { continue }
            actions.append(action)
        }
        return actions
    }

    /// RFC 4180: fields may be quoted, and a doubled quote inside a quoted
    /// field is one literal quote. Written out rather than split on commas
    /// because the `note` column is free text and will contain them.
    private static func splitCSVRow(_ row: String) -> [String] {
        var fields: [String] = []
        var current = ""
        var inQuotes = false
        let characters = Array(row)
        var index = 0

        while index < characters.count {
            let character = characters[index]
            if inQuotes {
                if character == "\"" {
                    if index + 1 < characters.count, characters[index + 1] == "\"" {
                        current.append("\"")
                        index += 1
                    } else {
                        inQuotes = false
                    }
                } else {
                    current.append(character)
                }
            } else if character == "\"" {
                inQuotes = true
            } else if character == "," {
                fields.append(current)
                current = ""
            } else {
                current.append(character)
            }
            index += 1
        }
        fields.append(current)
        return fields.map { $0.trimmingCharacters(in: .whitespaces) }
    }

    private static func parseRow(
        _ fields: [String],
        line: Int,
        platform: ActionFilePlatform
    ) throws -> InputAction? {
        guard let verb = fields.first, !verb.isEmpty else { return nil }

        func value(_ index: Int) -> String? {
            guard index < fields.count, !fields[index].isEmpty else { return nil }
            return fields[index]
        }

        if let rawPlatform = value(8), !rawPlatform.isEmpty {
            let labels = rawPlatform.split(separator: "|").map(String.init)
            guard !labels.isEmpty else {
                throw ActionFileError.unknownPlatform(rawPlatform, line: line)
            }
            let platforms = try labels.map { label in
                guard let actionPlatform = ActionFilePlatform(rawValue: label) else {
                    throw ActionFileError.unknownPlatform(label, line: line)
                }
                return actionPlatform
            }
            guard platforms.contains(where: { $0.matches(platform) }) else {
                throw ActionFileError.wrongPlatform(rawPlatform, expected: platform, line: line)
            }
        }

        let origin: Origin
        if let raw = value(3) {
            guard let parsed = Origin(rawValue: raw) else {
                throw ActionFileError.unknownOrigin(raw, line: line)
            }
            origin = parsed
        } else {
            origin = .client
        }

        // A position is optional for the click and button verbs and required
        // for `move`. Partially given -- an x with no y -- is an error rather
        // than a default, because a silently assumed zero would click in the
        // corner and look like a missed target.
        let point: Point?
        switch (value(1), value(2)) {
            case (let rawX?, let rawY?):
                guard let x = Double(rawX), let y = Double(rawY) else {
                    throw ActionFileError.badNumber("\(rawX),\(rawY)", line: line)
                }
                point = Point(x: x, y: y, origin: origin)
            case (nil, nil):
                point = nil
            default:
                throw ActionFileError.incompletePosition(line: line)
        }

        func button() throws -> MouseButton {
            guard let raw = value(4) else {
                throw ActionFileError.missingButton(verb: verb, line: line)
            }
            guard let parsed = MouseButton(rawValue: raw) else {
                throw ActionFileError.unknownButton(raw, line: line)
            }
            return parsed
        }

        func key() throws -> Key {
            guard let raw = value(5) else {
                throw ActionFileError.missingKey(verb: verb, line: line)
            }
            // Rejected, not skipped. A key name this table does not know is
            // almost always a name borrowed from X11 or Win32, and skipping the
            // row would run the file to completion having quietly done less
            // than it says.
            guard let parsed = Key(rawValue: raw) else {
                throw ActionFileError.unknownKey(raw, line: line)
            }
            return parsed
        }

        switch verb {
            case "move":
                guard let point
                else { throw ActionFileError.missingPosition(verb: verb, line: line) }
                return .move(point)
            case "hover":
                // A position is required, like `move`'s and for the same reason: a hover with no
                // coordinates would report the cursor wherever the pointer happens to be, which
                // is a number about the machine rather than about the app.
                // 與 `move` 一樣必填座標,理由相同:一次沒有座標的 hover,回報的是「指標剛好在哪裡」
                // 的游標——那是一個關於這台機器、而不是關於這個 app 的數字。
                guard let point
                else { throw ActionFileError.missingPosition(verb: verb, line: line) }
                return .hover(at: point)
            case "click": return .click(try button(), at: point)
            case "doubleclick": return .doubleClick(try button(), at: point)
            case "longpress":
                // `micros` is the hold, and it is REQUIRED: a long press with no
                // duration is a tap, and a row that silently became a tap would
                // pass while testing nothing. 500000 is the usual figure; the
                // row has to say so.
                // `micros` 是按住的時長,而且是**必填**:一個沒有時長的長按就是一次點擊,而一列
                // 「靜默變成點擊」的動作會通過、卻什麼也沒測到。慣用值是 500000;那一列必須自己寫出來。
                guard let raw = value(6), let micros = Int(raw), micros > 0 else {
                    throw ActionFileError.missingDuration(verb: verb, line: line)
                }
                return .longPress(at: point, micros: micros)
            case "mousedown": return .mouseDown(try button(), at: point)
            case "mouseup": return .mouseUp(try button(), at: point)
            case "scroll":
                // x and y are wheel notches here, not a position. The verb
                // scrolls wherever the pointer already is -- see InputAction --
                // so `origin` is meaningless for it and a `frame` on a scroll
                // row is a sign the writer expected it to move the pointer.
                // 此處的 x 與 y 是滾輪格數而非位置。此動作作用於指標當下所在之處（見 InputAction），
                // 因此 `origin` 對它毫無意義；scroll 列上出現 `frame` 即代表撰寫者誤以為它會移動指標。
                guard let point else {
                    throw ActionFileError.missingPosition(verb: verb, line: line)
                }
                return .scroll(dx: Int(point.x), dy: Int(point.y))
            case "swipe":
                // A distance, not a position; see `InputAction.swipe`.
                // 是距離，不是位置；見 `InputAction.swipe`。
                guard let point else {
                    throw ActionFileError.missingPosition(verb: verb, line: line)
                }
                return .swipe(dx: Int(point.x), dy: Int(point.y))
            case "pinch", "rotate":
                // x and y are not a position here, the same way they are not
                // one for `scroll` -- see `InputAction.pinch` for what each
                // column means. `origin` is meaningless for both and a `frame`
                // on one of these rows is a sign the writer expected the
                // gesture to move somewhere.
                //
                // 此處的 x 與 y 不是位置,與它們在 `scroll` 上不是位置是同一回事——各欄位的意義見
                // `InputAction.pinch`。`origin` 對兩者都沒有意義,而這兩種列上出現 `frame`,
                // 就代表撰寫者誤以為這個手勢會移動到某處。
                guard let point else {
                    throw ActionFileError.missingPosition(verb: verb, line: line)
                }
                return verb == "pinch"
                    ? .pinch(scalePercent: Int(point.x), velocityPercent: Int(point.y))
                    : .rotate(degrees: Int(point.x), degreesPerSecond: Int(point.y))
            case "orient":
                // The orientation's name in the `key` column; see
                // `InputAction.orientation`. 方向名稱寫在 `key` 欄;見 `InputAction.orientation`。
                let names = ["portrait", "portraitUpsideDown", "landscapeLeft", "landscapeRight"]
                guard let name = value(5), names.contains(name) else {
                    throw ActionFileError.missingKey(verb: verb, line: line)
                }
                return .orientation(name)
            case "keydown": return .keyDown(try key())
            case "keyup": return .keyUp(try key())
            case "key": return .key(try key())
            case "taplabel":
                guard let label = value(5), !label.isEmpty else {
                    throw ActionFileError.missingKey(verb: verb, line: line)
                }
                // `x,y`, when given, is an offset in points from the text's centre:
                // a control beside a label that is the only unique text near it
                // (P41-change-seconds: the seconds field's "+" next to ".rows
                // seconds", 2026-10-29). The origin column does not apply.
                // 有 `x,y` 時，它是自文字中心起算、以點為單位的位移：用於旁邊只有某個標籤是唯一文字的控制項
                // (P41-change-seconds:".rows seconds" 旁邊秒數欄的「+」,2026-10-29)。origin 欄不適用。
                return .tapLabel(label, dx: point?.x ?? 0, dy: point?.y ?? 0)
            case "focus":
                // Column 9 (`target`), a tenth column older files do not have.
                // `value(_:)` returns nil for an index past the end, so every
                // existing file still parses unchanged -- adding a column here
                // costs nothing, while overloading `key` or `note` would have
                // made a window title look like a keystroke or a comment.
                // 第 9 欄（`target`），這是舊檔沒有的第十欄。`value(_:)` 對超出範圍的索引回傳 nil，
                // 因此每一個既有檔案都照舊解析得過——在此處新增一欄不花任何代價，而挪用 `key` 或
                // `note` 則會讓一個視窗標題看起來像一次按鍵或一句註解。
                guard let title = value(9), !title.isEmpty else {
                    throw ActionFileError.missingWindowTitle(line: line)
                }
                return .focus(window: title)
            case "sleep":
                guard let raw = value(6), let micros = Int(raw) else {
                    throw ActionFileError.badNumber(value(6) ?? "", line: line)
                }
                return .sleep(microseconds: micros)
            default:
                throw ActionFileError.unknownAction(verb, line: line)
        }
    }
}

/// Every case names the offending line, because a file is edited by hand and a
/// parse error without a line number sends the reader to the top of it.
public enum ActionFileError: Error, Equatable, CustomStringConvertible {
    case unknownAction(String, line: Int)
    case unknownKey(String, line: Int)
    case unknownButton(String, line: Int)
    case unknownOrigin(String, line: Int)
    case unknownPlatform(String, line: Int)
    case wrongPlatform(String, expected: ActionFilePlatform, line: Int)
    case missingKey(verb: String, line: Int)
    case missingButton(verb: String, line: Int)
    case missingPosition(verb: String, line: Int)
    case missingDuration(verb: String, line: Int)
    case missingWindowTitle(line: Int)
    case incompletePosition(line: Int)
    case badNumber(String, line: Int)

    public var description: String {
        switch self {
            case .unknownAction(let name, let line):
                "line \(line): unknown action '\(name)'"
            case .unknownKey(let name, let line):
                "line \(line): unknown key '\(name)'; names follow macOS, see the InputEvent README"
            case .unknownButton(let name, let line):
                "line \(line): unknown button '\(name)'; expected left, right or middle"
            case .unknownOrigin(let name, let line):
                "line \(line): unknown origin '\(name)'; expected client, frame or popover"
            case .unknownPlatform(let name, let line):
                "line \(line): unknown platform '\(name)'; expected any, macos, windows, gtk, ios or android"
            case .wrongPlatform(let actual, let expected, let line):
                "line \(line): action file is for \(actual), current backend is \(expected.rawValue)"
            case .missingKey(let verb, let line):
                "line \(line): '\(verb)' needs a key"
            case .missingButton(let verb, let line):
                "line \(line): '\(verb)' needs a button"
            case .missingWindowTitle(let line):
                "line \(line): 'focus' needs a window title in the 'target' column"
            case .missingPosition(let verb, let line):
                "line \(line): '\(verb)' needs x and y"
            case .missingDuration(let verb, let line):
                "line \(line): '\(verb)' needs a hold in micros; 500000 is the usual figure"
            case .incompletePosition(let line):
                "line \(line): x given without y, or y without x"
            case .badNumber(let raw, let line):
                "line \(line): '\(raw)' is not a number"
        }
    }
}
