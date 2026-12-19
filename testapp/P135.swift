import DefaultBackend
import Foundation
import SwiftCrossUI

#if os(Windows)
    import WinSDK
#endif

// P135 A page in a WebView gets the camera and microphone through getUserMedia, decided by
// `.webViewMediaCapture { request in ... }` (BackendFeatures.WebViewMediaCapture).
//
// The number was checked: `ls testapp` gives P0..P134, and P136-P138 are taken by the branches
// ajni-secure-storage, ajni-notifications and ajni-push (plan-android-jni.md 6.1, 2026-12-19).
//
// The app writes a small page to a file and opens it in a WebView. A local file rather than a
// data: URL, because getUserMedia needs a secure context and a data: URL is an opaque origin,
// which is not one; file:// is (measured on WKWebView 2026-12-19: origin "file://", the request
// reached the delegate). Rather than meet.jit.si, so CI does not depend on a third party; the
// "Open Jitsi Meet" button loads https://meet.jit.si/<room> for checking a real call by hand.
//
// The page lists the devices (enumerateDevices), asks getUserMedia for the kinds that exist,
// and reports by navigating to itself with `?result=...`, which reaches the app through the
// WebView's onNavigate. The handler records every request. The verdict needs both halves:
//
//   grant (the default): every request came from origin "file://", together they asked for
//     exactly the kinds the page asked for, and the page got a stream with one track of each.
//   deny (`-expect deny`): the handler was asked and the page got NotAllowedError.
//
// `-decide grant|deny|prompt` makes the handler answer something other than what the verdict
// expects; `-decide deny` with the default `-expect grant` is how the check is shown to fail.
//
// Devices: the app sets SCUI_WEBVIEW_MOCK_MEDIA_DEVICES=1 (unless `-real-devices`), so WebKit
// (AppKit, UIKit, GTK on macOS and Linux) and WebView2 use fake capture devices: none of the CI
// runners or simulators has a camera, and WebKit does not even ask without a matching device.
// Android has no such switch; its emulator's own virtual camera and microphone are used, and
// the runtime permissions are granted by the action file's `# grant-permissions:` line
// (test_android.zsh), so the system dialog does not cover the window. If the page sees no
// device at all it reports "nodevices" and the app logs P135 UNAVAILABLE, never PASS.
//
// It logs "P135 PASS grant" / "P135 PASS deny" or "P135 FAIL (...)" / "P135 UNAVAILABLE (...)"
// to p135-debug-events.log (SCUI_DEBUG_EVENTS_DIR), stdout (logcat on Android) and the window.
//
// P135 WebView 中的頁面經 getUserMedia 取得相機與麥克風，由 `.webViewMediaCapture { request in ... }` 決定
// (BackendFeatures.WebViewMediaCapture)。
//
// 編號查過:`ls testapp` 給出 P0..P134,P136-P138 由 ajni-secure-storage、ajni-notifications、ajni-push 分支使用
// (plan-android-jni.md 6.1,2026-12-19)。
//
// app 把一個小頁面寫進檔案，在 WebView 中開啟。用本機檔案而非 data: URL,因為 getUserMedia 需要 secure context,
// data: URL 是 opaque origin,不算;file:// 算(2026-12-19 在 WKWebView 實測:origin「file://」,請求到達 delegate)。
// 不用 meet.jit.si,讓 CI 不依賴第三方；「Open Jitsi Meet」按鈕會載入 https://meet.jit.si/<room>,供人工檢查真實通話。
//
// 頁面列出裝置(enumerateDevices),只對存在的種類呼叫 getUserMedia,再以 `?result=...` 導覽到自己來回報，經 WebView
// 的 onNavigate 到達 app。handler 記錄每個請求。結論兩半都要:grant(預設):每個請求的 origin 都是「file://」,合起來
// 索取的種類恰好是頁面索取的種類，頁面取得的 stream 每種各一軌。deny(`-expect deny`):handler 有被詢問，頁面得到
// NotAllowedError。`-decide grant|deny|prompt` 讓 handler 回答與結論預期不同的值;預設 `-expect grant` 加
// `-decide deny` 就是證明檢查會失敗的方式。
//
// 裝置:app 會設定 SCUI_WEBVIEW_MOCK_MEDIA_DEVICES=1(除非 `-real-devices`),讓 WebKit(AppKit、UIKit、macOS 與 Linux
// 上的 GTK)與 WebView2 使用假的擷取裝置:CI runner 與模擬器都沒有相機，而沒有相符裝置時 WebKit 根本不會詢問。Android
// 沒有這種開關，用 emulator 自己的虛擬相機與麥克風，執行期權限由動作檔的 `# grant-permissions:` 行授予
// (test_android.zsh),系統對話框才不會蓋住視窗。頁面完全看不到裝置時回報「nodevices」,app 記下 P135 UNAVAILABLE,
// 絕不是 PASS。
//
// 結果「P135 PASS grant」/「P135 PASS deny」或「P135 FAIL (...)」/「P135 UNAVAILABLE (...)」寫到 p135-debug-events.log
// (SCUI_DEBUG_EVENTS_DIR)、stdout(Android 上是 logcat)與視窗。
//
// Build this file as a standalone app target.

