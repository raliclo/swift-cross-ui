// Hides every other app on macOS for a measurement or a recording, and shows them again
// afterwards: the counterpart of "show the desktop" on Windows. NSRunningApplication.hide
// needs no Automation or Accessibility permission, so it raises no dialog (2026-12-02).
//   xcrun swift testapp/test_support/mac_hide_others.swift hide STATE
//   xcrun swift testapp/test_support/mac_hide_others.swift unhide STATE
// `hide` writes the pids it hid to STATE, one per line; `unhide` shows exactly those again.
// 在 macOS 上為了量測或錄影隱藏其他所有 app,事後再讓它們出現：相當於 Windows 的「顯示桌面」。
// NSRunningApplication.hide 不需要「自動化」或「輔助使用」權限，所以不會跳出對話框(2026-12-02)。
// `hide` 把它隱藏的 pid 一行一個寫入 STATE;`unhide` 只讓那些 app 重新出現。
import AppKit

let arguments = CommandLine.arguments
guard arguments.count == 3, ["hide", "unhide"].contains(arguments[1]) else {
    FileHandle.standardError.write(Data("usage: mac_hide_others.swift hide|unhide STATE\n".utf8))
    exit(64)
}
let state = URL(fileURLWithPath: arguments[2])

if arguments[1] == "hide" {
    var hidden: [String] = []
    for app in NSWorkspace.shared.runningApplications
    where app.activationPolicy == .regular && !app.isHidden
        && app.processIdentifier != ProcessInfo.processInfo.processIdentifier
    {
        // Recorded whatever hide() returns: run from a script it returned false for every app
        // and hid them all the same (2026-12-02), so nothing was recorded and nothing shown again.
        // 不論 hide() 回傳什麼都記下：從腳本執行時它對每個 app 都回傳 false,卻照樣全部隱藏(2026-12-02),結果什麼都沒記、也沒恢復。
        _ = app.hide()
        hidden.append(String(app.processIdentifier))
        print("hid \(app.localizedName ?? "?") (\(app.processIdentifier))")
    }
    try? (hidden.joined(separator: "\n") + "\n").write(to: state, atomically: true, encoding: .utf8)
    // Let the window server finish before anything is launched or captured.
    // 讓 window server 處理完，再啟動或擷取任何東西。
    RunLoop.main.run(until: Date().addingTimeInterval(1))
} else {
    let text = (try? String(contentsOf: state, encoding: .utf8)) ?? ""
    for pid in text.split(separator: "\n").compactMap({ pid_t($0) }) {
        guard let app = NSRunningApplication(processIdentifier: pid) else { continue }
        _ = app.unhide()
        print("showed \(app.localizedName ?? "?") (\(pid))")
    }
    RunLoop.main.run(until: Date().addingTimeInterval(1))
}
