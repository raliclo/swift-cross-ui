/// Splits one launch-argument string into words, the way a POSIX shell would.
///
/// Android has no command line: its harness passes one intent extra
/// (`scui_args`, see `AndroidLaunchArguments`) and argv is rebuilt from it.
/// It used to be split on every space, so a value with a space in it --
/// `--title "Dr Lin"`, a path -- arrived as two arguments and scripts had to
/// write `+` for the space. This understands the quoting a script writes:
///
/// - spaces, tabs and newlines separate words; runs of them count once;
/// - `'...'` keeps everything inside literally;
/// - `"..."` keeps everything inside, except that `\"` and `\\` are escapes;
/// - outside quotes, `\` makes the next character literal;
/// - `""` or `''` is an empty argument, not nothing.
///
/// A string with no quotes or backslashes splits exactly as before, so every
/// existing script keeps working. An unterminated quote runs to the end of the
/// string rather than dropping the text: a flag that arrives slightly wrong is
/// visible in the launch-argument log line, a flag that vanished is not.
///
/// 把一個啟動參數字串照 POSIX shell 的規則切成多個詞。
///
/// Android 沒有命令列:harness 只傳一個 intent extra(`scui_args`,見 `AndroidLaunchArguments`),
/// argv 由它重建。以前遇到空白就切，所以含空白的值——`--title "Dr Lin"`、一個路徑——會變成兩個參數，
/// 腳本只好用 `+` 代替空白。現在支援腳本會寫的引號:
///
/// - 空白、tab、換行分隔詞，連續多個只算一次;
/// - `'...'` 內一律照字面;
/// - `"..."` 內照字面，但 `\"` 與 `\\` 是跳脫;
/// - 引號外的 `\` 讓下一個字元照字面;
/// - `""` 或 `''` 是一個空參數，不是沒有參數。
///
/// 不含引號與反斜線的字串切法和以前完全一樣，所以既有腳本都不受影響。沒有收尾的引號會延伸到字串結尾，
/// 而不是把文字丟掉：一個稍微錯了的旗標會出現在 launch-argument 那行紀錄裡，消失的旗標則看不見。
@_spi(Backends)
public enum LaunchArgumentWords {
    public static func split(_ string: String) -> [String] {
        var words: [String] = []
        var current = ""
        // A word exists once a quote opens, even if nothing follows it, so
        // `""` yields an empty argument.
        // 只要開了引號，詞就存在，即使後面什麼都沒有，所以 `""` 會產生一個空參數。
        var inWord = false
        var iterator = string.makeIterator()

        while let character = iterator.next() {
            switch character {
                case " ", "\t", "\n", "\r":
                    if inWord {
                        words.append(current)
                        current = ""
                        inWord = false
                    }
                case "'":
                    inWord = true
                    while let next = iterator.next(), next != "'" {
                        current.append(next)
                    }
                case "\"":
                    inWord = true
                    while let next = iterator.next(), next != "\"" {
                        if next == "\\" {
                            guard let escaped = iterator.next() else { break }
                            if escaped != "\"" && escaped != "\\" {
                                current.append("\\")
                            }
                            current.append(escaped)
                        } else {
                            current.append(next)
                        }
                    }
                case "\\":
                    inWord = true
                    if let escaped = iterator.next() {
                        current.append(escaped)
                    }
                default:
                    inWord = true
                    current.append(character)
            }
        }
        if inWord {
            words.append(current)
        }
        return words
    }
}