enum P135 {
    static let title = "P135 WebView camera and microphone"

    /// What the verdict expects, and what the handler answers.
    /// 結論預期的值，以及 handler 回答的值。
    static let expected = argument("-expect") ?? "grant"
    static let decided = argument("-decide") ?? expected

    nonisolated(unsafe) static var requests: [WebViewMediaCaptureRequest] = []
    /// What the backend reported for each request (onOutcome). 後端為每個請求回報的結果(onOutcome)。
    nonisolated(unsafe) static var outcomes: [WebViewMediaCaptureOutcome] = []

    static func argument(_ name: String) -> String? {
        let arguments = CommandLine.arguments
        guard let index = arguments.firstIndex(of: name), index + 1 < arguments.count else {
            return nil
        }
        return arguments[index + 1]
    }

    static func log(_ message: String) {
        FileHandle.standardOutput.write(Data((message + "\n").utf8))
        let path = URL(
            fileURLWithPath: ProcessInfo.processInfo.environment["SCUI_DEBUG_EVENTS_DIR"]
                ?? FileManager.default.currentDirectoryPath
        ).appendingPathComponent("p135-debug-events.log")
        let data = Data("\(Date()) \(message)\n".utf8)
        if let handle = try? FileHandle(forWritingTo: path) {
            _ = try? handle.seekToEnd()
            try? handle.write(contentsOf: data)
            try? handle.close()
        } else {
            try? data.write(to: path)
        }
    }

    /// Fake capture devices for the web engines; see the header. Before any web view exists.
    /// 給網頁引擎的假擷取裝置；見檔頭。在任何網頁視圖存在之前。
    static func useMockDevices() {
        guard !CommandLine.arguments.contains("-real-devices") else { return }
        #if os(Windows)
            "SCUI_WEBVIEW_MOCK_MEDIA_DEVICES".withCString(encodedAs: UTF16.self) { name in
                "1".withCString(encodedAs: UTF16.self) { value in
                    _ = SetEnvironmentVariableW(name, value)
                }
            }
        #else
            setenv("SCUI_WEBVIEW_MOCK_MEDIA_DEVICES", "1", 1)
        #endif
    }

    /// A folder the app may write and its web view may read.
    /// app 可寫、其網頁視圖可讀的資料夾。
    static var folder: URL {
        #if os(Android)
            // The app's own cache folder, /data/data/<package>/cache; the package name is
            // the process name. app 自己的 cache 資料夾；套件名稱即行程名稱。
            let command = (try? String(contentsOfFile: "/proc/self/cmdline", encoding: .utf8)) ?? ""
            let package = command.split(separator: "\0").first.map(String.init) ?? ""
            return URL(fileURLWithPath: "/data/data/\(package)/cache", isDirectory: true)
        #elseif os(iOS)
            return FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
        #else
            return FileManager.default.temporaryDirectory
        #endif
    }

