import DefaultBackend
import Foundation
import SwiftCrossUI

// P136 SecureStorage keeps a login token across a process restart, in the OS's secure store,
// and removes it.
//
// The number was checked: `ls testapp` gives P0..P134, and plan-android-jni.md section 6.1
// gives P135 to ajni-webview-media and P136 to this branch (2026-12-19).
//
// Two launches make one check, so the value has to survive the process ending:
//
//   -p136 write   removes any old value, checks it is gone, stores the token through
//                 `SecureStorage` and 256 bytes 0...255 (the binary path: base64 on Linux,
//                 the credential blob on Windows, the GCM seal on Android), stores a second
//                 token through `@SecureStored`, and reads all three back in the same process.
//                 Logs "P136 WRITE PASS".
//   -p136 read    a NEW process: reads the three back and compares them with what write
//                 stored, then removes them (one through `remove(_:)`, one by setting the
//                 `@SecureStored` optional to nil) and checks they are gone. Logs
//                 "P136 READBACK PASS".
//
// Because read removes what it read, a read that is not preceded by a write fails: run
// `-p136 read` twice and the second logs "P136 READBACK FAIL (token: nothing stored ...)".
// That is how the check was seen to fail (actions/*/P136-*.actions).
//
// On macOS a third check runs across a rebuild: test_support/p136_rebuild_mac.zsh runs write, re-signs
// the binary (an ad-hoc signature changes with every rebuild) and runs `-p136 read-after-rebuild`,
// which logs "P136 REBUILD PASS" when the old token reads back (a signed app) or reads as
// SecureStorageError.accessDenied without a prompt (ad-hoc), and storing, reading and removing still
// work. See KeychainSecureStorageProvider for what was measured.
//
// With no `-p136` the window has Write, Read and Remove buttons for a run by hand. Every
// line goes to p136-debug-events.log (SCUI_DEBUG_EVENTS_DIR), stdout (logcat on Android) and
// the window.
//
// P136 SecureStorage 把登入 token 存在作業系統的安全存放區，跨越行程重啟後仍讀得到，並能移除。
//
// 編號查過:`ls testapp` 給出 P0..P134,plan-android-jni.md 6.1 節把 P135 給 ajni-webview-media、P136 給本分支
// (2026-12-19)。
//
// 兩次啟動構成一次檢查，所以值必須撐過行程結束:
//   -p136 write   移除舊值並確認已移除，經 `SecureStorage` 存入 token 與 256 個位元組 0...255(二進位路徑:Linux
//                 的 base64、Windows 的 credential blob、Android 的 GCM 封裝),經 `@SecureStored` 存入第二個 token,
//                 並在同一個行程中讀回三者。記下「P136 WRITE PASS」。
//   -p136 read    **新的**行程：讀回三者並與 write 所存的比較，然後移除(一個經 `remove(_:)`,一個把 `@SecureStored`
//                 的 optional 設為 nil),並確認已移除。記下「P136 READBACK PASS」。
//
// 因為 read 會移除它讀到的值，沒有先 write 的 read 會失敗：連續執行兩次 `-p136 read`,第二次記下
// 「P136 READBACK FAIL (token: nothing stored ...)」。檢查就是這樣被看到會失敗的。
//
// macOS 上另有跨越重建的第三項檢查:test_support/p136_rebuild_mac.zsh 執行 write、把執行檔重新簽章(ad-hoc 簽章每次重建都會變)、
// 再執行 `-p136 read-after-rebuild`:舊 token 讀得回來(有簽署的 app),或不跳詢問地讀成 SecureStorageError.accessDenied(ad-hoc),
// 且存入、讀回、移除仍可用時，記下「P136 REBUILD PASS」。實測結果見 KeychainSecureStorageProvider。
//
// 不帶 `-p136` 時視窗有 Write、Read、Remove 三個按鈕，供手動執行。每一行都寫到 p136-debug-events.log、stdout
// (Android 上是 logcat)與視窗。
//
// Build this file as a standalone app target.

