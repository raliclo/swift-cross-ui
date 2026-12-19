import Testing

@_spi(Backends) @testable import SwiftCrossUI

/// `scui_args` on Android: see `LaunchArgumentWords`.
/// Android 的 `scui_args`:見 `LaunchArgumentWords`。
@Suite struct LaunchArgumentWordsTests {
    @Test func unquotedSplitsAsBefore() {
        #expect(
            LaunchArgumentWords.split("--debug -actionfile /data/local/tmp/P12.actions")
                == ["--debug", "-actionfile", "/data/local/tmp/P12.actions"]
        )
        #expect(LaunchArgumentWords.split("  --a   --b  ") == ["--a", "--b"])
        #expect(LaunchArgumentWords.split("") == [])
        #expect(LaunchArgumentWords.split("   ") == [])
    }

    @Test func spacesInsideQuotesStayInOneArgument() {
        #expect(LaunchArgumentWords.split("--title \"Dr Lin\"") == ["--title", "Dr Lin"])
        #expect(LaunchArgumentWords.split("--title 'Dr Lin'") == ["--title", "Dr Lin"])
        #expect(LaunchArgumentWords.split("--title Dr\\ Lin") == ["--title", "Dr Lin"])
        #expect(LaunchArgumentWords.split("--name=\"a b\"c") == ["--name=a bc"])
    }

    @Test func escapes() {
        #expect(LaunchArgumentWords.split("\"say \\\"hi\\\"\"") == ["say \"hi\""])
        #expect(LaunchArgumentWords.split("\"a\\\\b\"") == ["a\\b"])
        // Inside double quotes only \" and \\ are escapes, as in sh.
        // 雙引號內只有 \" 與 \\ 是跳脫，與 sh 相同。
        #expect(LaunchArgumentWords.split("\"a\\nb\"") == ["a\\nb"])
        #expect(LaunchArgumentWords.split("'a\\b'") == ["a\\b"])
    }

    @Test func emptyQuotesAreAnEmptyArgument() {
        #expect(LaunchArgumentWords.split("--x \"\" --y") == ["--x", "", "--y"])
        #expect(LaunchArgumentWords.split("''") == [""])
    }

    @Test func unterminatedQuoteKeepsTheText() {
        #expect(LaunchArgumentWords.split("--title \"Dr Lin") == ["--title", "Dr Lin"])
    }

    @Test func nonASCII() {
        #expect(LaunchArgumentWords.split("--lang zh-TW --title '林 醫師'") == ["--lang", "zh-TW", "--title", "林 醫師"])
    }
}