    static let page = """
        <!doctype html>
        <html><head><meta name="viewport" content="width=device-width">
        <title>P135</title></head>
        <body style="font: 16px sans-serif">
        <p id="status">P135 page: asking for camera and microphone</p>
        <script>
        (async () => {
          const query = new URLSearchParams(location.search);
          const status = document.getElementById("status");
          if (query.has("result")) {
            status.textContent = "P135 page result: " + query.get("result");
            return;
          }
          const report = (result) =>
            location.replace(location.pathname + "?result=" + encodeURIComponent(result));
          // A call that never settles is reported by name rather than left to the
          // app's 20-second timeout. 永不完成的呼叫以名稱回報，而不是留給 app 的 20 秒逾時。
          const within = (promise, name, ms) => Promise.race([promise, new Promise((_, reject) =>
            setTimeout(() => reject({ name: name + "-never-settled(" + document.visibilityState + (document.hasFocus() ? ",focused" : ",unfocused") + ")" }), ms))]);
          let asked = "";
          let listed = true;
          try {
            if (!navigator.mediaDevices) {
              report("error:no-mediaDevices,secure=" + window.isSecureContext);
              return;
            }
            const devices = await within(navigator.mediaDevices.enumerateDevices(), "enumerateDevices", 6000);
            let camera = devices.some((d) => d.kind === "videoinput");
            let microphone = devices.some((d) => d.kind === "audioinput");
            if (!camera && !microphone) {
              // An engine may list nothing before permission is given; ask for both, and
              // call it no devices only if getUserMedia then finds none. 引擎可能在授權前什麼都不列出;
              // 仍索取兩者，只有 getUserMedia 也找不到時才算沒有裝置。
              listed = false; camera = true; microphone = true;
            }
            asked = (camera ? "camera" : "") + (camera && microphone ? "+" : "") + (microphone ? "microphone" : "");
            const stream = await within(navigator.mediaDevices.getUserMedia({ video: camera, audio: microphone }), "getUserMedia", 12000);
            const video = stream.getVideoTracks().length;
            const audio = stream.getAudioTracks().length;
            stream.getTracks().forEach((track) => track.stop());
            report("ok,asked=" + asked + ",video=" + video + ",audio=" + audio);
          } catch (error) {
            if (!listed && (error.name === "NotFoundError" || error.name === "OverconstrainedError")) {
              report("nodevices,error=" + error.name);
              return;
            }
            report("error:" + error.name + ",asked=" + asked);
          }
        })();
        </script>
        </body></html>
        """

    /// Writes the page and returns its URL. 寫出頁面並回傳其 URL。
    static func pageURL() -> URL {
        let directory = folder.appendingPathComponent("scui-p135", isDirectory: true)
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let file = directory.appendingPathComponent("p135-media.html")
        do {
            try Data(page.utf8).write(to: file)
        } catch {
            log("P135 could not write the page to \(file.path): \(error)")
        }
        return file
    }

    static func describe(_ kinds: WebViewMediaCaptureRequest.Kinds) -> String {
        [kinds.contains(.camera) ? "camera" : nil, kinds.contains(.microphone) ? "microphone" : nil]
            .compactMap { $0 }.joined(separator: "+")
    }