enum P136 {
    static let title = "P136 Secure storage"
    static let tokenKey = "p136-login-token"
    static let token = "p136-token-7f3a-\u{5BC6}\u{78BC}"
    static let bytesKey = "p136-bytes"
    static let bytes = Data((0...255).map { UInt8($0) })
    static let wrappedKey = "p136-wrapped-token"
    static let wrappedToken = "p136-wrapped-value"

    static var mode: String {
        let arguments = CommandLine.arguments
        if let at = arguments.firstIndex(of: "-p136"), at + 1 < arguments.count {
            return arguments[at + 1]
        }
        return "manual"
    }

    static func log(_ message: String) {
        FileHandle.standardOutput.write(Data((message + "\n").utf8))
        let path = URL(
            fileURLWithPath: ProcessInfo.processInfo.environment["SCUI_DEBUG_EVENTS_DIR"]
                ?? FileManager.default.currentDirectoryPath
        ).appendingPathComponent("p136-debug-events.log")
        let data = Data("\(Date()) \(message)\n".utf8)
        if let handle = try? FileHandle(forWritingTo: path) {
            _ = try? handle.seekToEnd()
            try? handle.write(contentsOf: data)
            try? handle.close()
        } else {
            try? data.write(to: path)
        }
    }

    /// What a value reads as, for the log. / 值在 log 中的樣子。
    static func describe(_ data: Data?) -> String {
        guard let data else { return "nothing stored" }
        if let string = String(data: data, encoding: .utf8), data.count < 64 {
            return "\"\(string)\""
        }
        return "\(data.count) bytes"
    }
}

@main
struct P136App: App {
    var body: some Scene {
        WindowGroup(P136.title) {
            P136View()
        }
        .defaultSize(width: 520, height: 420)
    }
}