    /// The verdict for the page's `result`. 依頁面的 `result` 得出結論。
    static func verdict(for result: String?) -> String {
        let asked = requests.map { "\(describe($0.kinds)) from \($0.origin.absoluteString)" }
        let reported = outcomes.map { outcome -> String in
            switch outcome {
                case .granted(let kinds): "granted \(describe(kinds))"
                case .denied: "denied"
                case .askedByEngine: "asked by the engine"
            }
        }
        let summary = "requests [\(asked.joined(separator: "; "))], page \(result ?? "(no result)")"
            + ", outcomes [\(reported.joined(separator: "; "))]"
        guard let result else {
            return "P135 FAIL (no result from the page within the time; \(summary))"
        }
        if result.hasPrefix("nodevices") {
            // With the test aid on, the devices are ours to provide, so seeing none is a
            // failure of the aid, not missing hardware; UNAVAILABLE is only for -real-devices.
            // 測試輔助開啟時裝置由我們提供，看不到裝置是輔助失敗，不是硬體不存在;UNAVAILABLE 只用於 -real-devices。
            #if os(Android)
                let fakeDevices = false  // Android has no fake-device switch. Android 沒有假裝置開關。
            #else
                let fakeDevices = ProcessInfo.processInfo.environment["SCUI_WEBVIEW_MOCK_MEDIA_DEVICES"] == "1"
            #endif
            if fakeDevices {
                return "P135 FAIL (SCUI_WEBVIEW_MOCK_MEDIA_DEVICES=1, yet the page sees no fake camera or microphone; \(summary))"
            }
            return "P135 UNAVAILABLE (the page sees no camera or microphone; \(summary))"
        }
        let fields = Dictionary(
            result.split(separator: ",").compactMap { field -> (String, String)? in
                let parts = field.split(separator: "=", maxSplits: 1)
                return parts.count == 2 ? (String(parts[0]), String(parts[1])) : nil
            },
            uniquingKeysWith: { first, _ in first }
        )
        let pageAsked = fields["asked"] ?? ""
        var failures: [String] = []
        if requests.isEmpty {
            failures.append("the handler was never asked")
        }
        if outcomes.count != requests.count {
            failures.append("\(outcomes.count) outcomes for \(requests.count) requests")
        }
        switch expected {
            case "deny":
                if outcomes.contains(where: { $0 != .denied }) {
                    failures.append("an outcome was not denied")
                }
                if !result.hasPrefix("error:NotAllowedError") {
                    failures.append("the page did not get NotAllowedError")
                }
            default:
                let union = requests.reduce(into: WebViewMediaCaptureRequest.Kinds()) { $0.formUnion($1.kinds) }
                if describe(union) != pageAsked {
                    failures.append("the handler was asked for \(describe(union)), the page asked for \(pageAsked)")
                }
                for (request, outcome) in zip(requests, outcomes) where outcome != .granted(request.kinds) {
                    failures.append("\(describe(request.kinds)) was not reported granted")
                }
                if let origin = requests.first(where: { $0.origin.absoluteString != "file://" })?.origin {
                    failures.append("a request came from \(origin), not file://")
                }
                if !result.hasPrefix("ok,") {
                    failures.append("the page got no stream")
                } else {
                    let video = fields["video"] ?? "", audio = fields["audio"] ?? ""
                    if video != (pageAsked.contains("camera") ? "1" : "0") {
                        failures.append("video tracks \(video)")
                    }
                    if audio != (pageAsked.contains("microphone") ? "1" : "0") {
                        failures.append("audio tracks \(audio)")
                    }
                }
        }
        return failures.isEmpty
            ? "P135 PASS \(expected) (\(summary))"
            : "P135 FAIL (\(failures.joined(separator: "; ")); \(summary))"
    }
}

@main
struct P135App: App {
    init() {
        P135.useMockDevices()
    }

    var body: some Scene {
        WindowGroup(P135.title) {
            P135View()
        }
        .defaultSize(width: 560, height: 520)
    }
}

struct P135View: SwiftCrossUI.View {
    @State var url = P135.pageURL()
    @State var verdict = "Waiting for the page"
    @State var finished = false

    var body: some SwiftCrossUI.View {
        VStack(alignment: .leading, spacing: 10) {
            Text(P135.title)
            Text(verdict)
            Text("The handler answers \(P135.decided).")
            Button("Open Jitsi Meet") {
                url = URL(string: "https://meet.jit.si/scui-p135-\(Int(Date().timeIntervalSince1970))")!
            }
            WebView($url)
                .webViewMediaCapture { request in
                    P135.requests.append(request)
                    P135.log("P135 request \(P135.describe(request.kinds)) from \(request.origin) -> \(P135.decided)")
                    switch P135.decided {
                        case "deny": return .deny
                        case "prompt": return .prompt
                        default: return .grant
                    }
                } onOutcome: { request, outcome in
                    P135.outcomes.append(outcome)
                    P135.log("P135 outcome for \(P135.describe(request.kinds)): \(outcome)")
                }
                .frame(minHeight: 200)
            Text("Expected: P135 PASS \(P135.expected), after the page reports.")
            Text("預期：頁面回報後顯示 P135 PASS \(P135.expected)。")
        }
        .padding(20)
        .onChange(of: url) {
            report(url)
        }
        .onAppear {
            P135.log("P135 page \(url.absoluteString), expect \(P135.expected), handler answers \(P135.decided)")
            DispatchQueue.main.asyncAfter(deadline: .now() + 20) {
                finish(nil)
            }
        }
    }

    func report(_ url: URL) {
        guard url.isFileURL,
            let items = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems,
            let result = items.first(where: { $0.name == "result" })?.value
        else { return }
        P135.log("P135 page result \(result)")
        finish(result)
    }

    func finish(_ result: String?) {
        guard !finished else { return }
        finished = true
        let line = P135.verdict(for: result)
        P135.log(line)
        verdict = line
    }
}