struct P136View: View {
    @Environment(\.secureStorage) var secureStorage
    @SecureStored(P136.wrappedKey) var wrapped: String?
    @State var lines: [String] = []
    @State var verdict = "Checking"
    @State var ran = false

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(P136.title)
            Text("mode: \(P136.mode), service: \(secureStorage.service)")
            Text(verdict)
            HStack {
                Button("Write") { write() }
                Button("Read") { read(removing: false) }
                Button("Remove") { remove() }
            }
            ForEach(0..<lines.count, id: \.self) { index in
                Text(lines[index])
            }
            Text("Expected: -p136 write logs P136 WRITE PASS; a later -p136 read logs P136 READBACK PASS.")
            Text("預期:-p136 write 記下 P136 WRITE PASS;之後的 -p136 read 記下 P136 READBACK PASS。")
        }
        .padding(24)
        .onAppear {
            guard !ran else { return }
            ran = true
            note("P136 provider \(type(of: secureStorage.provider)), service \(secureStorage.service)")
            switch P136.mode {
                case "write": write()
                case "read": read(removing: true)
                case "read-after-rebuild": readAfterRebuild()
                default: verdict = "manual: press Write, then relaunch and press Read"
            }
        }
    }

    func note(_ line: String) {
        P136.log(line)
        lines.append(line)
    }

    func finish(_ name: String, _ failures: [String]) {
        let result =
            failures.isEmpty ? "P136 \(name) PASS" : "P136 \(name) FAIL (\(failures.joined(separator: "; ")))"
        note(result)
        verdict = result
    }

    func write() {
        var failures: [String] = []
        do {
            try secureStorage.remove(P136.tokenKey)
            try secureStorage.remove(P136.bytesKey)
            if let old = try secureStorage.data(for: P136.tokenKey) {
                failures.append("token: still \(P136.describe(old)) after remove")
            }
            try secureStorage.set(P136.token, for: P136.tokenKey)
            try secureStorage.set(P136.bytes, for: P136.bytesKey)
            wrapped = P136.wrappedToken

            let token = try secureStorage.string(for: P136.tokenKey)
            note("P136 wrote token, reads back \(P136.describe(token.map { Data($0.utf8) }))")
            if token != P136.token { failures.append("token: reads back \(token ?? "nothing")") }
            let bytes = try secureStorage.data(for: P136.bytesKey)
            if bytes != P136.bytes { failures.append("bytes: reads back \(P136.describe(bytes))") }
            let stored = try secureStorage.string(for: P136.wrappedKey)
            note("P136 @SecureStored wrote \(P136.describe(stored.map { Data($0.utf8) }))")
            if stored != P136.wrappedToken { failures.append("@SecureStored: store holds \(stored ?? "nothing")") }
        } catch {
            failures.append("\(error)")
        }
        finish("WRITE", failures)
    }

    func read(removing: Bool) {
        var failures: [String] = []
        do {
            let token = try secureStorage.data(for: P136.tokenKey)
            note("P136 token after restart: \(P136.describe(token))")
            if token != Data(P136.token.utf8) {
                failures.append("token: \(P136.describe(token)), wrote \"\(P136.token)\"")
            }
            let bytes = try secureStorage.data(for: P136.bytesKey)
            note("P136 bytes after restart: \(P136.describe(bytes))")
            if bytes != P136.bytes { failures.append("bytes: \(P136.describe(bytes)), wrote 256 bytes 0...255") }
            note("P136 @SecureStored after restart: \(wrapped.map { "\"\($0)\"" } ?? "nil")")
            if wrapped != P136.wrappedToken { failures.append("@SecureStored: \(wrapped ?? "nil")") }

            if removing {
                try secureStorage.remove(P136.tokenKey)
                try secureStorage.remove(P136.bytesKey)
                wrapped = nil
                for key in [P136.tokenKey, P136.bytesKey, P136.wrappedKey] {
                    if let left = try secureStorage.data(for: key) {
                        failures.append("\(key): \(P136.describe(left)) after remove")
                    }
                }
                note("P136 removed: \(failures.isEmpty ? "all three gone" : "see failures")")
            }
        } catch {
            failures.append("\(error)")
        }
        finish("READBACK", failures)
    }

    /// macOS, after testapp/test_support/p136_rebuild_mac.zsh re-signed the binary that ran
    /// `-p136 write` (a new code signature, as every ad-hoc rebuild gets). A signed app reads the
    /// token back; an ad-hoc one must get accessDenied -- not nil, not a hang -- and must then still
    /// be able to store, read back and remove. Anything else fails.
    /// macOS 上，在 test_support/p136_rebuild_mac.zsh 把跑過 `-p136 write` 的執行檔重新簽章之後執行(新的簽章，如同每次
    /// ad-hoc 重建)。有簽署的 app 讀回 token;ad-hoc 的必須得到 accessDenied——不是 nil、不是卡住——之後仍要能存入、讀回、移除。
    /// 其他結果一律失敗。
    func readAfterRebuild() {
        var failures: [String] = []
        var outcome = ""
        do {
            let token = try secureStorage.data(for: P136.tokenKey)
            if token == Data(P136.token.utf8) {
                outcome = "the token survived the rebuild"
            } else {
                failures.append("token after rebuild: \(P136.describe(token)) -- neither the value nor an error")
            }
        } catch SecureStorageError.accessDenied(let error) {
            outcome = "accessDenied (\(error.code)): the rebuilt build may not read the old item"
        } catch {
            failures.append("token after rebuild: \(error)")
        }
        note("P136 after rebuild: \(outcome.isEmpty ? "see failures" : outcome)")
        do {
            try secureStorage.set(P136.token, for: P136.tokenKey)
            let again = try secureStorage.string(for: P136.tokenKey)
            if again != P136.token { failures.append("set after rebuild reads back \(again ?? "nothing")") }
            try secureStorage.remove(P136.tokenKey)
            try secureStorage.remove(P136.bytesKey)
            try secureStorage.remove(P136.wrappedKey)
            if let left = try secureStorage.data(for: P136.tokenKey) {
                failures.append("token: \(P136.describe(left)) after remove")
            }
            note("P136 after rebuild: set, read back and removed")
        } catch {
            failures.append("after rebuild: \(error)")
        }
        finish("REBUILD", failures)
    }

    func remove() {
        do {
            try secureStorage.remove(P136.tokenKey)
            try secureStorage.remove(P136.bytesKey)
            wrapped = nil
            note("P136 removed by hand")
        } catch {
            note("P136 remove failed: \(error)")
        }
    }
}
