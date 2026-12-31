# todo

## WinUI failures from the all-Pn CI sweep / 全 Pn CI 掃描的 WinUI 失敗（2026-12-23, Windows）

Branch pn-win-fixes, from ci-pn-groups. Source: run 51322301417, windows job, P1-P10.
分支 pn-win-fixes，源自 ci-pn-groups。來源：run 51322301417 的 windows 工作，P1-P10。

- [x] P10-ctrl-q: Ctrl+Q reached the window (foreground, all 5 actions sent) but WinUIBackend had no quit shortcut; GtkBackend binds <Control>q itself. Added; passed in run 51339351112: the app ended itself, exit code 0, and P10's other three files still pass.
  P10-ctrl-q：Ctrl+Q 有送到視窗（在前景，5 個動作都送出），但 WinUIBackend 沒有結束快捷鍵；GtkBackend 自己綁了 <Control>q。已補上，run 51339351112 通過：app 自己結束、結束碼 0，P10 其他三份檔案仍通過。
- [x] P5-stacked-alerts: the only file held GtkBackend coordinates; now a -gtk4 twin and a WinUI file. Passed: WinUI run 51348022245, Windows GTK run 51343315652.
  P5-stacked-alerts：唯一的檔案是 GtkBackend 的座標；現在有 -gtk4 對應檔與 WinUI 檔。通過：WinUI run 51348022245、Windows GTK run 51343315652。
- [x] P6-transport-toggles: the runner has no video; one is generated with ffmpeg. Playback then stalled because a stopped session ended only Chocolatey's ffmpeg launcher and left the real ffmpeg; P6 now ends the whole process tree, and the file requires playback after the last change. Passed in WinUI runs 51370082285 and 51370090676, every session started playing.
  P6-transport-toggles：runner 上沒有影片，改用 ffmpeg 產生。之後播放會卡住，因為停止工作時只結束了 Chocolatey 的 ffmpeg 啟動器，留下真正的 ffmpeg；P6 現在會結束整個行程樹，動作檔也要求最後一次變更後確實播放。WinUI run 51370082285 與 51370090676 通過，每個工作都有開始播放。
- [x] WinUIBackend reported a slider value set from code as the user's, so P6 sought and restarted about once a second (same two runs). It is no longer reported: in run 51378114156 P6 restarted only for the three clicks that ask for it, and P61 still passes.
  WinUIBackend 會把程式設定的滑桿數值當成使用者的回報，P6 因此約每秒跳轉並重啟一次（同樣那兩次 run）。現在不再回報：run 51378114156 中 P6 只因三次操作而重啟，P61 仍通過。
- [x] P21-slider-step and P21-buttons-and-disabled held GtkBackend positions; the second missed every control on WinUI and still passed, as it had no expect: line. Both now have a -gtk4 twin, a WinUI file and a pass condition. Passed: WinUI run 51386339017, Windows GTK run 51386346511.
  P21-slider-step 與 P21-buttons-and-disabled 是 GtkBackend 的位置；後者在 WinUI 上每個控制項都沒點到，卻因沒有 expect: 行而仍算通過。兩者現在都有 -gtk4 對應檔、WinUI 檔與通過條件。通過：WinUI run 51386339017、Windows GTK run 51386346511。
- [x] P10-secondary-and-longpress on Windows GTK: the only file held WinUI positions, 25 px above the row; a -gtk4 twin is added. Passed in run 51343315652, long press included.
  Windows GTK 的 P10-secondary-and-longpress：唯一的檔案是 WinUI 的位置，比該列高 25 px；已補 -gtk4 對應檔。run 51343315652 通過，含長按。
- [ ] P6-transport-toggles on macOS CI: same missing video; test_P6.zsh generates it there too, and the macos job needs ffmpeg installed.
  macOS CI 的 P6-transport-toggles：同樣缺影片；test_P6.zsh 在那裡也會產生，macos 工作需要安裝 ffmpeg。
- [x] Action files that missed their controls and still passed (WinUI sweep, run 51490190840; branch win-action-files): 17 files in actions/win now name controls by label and carry a pass condition: P1, P3, P4, P13, P15, P17, P20, P23 (4), P41 (3), P45, P53, P92. All pass on both Windows backends (runs 51513907697, 51513912499, 51552305109, 51552309968, 51579624783).
  點擊落空卻仍算通過的動作檔(WinUI 掃描,run 51490190840;分支 win-action-files):actions/win 的 17 份檔案改以標籤指名控制項，並有通過條件：P1、P3、P4、P13、P15、P17、P20、P23(4 份)、P41(3 份)、P45、P53、P92。在兩個 Windows backend 上全部通過(run 51513907697、51513912499、51552305109、51552309968、51579624783)。
- [x] WinUI: a Toggle in a Menu never changed anything (P19, P20; CI runs 51517314959, 51513907697). The click handler held the item weakly and the wrapper was gone. Fixed on win-sweep-defects; P19 and P20 pass in CI run 51552305109.
  WinUI:選單裡的 Toggle 從來沒有作用(P19、P20;CI run 51517314959、51513907697)。點擊 handler 只以 weak 持有項目，而包裝早已釋放。已在 win-sweep-defects 修正，P19、P20 在 CI run 51552305109 通過。
- [x] WinUI: changing the locale of a graphical DatePicker on screen hung the app for minutes (P41). A CalendarView cannot change Language once loaded; it is now rebuilt. Here: over 150 s before, 0.6-0.75 s after, four locales (SCUI_P41_SWITCH_LOCALE). P41-locale-* pass in CI run 51552305109.
  WinUI:更換已上畫面之 graphical DatePicker 的 locale,app 會卡住數分鐘(P41)。CalendarView 載入後不能換 Language,現在改為重建。本機：修正前超過 150 秒，修正後 0.6-0.75 秒，四種 locale(SCUI_P41_SWITCH_LOCALE)。P41-locale-* 在 CI run 51552305109 通過。
- [x] Every platform: a ForEach committed twice with no layout between trapped in a redistributing stack (P41 launched with SCUI_P41_LOCALE=en_US). ForEach now keeps its child list. Launches fixed here; P13 and P41 pass on Windows (both backends), Linux and macOS (runs 51552305109, 51552309968, 51552315218, 51552320677). Host tests: 551 passed on Linux (run 51579620230).
  所有平台：ForEach 若在沒有排版的情況下連續 commit 兩次，會在重新分配空間的 stack 中中止(以 SCUI_P41_LOCALE=en_US 啟動的 P41)。ForEach 現在保留子節點清單。本機啟動已修好；P13、P41 在 Windows(兩個 backend)、Linux、macOS 通過(run 51552305109、51552309968、51552315218、51552320677)。主機測試在 Linux 通過 551 項(run 51579620230)。
- [ ] GTK: Snapshot on a mesh view ended the process where there is no OpenGL (P72, CI run 51517319098). It now reports why and returns nothing (P72-stop-and-check passes, run 51552309968). The mesh view itself still draws nothing there while reporting "supported: yes". P72 now asks GDK and says "NO, <reason>" (seen in run 52975669494). Drawing there without OpenGL is still open.
  GTK:在沒有 OpenGL 的環境按 mesh view 的 Snapshot 會讓行程結束(P72,CI run 51517319098)。現在會說明原因並回傳空值。但 mesh view 在那裡仍然什麼都沒畫，卻回報「supported: yes」。P72 現在會詢問 GDK,並顯示「NO, <原因>」(run 52975669494 已見到)。在那裡不靠 OpenGL 繪圖仍未完成。
- [ ] WinUI: entering P72's mesh view sometimes leaves the arrow until the pointer moves again; then it is the crosshair, also while it redraws (run 52384260120). P72-cursor checks after a second move. Why the first move is missed is not known.
  WinUI:指標移入 P72 的 mesh view 時，有時仍是箭頭，再動一次就變成十字，重繪中也一樣(run 52384260120)。P72-cursor 改在第二次移動後檢查。第一次移動為何沒有生效，原因不明。
- [x] GTK: P80-cursor holds WinUI positions; it reads arrow at all of them and still passes (run 51517319098). Needs a -gtk4 twin and expect lines. Both written; all seven points read right on both backends (runs 52975669494, 52975664963).
  GTK:P80-cursor 是 WinUI 的位置；每一點都讀到 arrow 卻仍算通過(run 51517319098)。需要 -gtk4 對應檔與 expect 行。兩者已寫好；七個點在兩個 backend 都讀對(run 52975669494、52975664963)。
- [x] WinUI: the title bar stayed white in dark mode, and dark content and menu bars were unreadable (P15, P71, P92). Title bar black in CI run 51536688241, the rest in 51516663051.
  WinUI:深色模式下標題列仍是白色，深色內容與選單列無法辨讀(P15、P71、P92)。CI run 51536688241 中標題列為黑色，其餘見 51516663051。
- [x] P13-zorder on WinUI: Reverse was off the bottom of the screen and Tab did not reach it; P13 now draws it beside the title and every platform finds it by label. Passes on windows, windows-gtk and macos (runs 51552305109, 51552309968, 51552320677); macos-gtk too (run 52391644293).
  WinUI 的 P13-zorder:Reverse 在螢幕下緣之外，Tab 也到不了；P13 現在把它畫在標題旁，各平台都以標籤找它。windows、windows-gtk、macos 已通過(run 51552305109、51552309968、51552320677);macos-gtk 也已通過(run 52391644293)。
- [x] The Windows replayer moves the pointer to the screen edge when a target is off the screen, and still reports `replayed` (Win32Synthesiser). It should fail. It does: a click at y 5000 fails with rc 6 (run 53000404954), and no file of the full sweeps is affected.
  Windows 重放程式在目標位於螢幕之外時，把指標停在螢幕邊緣，仍回報 `replayed`(Win32Synthesiser)。應該要失敗。現在會:y 5000 的點擊以 rc 6 失敗(run 53000404954),完整掃描的檔案都不受影響。
- [x] WinUI: three more colours are looked up in `Application.resources`, so they may ignore a colour scheme set on the view: the sidebar background, the destructive label, the focus stroke. Not checked on screen. All three did, on a dark system with a light window. Fixed on win-ui-polish and checked on screen in both schemes (P15-theme-colours-light, -dark; also run 53000480953).
  WinUI:還有三個顏色取自 `Application.resources`,可能不理會 view 上設定的 color scheme:側欄背景、destructive 標籤、焦點外框。尚未在畫面上檢查。在深色系統上開淺色視窗時，三者都錯。已在 win-ui-polish 修正，並在畫面上檢查過兩種配色(P15-theme-colours-light、-dark;另見 run 53000480953)。
- [x] WinUI, seen in captures: titles lose the bottom of their descenders (P13, P15 "height", P34), and P36's Tagged picker lacks its right border. Both fixed on win-ui-polish; checked on screen (P15, P36), and all 90 files of the WinUI sweep pass (run 52975664963).
  WinUI,由擷圖看到：標題字母的下伸部分被切掉(P13、P15 的「height」、P34),P36 的 Tagged picker 缺少右側框線。兩者已在 win-ui-polish 修正，並在畫面上檢查過(P15、P36);WinUI 掃描的 90 份檔案全部通過(run 52975664963)。
- [x] P57 and P69 did not compile on WinUI: calls that can throw had no `try` (same run). Fixed; both pass on both Windows backends (runs 51552305109, 51552309968, 51517314959, 51517319098).
  P57 與 P69 在 WinUI 上無法編譯：會拋錯的呼叫沒有 `try`(同一次 run)。已修正，兩者在兩個 Windows backend 上通過(run 51552305109、51552309968、51517314959、51517319098)。
- [x] P26 never opened its window on a CI Windows runner: test_P26.zsh ran its cache checks through WSL. A `-win` run leaves them out and says so. P26 passes on both (runs 51513907697, 51513912499). The appCache itself is still unchecked on Windows.
  P26 在 CI 的 Windows runner 上從未開啟視窗：test_P26.zsh 經由 WSL 執行快取檢查。`-win` 執行現在會略過並說明。兩個 backend 都通過(run 51513907697、51513912499)。Windows 上的 appCache 本身仍未檢查。
- [x] P75-close-the-window failed on Windows GTK (exit 7, run 51494855384) because the window had closed before the first screenshot. test_common.zsh accepts that only when the file says `# expect: process-exits` and the app ended itself; a window that stays open fails with 8. Passes on both (runs 51513907697, 51513912499).
  P75-close-the-window 在 Windows GTK 上失敗(exit 7,run 51494855384)，因為視窗在第一張截圖前就關了。test_common.zsh 只在檔案寫了 `# expect: process-exits` 且 app 確實自己結束時才接受；視窗沒關則以 8 失敗。兩個 backend 都通過(run 51513907697、51513912499)。
- [x] WinUI apps die at launch with 0xC0000409, about 6 launches in 100 (P2 on the runner, 15 of 200 alone in run 51480116442). Cause, run 51496568603: `attachToParentConsole` ran twice; `FreeConsole` closes the five handles the process started with every time it is called, and the second call closed whatever had reused their values, in all 15 deaths a registry key COM held. Now it runs once: 15 deaths in 250 launches run twice, 0 in 250 run once, 0 in 250 not run. Shipped code: 750 launches, none died (run 51512077371).
  WinUI app 啟動時以 0xC0000409 結束，約每 100 次 6 次（runner 上的 P2，run 51480116442 單獨啟動 200 次中 15 次）。原因見 run 51496568603：`attachToParentConsole` 執行了兩次；`FreeConsole` 每次被呼叫都會關掉行程啟動時的那五個 handle，第二次關掉的是重用了那些數值的東西，15 次當機中每次都包含 COM 持有的登錄機碼。現在只執行一次：執行兩次 250 次啟動當 15 次，一次為 0，不執行為 0。正式程式碼：啟動 750 次，沒有一次當掉(run 51512077371)。

## Screenshot follow-up / 截圖修正後續（2026-12-05）

The visual review of CI run 47126943664 found defects despite passing geometry/log checks. The current target-platform validation status follows.
CI 47126943664 的尺寸／日誌判定雖通過，截圖仍有缺陷。以下列出目前各平台的驗證狀態。

Local captures checked: iOS P132 blend pixels, P2/P30/P39 phone layouts and P119 cycle 20/20; Android API 34 P2/P30/P39/P48 and P119 cycle 20/20, API 36 P131 with the keyboard dismissed; macOS GTK P12/P122/P129 and P48 with all RGB sliders.
已檢查本機截圖：iOS P132 混色像素、P2/P30/P39 手機版面、P119 20/20；Android API 34 的 P2/P30/P39/P48 與 P119 20/20，以及 API 36 的 P131 關閉鍵盤後完整判定；macOS GTK 的 P12/P122/P129 與展開全部 RGB 滑桿的 P48。

- [x] Windows, Windows GTK and Linux CI passed in 47539335453. Screenshots confirm the P2 idle editor border, P12 final state, P122 spacing/truncation and P129 large button. Windows and Windows GTK show all P48 RGB sliders; Linux still needs a post-expansion scroll (below).
  Windows、Windows GTK 與 Linux 的 CI 47539335453 通過；截圖確認 P2 未聚焦外框、P12 最終狀態、P122 字距／截斷與 P129 large 按鈕。Windows 兩種 backend 顯示全部 P48 RGB 滑桿；Linux 仍需展開後捲動（如下）。
- [x] Automatic Cairo selection is confirmed on Apple Software Renderer in CI 47721997838. All four window PNGs pass independent local pixel checks and visual review. Its final CI checker compilation failed because the selected Swift clang had no SDK; the workflow now supplies an explicit macOS sysroot and awaits rerun.
  CI 47721997838 已確認 Apple Software Renderer 自動選用 Cairo；四張視窗 PNG 均通過獨立本機像素檢查與人工看圖。最後的 CI 檢查器編譯因 Swift clang 缺少 SDK 而失敗；workflow 已補明確 macOS sysroot，仍待重跑。
- [ ] macOS GTK on CI draws with Cairo, not GL: a workaround, not a fix. `scui_gtk_configure_renderer` (Sources/GtkCHelpers/gtk_renderer_selection.c) picks Cairo only when GL_RENDERER is "Apple Software Renderer", the GitHub macOS VM's driver. Under that driver GL still draws full-strength blend modes (plusDarker, plusLighter, opacity multiply) unblended, and CI no longer sees it. Hardware GL, the path every real Mac takes, never runs on CI. So before a change to GtkBackend drawing lands, every macOS GTK Pn in CI's SWEEP_APPS is also run on a real-GPU Mac: `GSK_DEBUG=renderer zsh testapp/sweep_apple.zsh --macos-gtk4 <SWEEP_APPS>`, then check_p132_screenshot.py and check_effects_screenshot.py, and the app logs must name GskGLRenderer. Open until GL draws the blends right on Apple Software Renderer or CI gets a hardware GPU.
  CI 上的 macOS GTK 以 Cairo 繪製而非 GL：這是避開，不是修好。`scui_gtk_configure_renderer`（Sources/GtkCHelpers/gtk_renderer_selection.c）只在 GL_RENDERER 為 GitHub macOS 虛擬機的「Apple Software Renderer」時改用 Cairo。該驅動下 GL 仍把全強度混色（plusDarker、plusLighter、opacity multiply）畫成未混合，CI 已看不到。真機都走的硬體 GL 從不在 CI 上執行。因此改動 GtkBackend 繪製的變更在合入前，CI SWEEP_APPS 中每個 macOS GTK Pn 都要在有真 GPU 的 Mac 上再跑一次：`GSK_DEBUG=renderer zsh testapp/sweep_apple.zsh --macos-gtk4 <SWEEP_APPS>`，再跑 check_p132_screenshot.py 與 check_effects_screenshot.py，且 app 日誌必須是 GskGLRenderer。直到 GL 在 Apple Software Renderer 上畫對混色、或 CI 有硬體 GPU 為止。
  - 2026-12-08, Apple M4 (Mac16,10), land-p132 5509e629, Retina scale 2: every surface used GskGLRenderer (305 log lines, none Cairo). 30 of 31 action files passed; P120-compact-row-then-back failed once ("no shown view has the text ‹ Back") and passed in both reruns, a replay flake, not a drawing defect. All 11 P132 expect lines MET (plusDarker 26,0,79 against 26,0,78; destinationOut alpha 0). check_p132_screenshot.py and check_effects_screenshot.py (P30, P39) PASS.
    2026-12-08，Apple M4（Mac16,10），land-p132 5509e629，Retina 2 倍：所有 surface 都用 GskGLRenderer（305 行日誌，沒有 Cairo）。31 份動作檔通過 30 份；P120-compact-row-then-back 失敗一次（「no shown view has the text ‹ Back」），兩次重跑都通過，屬重放偶發，不是繪製缺陷。P132 的 11 行 expect 全部 MET（plusDarker 26,0,79，預期 26,0,78；destinationOut alpha 0）。check_p132_screenshot.py 與 check_effects_screenshot.py（P30、P39）PASS。
- [x] Changed iOS actions passed in CI 47539335453 with matching Xcode/CoreSimulator. The P131 screenshot shows PASS with all native hits and the keyboard dismissed. The local CoreSimulator version limitation remains local only.
  已變更的 iOS 動作在相容 Xcode／CoreSimulator 的 CI 47539335453 通過；P131 截圖顯示完整 PASS、所有原生命中且鍵盤已關閉。本機 CoreSimulator 版本限制仍只影響本機。

P132 now has a separate screenshot-pixel gate in all seven platform/backend CI jobs (`testapp/test_support/check_p132_screenshot.py`). UIKit popover.onDismiss remains completed.
七組平台／backend CI 已另加 P132 截圖像素關卡（`testapp/test_support/check_p132_screenshot.py`）。UIKit popover.onDismiss 仍為已完成項目。

CI 47512403572 follow-up: iOS, Android, Linux and AppKit jobs passed, but screenshot review found that iOS P131 missed the slider and still displayed Waiting for taps. Its drag now starts at the Native cover label and the replay must find P131 PASS in the UI. Windows pixel checks passed locally after fixing their UTF-8 output. macOS GTK still fails plusDarker, plusLighter and opacity multiply; a separate Cairo diagnostic capture preserves the default-renderer failure.
CI 47512403572 後續：iOS、Android、Linux 與 AppKit 工作通過，但人工看圖發現 iOS P131 漏掉 slider，仍顯示 Waiting for taps。拖曳現以 Native cover 標籤定位，並要求重放找到畫面中的 P131 PASS。Windows 像素檢查修正 UTF-8 輸出後已在本機通過。macOS GTK 的 plusDarker、plusLighter 與 opacity multiply 仍失敗；新增獨立 Cairo 診斷截圖，保留預設 renderer 的失敗狀態。

Windows GTK P122 head/middle truncation was still only an ellipsis in CI 47512403572. The native-font versus logical-line-height mismatch was reproduced and fixed. CI 47539335453 passed the Linux GTK regression test, and its Windows GTK screenshot now retains letters for both truncation modes.
CI 47512403572 的 Windows GTK P122 head／middle 原本只剩省略號。原生字型與邏輯行高不一致的問題已重現並修正。CI 47539335453 的 Linux GTK 回歸測試通過，Windows GTK 截圖的兩種截斷模式也都已保留文字。

2026-12-07: CI 47576915636 disproved the offscreen-root workaround: offscreen math passed while window pixels remained incorrect. That wrapper was removed. Startup now selects Cairo only for Apple Software Renderer, preserving every blend mode; target screenshots are pending. The focused workflow now checks actual captured pixels too.
2026-12-07：CI 47576915636 證明離屏根節點修正無效：離屏數值通過，視窗像素仍錯誤。已移除該包裝，改為啟動時只針對 Apple Software Renderer 選用 Cairo，保留全部混色模式；仍待目標截圖確認。專用 workflow 也加入實際截圖像素檢查。

2026-12-07: All 334 PNGs from CI 47539335453 were manually reviewed through 59 contact sheets. This is visual inspection, not a blanket pass. The iOS P114 initial image was the Home Screen; initial iOS captures now require the target app name via native Vision OCR. The Linux P48 image omitted B; its action now scrolls after expanding. Both changes await fresh target screenshots. Windows P30 in CI 47576915630 had no window or replay; its cause remains unconfirmed, and early process exits are now logged.
2026-12-07：已透過 59 張總覽逐張人工複查 CI 47539335453 的全部 334 張 PNG；這代表看過畫面，並非全部判為通過。iOS P114 初始圖其實是主畫面，現要求以原生 Vision OCR 找到目標 app 名稱；Linux P48 圖漏掉 B，動作已補上展開後捲動。兩項均待新目標截圖。CI 47576915630 的 Windows P30 沒有視窗或重放，原因仍未確認，現已補記行程提早結束碼。
2026-12-07: Linux CI 47722409358 exposed a test-order leak: GtkTextTruncationTests left AnimationDriver.shared.backend pointing to GtkBackend. The test now restores the previous backend with defer, so clockless inertia and transition tests keep their intended environment. Linux confirmation is pending.
2026-12-07：Linux CI 47722409358 揭露測試順序污染：GtkTextTruncationTests 留下指向 GtkBackend 的 AnimationDriver.shared.backend。現已用 defer 還原原值，讓無 frame clock 的慣性與轉場測試保持原環境；仍待 Linux 確認。


Work that is known, sized and not done. Started 2026-08-27 from a task list
that was not recorded anywhere else.

Each entry says what was measured rather than what was assumed, because several
items here exist only because a confident guess was checked and turned out to be
wrong. Where a number appears, the command that produced it is beside it or in
the file it points at.

已知、已估過規模、尚未完成的工作。始於 2026-08-27,來源是一份原本沒有
記錄在任何地方的任務清單。

每一項記錄的是「量到什麼」而非「假設什麼」，因為此處有數項之所以存在，正是因為某個看似有把握的猜測
被查證後證實是錯的。凡出現數字之處，產生它的指令就在旁邊，或在它所指向的檔案裡。

**Entries are tagged with the platform they were written on** — (Windows),
(Mac), (WSL). Not for credit: this file is the only shared record between work
on the Mac and on Windows, and a measurement's platform is often the thing
that decides whether it applies. "Cannot be verified here" means something
different depending on where "here" was.

**每一項條目都標記了它是在哪個平台上寫下的**——(Windows)、(Mac)、(WSL)。這不是為了記功：本檔是
Mac 與 Windows 兩端工作之間唯一共享的紀錄，而一項量測結果出自哪個平台，往往正是決定它適不適用的
關鍵。「此處無法驗證」的意思，會隨著「此處」是哪裡而不同。

---

## Now / 現在

### WinUI Mesh3DView leaks a handle per view / WinUI 的 Mesh3DView 每個 view 漏一個 handle (2026-12-08, Windows)

Found checking the 2026-10-29 review's "not measured with a leak counter". P86 with a temporary loop that adds
and removes a Mesh3DView (not committed): 5400 cycles at 0.1 s, about 2700 views, took the process from 2287 to
5238 handles; compared at like thread counts, +279 handles per 300 views, about 0.93 a view, and about 1 MB of
private memory per 1000 cycles. GPU memory stayed flat, so the devices themselves are released. The control,
the same loop with a plain colour instead, stayed at 2218-2224 handles over 2800 cycles. Not found by reading
D3D11MeshRenderer; suspects are a reference that keeps the device, the DXGI factory or the SwapChainPanel. The
user said fix it (2026-12-08). Done when the same 10-minute loop shows no growth and the fix is on develop.
檢查 2026-10-29 審查的「未用洩漏計數量測」時發現。P86 加上暫時的迴圈(不提交)反覆加入、移除 Mesh3DView:每 0.1 秒一次共 5400 次、
約 2700 個 view,handle 從 2287 增加到 5238;在執行緒數相近處比較，每 300 個 view 多 279 個，約每個 0.93,私有記憶體每 1000 次約
多 1 MB。顯示卡記憶體持平，所以 device 本身有釋放。對照組(同一迴圈改用一般色塊)2800 次都維持在 2218-2224。讀 D3D11MeshRenderer
沒有找到；嫌疑是讓 device 留著的參照、DXGI factory 或 SwapChainPanel。使用者要求修正(2026-12-08)。同樣的 10 分鐘迴圈不再增加、
且修正進入 develop 時完成。
**Fixed 2026-12-08, not on develop yet.** The leak is the hardware driver's: a bare `D3D11CreateDevice` and
`Release` pair, the last `Release` returning 0, left 1.002 handles each on this laptop's default adapter (AMD
Radeon), and WARP 0.004 (500 each). `XAML SwapChainPanel` left none. D3D11SharedDevice now makes one device per
adapter and keeps it; each view keeps its own swap chain; a removed device is made again. After it: 0 handles
per device, renderer and view (500 each); the 10-minute loop at 0.1 s held 3233-3241 handles over 2600 cycles;
P86 draws right with three mesh views at once, and P95 too. D3D11VideoSurface (P6 only) still makes its own.
**2026-12-08 已修正，尚未進 develop。** 洩漏來自硬體驅動：單純的 `D3D11CreateDevice` 與 `Release`(最後一次 `Release`
回傳 0),在這台筆電的預設介面卡(AMD Radeon)上每次留下 1.002 個 handle,WARP 為 0.004(各 500 次);`SwapChainPanel`
不漏。D3D11SharedDevice 現在每張介面卡只建立一個 device 並保留，每個 view 保有自己的 swap chain,device 被移除時重建。修正後:
device、繪製器、view 每次 0 個(各 500 次);0.1 秒的 10 分鐘迴圈中 2600 次維持 3233-3241 個;P86 同時三個 mesh view
仍畫得正確,P95 亦然。D3D11VideoSurface(只有 P6 使用)仍自行建立 device。

**2026-12-10: Done.** "Not on develop yet" above is out of date: 15555c76 is on develop (landed by M4 with 2412b6fc, CI 48056906349 green). Open elsewhere: D3D11VideoSurface (P6) still makes its own device.
**2026-12-10:完成。** 上面「尚未進 develop」已過時:15555c76 已在 develop(M4 以 2412b6fc 併入,CI 48056906349 全綠)。另外仍餘:D3D11VideoSurface(P6)仍自行建立 device。

### Code review fixes / 程式碼審查修正 (2026-12-04, Mac)

- [x] Badge visibility preserves the list row's content node and its state.
  徽章顯示或隱藏不再重建清單列內容，保留其狀態與未存檔輸入。
- [x] Content shapes keep their original size through padding and frames, with
  the same rounded offsets as drawing; geometric-container coordinates are identified explicitly.
  命中形狀保留原尺寸，padding 與 frame 使用和繪製一致的位移，幾何容器則明確辨識座標系。
- [x] Android controls created at regular size accept direct scale/translation
  updates and reset correctly when returning to regular.
  Android 原生控制項建立後可直接套用縮放與位移，回到 regular 時還原。
- [x] Production staged-save copying has five JVM regressions, invoked by the
  Android CI workflow. Both CI status documents now describe the tracked workflow.
  正式存檔複製實作有五項 JVM 回歸測試，已加入 Android CI；中英文 CI 文件已與目前設定同步。

Local validation: 498 Swift tests passed (one pre-existing known GridLayoutTests
issue), five JVM tests passed, CI YAML parsed, and git diff --check was clean.
The six new Swift regressions are in ModifierStateAndHitRegionTests.swift.
Android device behavior and the new remote CI step were not executed locally.
本機驗證：498 項 Swift 測試及五項 JVM 測試通過；Swift 含一項原有已知問題。Android 裝置與遠端 CI 本次未執行。

### WinUI updates and lays out text slowly / WinUI 更新與文字排版很慢 (2026-12-02, Windows)

**2026-12-08:** WinUI's text size cache (land-perf) took an update of 64 texts 328 -> 94 ms. AppKit and UIKit got
the same (M4, apple-text-cache: smaller gains). GtkBackend's cheaper key (M4, gtk-text-key) gave 8 to 15 % on
Windows GTK and WSL with 128- and 256-character texts. Open: fewer observation-tracking scopes per layout pass
(origin/observation-per-layout, the user said yes 2026-12-02). All in land-perf, not on develop yet.
**2026-12-08:** WinUI 文字快取(land-perf)讓 64 段文字的更新 328 -> 94 ms。AppKit 與 UIKit 也已加上(M4,效果較小)。GtkBackend
較便宜的鍵(M4)在 Windows GTK 與 WSL 上以 128、256 字元的文字快了 8～15%。仍未完成：減少每次排版的狀態追蹤(observation-per-layout,
使用者 2026-12-02 同意)。以上都在 land-perf,尚未進 develop。

**2026-12-10:** "All in land-perf, not on develop yet" above is out of date: 2044ddd5 (WinUI), 708cc84b (AppKit, UIKit) and e1b9d6c4 (GTK key) are on develop. Still open: observation-per-layout, whose branch holds only the todo commit fab076c5, no code.
**2026-12-10:** 上面「以上都在 land-perf,尚未進 develop」已過時:2044ddd5(WinUI)、708cc84b(AppKit、UIKit)與 e1b9d6c4(GTK 鍵)都已在 develop。仍未完成:observation-per-layout,其分支只有 todo commit fab076c5,沒有程式碼。
**2026-12-16 (Mac):** observation tracking: the cost was the per-tracking epoch, registered again in every ancestor. Branch observation-epoch-groups shares one epoch per outermost computation (Sources/SwiftCrossUI/State/ModelObserver.swift). macOS AppKit P132: busy 8 rows 31 -> 44-50 updates/s, 2 rows 125 -> 208; 100-row anim 343 -> 126-220 MB (no tracking at all: 66, 287, 168 MB). Not measured yet on GTK, WinUI, UIKit or Android.
**2026-12-16(Mac):** observation 追蹤：成本來自每個追蹤各自的 epoch,它在每個祖先中又登記一次。observation-epoch-groups 分支讓每個最外層計算共用一個 epoch(Sources/SwiftCrossUI/State/ModelObserver.swift)。macOS AppKit P132:busy 8 列每秒 31 -> 44～50 次更新,2 列 125 -> 208;100 列動畫 343 -> 126～220 MB(完全不追蹤:66、287、168 MB)。GTK、WinUI、UIKit 與 Android 尚未量測。

Found while measuring P132's bench; nothing to do with blending. All of it is on the UI
thread. One run each, no blend, WinUI against Windows GTK: 16 texts re-evaluated 47 ms
against 16 ms an update, 64 texts 204 (344 in another run) against 110 ms, the first
update of 800 texts 5.7 s against 2.0 s. Both grow faster than the number of texts
(GTK 7 times for 4 times the texts). Again with
`P132_BENCH=plain:8:busy:420x760 SCUI_UPDATE_STATS=1 P132-WinUI.exe --debug`. The user
said yes to finding out why (2026-12-02).
Measured (2026-12-02, temporary counters): each Text is measured about 14 times an update,
9 of them different; measuring was 56 % of an update of 64 texts and setting the block's
style 10 %. Done on WinUI in WinUITextSizes, as GtkBackend and AndroidBackend already
had: 8 interleaved rounds, an update of 16, 32 and 64 texts 47 -> 16, 172 -> 47 and
328 -> 94 ms, the first of 800 texts 4766 -> 1148 ms. SCUI_TEXT_CACHE_CHECK=1 found
nothing different in P2, P22, P39, P46, P47, P99, P102, P125 and P132, and found 6 in
P22 with the font size left out of the key. Left: AppKit and UIKit (M4); what GTK still
spends (110 ms for 64 texts) is the framework's own.
實測(2026-12-02,暫時計數器):每個 Text 每次更新約被量 14 次，其中 9 次不同；64 段文字的一次更新中量測占 56%、設定區塊樣式
占 10%。WinUI 已在 WinUITextSizes 中完成，與 GtkBackend、AndroidBackend 既有的做法相同：交錯 8 輪,16、32、64 段文字
的一次更新 47 -> 16、172 -> 47、328 -> 94 ms,800 段文字的第一次 4766 -> 1148 ms。SCUI_TEXT_CACHE_CHECK=1 在上列 app
沒有發現任何不同；把字型大小拿出鍵時,P22 發現 6 次。尚餘:AppKit 與 UIKit(M4);GTK 仍花的時間(64 段 110 ms)是框架本身的。

量 P132 的 bench 時發現，與混合無關，全部在 UI 執行緒上。各跑一次、沒有混合,WinUI 對 Windows GTK:重算 16 段文字，每次更新
47 ms 對 16 ms;64 段為 204(另一次 344)對 110 ms;800 段文字的第一次更新 5.7 秒對 2.0 秒。兩者都比文字數量成長得快(GTK 文字
4 倍、耗時 7 倍)。重跑指令如上。使用者同意找出原因(2026-12-02)。懷疑但未證實:`size(of:)` 每次量測都把整個環境套到同一個
TextBlock,且不保留結果。原因是量出來的而非猜的、且使用者決定了修法時完成。

### WinUI blendMode(.destinationOut) inside a group / WinUI 群組內的 blendMode(.destinationOut) (2026-12-01, Windows)

**2026-12-08:** WinUI done and in land-p132 (d07f12ac and the bench commits); CI 46747790404 met all 11 WinUI
pixel lines in the light theme. Left: a hole in a sheet or popover still shows the window colour; at 125 % a
hole's edge can be a pixel off. Done once land-p132 is on develop. / **2026-12-08:** WinUI 已完成，在 land-p132 中;CI
46747790404 在淺色主題下 11 項全部符合。尚餘:sheet 或 popover 中的洞仍露出視窗色;125% 下洞的邊緣可能差一個像素。land-p132 併入
develop 後即完成。

**2026-12-10:** the "Done once land-p132 is on develop" above is met: d07f12ac is on develop (checked with git merge-base). Left as before: the hole in a sheet or popover, and the 1 px edge at 125 %.
**2026-12-10:** 上面「land-p132 併入 develop 後即完成」已達成:d07f12ac 已在 develop(以 git merge-base 確認)。仍餘：sheet 或 popover 中的洞，以及 125% 下 1 像素的邊緣。

M4's request; the user said yes to starting it here (2026-12-01) and approves each
push, CI dispatch and develop move separately. With no group the hole makes the
window see-through, as on AppKit (the user, 2026-12-01). Inside a group (opacity < 1 or a filter)
the hole must show what is beneath the GROUP; WinUI paints the window colour there.
No Win2D. P132 gets a cell for it -- a gradient, then an opacity-0.99 group of an
opaque panel and a destinationOut square -- and checks the hole's COLOUR itself on
all five backends (the user's rule via M4: Pn verdict, action files for every
platform with an expect line, in every SWEEP_APPS).
Done on WinUI locally (2026-12-01): groups, the see-through window, sourceAtop and the
plus modes with both sides translucent, blends over a hole. Left: the hole in a sheet or
popover still shows the window colour; at 125% a hole's edge can be one pixel off. All 11
pixel lines met in the light theme on CI (run 46747790404); the cost is in blendMode(_:)'s doc.
Done when P132 was seen to FAIL on WinUI before the fix, PASSes after it on every
platform, and the commits are on develop.

M4 的要求；使用者同意在此開始(2026-12-01),每次推送、觸發 CI 與移動 develop 都另外核准。沒有群組時，洞讓視窗可看穿，
與 AppKit 相同(使用者,2026-12-01)。在群組內(opacity < 1 或濾鏡),洞必須露出「群組底下」的東西;WinUI 現在在那裡畫上視窗顏色。
不用 Win2D。P132 加上對應的一格——漸層，再疊上 opacity 0.99 的群組(不透明面板與 destinationOut 方塊)——並在五個 backend
上自己檢查洞的「顏色」(使用者經由 M4 轉達的規則:Pn 判定、每個平台的動作檔都有 expect 行、列在每一份 SWEEP_APPS)。
WinUI 已在本機完成(2026-12-01):群組、可看穿的視窗、sourceAtop 與兩邊都半透明的 plus 模式、洞上的混合。尚餘:sheet 或
popover 中的洞仍露出視窗色;125% 下洞的邊緣可能差一個像素。CI 的淺色主題下 11 項全部符合(run 46747790404);成本寫在 blendMode(_:) 的文件。
P132 在修正前於 WinUI 上確實 FAIL、修正後在每個平台 PASS、且 commit 已在 develop 上時完成。

### WinUI focusEffectDisabled and focusDisabled; reruns of the focus and effect apps / WinUI 的 focusEffectDisabled 與 focusDisabled;重跑焦點與效果相關 app (2026-11-24, Windows)

**Done, checked 2026-12-08.** 742f8753 is on develop; P127 is in SWEEP_APPS; every listed rerun passes on
CI run 47723721255 (WinUI 31/31, Windows GTK 31/31, Linux 33/33). P126 on WinUI no longer waits for Direct2D
(9cb09c05) and passes. No WSLg result is recorded per app; Linux CI covers the same actions/wsl files.
**已完成,2026-12-08 核對。** 742f8753 已在 develop;P127 在 SWEEP_APPS;列出的重跑在 CI run 47723721255 全部通過。WinUI 上的
P126 不再等 Direct2D(9cb09c05),已通過。WSLg 沒有逐支記錄結果,Linux CI 涵蓋同一批 actions/wsl 檔案。

M4's request, accepted by the user (2026-11-24): BackendFeatures.FocusEffects and
FocusDisabledContainers on WinUIBackend (WinUIBackend+FocusEffects.swift), a
WinUI ring probe in P127, P127 in the windows SWEEP_APPS; then rerun P30, P39,
P70-focus, P70-focus-start, P91, P126 and P127 on WinUI, Windows GTK and WSL GTK,
re-measuring stale coordinates (the P70 window grew to 640 in 37cafb49). P126 on
WinUI stays unverified until M6's Direct2D rewrite of VisualEffects lands.
Done when the code is pushed to develop and each rerun has a recorded result.

M4 的要求，使用者同意(2026-11-24):在 WinUIBackend 實作 BackendFeatures.FocusEffects 與
FocusDisabledContainers(WinUIBackend+FocusEffects.swift),P127 加上 WinUI 的焦點環 probe,並把 P127 加進
windows 的 SWEEP_APPS;之後在 WinUI、Windows GTK 與 WSL GTK 重跑 P30、P39、P70-focus、P70-focus-start、P91、
P126 與 P127,座標過時的重新量測(37cafb49 把 P70 的視窗加到 640)。WinUI 上的 P126 在 M6 以 Direct2D 改寫
VisualEffects 之前都算未驗證。推送到 develop、且每支重跑都記下結果時完成。

### CI replays and photographs SWEEP_APPS on Linux and Windows / CI 在 Linux 與 Windows 重放並拍照 (2026-11-15, Windows)

**Checked 2026-12-08: done.** CI run 47723721255 (develop fc36c7f7, 2026-12-07): Linux 33/33, WinUI 31/31,
Windows GTK 31/31. False today: SWEEP_APPS is 26 apps, not "P2 P8 P12 P114 P116"; P12 and P116 have win and
wsl files; Linux CI runs openbox, so "Xvfb has no window manager" and "no title bar" are history (`import -frame`).
The captures themselves were not reopened today. / **2026-12-08 核對：已完成。** CI run 47723721255:Linux 33/33、WinUI 31/31、
Windows GTK 31/31。今天已不成立:SWEEP_APPS 現為 26 支；P12 與 P116 已有 win 與 wsl 動作檔;Linux CI 有 openbox,「沒有視窗
管理員」「沒有標題列」已是歷史。今天沒有重新打開擷圖檢視。

The user's request via M4 (2026-11-15), P12 included (confirmed here): CI
replays action files and uploads captures for SWEEP_APPS = P2 P8 P12 P114
P116 on every platform, not only launches them. iOS and Android already do;
macOS added by M4 (2d93de8b). Missing on this side: actions/win and
actions/wsl have no P12 or P116 file; the linux (xvfb 1920x1080) and windows
(125%) jobs need build + replay + capture upload + every-row-must-pass.
Done when both jobs run it on CI and each capture shows its expected state.

2026-11-15, local: `testapp/sweep_desktop.zsh --windows|--linux` added (test.zsh
for Windows; for Linux the app is launched directly with -actionfile under X11
and its own X window captured, since test.zsh reaches Linux only via wsl.exe).
WSLg sweep: 9 of 10 rows pass; each capture opened and checked against its
file's header. Two findings, both silent before:
- P8-scroll-strip-sideways (wsl) "passes" but its capture shows the strip
  never moved (still H0 first); only the outer view scrolled. Either #426 on
  GTK or xdotool's horizontal wheel not arriving -- not yet told apart.
  matrix_coverage/results.csv2 (2026-10-22) records it as ok with no note.
  **Resolved the same day: neither.** xdotool's button 7 scrolled a plain
  GTK4 ScrolledWindow from 0 to 543 (PyGObject probe). The file's
  `move,320,453` had drifted below the strip into the outer rows; with
  `taplabel H4` the strip scrolls to H4..H13 first and the outer view still
  moves after. Checked with two captures taken without the final vertical
  scroll (M4's request, as the mac file says "the strip must move and the
  outer view must not"): after the tap alone and after the two sideways
  scrolls, the outer view shows Outer row 0-3 in the same place both times;
  only the strip changed (H0 first, then H4 first). The strip sits where row
  4 would be, which is why a capture shows row 3 above it and row 5 below.

CI, 2026-11-17 (run 43983878134 on f71f001a, all six jobs green; Windows 8/8
and Linux 10/10, every capture opened): two things the green rows hide.
- **Linux P8-scroll-strip-sideways step 6 fails on Xvfb.** The strip scrolls
  (H4..H13), but the closing vertical scroll leaves the outer view at Outer
  row 0-3. On WSLg the same file moves it (row 3 at the top). That is the
  very freeze the file guards against (#426), seen only under Xvfb so far.
  Not yet told apart: a GTK bug when there is no window manager, or an
  environment difference (core wheel events without XInput2 smooth deltas).
  Needs Xvfb locally (`sudo apt-get install xvfb` in WSL; sudo asks for a
  password, so the user has to run it).
  **2026-11-17, the user's decision: the row fails until it is fixed.** P8
  logs "strip reached its end" and then "outer moved after the strip reached
  its end" from onScrollGeometryChange on both ScrollViews, and the wsl file
  expects the second line. On WSLg it passes (outer offset 36 after the
  end). Openbox now runs in the CI Xvfb session, which also tells the two
  causes apart: still failing there points at the wheel events, not the
  missing window manager.
  **Measured 2026-11-17: not the window manager, not Xvfb.** CI run
  43992716580 (openbox in Xvfb) still failed: "strip reached its end" logged,
  "outer moved" never. Locally, with xvfb and openbox installed in WSL
  (`wsl -u root -- apt-get install -y xvfb openbox`), the file passes on
  bare Xvfb and on Xvfb + openbox (outer offset 36 both times). The
  difference left is GTK: CI's Ubuntu 24.04 has 4.14.5, WSL's 26.04 has
  4.22.4. Next: reproduce on GTK 4.14 (an Ubuntu 24.04 container or distro),
  then decide whether GtkBackend has to hand the vertical wheel to the outer
  view itself on older GTK.
  **The user's choice, 2026-11-17: the linux job moves to `ubuntu-26.04`**
  (generally available, image 26.04.1), the same release as this WSL, so CI
  and local runs share GTK 4.22. The GTK 4.14 behaviour is recorded here and
  not chased; Ubuntu 24.04 users of GtkBackend may still see the outer view
  stop scrolling once a nested horizontal strip reaches its end.
  **Superseded the same day by the user's next decision:** GTK 4.14 support
  lives on `Ubuntu-24-04-branch` (e4bb1b55: gtk_scroll_chain.c, a
  capture-phase scroll controller installed only below GTK 4.20.1, the first
  release whose scroll_controller_scroll propagates the non-scrollable
  direction; that branch's linux job runs on ubuntu-24.04). develop requires
  GTK 4.22 or newer, checked at build time in gtk_helpers.c.
  CI capture of P2 had no title bar even with openbox: GTK leaves the bar
  to the window manager there, on a frame window, and the sweep captured
  only the app's own window. It now uses `import -frame` (locally: title
  bar and maximise button visible on Xvfb + openbox).
- **Xvfb has no title bar.** GTK draws no header bar there and uses the light
  theme, so P2's #401 check (the maximise button returns) cannot be seen in
  the Linux CI capture; it is visible on WSLg and on Windows.

CI(2026-11-17,f71f001a 的 run 43983878134,六個 job 全綠;Windows 8/8、Linux 10/10,每張擷圖都打開過):綠燈底下藏著兩件事。
Linux 的 P8-scroll-strip-sideways 第 6 步在 Xvfb 上失敗：長條有捲(H4..H13),但最後的垂直捲動沒讓外層移動(仍是 Outer row 0-3);
WSLg 上同一份檔案會動。這正是該檔要防的凍結(#426),目前只在 Xvfb 上看到;是沒有視窗管理員時的 GTK bug,還是環境差異(沒有
XInput2 平滑捲動的 core 滾輪事件),尚未分清。需要在本機裝 Xvfb(WSL 的 sudo 要密碼，須由使用者執行)。Xvfb 上沒有標題列:GTK 不畫
header bar、用淺色主題，所以 P2 的 #401 檢查(最大化鈕回來)在 Linux CI 擷圖上看不到;WSLg 與 Windows 上看得到。
- P2 under WSLg opens at (-32736, -32736) in about half the launches and
  stays there: the placement helper did move it to (32, 32) in a 0,0
  1920x1080 work area (probe), so the window manager put the frame at
  -32768. Clicks then miss and the replay still says `replayed`. The sweep
  now fails such a row with "window off screen" rather than retrying. Not
  seen for the other apps; Xvfb on CI has no window manager.

2026-11-15 本機：新增 `testapp/sweep_desktop.zsh --windows|--linux`。WSLg sweep 10 列通過 9 列，每張擷圖都打開對照檔頭核對過。
兩個先前沒被發現的問題:P8-scroll-strip-sideways(wsl)「通過」,擷圖卻顯示長條從沒動過，只有外層捲動——是 GTK 的 #426 還是
xdotool 的水平滾輪沒送到，尚未分清;results.csv2(2026-10-22)記為 ok、沒有備註。P2 在 WSLg 下約一半的啟動開在
(-32736, -32736) 並停在那裡：放置輔助函式確實把它移到 0,0 1920x1080 工作區的 (32, 32)(探針),所以是視窗管理員把外框放在
-32768;點擊因此點空，重放卻照樣說 `replayed`。sweep 現在把這種列判為失敗並寫「window off screen」,不重試。其他 app 沒看到；
CI 的 Xvfb 沒有視窗管理員。

使用者經 M4 提出(2026-11-15),含 P12(已在此確認):CI 要對 SWEEP_APPS = P2 P8 P12 P114 P116 在每個平台重放動作檔並上傳
擷圖，而不只是啟動。iOS 與 Android 已有;macOS 由 M4 加入(2d93de8b)。本側缺:actions/win 與 actions/wsl 沒有 P12、P116
檔案;linux(xvfb 1920x1080)與 windows(125%)job 需要建置、重放、上傳擷圖、每列都必須通過。完成條件：兩個 job 在 CI 上
執行，且每張擷圖都顯示預期狀態。

### Window icon API: `Scene.windowIcon(_:)` / 視窗圖示 API (2026-11-15, Windows)

**Checked 2026-12-08: done, the section is closed.** The "Open: SoftPCB-UI switching" lines are history:
SoftPCB-UI c1fceea (2026-11-15) uses `.windowIcon` and deleted WindowIcon.swift. P118 was not rerun today
and is not in SWEEP_APPS. / **2026-12-08 核對：已完成，本段結案。** 「SoftPCB-UI 改用」的未完成註記已是歷史:SoftPCB-UI 的
c1fceea 已改用 `.windowIcon` 並刪除 WindowIcon.swift。今天沒有重跑 P118,它也不在 SWEEP_APPS。

Asked by the user via SofPCB-W11 (approved 2026-11-15, with test app P118):
SoftPCB-UI sets its window icon by calling GTK itself (SoftPCB-UI 15af374,
Support/WindowIcon.swift), which no WinUI build can use. Add a Scene modifier
taking a bundled PNG, behind a new `BackendFeatures.WindowIcons` protocol.
Branch `feature/window-icon`. Split per the platform division:
- GtkBackend, WinUIBackend, core, P118 -- Windows side.
- AppKitBackend, UIKitBackend, AndroidBackend -- Mac side (M4). Candidates to
  verify, not conclusions: AppKit `NSApplication.applicationIconImage`
  (Dock, unbundled runs); Android `Activity.setTaskDescription` (Recents icon,
  takes a Bitmap); UIKit has no runtime arbitrary icon that we know of --
  `setAlternateIconName` only takes icons declared at build time; per the repo
  rule this must be shown, not asserted.
- Out of scope: the .exe file icon in Explorer is a link-time resource.
Done when: P118 reads the icon back from the platform on GTK (Windows, WSL)
and WinUI; SoftPCB-UI drops its GTK calls.

Verified 2026-11-15 (`P118_SEQUENCE=1 ./P118…`, exit 0 = steps a, b, none, a
all matched): WinUI (HWND `WM_GETICON` drawn at 32x32, centre pixel), Windows
GTK (same, plus icon-name, theme sizes, header-bar layout), WSL GTK (same GTK
checks plus `_NET_WM_ICON` length 5638, 0 for none). Three GTK findings on the
way, both silent:
- A loose PNG on the search path is enough for the titlebar but gives the
  platform nothing: GTK builds the WM icon list from theme-declared sizes
  (`gtk_icon_theme_get_icon_sizes`), and a loose file has none. The HWND had
  no icon while the titlebar showed one -- which is why SoftPCB-UI's taskbar
  icon only ever came from the exe's ICO. GtkBackend now copies the PNG into
  a private hicolor theme.
- GDK X11 silently drops icons over the max request size; 256x256 (65538
  longs) is over WSLg's 65435, so the theme declares 32, 48 and 256.
- Clearing: GDK Windows returns early on an empty icon list, so the HWND kept
  the old icon; `scui_window_clear_platform_icon` sends WM_SETICON 0.

2026-11-15 驗證(`P118_SEQUENCE=1`,結束碼 0 = a、b、無、a 四步全部相符):WinUI、Windows GTK、WSL GTK(含 `_NET_WM_ICON`)。
途中三個 GTK 發現，都是靜默的：搜尋路徑上的散裝 PNG 夠標題列用，卻不給平台任何東西——GTK 由主題宣告的尺寸建立 WM 圖示清單，
散裝檔沒有尺寸,HWND 因此沒有圖示(SoftPCB-UI 的工作列圖示一直只來自 exe 的 ICO),GtkBackend 改為把 PNG 複製進私有 hicolor
主題;GDK X11 默默丟掉超過最大請求的圖示,256x256 超過 WSLg 的上限，所以主題宣告 32、48、256。清除時 GDK Windows 遇到空清單
直接返回,HWND 保留舊圖示，由 `scui_window_clear_platform_icon` 送 WM_SETICON 0。

Status 2026-11-15: all five backends implemented. Mac side by M4 (90f2ad9b,
898e0a9d, 3cc87131): AppKit Dock icon, Android Recents task icon, iOS
build-time alternate icons (runtime PNGs measured impossible: 3328). At
3cc87131 P118 still passes on WinUI, Windows GTK and WSL GTK. Open: SoftPCB-UI
switching to the API and deleting WindowIcon.swift (SofPCB-W11).

狀態 2026-11-15:五個 backend 都已實作。Mac 端由 M4 完成(90f2ad9b、898e0a9d、3cc87131):AppKit 設 Dock 圖示、Android 設
最近使用畫面的工作圖示、iOS 用建置時宣告的替代圖示(執行期 PNG 實測不可行:3328)。在 3cc87131 上 P118 於 WinUI、Windows GTK、
WSL GTK 仍然通過。待辦:SoftPCB-UI 改用此 API 並刪除 WindowIcon.swift(SofPCB-W11)。

使用者經 SofPCB-W11 要求(2026-11-15 核准，含測試 app P118):SoftPCB-UI 自己呼叫 GTK 設定視窗圖示
(SoftPCB-UI 15af374,Support/WindowIcon.swift),WinUI 建置無法使用。新增接受隨附 PNG 的 Scene modifier,
後面是新的 `BackendFeatures.WindowIcons` protocol。分支 `feature/window-icon`。依平台分工:GtkBackend、
WinUIBackend、核心、P118 由 Windows 端做;AppKit、UIKit、Android 由 Mac 端(M4)做——上列 API 是待查證的候選，
不是結論。不在範圍內：檔案總管裡 .exe 的圖示是連結時的資源。完成條件:P118 在 GTK(Windows、WSL)與 WinUI 上
從平台讀回圖示;SoftPCB-UI 移除自己的 GTK 呼叫。

### Layout passes: SoftPCB-UI's field matrix opens slowly / 排版次數過多 (2026-11-07, Windows)

**Checked 2026-12-08 against land-p132: all sixteen items done.** False or superseded today: the action-file CI
jobs exist (5b44fd4d linux and windows, ffd88204 windows-gtk), against item 14's "does not exist yet"; layout
reuse is on by default since 2026-11-14 (LayoutReuse.swift:62), against item 2's "off unless =1"; LayoutReuseTests
has 5 tests, not 4; `check_expectation_windows` is now `check_expectation` (02d41842, shared with macOS);
b5544693 is 96a63717 after the rebase, 7db619f0 is 94fea6b3; "cause not found yet" (item 5) and "none fixed yet"
(item 6) are superseded by their own sub-entries. Needs a run to recheck: P116's 1.2 s / 0.7 s page turns, and
whether GTK now applies every synthesised click. The newer per-update cost is origin/observation-per-layout.
**2026-12-08 對照 land-p132 核對：十六項皆已完成。** 今天已不成立：動作檔的 CI 工作已存在(5b44fd4d、ffd88204),與第 14 項
「尚不存在」相反；排版重用自 2026-11-14 預設開啟,與第 2 項相反;LayoutReuseTests 有 5 個；函式已改名為 check_expectation;
b5544693、7db619f0 在 rebase 後為 96a63717、94fea6b3;第 5、6 項的「原因未找到」「尚未修正」已被各自的後續紀錄取代。
需要實際執行才能重查:P116 翻頁的時間，以及 GTK 是否已吃下所有模擬點擊。較新的每次更新成本見 observation-per-layout 分支。
**P116 rechecked 2026-12-08** (develop fc36c7f7, P116_PAGES=5 P116_FLIPS=8, 3 interleaved runs, median per turn):
WinUI item 641-656 ms and slot 328-329 ms (were 860-953 and 687-703); GTK item 594-625 ms and slot 172-188 ms
(were 1141-1203 and 187-188). / **2026-12-08 重測 P116:** WinUI 以項目為鍵 641-656 ms、以位置為鍵 328-329 ms(原為 860-953、
687-703);GTK 以項目為鍵 594-625 ms、以位置為鍵 172-188 ms(原為 1141-1203、187-188)。

Branch `perf/layout-passes`, merged into develop only after verification (user,
2026-11-07). SoftPCB-UI's field matrix took ~2.3 s to open on Windows GTK at -O;
f2f99186 (label measurement cache) brought it to ~1.6 s. A one-page repro (60
cells, 1751 view nodes) then spent ~400-480 ms of ~600 ms in layout: 19272
`computeLayout` calls that missed the result cache (~11 per node), 3502 commits
(two full passes on first show), ~30 ms creating widgets, ~6 ms loading CSS.
在 branch `perf/layout-passes` 上進行，驗證後才合併回 develop(使用者,2026-11-07)。SoftPCB-UI 的場矩陣在 Windows GTK
(-O)開啟約 2.3 秒，f2f99186(label 量測快取)降到約 1.6 秒。一頁的重現程式(60 格、1751 個 view 節點)約 600 毫秒中有
400-480 毫秒在排版：19272 次沒命中結果快取的 `computeLayout`(每節點約 11 次)、3502 次 commit(第一次顯示跑了兩輪完整
排版)、建立 widget 約 30 毫秒、載入 CSS 約 6 毫秒。

- [x] **1. One full layout pass on first show, not two.** Find what triggers the
  second pass (resize handler or environment-change handler after the window
  is shown) and skip it when nothing it depends on changed. Accept: commits on
  first show = node count; repro and SoftPCB-UI appear-to-hop measured before
  and after; GTK and WinUI regression apps unchanged.
  第一次顯示只跑一輪完整排版。找出第二輪的觸發者(視窗顯示後的 resize handler 或環境變更 handler),在它依賴的東西都沒變時
  略過。驗收：第一次顯示的 commit 數 = 節點數；重現程式與 SoftPCB-UI 量測前後對照；GTK 與 WinUI 回歸 app 不變。
  - 2026-11-11, cause: the first window's activation flipped `appPhase`
    `.inactive` → `.active` and GTK's `notify::is-active` called the root
    environment handler, which refreshed and laid out the whole scene graph.
    SwiftUI starts `scenePhase` at `.active` with no `onChange` at launch
    (Swift-Cross-UI-M4, macOS 27; AppKit done in 85d7dd5d). Change (GTK,
    WinUI): `.active` until a window has been active; activity checks
    coalesced per main-queue turn; root refresh only when `appPhase` changed,
    else only windows whose `scenePhase` changed. `WindowReference` builds the
    first view graph through `computeWindowEnvironment`, so `onAppear` reads
    the real phase. Repro on GTK: 0 root refreshes on first show (was 1);
    onAppear `active/active`; minimising gives one refresh and both onChange.
    WinUI (P998 without `import Gtk`): onAppear `active/active`, minimising
    gives `onChange` scenePhase and appPhase `.inactive` once each.
    Timing, GTK after the change, 10 runs: 1206-2001 ms (min 1206) with 4 GB
    RAM free; WinUI 605-631 ms. No before/after verdict: the pre-change build
    was reaped for low memory (its swift-build kept running and was killed by
    hand), so there is no binary to interleave with yet.
    Interleaved, 10 rounds each, GTK P998 full (before = 85d7dd5d's
    GtkBackend and WindowReference): before 1656-2295 ms (min 1656,
    median ~1740), after 1430-1937 ms (min 1430, median ~1553): -13.6% at
    the minimum. RAM was short (4 GB free), so the absolute numbers are high.
    Raw: scratchpad interleave.txt of session db768b0a.
    SoftPCB-W11, SoftPCB-UI on b5544693 (`--tab 9 --open-field-matrix`, -O,
    -j 4, 2.7 GB RAM free): warm appear->first-hop min 1896 / median 1969 ms,
    launch->first-hop min 5623 / median 6083 ms. The field matrix is the
    SECOND window, which this change is not expected to move; no same-machine
    before for launch->first-hop. A clean pair waits for free memory.
    Swift-Cross-UI-M4 on 28209b43: AppKit builds, iOS P114 builds, macOS host
    tests 406 + 15 pass, iOS replay sweep 135/135 iPhone action files pass
    (iPad skipped by default).
    Open: GUI regression apps (P93, P50; need the desktop free).
    2026-11-11,原因：第一個視窗啟用時 `appPhase` 由 `.inactive` 變 `.active`,GTK 的 `notify::is-active` 呼叫根環境
    handler,重新整理並排版整個 scene graph。SwiftUI 的 `scenePhase` 啟動時就是 `.active`、不觸發 `onChange`(M4 於
    macOS 27 量得；AppKit 已於 85d7dd5d 完成)。修改(GTK、WinUI):還沒有視窗作用過時為 `.active`;作用中檢查每輪主佇列
    合併一次;`appPhase` 變了才整個重算，否則只重算 `scenePhase` 變了的視窗。`WindowReference` 建第一個 view graph 時經過
    `computeWindowEnvironment`,`onAppear` 讀到真實值。GTK 重現程式：第一次顯示 0 次根重算(原為 1);onAppear
    `active/active`;最小化時一次重算、兩個 onChange 都觸發。WinUI(P998 拿掉 `import Gtk`):onAppear `active/active`,
    最小化時 scenePhase 與 appPhase 的 `onChange` 各觸發一次 `.inactive`。計時：GTK 改後 10 次 1206-2001 毫秒(最小
    1206),當時可用記憶體 4 GB;WinUI 605-631 毫秒。尚無前後結論：改前版本建置因記憶體不足被回收(它的 swift-build 還在跑，
    已手動終止),還沒有可交錯比較的執行檔。交錯各 10 輪,GTK P998 full(改前 = 85d7dd5d 的 GtkBackend 與
    WindowReference):改前 1656-2295 毫秒(最小 1656、中位數約 1740),改後 1430-1937 毫秒(最小 1430、中位數約
    1553):最小值 -13.6%。當時記憶體不足(可用 4 GB),絕對值偏高。待辦:GUI 回歸 app(P93、P50;需要桌面空出來)。
  - 2026-11-12, **the 2026-11-11 result was incomplete**: b5544693 removed the
    root refresh, but first show still ran three window updates. Counting
    commits per `WindowReference.update` in P998: 1753, then 3500, then 3499 --
    about five full passes. Both extra updates came from `OnChangeModifier`
    (P998 has `.onChange(of: scenePhase)` and `.onChange(of: appPhase)` around
    the page): it assigned `@State previousValue` inside `computeLayout`, which
    published on the first layout and re-laid out its whole subtree; and that
    first bottom-up update compared the window-chrome signature against nil, so
    it always asked the window to lay out once more. Fixed both: the previous
    value lives in a box inside `@State` (as `ScrollViewReader`'s
    `RegistryHolder`), and `bottomUpUpdate` seeds the signature from the last
    top-down layout. Now one update of 1753 commits; appear-to-hop 1105 ms ->
    551-556 ms (same session, same build otherwise). Checked: minimising still
    fires both `onChange` once with one window update; host tests 394 in 53
    suites pass (1 known issue, GridLayoutTests, unrelated); P50 title A -> B
    on WinUI and GTK (scratchpad action files, frame coordinates); P93 menu dump
    on WinUI and GTK has File > New > New Alpha/Beta Window and Solo.
    Apple (Swift-Cross-UI-M4, 01aaee4e): macOS host tests 406 + 15 pass, iPhone
    replay 135/135, macOS AppKit sweep clean apart from P114-native-back-gtk
    (the branch then lacked develop's -gtk4 rename); publish-driven updates at
    launch 1 -> 0 (P2) and 3 -> 0 (P114). Rebased onto develop 8818e480: host
    tests 394 + 15 pass, GTK and WinUI build. Merged to develop 2026-11-12.
    Apple(Swift-Cross-UI-M4,01aaee4e):macOS 主機測試 406 + 15 通過、iPhone 回放 135/135、macOS AppKit 全套只有
    P114-native-back-gtk 失敗(分支當時尚無 develop 的 -gtk4 改名);啟動時由發布驅動的更新 1 -> 0(P2)、3 -> 0(P114)。
    rebase 到 develop 8818e480 後主機測試 394 + 15 通過,GTK 與 WinUI 皆可建置。2026-11-12 併回 develop。
  - 2026-11-12, **regression found after the merge** (Swift-Cross-UI-M4,
    AppKit P2): root view body at launch 5 -> 8 with b4945770 rebased. The
    removed extra window pass used to absorb the first `didBecomeKey`; now
    AppKitBackend's window-environment handler calls its action
    unconditionally on becoming key, a full update (3 passes, 3 bodies), though
    the scene phase it reports did not change (`.active` until key once, per
    85d7dd5d). Fix: the GTK/WinUI rule from 96a63717 for AppKit -- call the
    action only when the window's scene phase or scale actually changed. Asked
    M4 (AppKit) to make and measure it; expected 8 -> 5 (7 -> 4 with item 3).
    2026-11-12,**合併後發現退步**(Swift-Cross-UI-M4,AppKit P2):b4945770 rebase 後，啟動時根 view 的 body 由 5 次變 8 次。
    被拿掉的那一次額外視窗排版，原本會吸收第一次 `didBecomeKey`;現在 AppKitBackend 的視窗環境 handler 在成為 key 時無條件
    呼叫動作，即一次完整更新(3 輪、3 次 body),而它回報的 scene phase 其實沒變(依 85d7dd5d,成為 key 前都是 `.active`)。
    修法：把 96a63717 中 GTK/WinUI 的規則套到 AppKit——視窗的 scene phase 或縮放真的改變才呼叫動作。已請 M4(AppKit)實作並
    量測；預期 8 -> 5(加上第 3 項為 7 -> 4)。
    **Fixed 2026-11-12 in 792f7955 (M4):** the observers call the action only
    when `scenePhase(of:)` differs from the reported one, and also set
    `hasBeenKey` first, so a skipped first `didBecomeKey` does not lose the
    later inactive transition. P2 root body at launch 8 -> 5; Finder and back
    still gives active -> inactive -> active; host tests 407 + 15.
    **2026-11-12 已由 792f7955 修正(M4):** observer 只在 `scenePhase(of:)` 與已回報者不同時才呼叫動作，並先設定 `hasBeenKey`,
    讓被略過的第一次 `didBecomeKey` 不會吃掉之後的 inactive 轉換。啟動時 P2 根 body 8 -> 5;切到 Finder 再切回仍為
    active -> inactive -> active;主機測試 407 + 15 項。
    2026-11-12,**2026-11-11 的結果不完整**:b5544693 拿掉了根重算，但開窗仍跑了三次視窗更新。以 P998 計算每次
    `WindowReference.update` 的 commit 數:1753、3500、3499——約五輪完整排版。兩次多出的更新都來自 `OnChangeModifier`
    (P998 用 `.onChange(of: scenePhase)` 與 `.onChange(of: appPhase)` 包住頁面):它在 `computeLayout` 裡賦值
    `@State previousValue`,第一次排版就發出變更，把整棵子樹重排一次；而那第一次由下往上的更新拿 nil 比較視窗外框簽章，每次
    都再要求視窗排一次。兩者都修了：上一個值放進 `@State` 裡的 box(與 `ScrollViewReader` 的 `RegistryHolder` 相同),
    `bottomUpUpdate` 以上一次由上往下的排版結果填入簽章。現在只有一次 1753 次 commit 的更新;appear-to-hop 1105 毫秒 ->
    551-556 毫秒。已驗證：最小化時兩個 `onChange` 各觸發一次、視窗只更新一次；主機測試 53 個 suite 394 項通過(1 個 known
    issue 在 GridLayoutTests,無關);P50 標題 A -> B 在 WinUI 與 GTK 皆正確;P93 選單傾印在 WinUI 與 GTK 都有 File > New >
    New Alpha/Beta Window 與 Solo。
- [x] **2. Keep layout results across commits while nothing changed.** Today
  every commit clears each node's result cache, so each pass re-measures
  everything. Riskier: needs a precise invalidation rule (view, environment,
  proposal). Accept: layout calls per node drop, a re-measure-and-compare check
  finds 0 mismatches, full GUI regression on WinUI and GTK.
  畫面沒變時，排版結果跨 commit 保留。目前每次 commit 都清掉每個節點的結果快取，所以每一輪都全部重量。風險較高：需要精確的失效
  規則(view、環境、提議尺寸)。驗收：每節點排版次數下降、重量比對檢查 0 不一致、WinUI 與 GTK 完整 GUI 回歸。
  - 2026-11-11, redirected by the user: **reuse within one pass**, not across
    commits. After a commit, a state change already re-lays out only the
    changed node (`bottomUpUpdate`), and item 1 removed the second full pass
    on first show, so keeping results across commits would help only whole-
    window passes (resize, environment). The ~11 `computeLayout` per node are
    inside ONE pass: stacks probe children with `allowLayoutCaching`, then
    the final pass runs without it and misses the cache
    (`ViewGraphNode.computeLayout`), and nesting multiplies it. Goal: the
    final pass reuses a probe's result for the same proposal when it is safe.
    Measure the per-node count first.
    2026-11-11,使用者改了方向：改為**一輪內重用**,不是跨 commit。commit 之後的狀態改變本來就只重排變動的節點
    (`bottomUpUpdate`),而第 1 項已拿掉開窗時的第二輪，所以跨 commit 保留只對整窗重排(縮放、環境)有幫助。每節點約 11 次
    `computeLayout` 發生在**同一輪**裡:stack 先以 `allowLayoutCaching` 試探子節點，最後一輪不帶它、查不到快取
    (`ViewGraphNode.computeLayout`),巢狀時次數相乘。目標：在安全時，最後一輪重用同一提議尺寸的試探結果。先量每節點次數。
  - 2026-11-12, measured (P998 full, GTK, one pass of 1753 commits, temporary
    counters in `ViewGraphNode.computeLayout`): probe hits 840, probe misses
    6377, `reuseCurrent` 601, final-pass misses 3263 of which **3064 already
    had a probe result for the same proposal** and only 199 were fresh. So the
    final pass could skip ~94% of its work if those results are safe to reuse.
    Not safe in general: `GeometryReader` answers a probe with its size alone
    and `List` probes differently, and a parent's reused result needs its
    children's `currentLayout` restored for commit. Next: mark results computed
    with no probe-only shortcut in the subtree, and reuse only those. The
    counters are saved as scratchpad ViewGraphNode.stats.swift (session
    db768b0a).
    2026-11-12 實測(P998 full、GTK、一輪 1753 次 commit,在 `ViewGraphNode.computeLayout` 加暫時計數):試探命中 840、
    試探未命中 6377、`reuseCurrent` 601;最後一輪未命中 3263 次，其中 **3064 次已有同一提議尺寸的試探結果**,只有 199 次是
    全新的。若那些結果可以安全重用，最後一輪可省下約 94%。一般而言並不安全:`GeometryReader` 被試探時只回答尺寸,`List`
    的試探也不同，而父節點重用結果時，commit 需要子節點的 `currentLayout` 一併還原。下一步：為子樹中沒有走試探捷徑的結果做
    標記，只重用這些。計數程式存在 session db768b0a 的 scratchpad ViewGraphNode.stats.swift。
  - 2026-11-12, why it is not a local change: commit reads state that the
    LAST computeLayout left, not the result being committed. Stacks commit
    children with `children.map { $0.commit() }`, each child using its own
    `currentLayout`, and `commitStackLayout` reads the node's
    `StackLayoutCache` (`cache: inout`), which records the last proposal. A
    reused probe result therefore needs every descendant's `currentLayout` and
    every stack cache restored to what they were for that probe, i.e. a
    snapshot per cached result. Options to decide before coding: (a) leaf-only
    reuse (safe, small gain: Text measurement is already cached in GtkBackend
    since f2f99186); (b) snapshot-and-restore per cached result, with a debug
    mode that also recomputes and compares (the acceptance check above);
    (c) make commit consume `layout.childResults` instead of node state.
    2026-11-12,為何不是局部修改:commit 讀的是「最後一次」computeLayout 留下的狀態，而不是要 commit 的那份結果。stack
    以 `children.map { $0.commit() }` commit 子節點，每個子節點用自己的 `currentLayout`;`commitStackLayout` 讀節點上的
    `StackLayoutCache`(`cache: inout`),它記錄的是最後一次的提議尺寸。因此重用一份試探結果時，每個子孫的 `currentLayout`
    與每個 stack 快取都要還原成那次試探時的值——也就是每份快取結果都要一份快照。動手前要決定的選項:(a) 只重用葉節點(安全，
    效益小:GtkBackend 自 f2f99186 起已快取 Text 量測);(b) 每份快取結果都做快照與還原，並加一個同時重算比對的 debug 模式
    (即上方的驗收檢查);(c) 讓 commit 改用 `layout.childResults`,不再讀節點狀態。
  - 2026-11-12, the user chose **(b)**. Swift-Cross-UI-M4 traced AppKit's P2
    root view body at launch (develop 8818e480 and 01aaee4e alike): 5
    evaluations. 3 are `defaultComputeLayout` in the passes of ONE
    `WindowReference.update` -- each pass re-evaluates body because the full
    update path sets `reusesBodies = false` (ViewGraphNode.computeLayout) --
    and are this item. The other 2 are item 3 below.
    2026-11-12,使用者選了 **(b)**。Swift-Cross-UI-M4 追蹤 AppKit 上 P2 啟動時根 view 的 body(develop 8818e480 與 01aaee4e
    相同):共 5 次。其中 3 次是同一次 `WindowReference.update` 各輪裡的 `defaultComputeLayout`——完整更新路徑把
    `reusesBodies` 設為 false(ViewGraphNode.computeLayout),所以每輪都重新求值 body——屬於本項。另外 2 次見下方第 3 項。
  - 2026-11-12, branch `perf/layout-reuse` (on `perf/body-once`):
    `Sources/SwiftCrossUI/Layout/LayoutReuse.swift`. Each real computation
    records a `LayoutReuseRecord` (`lastBody`, final environment, children
    snapshot, and the last proposal every node under it was given); a final
    call whose record is reusable restores the subtree from each node's OWN
    record and returns the cached result. Reusable only if the children type
    snapshots (`TupleViewChildren`, `ForEachViewChildren`, and the types the
    audit found stateless), nothing called `LayoutReuse.markUnsafe()` (the 5
    representables), and every record below is reusable -- so GeometryReader,
    List, ScrollView, Table and SplitView are excluded by construction. **Off
    unless `SCUI_LAYOUT_REUSE=1`**; `SCUI_LAYOUT_REUSE_CHECK=1` computes anyway
    and reports differing results. `LayoutReuseTests` (4): same committed
    geometry with and without reuse, a probe-P1/probe-P2/final-P1 sequence
    (which fails when descendant restore is disabled -- checked by mutating
    it), the check finds 0 mismatches, and off records nothing. Host tests
    401 in 55 suites + 15 pass in all three modes (off, check, on) with 0
    mismatch lines. Open: GUI measurement and regression with the flag on
    (P998 counts, SoftPCB-UI), then deciding whether to turn it on by default.
    2026-11-12,分支 `perf/layout-reuse`(在 `perf/body-once` 之上):`Sources/SwiftCrossUI/Layout/LayoutReuse.swift`。每次
    真正的計算都記錄一份 `LayoutReuseRecord`(`lastBody`、最後一輪的 environment、children 快照，以及其下每個節點最後收到的
    提議尺寸);最後一次呼叫若找到可重用的紀錄，就依每個節點**自己的**紀錄還原整棵子樹並傳回快取結果。可重用的條件:children
    型別能做快照(`TupleViewChildren`、`ForEachViewChildren` 與盤點判定為無狀態的型別)、沒有任何東西呼叫
    `LayoutReuse.markUnsafe()`(5 個 representable)、其下每份紀錄都可重用——因此 GeometryReader、List、ScrollView、Table 與
    SplitView 在結構上就被排除。**除非 `SCUI_LAYOUT_REUSE=1` 否則關閉**;`SCUI_LAYOUT_REUSE_CHECK=1` 照常計算並回報結果不同者。
    `LayoutReuseTests`(4 項):有無重用 commit 出相同幾何、P1 試探/P2 試探/P1 最後呼叫的序列(拿掉子孫還原時會失敗——已以
    突變驗證)、檢查找到 0 個不一致、關閉時不記錄。主機測試 55 個 suite 401 項 + 15 項在關閉、檢查、開啟三種模式下皆通過，
    不一致 0 行。待辦：開啟旗標的 GUI 量測與回歸(P998 次數、SoftPCB-UI),再決定是否預設開啟。
  - 2026-11-12, GUI measurement. P998 is now **P116** (`testapp/P116.swift`,
    `test_support/test_P116.zsh`); the entries above keep the old name.
    "appear-to-hop" (onAppear to the next main-queue turn, covering the first
    layout and commit), interleaved, 10 rounds per mode, full mode, 10 rows:
    | Backend | reuse off min / median | reuse on min / median |
    | --- | --- | --- |
    | WinUI (P998-WinUI.exe from 8535388d) | 573 / 592 ms | 485 / 493 ms |
    | GTK (P116-gtk4.exe from 8535388d + rename) | 573 / 596 ms | 587 / 602 ms |
    WinUI: about 15% faster. GTK: no difference beyond noise -- not explained
    yet; nothing counts reuse hits in a GUI app, so whether GTK reuses at all
    is unmeasured. `SCUI_LAYOUT_REUSE_CHECK=1`: 0 mismatch lines on both.
    Regenerate: run the exe with `SCUI_LAYOUT_REUSE=0|1`, close it with
    `taskkill -im` (no `-f`, so stdout is flushed) and read `appear-to-hop`.
    Apple (M4, c25d9480): macOS host tests 414 + 15 under the check, 0
    mismatches; AppKit sweep 136/136 with reuse and check on, 0 mismatch lines
    in 136 logs; iOS builds, P2 passes with reuse off (simulator env path
    unverified). M4's temporary probe in AppKit P2: reuse applies on child
    nodes (16+ applied), but P2's root body count stays 7 -- the three window
    passes at launch are separate full updates, which in-pass reuse was not
    designed to remove. Open: a reuse-hit counter printed under the check flag
    (M4's suggestion), the GTK result, SoftPCB-UI, and then the default.
    2026-11-12,GUI 量測。P998 已改名為 **P116**(`testapp/P116.swift`、`test_support/test_P116.zsh`);上方紀錄保留舊名。
    「appear-to-hop」(從 onAppear 到主佇列下一輪，涵蓋第一次排版與 commit),交錯執行，每種模式 10 輪,full 模式 10 列:
    WinUI 關閉 573 / 592 ms、開啟 485 / 493 ms(最小 / 中位數),約快 15%;GTK 關閉 573 / 596 ms、開啟 587 / 602 ms,
    差異在雜訊內——原因尚未查明；GUI app 裡沒有任何東西計算重用命中次數，所以 GTK 究竟有沒有重用仍未量測。
    `SCUI_LAYOUT_REUSE_CHECK=1`:兩者皆 0 行不一致。重做方式：以 `SCUI_LAYOUT_REUSE=0|1` 執行 exe,用 `taskkill -im`
    (不加 `-f`,stdout 才會寫出)關閉，讀取 `appear-to-hop`。Apple(M4,c25d9480):檢查模式下 macOS 主機測試 414 + 15 項、
    0 不一致；開啟重用與檢查的 AppKit 測試 136/136,136 份日誌 0 行不一致；iOS 可建置，P2 在關閉重用時通過(模擬器的環境
    變數路徑未驗證)。M4 在 AppKit P2 的臨時探針：子節點確實有重用(套用 16 次以上),但 P2 根節點的 body 次數仍為 7——
    啟動時三次視窗排版是各自獨立的完整更新，一輪內的重用本來就不是為了消除它們。待辦：在檢查旗標下印出重用命中次數
    (M4 的建議)、GTK 的結果、SoftPCB-UI,之後再決定預設值。
  - 2026-11-13, **the reuse-hit counter exists, and GTK does reuse.** Under
    `SCUI_LAYOUT_REUSE_CHECK=1`, every window commit prints `layout-reuse
    counts: reusable R unreusable U no-record F mismatches M`, counted since
    launch (`LayoutReuse.reportCounts()`). P116-gtk4: full mode reusable 3064,
    unreusable 0, no-record 199, mismatches 0; text mode 1204 / 0 / 199 / 0.
    So 94% of the final calls reuse on GTK, the same 3064 as the 2026-11-12
    temporary counters, and nothing is excluded by `ScrollView`. The "no gain
    on GTK" in the table above is therefore not missing reuse: the skipped
    final calls are cheap on GTK (Text measurement is cached since f2f99186),
    and its time goes elsewhere. Next for GTK: profile one launch to see
    where. Regenerate: run `P116-gtk4.exe` with the check flag set, close it
    with `taskkill -im`, and read the counts line.
    2026-11-13,**重用命中計數器已加上，而 GTK 確實有重用。** 設定 `SCUI_LAYOUT_REUSE_CHECK=1` 時，每次視窗 commit
    都會印出 `layout-reuse counts: reusable R unreusable U no-record F mismatches M`,為自啟動起的累計
    (`LayoutReuse.reportCounts()`)。P116-gtk4:full 模式 reusable 3064、unreusable 0、no-record 199、mismatches 0;
    text 模式 1204 / 0 / 199 / 0。所以 GTK 上 94% 的最後一次呼叫都重用了，與 2026-11-12 暫時計數的 3064 相同，也沒有任何
    一筆被 `ScrollView` 排除。上表「GTK 沒有加速」因此不是沒重用：被省下的最後一次呼叫在 GTK 上本來就便宜(Text 量測自
    f2f99186 起已快取),時間花在別處。GTK 的下一步：剖析一次啟動，看時間花在哪裡。重做方式：帶檢查旗標執行
    `P116-gtk4.exe`,以 `taskkill -im` 關閉，讀計數那一行。
    Mac (M4) on baf796ad: host tests 415 in 58 suites + 15 pass.
    Mac(M4)於 baf796ad:主機測試 58 個 suite 415 項 + 15 項通過。
  - 2026-11-13, **where the first window update spends its time** (P116 full,
    1750 nodes, 3 runs each, temporary `Date()` probes in
    `WindowReference.update`, reverted, not committed; reuse off):
    | Step | GTK | WinUI |
    | --- | --- | --- |
    | build the view graph | 7-11 ms | 12-18 ms |
    | (0,0) probe pass | 242-346 ms | 205-231 ms |
    | final pass at 1180x620 | 29-37 ms | 71-95 ms |
    | from the final pass to commit | 37-39 ms | 69-91 ms |
    | commit | 229-299 ms | 359-485 ms |
    | show | 129-160 ms | 34-46 ms |
    Layout reuse can only skip work in the final pass: about 30 ms on GTK,
    which is why GTK shows no gain, and 70-95 ms on WinUI, matching its ~15%.
    The (0,0) probe pass and the commit are each ~40% of the update on both
    backends. So reuse is worth keeping, but the next gains are in those two,
    not in more reuse. SoftPCB-W11 saw the same shape in SoftPCB-UI's field
    matrix with reuse on: reusable 17580, unreusable 235, no-record 3216,
    mismatches 0, and the (0,0) pass and commit dominate. Default: leave reuse
    off until the GUI regression runs with it on.
    Regenerate: add `Date()` deltas around `ViewGraph(...)`, each
    `viewGraph.computeLayout` in `layoutPass`, `viewGraph.commit()` and
    `backend.show(window:)`, then run P116 3 times per backend.
    2026-11-13,**第一次視窗更新的時間花在哪裡**(P116 full、1750 個節點、各 3 次；在 `WindowReference.update` 加暫時的
    `Date()` 探針，已還原、未提交；重用關閉):建 view graph GTK 7-11 / WinUI 12-18 ms;(0,0) 試探 242-346 / 205-231 ms;
    1180x620 的最後一輪 29-37 / 71-95 ms;最後一輪到 commit 37-39 / 69-91 ms;commit 229-299 / 359-485 ms;
    顯示 129-160 / 34-46 ms。layout reuse 只能省最後一輪：GTK 約 30 ms,所以看不出效果;WinUI 70-95 ms,與約 15% 相符。
    兩個 backend 上 (0,0) 試探與 commit 各佔約 40%。所以重用值得保留，但接下來的收穫在這兩段，而不是更多重用。SoftPCB-W11
    在 SoftPCB-UI 的欄位矩陣(開啟重用)看到同樣的形狀:reusable 17580、unreusable 235、no-record 3216、mismatches 0,
    (0,0) 試探與 commit 為主。預設值：在開啟重用跑過 GUI 回歸之前維持關閉。重做方式：在 `ViewGraph(...)`、`layoutPass` 裡每次
    `viewGraph.computeLayout`、`viewGraph.commit()` 與 `backend.show(window:)` 前後加 `Date()` 差值，各 backend 跑 P116 三次。
  - 2026-11-13, **the window passes, merged as 2df43059** (M4, branch
    `perf/window-passes`, fast-forwarded onto develop from e373e94f). In
    `WindowReference.update` only the first pass builds `scene.content()`; the
    later passes (probe, maximum, ideal height, final) run with
    `reusesBodies = true` unless the color scheme differs from the one the
    bodies were laid out with. Apple (M4): macOS sweep 136/136, iPhone 135/135,
    host tests 414 + 15, P2 root body at launch 4 -> 2. Windows (this machine):
    host tests pass with reuse off and on. The GUI regression was 48
    action-file runs: every `actions/win` file of P15, P17, P41, P84, P50, P93
    and P104, on WinUI and GTK, and 45 were rc 0. The 3 failures are P50
    popover files and fail the same way on develop (item 4). P116
    appear-to-hop, interleaved, 10 rounds, reuse off: WinUI develop
    636 / 656 ms vs 2df43059 622 / 645 ms (min / median), GTK 629 / 663 vs
    640 / 666 -- within 2%, no measurable change in this metric. The absolute
    numbers are higher than the table above because the machine state was
    different; only the interleaved pairs compare. Raw data:
    scratchpad p116-ab.txt and sweep-2df43059/ of session db768b0a.
    Regenerate: interleave `P116dev-<be>.exe` and `P116wp-<be>.exe` copies,
    close each with `taskkill -im`, and read `appear-to-hop`.
    2026-11-13,**視窗各輪排版，以 2df43059 合併**(M4,分支 `perf/window-passes`,由 e373e94f 快轉併入 develop)。
    `WindowReference.update` 只有第一輪建立 `scene.content()`;之後各輪(試探、最大、理想高度、最後)以 `reusesBodies = true`
    執行，除非 color scheme 與排版 body 時不同。Apple(M4):macOS 136/136、iPhone 135/135、主機測試 414 + 15、啟動時 P2
    根 body 4 -> 2。Windows(本機):主機測試在重用關閉與開啟下皆通過。GUI 回歸共 48 次動作檔執行:P15、P17、P41、P84、
    P50、P93、P104 在 `actions/win` 的每個動作檔，WinUI 與 GTK 各跑一次,45 次 rc 0。3 個失敗是 P50 的 popover 檔，在
    develop 上以相同方式失敗(第 4 項)。P116 appear-to-hop,交錯 10 輪、重用關閉:WinUI develop 636 / 656 ms 對 2df43059
    622 / 645 ms(最小 / 中位數),GTK 629 / 663 對 640 / 666——差距在 2% 內，此指標量不出變化。絕對值比上表高，是機器狀態
    不同；只有交錯的成對數字可以比較。原始資料:session db768b0a 的 scratchpad p116-ab.txt 與 sweep-2df43059/。重做方式：
    交錯執行 `P116dev-<be>.exe` 與 `P116wp-<be>.exe` 兩份副本，以 `taskkill -im` 關閉，讀 `appear-to-hop`。
  - 2026-11-14, **the GUI regression with reuse on.** Every `actions/win`
    file of P15, P17, P41, P84, P50, P93 and P104, each run with
    `SCUI_LAYOUT_REUSE=0` and `=1` interleaved and the two final captures
    compared by PSNR: WinUI 21 files, GTK 24 (90 runs). Identical captures
    (PSNR inf): WinUI 10, GTK 15. The rest were checked side by side
    (difference images): only the timing numbers P84/P104 print, and the
    mouse cursor or its hover highlight (P41) -- no layout difference. Every
    failure failed the same way with reuse off: on WinUI the two P50 files
    that carry GtkBackend coordinates (renamed `-gtk4`, 15fb68b8), on GTK
    `P50-press-inside-popover-gtk4`, which its header says is expected
    UNMET. So the acceptance in this item (layout calls drop, 0 check
    mismatches, full GUI regression on WinUI and GTK) is met on Windows; M4's
    AppKit 136/136 and iPhone 135/135 with reuse on were already in. Open:
    the user's decision to turn reuse on by default (`LayoutReuse.isEnabled`,
    a core change for every backend). Script and data: scratchpad
    reg/reg.zsh and reg/out/summary.txt of session db768b0a.
    2026-11-14,**開啟重用的 GUI 回歸。** P15、P17、P41、P84、P50、P93、P104 在 `actions/win` 的每個動作檔，以
    `SCUI_LAYOUT_REUSE=0` 與 `=1` 交錯各跑一次，兩張最後截圖以 PSNR 比較:WinUI 21 個檔案、GTK 24 個(共 90 次執行)。
    截圖完全相同(PSNR inf):WinUI 10 個、GTK 15 個。其餘以差異圖並排檢查：只有 P84/P104 印出的計時數字，以及滑鼠游標或它的
    懸停效果(P41)——沒有任何版面差異。每個失敗在關閉重用時也一樣失敗:WinUI 上是兩個帶 GtkBackend 座標的 P50 檔(已改名
    `-gtk4`,15fb68b8),GTK 上是檔頭寫明預期 UNMET 的 `P50-press-inside-popover-gtk4`。所以本項的驗收(每節點排版次數下降、
    檢查 0 不一致、WinUI 與 GTK 完整 GUI 回歸)在 Windows 上已達成;M4 在開啟重用下的 AppKit 136/136 與 iPhone 135/135
    先前已完成。待辦：由使用者決定是否預設開啟重用(`LayoutReuse.isEnabled`,影響每個 backend 的核心改動)。腳本與資料:
    session db768b0a 的 scratchpad reg/reg.zsh 與 reg/out/summary.txt。
  - 2026-11-14, **on by default** (the user's decision, on branch
    `perf/layout-reuse-default`, then merged). P116 appear-to-hop on current
    develop, 10 interleaved rounds, min / median: WinUI off 323 / 330, on
    276 / 284 ms (median -14%); GTK off 281 / 306, on 274 / 282 ms (-8%).
    `LayoutReuse.isEnabled` is now `SCUI_LAYOUT_REUSE != "0"`. Host tests
    405 + 15 pass with the default, with `SCUI_LAYOUT_REUSE_CHECK=1` (0
    mismatch lines) and with `SCUI_LAYOUT_REUSE=0`.
    2026-11-14,**預設開啟**(使用者的決定，在分支 `perf/layout-reuse-default` 上做完再合併)。目前 develop 上的 P116
    appear-to-hop,交錯 10 輪，最小 / 中位數:WinUI 關閉 323 / 330、開啟 276 / 284 ms(中位數 -14%);GTK 關閉 281 / 306、
    開啟 274 / 282 ms(-8%)。`LayoutReuse.isEnabled` 現在是 `SCUI_LAYOUT_REUSE != "0"`。主機測試 405 + 15 在預設、
    `SCUI_LAYOUT_REUSE_CHECK=1`(0 行不一致)與 `SCUI_LAYOUT_REUSE=0` 下皆通過。
- [x] **3. A new node evaluates its view's body twice.** Done 2026-11-13:
  f641f413 is on develop, and every acceptance check below passed (body
  probe, host tests, GUI regression on WinUI, GTK, AppKit and iPhone).
  2026-11-13 完成:f641f413 已在 develop,下方各項驗收(body 探針、主機測試、WinUI/GTK/AppKit/iPhone 的 GUI 回歸)皆通過。 `ViewGraphNode.init`
  calls `view.children(...)` (`View.defaultChildren`) and then
  `view.asWidget(...)` (`View.defaultAsWidget`), and each evaluates `body`
  (M4's stack traces on AppKit P2, 2026-11-12). Accept: one body evaluation
  per node creation, measured with a body probe; host tests and GUI regression
  unchanged.
  新節點會求值它 view 的 body 兩次。`ViewGraphNode.init` 先呼叫 `view.children(...)`(`View.defaultChildren`)再呼叫
  `view.asWidget(...)`(`View.defaultAsWidget`),兩者各求值一次 `body`(M4 於 2026-11-12 在 AppKit P2 取得的呼叫堆疊)。
  驗收：每次建立節點只求值 body 一次，以 body 探針量測；主機測試與 GUI 回歸不變。
  - 2026-11-12, branch `perf/body-once`: `defaultChildren` records its body
    through the node's `BodyCapture`, and the node offers it to `asWidget`
    through `BodyHandoff` (a one-shot, owner-typed slot, since `asWidget` takes
    no environment); `defaultAsWidget` takes it instead of evaluating `body`.
    New `BodyEvaluationTests` (builder body, explicit-return body, the same type
    nested 3 deep): all 3 fail without the change (2 evaluations per node) and
    pass with it; host tests 397 in 54 suites + 15 pass. Open: GUI regression
    on WinUI and GTK (needs the desktop free), Apple check by M4.
    2026-11-12,分支 `perf/body-once`:`defaultChildren` 經由節點的 `BodyCapture` 記下 body,節點再經 `BodyHandoff`
    (一次性、以擁有者型別區分的欄位，因為 `asWidget` 不接受 environment)交給 `asWidget`;`defaultAsWidget` 取用它而不再
    求值 `body`。新增 `BodyEvaluationTests`(builder body、顯式 return 的 body、同一型別巢狀 3 層):改動前 3 項全失敗(每個
    節點 2 次),改動後全通過；主機測試 54 個 suite 397 項 + 15 項通過。待辦:WinUI 與 GTK 的 GUI 回歸(需要桌面空出來)、
    M4 的 Apple 檢查。
  - 2026-11-12, M4's Apple results for `perf/body-once` 2149422e: macOS host
    tests 410 + 15 pass; iPhone sweep 135/135; AppKit sweep **135/136**.
    **P6-transport-toggles fails twice in a row**: the replay runs to the end
    and only the final capture fails. The develop sweep (with 792f7955) passes
    P6, and so did 8818e480's earlier sweep; the one earlier P6 capture miss
    was during the password-dialog period. Not root-caused. A capture failure
    after a complete replay can mean the window is gone (P6 exited or crashed
    during the steps), has another title (`mac_resolve` matches title or
    owner), or could not be captured. Log on the Mac:
    `wt-bo testapp/output/sweep-macos/P6-transport-toggles.log`. Blocks the
    merge of this branch until explained.
    2026-11-12,M4 對 `perf/body-once` 2149422e 的 Apple 結果:macOS 主機測試 410 + 15 項通過;iPhone 測試 135/135;
    AppKit 測試 **135/136**。**P6-transport-toggles 連續兩次失敗**:重放跑完，只有最後的截圖失敗。develop(含 792f7955)
    的測試中 P6 通過,8818e480 先前的測試也通過；先前那一次 P6 截圖失敗發生在密碼對話框期間。尚未找出原因。重放跑完後截圖失敗，
    可能是視窗已不在(P6 在操作途中結束或當掉)、標題不同(`mac_resolve` 比對標題或程式名稱)，或無法擷取。Mac 上的日誌:
    `wt-bo testapp/output/sweep-macos/P6-transport-toggles.log`。在弄清楚之前，本分支不合併。
    **Corrected the same day (M4): not a regression.** P6 auto-loads a .webm
    from `testapp/output/`, which is gitignored and exists only in the main
    checkout; M4's worktree had none, so nothing loaded, no frames came and the
    wait timed out. With a symlink to the main checkout's video, P6 passes on
    2149422e (327 video frames), so the AppKit sweep is 136/136. The earlier P6
    miss in the perf/layout-passes worktree was very likely the same cause. The
    paragraph above stays as written: a worktree without the gitignored input
    reproduces "fails twice in a row" exactly. The merge is no longer blocked
    by it.
    **同日更正(M4):不是退步。** P6 會自動載入 `testapp/output/` 裡的 .webm,而該目錄被 gitignore,只存在於主要的
    checkout;M4 的 worktree 裡沒有，所以沒有載入、沒有影格，等待逾時。改用指向主要 checkout 影片的 symlink 後,P6 在
    2149422e 上通過(327 個影格),AppKit 測試為 136/136。先前 perf/layout-passes worktree 中那次 P6 失敗，很可能是同一原因。
    上一段保留原文：缺少被 gitignore 之輸入檔的 worktree,正好會重現「連續兩次失敗」。合併不再因此受阻。
  - 2026-11-12, Windows GUI regression of `perf/body-once` (exes built 09:49-09:59
    from 2149422e, run with `test.zsh Pn -win --no-build`): P50 WinUI and GTK
    (title A then B after the click), P93 WinUI and GTK, P104 WinUI and GTK --
    all rc 0, every capture 85-97% non-black, each action file replayed to the
    end. With M4's 136/136 AppKit and 135/135 iPhone, the GUI regression this
    item asked for is done.
    2026-11-12,`perf/body-once` 的 Windows GUI 回歸(執行檔於 09:49-09:59 由 2149422e 建置，以 `test.zsh Pn -win --no-build`
    執行):P50 WinUI 與 GTK(點擊後標題由 A 變 B)、P93 WinUI 與 GTK、P104 WinUI 與 GTK——全部 rc 0,每張截圖 85-97%
    非黑，每個動作檔都重放到結束。加上 M4 的 AppKit 136/136 與 iPhone 135/135,本項要求的 GUI 回歸已完成。
- [x] **4. Three P50 popover action files fail, on develop too.** Found
  2026-11-13 in the 2df43059 regression and checked against a develop e373e94f
  build, 3 interleaved rounds per backend: identical on both builds. Every run
  stops at the first `origin=popover` row with "no popover, menu or modal is
  open over the window being driven".
  - `P50-popover-button-sweep` and `P50-probe-popover-centre` on WinUI: both
    are GtkBackend diagnostics (task #111), and the anchor (252,711) is a
    GTK-layout frame coordinate, so on WinUI the click opens no popover.
    Either mark them gtk-only or give WinUI its own anchor.
    **Done 2026-11-13:** M4 renamed both to `-gtk4.actions` (a075f874), and
    the Windows runner (`run_windows` in test_common.zsh) now refuses a
    `-gtk4.actions` file unless the exe is `-gtk4`, as sweep_apple.zsh does.
    Checked: `TEST_BACKEND=WinUI` with P50-probe-popover-centre-gtk4 stops
    before launching. **2026-11-13 完成:** M4 把兩者改名為 `-gtk4.actions`(a075f874);Windows runner
    (test_common.zsh 的 `run_windows`)現在除非 exe 是 `-gtk4`,否則拒絕 `-gtk4.actions` 檔，與 sweep_apple.zsh 相同。
    已驗證:`TEST_BACKEND=WinUI` 搭配 P50-probe-popover-centre-gtk4 會在啟動前停下。
  - `P50-popover-button-sweep` on GTK: the popover opens (291x222 now; the
    file says 291x221), and in all 6 runs it is gone after the click at
    sweep point 10, popover (50,170). The file expects "press me" between 170
    and 180 and "close this panel" at 180, so the layout has moved. Re-measure
    the buttons (gtk_widget_pick) and fix the sweep points.
    **Done 2026-11-13:** the pick lines put "press me" at y=130..150 and
    "close this panel" at y=170, so the sweep now ends at y=170 and point 11
    (y=180) is gone. Rerun on GTK: rc 0, "replayed ... (46 actions)", and the
    events log has `popover counter 1`, `2`, `3`, then "closed
    programmatically". `Scripts/check_action_files.zsh` rc 0.
    **2026-11-13 完成:** pick 顯示「press me」在 y=130..150、「close this panel」在 y=170,所以掃描改在 y=170 結束，
    移除 y=180 的第 11 點。GTK 重跑:rc 0、「replayed ... (46 actions)」,事件紀錄依序為 `popover counter 1`、`2`、`3`
    與「closed programmatically」。`Scripts/check_action_files.zsh` rc 0。
  三個 P50 popover 動作檔失敗，在 develop 上也一樣。2026-11-13 在 2df43059 的回歸中發現，並以 develop e373e94f 的建置
  對照，每個 backend 交錯 3 輪：兩版完全相同。每次都停在第一個 `origin=popover` 列:「no popover, menu or modal is open
  over the window being driven」。WinUI 上的 `P50-popover-button-sweep` 與 `P50-probe-popover-centre` 都是 GtkBackend 的
  診斷檔(任務 #111),錨點 (252,711) 是 GTK 版面的 frame 座標，所以在 WinUI 上點擊不會開啟 popover;要嘛標為僅限 gtk,
  要嘛給 WinUI 自己的錨點。GTK 上的 `P50-popover-button-sweep`:popover 有開啟(現為 291x222,檔案寫 291x221),6 次都在
  掃描第 10 點 popover (50,170) 點擊後消失。檔案預期「press me」在 170 到 180 之間、「close this panel」在 180,所以版面已
  移動。以 gtk_widget_pick 重新量測按鈕位置並修正掃描點。
- [x] **5. Windows run extra full window updates after they open.** Two
  reports, 2026-11-13, cause not found yet:
  - P116 on WinUI, 1 run in 3 (profiling above): after the first update the
    content height went 620 -> 599 -> 598, and a second full update followed,
    with a (0,0) pass of 106 ms and a commit of 345 ms. That looks like a
    resize feedback loop between the requested and the actual client size.
    The reuse counts showed the same second update (6128 after two commits).
  - SoftPCB-UI on GTK (SoftPCB-W11, `--tab 9 --open-field-matrix`): after the
    field matrix opens, with no input, the main window and the matrix keep
    laying out and committing in pairs, 2-4 extra rounds about 2 s apart, until
    about t=14 s. Each matrix round costs a 300-500 ms (0,0) pass plus a
    700-1400 ms commit. No @Published in its models fired, so the trigger is
    in the framework: activation or focus as the second window opens, or the
    same resize loop. Logs: fm_trace.log and fm_trace2.log in SoftPCB-W11's
    scratchpad of session 5d3c6f7a; SoftPCB-UI bugs/bug-Windows.md #2.
  Accept: no window update after the first one until something it reads
  changes, on WinUI and GTK; P116 and the field matrix measured before and
  after.
  Windows 上視窗開啟後還會多跑幾次完整的視窗更新。2026-11-13 兩份回報，原因未明。P116 在 WinUI 上(3 次中 1 次，見上方剖析):
  第一次更新後內容高度 620 -> 599 -> 598,接著又一次完整更新((0,0) 試探 106 ms、commit 345 ms),看起來是要求的與實際的
  client 尺寸之間的 resize 迴圈；重用計數也看到同一次第二次更新(兩次 commit 後 6128)。SoftPCB-UI 在 GTK 上(SoftPCB-W11,
  `--tab 9 --open-field-matrix`):欄位矩陣開啟後，沒有任何輸入，主視窗與矩陣仍成對排版並 commit,每隔約 2 秒多 2-4 輪，直到約
  t=14 秒；矩陣每輪 (0,0) 試探 300-500 ms 加 commit 700-1400 ms。它的 model 沒有任何 @Published 觸發，所以觸發者在框架裡：
  第二個視窗開啟時的作用中或焦點變化，或同一個 resize 迴圈。紀錄:SoftPCB-W11 session 5d3c6f7a scratchpad 的 fm_trace.log
  與 fm_trace2.log;SoftPCB-UI bugs/bug-Windows.md #2。驗收：WinUI 與 GTK 上，第一次更新之後，在它讀取的東西改變之前不再有
  視窗更新;P116 與欄位矩陣前後量測。
  - 2026-11-14, WinUI half fixed. The P116 report was the window opened low
    in the cascade: `maximumSizeOnScreen` capped the first proposal at 599
    from that corner, then `setSize` rounded 1.25 x 599 = 748.75 down to 748
    px, which reads back as 598, so the resize handler updated the window
    again. Now the hidden window is measured from the work area (item 11) and
    `setSize` rounds up. `SCUI_DEBUG_WINDOW_SIZE=1`, 11 interleaved launches
    each: before, 2 of 11 had 3 window updates (599, 598, 598); after, 11 of
    11 had one (620). The GTK report (SoftPCB-UI field matrix) is still open.
    2026-11-14,WinUI 那一半已修正。P116 那份回報是視窗在層疊中開得太低:`maximumSizeOnScreen` 從那個角落把第一次提議
    限在 599,`setSize` 再把 1.25 x 599 = 748.75 捨去成 748 px,讀回是 598,resize handler 於是又更新一次視窗。現在隱藏的
    視窗從工作區量起(第 11 項),`setSize` 改為進位。`SCUI_DEBUG_WINDOW_SIZE=1`,各交錯啟動 11 次：修改前 11 次中 2 次有
    3 次視窗更新(599、598、598);修改後 11 次都只有 1 次(620)。GTK 的回報(SoftPCB-UI 欄位矩陣)仍未解決。
  - 2026-11-14, GTK half fixed. `GtkBackend.currentAppPhase` reported
    `.inactive` whenever no window was active, and opening the field matrix
    passes through that: the main window lost the focus 0.81 s before the
    matrix gained it, in separate main-queue turns, so the app phase went
    inactive and back and each change refreshed every window. Now a window
    presented within `presentationGrace` (2 s) and not yet active counts as
    taking the focus; `show(window:)` re-checks after 2.1 s in case it never
    came. SoftPCB-W11's A/B with temporary probes (one run each, `--tab 9
    --open-field-matrix`): grace 0 logged `app=inactive` between the two
    notifications and 2 extra main+matrix pairs; grace 2 never went inactive,
    with one main-only update (its scene phase) and no extra matrix update.
    P59 (a light second window) does not reproduce it: both notifications
    arrive in one turn there.
  - 2026-11-14,GTK 那一半已修正。`GtkBackend.currentAppPhase` 只要沒有作用中的視窗就回報 `.inactive`,而開啟欄位矩陣時正好
    經過這個狀態：主視窗失去焦點 0.81 秒後矩陣才取得，分在不同輪的主佇列，app phase 於是變 inactive 再變回來，每次變化都重新
    整理所有視窗。現在寬限期 `presentationGrace`(2 秒)內 present、還沒作用過的視窗算作正在取得焦點;`show(window:)` 在 2.1
    秒後再檢查一次，以防焦點一直沒來。SoftPCB-W11 以暫時探針做的對照(各一次,`--tab 9 --open-field-matrix`):grace 0 在兩次
    通知之間記到 `app=inactive`,多出 2 對主視窗 + 矩陣的更新;grace 2 從未變成 inactive,只有一次主視窗本身的更新(它的 scene
    phase),矩陣沒有多餘的更新。P59(第二個視窗很輕)重現不出來：那裡兩次通知在同一輪送達。
- [x] **6. Turning a page is slow: about 1.2 s on GTK, 0.9 s on WinUI.** The
  user reported it (2026-11-13) in SoftPCB-UI's field matrix, which keys its
  rows by item (`ForEach(slice, id: \.self) { caseID in`) and keeps `page` in a
  `@Published` model, so a turn replaces every row and updates the whole
  window. Reproduced in P116: `P116_PAGES=5 P116_FLIPS=8` turns 8 pages one
  second apart, after onAppear, with no input; `SCUI_UPDATE_STATS=1` times each
  turn. 10 rows of 6 cells, median per turn over 3 interleaved runs:
  | | `P116_IDS=item` (as the field matrix) | `P116_IDS=slot` (rows by position) |
  | --- | --- | --- |
  | GTK | 1141-1203 ms | 187-188 ms |
  | WinUI | 860-953 ms | 687-703 ms |
  Three things follow, none fixed yet:
  - App side: keying rows by position makes GTK about 6x faster and WinUI
    about 25%. Suggested to SoftPCB-W11; the rows hold no per-row state, so
    reusing them across pages is safe.
  - GTK: replacing 10 rows (1.2 s) costs more than opening the whole window
    (about 0.65 s), so removing and recreating widgets is slow on its own.
    Find which half -- removal or creation -- and why.
  - WinUI: a turn that creates nothing still takes about 0.7 s, so every
    update lays out and commits the whole window regardless of what changed;
    see the first-update profile in item 2 (the (0,0) pass and the commit).
  Regenerate: `SCUI_UPDATE_STATS=1 P116_PAGES=5 P116_FLIPS=8 P116_IDS=item|slot
  ./P116-<backend>.exe`, wait for "P116 flips done", read the last
  `update-stats` line.
  翻頁很慢:GTK 約 1.2 秒、WinUI 約 0.9 秒。使用者於 2026-11-13 在 SoftPCB-UI 的欄位矩陣回報；它以項目為列的鍵
  (`ForEach(slice, id: \.self) { caseID in`),並把 `page` 放在 `@Published` 的 model 裡，所以一次翻頁會換掉每一列並更新
  整個視窗。在 P116 重現:`P116_PAGES=5 P116_FLIPS=8` 在 onAppear 之後每秒翻一頁共 8 次，不需任何輸入;`SCUI_UPDATE_STATS=1`
  為每次翻頁計時。10 列 × 6 格，交錯 3 輪的每次翻頁中位數:GTK item 1141-1203 ms、slot 187-188 ms;WinUI item 860-953 ms、
  slot 687-703 ms。三件事，都還沒修：app 端改以位置為列的鍵,GTK 約快 6 倍、WinUI 約 25%,已建議 SoftPCB-W11(各列沒有
  自己的狀態，跨頁沿用是安全的);GTK 換掉 10 列(1.2 秒)比開整個視窗(約 0.65 秒)還貴，拆掉與重建元件本身就慢，要找出是
  哪一半以及原因;WinUI 一次什麼都不建立的翻頁仍要約 0.7 秒，表示每次更新都會排版並 commit 整個視窗，不管改了什麼，見第 2
  項的第一次更新剖析((0,0) 試探與 commit)。重做方式見上方英文段落。
  - 2026-11-13, AppKit, iOS and Android baselines (M4, same probes, P116 10x6,
    3 interleaved rounds, min/median over 24 turns): AppKit item ~175 / slot
    ~70 ms per turn; iOS simulator ~394 / ~230; Android emulator ~318 / ~118.
    On every backend most of a slot-mode commit was HStack self time (27 ms
    AppKit, 140 iOS, 53 Android).
    2026-11-13,AppKit、iOS 與 Android 的基準(M4,同一組探針,P116 10x6,交錯 3 輪，24 次翻頁的最小 / 中位數):AppKit item 約
    175 / slot 約 70 ms;iOS 模擬器約 394 / 230;Android 模擬器約 318 / 118。每個 backend 上 slot 模式的 commit 大多是 HStack 的
    自身時間(AppKit 27 ms、iOS 140、Android 53)。
  - 2026-11-13, **two causes found and fixed** (temporary per-type self-time
    probes, reverted):
    1. All backends: `LayoutSystem.commitStackLayout` re-lays out every child
       when the stack was proposed a nil perpendicular size, which every row of
       a vertical ScrollView is (`redistributeSpaceOnCommit`). That was the
       HStack self time: 223-245 ms of a 267-319 ms WinUI commit. Now, in that
       redistribution only (`EnvironmentValues.isStackRedistribution`), a child
       proposed in each axis either its last proposal or exactly the size it
       produced keeps its layout. WinUI slot commit 262-291 -> 31 ms, turn
       422-438 -> 187 ms; GTK slot turn 125 -> 62 ms. Tests in
       StackLayoutTests; a mutation that always keeps the layout fails both
       the new test and #453.
    2. GTK: every widget's own `CSSProvider` was installed for the whole
       display, so each new widget's style lookup scanned every other widget's
       provider. A turn that replaced rows grew with the square of the row
       count: 5/10/20/40 rows 220/579/1969/8766 ms. Widget providers are now
       scoped to the widget (`CSSProvider(forWidget:)`, a C helper around the
       GTK 4.10-deprecated `gtk_style_context_add_provider`); popover, picker
       and menu keep display scope because their rules name descendants.
       Now 110-125/234/469/985 ms. Also: GTK label measurements are cached
       across labels, keyed by the full Pango layout shape.
    GTK P116 10 rows, item mode: 1.2 s per turn this morning, 0.24 s now.
    Remaining: AppKit/iOS/Android numbers after the push (M4), and whether
    SoftPCB-UI's "min width of 7 for height of 14" GTK warnings predate the
    CSS change (asked SoftPCB-W11 to check against baf796ad).
    2026-11-13,**找到並修正兩個原因**(暫時的逐型別自身時間探針，已移除):1. 所有 backend:stack 被提議的垂直尺寸為 nil 時
    (垂直 ScrollView 的每一列都是),`LayoutSystem.commitStackLayout` 會在 commit 時把每個子元件重排一次
    (`redistributeSpaceOnCommit`),那就是 HStack 的自身時間:WinUI commit 267-319 ms 中占 223-245 ms。現在只在這次重新分配中
    (`EnvironmentValues.isStackRedistribution`),子元件在每一軸收到的若不是上次的提議，就是那次算出的尺寸，就沿用排版。
    WinUI slot commit 262-291 -> 31 ms、翻頁 422-438 -> 187 ms;GTK slot 翻頁 125 -> 62 ms。測試在 StackLayoutTests;改成
    「一律沿用」的突變會讓新測試與 #453 都失敗。2. GTK:每個 widget 自己的 `CSSProvider` 都裝在整個 display 上，新 widget 查樣式
    時要掃過其他每個 widget 的 provider,換列的翻頁隨列數平方成長:5/10/20/40 列 220/579/1969/8766 ms。現在 widget 的 provider
    只裝在該 widget 上(`CSSProvider(forWidget:)`,包住 GTK 4.10 起棄用之 `gtk_style_context_add_provider` 的 C 輔助函式);
    popover、picker 與選單的規則會指名後代，所以維持 display 範圍。現在為 110-125/234/469/985 ms。另外:GTK label 的量測改為所有
    label 共用快取，鍵包含完整的 Pango layout 形狀。GTK P116 10 列 item 模式：今早每頁 1.2 秒，現在 0.24 秒。待辦：推送後 M4 的
    AppKit/iOS/Android 數字；SoftPCB-UI 的「min width of 7 for height of 14」GTK 警告是否早於 CSS 改動(已請 SoftPCB-W11 以
    baf796ad 對照)。
  - 2026-11-14, SoftPCB-W11 (SoftPCB-UI 1d2d07c, Windows GTK, tab 9, 12 turns
    per run, 2 runs each, median): at the b3e86768 pin, release 250 / 250 ms
    with layout reuse and 250 / 235 with `SCUI_LAYOUT_REUSE=0`; debug 515 /
    516 against 532 / 516. Reuse makes no difference to a page turn, as
    expected: a turn is a bottom-up update, and reuse only saves the final call
    of a whole-window pass. Turns are about twice as fast as at dde4c701
    (release 453 ms, debug about 1100); which commit gave that is not bisected.
    2026-11-14,SoftPCB-W11(SoftPCB-UI 1d2d07c,Windows GTK,tab 9,每次 12 頁、各 2 次，中位數):釘在 b3e86768 時,release 開啟
    重用 250 / 250 ms、`SCUI_LAYOUT_REUSE=0` 為 250 / 235;debug 515 / 516 對 532 / 516。重用對翻頁沒有影響，符合預期：翻頁是由下而上
    的更新，重用只省整窗排版的最後一次呼叫。翻頁約比 dde4c701 快一倍(release 453 ms、debug 約 1100);是哪個 commit 帶來的，尚未二分查找。
  - 2026-11-14, the last open point closed (SoftPCB-W11, SoftPCB-UI f4c7cdb):
    the GTK "min width" warnings predate the CSS change. Debug builds of
    baf796ad and b3e86768, 15 s per run, 2 runs each: tab 8 gives 24 lines on
    both (22 "reports min width of 4 for height of 18, but overall min width
    of 10", 2 with 7); tab 9 with the field matrix 0 on both; the "height of
    14" form never appeared. Item done; the warnings themselves are item 16.
    2026-11-14,最後一個待辦也結束了(SoftPCB-W11,SoftPCB-UI f4c7cdb):GTK 的「min width」警告早於 CSS 修改。baf796ad 與
    b3e86768 的 debug 建置，每次 15 秒、各 2 次:tab 8 兩者都是 24 行(22 行「reports min width of 4 for height of 18, but overall
    min width of 10」、2 行為 7);tab 9 開欄位矩陣兩者都是 0;「height of 14」的形式從未出現。本項完成；警告本身見第 16 項。
- [x] **7. GtkBackend on Windows misses some synthesised clicks.** P2's
  `P2-controls-and-resizing-gtk4.actions` clicks three toggles; interleaved, 4
  runs each, the pre-fix build applied 7 of 12 and the current one 6 of 12,
  and a different click is lost each run (2026-11-13). Not the CSS or layout
  change (the pre-fix build loses them too) and not the window placement (the
  pre-fix build does not move the window). Win32 hit testing puts every click
  on the GTK toplevel at the right point, so the press reaches the surface and
  is lost after that. Find where: a probe on the button's gesture, as #111 did
  for popovers. The WinUI half of P2 now passes with its own coordinates.
  GtkBackend 在 Windows 上漏掉部分合成點擊。P2 的 `P2-controls-and-resizing-gtk4.actions` 點三個切換按鈕；交錯各 4 次，修改前的
  版本生效 12 下中的 7 下，目前版本 6 下，而每次漏掉的不是同一下(2026-11-13)。不是 CSS 或排版的改動(修改前的版本也漏),也不是
  視窗定位(修改前的版本不會移動視窗)。Win32 的命中測試顯示每一下都落在 GTK toplevel 的正確位置，所以按壓抵達了 surface,之後才
  遺失。找出在哪裡：在按鈕的 gesture 上加探針，如 #111 對 popover 所做。P2 的 WinUI 那半現在以自己的座標通過。
  - 2026-11-14, gone once the window is placed before it is shown (2350b555,
    item 12). P2-controls-and-resizing-gtk4.actions, 4 runs: every click took
    effect in every run (Picker expanded, Length 0, button row enabled,
    maximise button back), against 7 and 6 of 12 before. The likely cause was
    Win32Synthesiser moving the shown window to (32, 32) just before the first
    click while GDK was still taking the move. The one same-pixel case found
    since (item 13) is fixed separately in 769e5298.
    2026-11-14,視窗改為在顯示前就擺好之後(2350b555,第 12 項)就消失了。P2-controls-and-resizing-gtk4.actions 跑 4 次，每次
    每一下都生效(Picker 擴充、Length 0、按鈕列啟用、最大化按鈕回來),之前是 12 下中 7 下與 6 下。可能的原因是 Win32Synthesiser
    在第一下點擊之前才把已顯示的視窗移到 (32, 32),GDK 還在處理那次移動。之後發現的同一像素情況(第 13 項)另在 769e5298 修正。
- [x] **8. The item 6 layout fix lost P41's ":" and P84's spacing.** f1e915a4
  kept a child's layout when the redistribution proposed its own size, also
  for a ForEach last laid out at no proposal (nil, nil). That stack cache has
  no minimum lengths, so the picker's ":" got width 0 on WinUI and AppKit, and
  P84's title gap went 34 -> 21 px. Fixed in 6e115c14 (2026-11-14): no reuse
  when the last proposal had no axis or an infinite one; test "A kept child
  laid out at no proposal does not starve its children". Verified 2026-11-14 on
  WinUI: the colons are back, change-seconds ends at 09:46:41 as before; P84
  gap 34 px; GTK P41/P50/P84 captures pixel-identical to 2df43059; host tests
  405 + 15 pass. P116 per turn after it: WinUI slot 187-203 / item 360-375 ms,
  GTK 63-78 / 266-281 ms.
  M4, 2026-11-14: colons back on AppKit and Android (P41-change-seconds 40 ->
  41). iOS not shown: P41's last row cannot be scrolled into view on a 440x956
  iPhone; it predates f1e915a4 (M4 checked), see item 9. P116 pre -> now,
  median per turn: iOS sim slot 235-236 -> 87-111, item 413-430 -> 288-299;
  Android slot 107-140 -> 47-70, item 310-406 -> 250-262; AppKit about the same
  (slot 47-74, item 154-177).
  M4,2026-11-14:AppKit 與 Android 的冒號回來了(P41-change-seconds 40 -> 41)。iOS 未能確認：在 440x956 的 iPhone 上 P41
  最後一列捲不進畫面；早於 f1e915a4(M4 已查),見第 9 項。P116 前 -> 後，每頁中位數:iOS 模擬器 slot 235-236 -> 87-111、item
  413-430 -> 288-299;Android slot 107-140 -> 47-70、item 310-406 -> 250-262;AppKit 大致相同(slot 47-74、item 154-177)。
  第 6 項的排版修正讓 P41 的「:」與 P84 的間距消失。f1e915a4 在重新分配提議子元件自身尺寸時沿用其排版，連上次在無提議
  (nil, nil) 下排版的 ForEach 也沿用；那個 stack 快取沒有最小長度，於是 WinUI 與 AppKit 上 picker 的「:」寬度為 0,P84 標題間距
  34 -> 21 px。6e115c14 修正(2026-11-14):上次提議沒有任一軸或含無限大時不沿用；測試「A kept child laid out at no proposal does
  not starve its children」。2026-11-14 在 WinUI 驗證：冒號回來了，change-seconds 結尾與先前同為 09:46:41;P84 間距 34 px;GTK
  P41/P50/P84 截圖與 2df43059 逐像素相同；主機測試 405 + 15 通過。之後 P116 每頁:WinUI slot 187-203 / item 360-375 ms,GTK
  63-78 / 266-281 ms。
- [x] **9. ~~iOS: P41's last row cannot be scrolled into view on an iPhone~~ --
  not a bug (Mac, 2026-11-14).** A probe in RootScrollHost showed the layout
  is right: the host fills the safe area (y 62-922 on the 440 x 956 pt
  simulator), the root ScrollView ends at 922, and its contentSize (1270 pt)
  matches the deepest laid-out view, so it scrolls 446 pt. One replayed
  `scroll,0,40` swipe moves it only ~378 pt, leaving `.rows` ~68 pt below the
  screen. Two swipes from blank space bring the row in, and it shows the
  colons (6e115c14 confirmed on iOS). A scroll that starts on a wheel turns
  the wheel instead (August -> March once), so start on blank space.
  ~~iOS:iPhone 上 P41 的最後一列捲不進畫面~~——不是 bug(Mac,2026-11-14)。RootScrollHost 裡的探針顯示版面正確:host
  填滿 safe area(440 x 956 pt 模擬器上 y 62-922),根 ScrollView 結束於 922,contentSize(1270 pt)與最深的 view
  相符，所以可捲 446 pt。重放一次 `scroll,0,40` 只捲約 378 pt,`.rows` 還在螢幕下方約 68 pt。從空白處滑兩次就會出現，
  而且冒號都在(6e115c14 在 iOS 上確認)。從轉輪上開始的捲動會轉動轉輪(曾把 August 轉成 March),所以要從空白處開始。
- [x] **10. `.package(path: "Vendor/swift-winui")` breaks revision-pinned
  consumers.** SoftPCB-W11 reported it: a project pinning swift-cross-ui by
  revision cannot resolve a path inside it. Now a URL plus revision equal to
  the submodule's HEAD; testapp/compile.zsh reads that line from Package.swift
  and warns when the submodule is elsewhere. Accept: WinUI build through
  compile.zsh, and a scratch package pinning this commit by revision resolves.
  `.package(path: "Vendor/swift-winui")` 讓以 revision 釘住的使用者無法建置。SoftPCB-W11 回報：以 revision 釘住 swift-cross-ui
  的專案無法解析它裡面的路徑。現在改為 URL + 等於 submodule HEAD 的 revision;testapp/compile.zsh 從 Package.swift 讀那一行，
  submodule 在別處時警告。驗收：經 compile.zsh 建置 WinUI,以及一個以 revision 釘住此 commit 的暫存套件能解析。
  Done 2026-11-14 (7db619f0 before rebase): WinUI P41 built through
  compile.zsh (swift-winui resolved at c4225f8); a scratch package pinning
  swift-cross-ui by revision resolves at the new commit and, as the negative
  control, fails at 6e115c14 with "depends on local package 'swift-winui',
  which is not supported".
  2026-11-14 完成(rebase 前為 7db619f0):經 compile.zsh 建置 WinUI P41(swift-winui 解析到 c4225f8);以 revision 釘住
  swift-cross-ui 的暫存套件在新 commit 能解析，反向對照在 6e115c14 失敗:「depends on local package 'swift-winui', which is not
  supported」。
- [x] **11. WinUI window height differs run to run.** Windows cascades
  default-positioned windows, and a window placed low is clipped in height to
  the work area. `Win32Synthesiser.placeWindowOnce` moves the window to (32,32)
  but keeps the clipped size, so P84 (content centred) moves its buttons and
  some replayed clicks miss. Found 2026-11-14 in the 6e115c14 validation.
  Accept: the replayed window has the same client size on every run.
  WinUI 視窗高度每次不同。Windows 會層疊擺放預設位置的視窗，放得低的視窗高度會被工作區裁掉。`placeWindowOnce` 把視窗移到
  (32,32) 卻保留裁過的尺寸，所以 P84(內容置中)的按鈕位置會變，部分重放點擊落空。2026-11-14 驗證 6e115c14 時發現。驗收：每次重放
  的視窗 client 尺寸相同。
  Fixed 2026-11-14: while the window is hidden, `maximumSizeOnScreen` measures
  from the work area's corner, and `setSize` then moves a window that runs past
  the work area up and left (`keepInsideWorkArea`), keeping its size. P84, 8
  launches at cascade positions 26-179: always proposed 560x720, frame 574x758,
  top clamped to 58 where the cascade put it lower. The same change ends the
  WinUI half of item 5; see there.
  2026-11-14 修正：視窗隱藏時 `maximumSizeOnScreen` 從工作區角落量起，`setSize` 之後把超出工作區的視窗往上、往左移
  (`keepInsideWorkArea`),尺寸不變。P84 在層疊位置 26-179 啟動 8 次：提議一律 560x720、外框 574x758,層疊得較低時頂端
  夾在 58。同一個修改也解決第 5 項的 WinUI 那一半，見該項。
- [x] **12. P20's action coordinates are stale on both backends** (y=241, the
  control is near 282), and the Windows harness does not check `# expect:`
  lines, so a stale file still reports rc 0. Re-measure P20 and P2 (WinUI)
  with `uia_rects`, one click at a time with a capture after each.
  P20 的動作座標在兩個 backend 上都過時(y=241,控制項約在 282),而 Windows 測試工具不檢查 `# expect:` 行，所以過時的檔案仍回報
  rc 0。以 `uia_rects` 重新量測 P20 與 P2(WinUI),一次點一下，每下之後截圖。
  - 2026-11-14, harness half done: `run_windows` now ends with
    `check_expectation_windows`, which looks for the `# expect: log-contains`
    text in what the run wrote (MET / UNMET / UNCHECKED, as sweep_drive.zsh),
    and test.zsh exits 8 on UNMET. Checked offline on all three states with
    a CR-terminated marker line. Still to do: the re-measure, on a desktop
    nobody is using.
    2026-11-14,測試工具那一半完成:`run_windows` 結尾改呼叫 `check_expectation_windows`,在這次執行寫出的東西裡找
    `# expect: log-contains` 的文字(MET / UNMET / UNCHECKED,與 sweep_drive.zsh 相同),UNMET 時 test.zsh 以 8 結束。
    已離線測過三種狀態，標記行以 CR 結尾也正確。待辦：重新量測，要在沒人使用的桌面上做。
  - 2026-11-14, window placement first (the user's rule: fix the window's
    location for every action-file run, as WinUI does). With `-actionfile`
    (`DebugFeatures.replaysActionFile`) WinUIBackend places the window at
    work area + (32, 32) before `activate`, and GtkBackend before and again
    right after `present` (GDK's first show put it back at the cascade
    position in 2 of 4 launches); `placeWindowOnce` now says "opened at
    (32, 32); not moved". P20 launches: WinUI 4 of 4 and GTK 6 of 6 opened at
    (32, 32).
  - P20 re-measured on GTK from desktop captures, one click at a time: the
    content had moved down 26 px (button 285; page 1 rows 326/356/399; pages
    2 and 3 rows 326/356/386). With the new files: disabled-item `expect:
    MET`, open-level-1 logs level 1, 2 and 3, ctrl-k fires. The first run of
    the old disabled-item file was the first real `expect: UNMET` (exit 8).
    Still open: P2 on WinUI by uia_rects, and the level 3 toggle (item 13).
  - 2026-11-14,先固定視窗位置(使用者的規則：每次動作檔執行都先固定視窗位置，比照 WinUI)。帶 `-actionfile` 時
    (`DebugFeatures.replaysActionFile`),WinUIBackend 在 `activate` 之前把視窗放到工作區 + (32, 32),GtkBackend 在 `present`
    之前與之後各放一次(GDK 第一次顯示時，4 次中有 2 次把它放回層疊位置);`placeWindowOnce` 改說「opened at (32, 32); not
    moved」。P20 啟動:WinUI 4/4、GTK 6/6 都開在 (32, 32)。P20 在 GTK 上以桌面截圖一次一下重新量測：內容往下移了 26 px(按鈕
    285;第 1 頁各列 326/356/399;第 2、3 頁各列 326/356/386)。新檔案:disabled-item `expect: MET`,open-level-1 記下 level
    1、2、3,ctrl-k 觸發。舊的 disabled-item 檔第一次執行就是第一個真正的 `expect: UNMET`(exit 8)。待辦:P2 在 WinUI 上以
    uia_rects 量測，以及第三層的 toggle(第 13 項)。
  - 2026-11-14, the same placement on Linux/WSLg (X11), for the user's plan
    to run action files in CI: `scui_window_place_in_work_area` moves the X
    window with USPosition before the map and again 100 ms after it, because
    GDK maps at its own position: with only the pre-map move, 4 of 4 launches
    opened at (0, 0). `XdotoolSynthesiser` reports "the window's client area
    is at (x, y)" once. WSL P20 (`GDK_BACKEND=x11`), 6 launches: replay log
    and `xwininfo` both (32, 32), 660x524 every time. Wayland cannot place a
    toplevel, so CI needs an X server. AppKit is M4's (1a1d74cd).
    2026-11-14,同樣的定位做到 Linux/WSLg(X11),配合使用者在 CI 跑動作檔的計畫:`scui_window_place_in_work_area` 在映射前以
    USPosition 移動 X 視窗，映射 100 ms 後再移一次，因為 GDK 會以它自己的位置映射：只有映射前那次時，4 次啟動都開在 (0, 0)。
    `XdotoolSynthesiser` 回報一次「the window's client area is at (x, y)」。WSL 的 P20(`GDK_BACKEND=x11`)啟動 6 次：重放日誌與
    `xwininfo` 都是 (32, 32)、每次 660x524。Wayland 無法擺放頂層視窗，所以 CI 需要 X server。AppKit 由 M4 完成(1a1d74cd)。
  - 2026-11-14, P2 on WinUI measured with `measure_win.zsh P2` (uia_rects,
    window 793x911 px at 125%): Set 12345 67,262; Clear 145,262; expanded
    Picker 123,104; Enable button row 93,490; Allow window resizing 103,662
    DIPs, all within 2 of the file. Replayed one click more per launch (k = 0
    to 5) with a window capture each: after all five, Length 0, the Picker
    expanded and the button row enabled. Done; GTK's lost clicks stay item 7.
    2026-11-14,P2 在 WinUI 上以 `measure_win.zsh P2` 量測(uia_rects,視窗 793x911 px、125%):Set 12345 67,262;Clear
    145,262;擴充 Picker 123,104;Enable button row 93,490;Allow window resizing 103,662 DIP,與檔案相差都在 2 以內。每次
    啟動多重放一下(k = 0 到 5),各擷取一次視窗：五下之後 Length 0、Picker 已擴充、按鈕列已啟用。完成;GTK 漏點擊仍是第 7 項。
- [x] **13. GTK: the Toggle on P20's third menu page never reaches its
  binding.** Clicked at the row measured on a page 3 capture (frame 129,386,
  2026-11-14): `level 3 toggle` stays `false`, while the item rows on all
  three pages respond. P20-open-level-1.actions has recorded the same since
  2026-08-27 as an unproven observation; P19's flat-menu Toggle works. Check
  by hand once, then find where the toggle row's activation goes.
  GTK:P20 第三頁選單上的 Toggle 從未改到它的 binding。點在第 3 頁截圖量到的列上(frame 129,386,2026-11-14):`level 3
  toggle` 仍是 `false`,而三頁的項目列都有反應。P20-open-level-1.actions 自 2026-08-27 起就把同一件事記為未證實的觀察;P19
  扁平選單裡的 Toggle 則有效。先親手確認一次，再找出該 toggle 列的啟動去了哪裡。
  - 2026-11-14 probe (a temporary stderr line in GSimpleAction's stateful
    `activate` handler, reverted): never printed. The press lands on the
    popover's own surface (hitTarget is the popover HWND, not the window),
    and `menu.3_1_0` (Level 3 item, same page) does fire, so GTK takes the
    click but does not activate the stateful `menu.3_1_1`. `GTK_DEBUG=actions`
    shows the whole `menu.*` group removed and re-added on each update (17
    adds in one run), and no check mark is drawn, so the tracker may never
    see the action as boolean-stateful. Next: GtkMenuTrackerItem's role for
    that row, and whether P19's working Toggle is built the same way.
  - 2026-11-14 探針(GSimpleAction 狀態型 `activate` handler 裡暫時的一行 stderr,已移除):從未印出。按壓落在 popover
    自己的 surface 上(hitTarget 是 popover 的 HWND),同頁的 `menu.3_1_0`(Level 3 item)有觸發，所以 GTK 收到了點擊，卻沒有
    啟動狀態型的 `menu.3_1_1`。`GTK_DEBUG=actions` 顯示整組 `menu.*` 每次更新都被移除再加回(一次執行加回 17 次),也沒有畫出
    勾選記號，因此 tracker 可能從未把它當成布林狀態的 action。下一步：該列的 GtkMenuTrackerItem role,以及 P19 有效的 Toggle
    是否以同樣方式建立。
  - 2026-11-14, M4: AppKit's nested menu Toggle works (mac/P20-open-the-
    nested-menu.actions ends "level 3 toggle -> true"), so this is GTK-only.
    GTK source read (testapp/gtk4-source): the tracker marks `menu.3_1_1`
    activatable with the CHECK role, and a CHECK row's `clicked` reaches
    `gtk_menu_tracker_item_activated` the same way a normal row does, so the
    toggle row's `clicked` most likely never fires. Next: a probe on that
    GtkModelButton's `clicked`, on a free desktop.
    2026-11-14,M4:AppKit 的巢狀選單 Toggle 有效(mac/P20-open-the-nested-menu.actions 結尾為「level 3 toggle -> true」),
    所以只有 GTK 有此問題。讀 GTK 原始碼(testapp/gtk4-source):tracker 把 `menu.3_1_1` 判為可啟動、CHECK role,而 CHECK 列的
    `clicked` 與一般列一樣會走到 `gtk_menu_tracker_item_activated`,所以最可能是 toggle 列的 `clicked` 根本沒觸發。下一步：在桌面
    空閒時，在那個 GtkModelButton 的 `clicked` 上加探針。
  - 2026-11-14, **settled: a replay artifact, not a GtkBackend defect.**
    Temporary probes (removed): a capture-phase press on the menu popover
    picked `GtkLabel[Level 3 toggle] < GtkModelButton`, role
    `GTK_BUTTON_ROLE_CHECK`, sensitive; the button's `clicked` fired for every
    other row and never for the toggle, so `menu.3_1_1` never activated, while
    P19's top-level toggle did (`stateful activate 3`). The toggle is clicked at
    the same pixel as the "Level 3 submenu" row before it: the pointer never
    moved, GTK sent no enter to the row that slid in under it, and its gesture
    did not take the release. Clicking it at x 150 instead activated
    `3_1_1`. Fixed in Win32Synthesiser: when the cursor is already on the
    target it steps one pixel off and back first. The unchanged
    P20-open-level-1.actions now ends `level 3 toggle -> true`, 3 runs of 3.
  - 2026-11-14,**已判定：重放造成的假象，不是 GtkBackend 的缺陷。** 暫時探針(已移除):在選單 popover 的擷取階段，按壓 pick 到
    `GtkLabel[Level 3 toggle] < GtkModelButton`,role 為 `GTK_BUTTON_ROLE_CHECK`、sensitive;其他每一列的按鈕都發出了
    `clicked`,只有 toggle 從未發出，所以 `menu.3_1_1` 從未啟動，而 P19 頂層的 toggle 有(`stateful activate 3`)。toggle 點在與前一下
    「Level 3 submenu」列相同的像素上：指標從未移動,GTK 沒有替滑進它下方的列送 enter,它的手勢也就不接這次放開。改點 x 150 就啟動了
    `3_1_1`。在 Win32Synthesiser 修正：游標已位於目標時，先離開一個像素再回來。未修改的 P20-open-level-1.actions 現在結尾為
    `level 3 toggle -> true`,3 次中 3 次。
- [x] **14. Action files in CI: the runners' screens.** The user's rule
  (2026-11-14): CI and local replay at the same resolution, not only at the
  same window position. Done: every Windows and WSL replay prints `screen WxH
  scale S` (Win32Synthesiser, XdotoolSynthesiser), and test.zsh compares it
  (`check_screen_windows`, `check_screen_wsl`): a mismatch exits 9 when `CI`
  is set and warns locally, as M4's `check_screen_macos`. Expected values:
  Windows `1920x1080 scale 1.25` (where testapp/actions/win was measured),
  WSL/Linux `1920x1080 scale 1` (WSLg's X screen); `SCUI_REPLAY_SCREEN`
  overrides. Verified 2026-11-14: P2 WinUI and P20 GTK print `screen
  1920x1080 scale 1.25` and pass; with `CI=1 SCUI_REPLAY_SCREEN='1024x768
  scale 1'` P20 exits 9; WSL P20 prints `screen 1920x1080 scale 1` and
  passes. Open, before an action-file CI job exists: GitHub's windows-latest
  runner is reportedly 1024x768 at 100% (M4), so check what it reports, then
  either set it to 1920x1080 at 125% or decide on another standard and
  re-measure the files; the Linux job's `xvfb-run` needs `-s "-screen 0
  1920x1080x24"` (its default is 640x480).
  CI 上的動作檔：runner 的螢幕。使用者的規則(2026-11-14):CI 與本機在同一解析度上重放，不只是視窗位置相同。已完成：每次
  Windows 與 WSL 的重放都印出 `screen WxH scale S`(Win32Synthesiser、XdotoolSynthesiser),test.zsh 加以比對
  (`check_screen_windows`、`check_screen_wsl`):不符時，設了 `CI` 就以 9 結束，本機只警告，與 M4 的 `check_screen_macos`
  相同。預期值:Windows `1920x1080 scale 1.25`(testapp/actions/win 量測時的環境),WSL/Linux `1920x1080 scale 1`(WSLg 的 X
  螢幕);`SCUI_REPLAY_SCREEN` 可覆寫。2026-11-14 驗證:P2 WinUI 與 P20 GTK 印出 `screen 1920x1080 scale 1.25` 並通過；設
  `CI=1 SCUI_REPLAY_SCREEN='1024x768 scale 1'` 時 P20 以 9 結束;WSL 的 P20 印出 `screen 1920x1080 scale 1` 並通過。待辦(在
  建立動作檔的 CI 工作之前):據 M4 所說,GitHub 的 windows-latest runner 是 1024x768、100%,先確認它實際回報什麼，再決定是設成
  1920x1080、125%,還是另定標準並重量檔案;Linux 工作的 `xvfb-run` 需要 `-s "-screen 0 1920x1080x24"`(預設 640x480)。
  - 2026-11-14, c3ea0ee3: the linux job's xvfb-run now has `-screen 0
    1920x1080x24` and prints xrandr; the windows job sets 1920x1080 where
    Set-DisplayResolution exists and prints the resolution and DPI. Open: read
    that run's output (the first uncancelled one), then decide the scale.
    2026-11-14,c3ea0ee3:linux 工作的 xvfb-run 加上 `-screen 0 1920x1080x24` 並印出 xrandr;windows 工作在有
    Set-DisplayResolution 的地方設成 1920x1080,並印出解析度與 DPI。待辦：讀那次 CI(第一次沒被取消的)的輸出，再決定縮放比例。
  - 2026-11-14, run 43580086002 (769e5298, all jobs green), the first
    uncancelled one: linux's Xvfb is 1920x1080 (xrandr), and P2 and P116
    launch there; windows-latest is 1920x1080 at **100%** (Win32_VideoController
    1920x1080, AppliedDPI 96, no LogPixels), so the resolution matches this
    machine and the scale does not (125% here). Effect: WinUI's DIP screen is
    1920x1080 there against 1536x864 here, and GTK, virtualized, the same, so
    tall windows open at another size and check_screen_windows would exit 9.
    For the user to decide: (1) run this machine at 100% and re-measure the
    affected files (one standard, nothing special on CI); (2) set the runner to
    125% (registry and probably a new sign-in; unproven on hosted runners);
    (3) accept a different scale on CI (`SCUI_REPLAY_SCREEN`), which the rule
    "same resolution" forbids. Logs: scratchpad ci_win.log / ci_lin.log of
    session db768b0a.
    2026-11-14,第一次沒被取消的 CI 43580086002(769e5298,全部通過):linux 的 Xvfb 是 1920x1080(xrandr),P2 與 P116 都能啟動；
    windows-latest 是 1920x1080、**100%**(Win32_VideoController 1920x1080、AppliedDPI 96、沒有 LogPixels),解析度與本機相同，縮放
    不同(本機 125%)。影響:WinUI 在那裡的 DIP 螢幕是 1920x1080,本機是 1536x864;被虛擬化的 GTK 也一樣，所以高的視窗會開成別的
    大小,check_screen_windows 會以 9 結束。待使用者決定:(1) 本機改用 100%,重量受影響的檔案(單一標準,CI 不需特別設定);(2) 把
    runner 設成 125%(登錄檔，可能要重新登入；在 GitHub 的 runner 上未經證實);(3) 接受 CI 用不同縮放(`SCUI_REPLAY_SCREEN`),
    但這違反「同一解析度」的規則。日誌:session db768b0a 的 scratchpad ci_win.log / ci_lin.log。
  - 2026-11-14, **option 2 chosen by the user and done.** display_scale.zsh /
    display_scale.c set the per-monitor scale through DisplayConfigSetDeviceInfo
    (no sign-in needed). Run 43587194980: 100% before, 125% read back after.
    Run 43602448487 added the effective DPI a freshly started process sees: 96
    before, 120 (125%) after. The windows job's step now fails if the scale does
    not take or a process started after it does not see 120 dpi (checked
    locally against both outputs). Linux's Xvfb is 1920x1080; macOS (M4) is
    set to 1920x1080 scale 1 with its own check. Done for the screens; an
    action-file CI job itself does not exist yet.
    2026-11-14,**使用者選了選項 2,已完成。** display_scale.zsh / display_scale.c 透過 DisplayConfigSetDeviceInfo 設定每台顯示器的
    縮放(不需重新登入)。43587194980:設定前 100%,讀回 125%。43602448487 加上新啟動行程看到的有效 DPI:之前 96,之後 120(125%)。
    windows 工作的這一步現在會在縮放沒有生效、或之後啟動的行程看不到 120 dpi 時失敗(已在本機以兩種輸出驗證判斷)。Linux 的 Xvfb 是
    1920x1080;macOS(M4)設為 1920x1080 scale 1,有自己的檢查。螢幕的部分完成；動作檔的 CI 工作本身還不存在。
- [x] **15. `taskkill` without `-f` leaves a two-window app running
  (SoftPCB-W11, field matrix open).** Reproduced 2026-11-14 with P59 and
  its second window, 2 runs per case: with one window, `taskkill -im`
  ends the app in 0.5 s; with two, it closes ONE window and the app keeps
  running with the other -- GTK closed the second window, WinUI the main
  one -- and a second `taskkill -im` ends it. The same on both backends, so
  it is taskkill delivering one close per call to a multi-window app, and
  closing one window not ending the app; not a GtkBackend defect. Open, for
  the user to decide: should closing the main window close the others and
  quit (common on Windows), or keep them (SwiftUI on macOS)? Until then,
  scripts that end a multi-window app gracefully send one `taskkill -im`
  per window, or use `-f`.
  `taskkill` 不加 `-f` 時，有兩個視窗的 app 不會結束(SoftPCB-W11,開著欄位矩陣)。2026-11-14 以 P59 與它的第二個視窗重現，
  每種情況 2 次：只有一個視窗時,`taskkill -im` 在 0.5 秒內結束 app;有兩個時，它只關掉**一個**視窗,app 帶著另一個繼續執行——GTK
  關掉的是第二個視窗,WinUI 是主視窗——再一次 `taskkill -im` 才結束。兩個 backend 相同，所以是 taskkill 每次呼叫只對多視窗 app
  送一次關閉，以及關掉一個視窗不會結束 app;不是 GtkBackend 的缺陷。待使用者決定：關掉主視窗時，是否要關掉其他視窗並結束(Windows
  常見做法),還是保留它們(macOS 上的 SwiftUI)?在那之前，要正常結束多視窗 app 的腳本，每個視窗送一次 `taskkill -im`,或用 `-f`。
  - 2026-11-14, decided per app, as reported by SoftPCB-W11: the user chose
    "closing the main window quits" for SoftPCB-UI only, and the framework
    default stays (closing one window does not quit a multi-window app).
    SoftPCB-UI f978ff3 / SoftPCB f792373: RootView's `.onDisappear` calls
    `FieldMatrixModel.quitApp()` (NSApplication terminate on AppKit; cancel the
    solve and `exit(0)` elsewhere). Checked by SoftPCB-W11 on Windows GTK at
    d069ed77 with an action file (focus, Alt+F4): exits with the change, still
    running at 20 s without it; closing only the field matrix keeps the app.
    No framework change.
    2026-11-14,依 app 決定(SoftPCB-W11 轉述):使用者只為 SoftPCB-UI 選擇「關掉主視窗就結束」,框架預設不變(關掉一個視窗不會結束
    多視窗 app)。SoftPCB-UI f978ff3 / SoftPCB f792373:RootView 的 `.onDisappear` 呼叫 `FieldMatrixModel.quitApp()`(AppKit 上
    經由 NSApplication terminate;其他平台取消求解後 `exit(0)`)。SoftPCB-W11 在 Windows GTK、d069ed77 上以動作檔(focus、Alt+F4)
    驗證：有這個修改時 app 結束，沒有時 20 秒後仍在執行；只關掉欄位矩陣時 app 繼續執行。框架不需修改。
- [x] **16. GTK warns "Widget reports min width of 4 for height of 18, but
  overall min width of 10" in SoftPCB-UI's tab 8.** 24 lines per run (22 with
  4, 2 with 7), the same at baf796ad and b3e86768 (SoftPCB-W11, 2026-11-14), so
  it predates item 6. GTK prints it when a widget's minimum width for a given
  height is smaller than its minimum width for no height, i.e. one of
  GtkBackend's measure implementations answers the two inconsistently. Find
  which widget (a probe on GTK's measure warnings, or tab 8's controls one by
  one in a test app) and make the height-for-width answer at least the
  unconstrained minimum.
  GTK 在 SoftPCB-UI 的 tab 8 警告「Widget reports min width of 4 for height of 18, but overall min width of 10」。每次 24 行(22 行為
  4、2 行為 7),baf796ad 與 b3e86768 相同(SoftPCB-W11,2026-11-14),所以早於第 6 項。當某個 widget 在給定高度時的最小寬度，小於不
  限高度時的最小寬度,GTK 就會印出它，也就是 GtkBackend 的某個 measure 實作對這兩個問題回答不一致。找出是哪個 widget(對 GTK 的
  measure 警告加探針，或在測試 app 裡逐一放入 tab 8 的控制項),讓給定高度時的答案至少等於不限高度時的最小值。
  - 2026-11-14, cause found and fixed for the 21 "4@18" lines. SoftPCB-W11
    removed parts of tab 8 one at a time: not the TextEditor, but
    BubbleText's blank paragraphs, `Text(" ")` in `.frame(width: 640)`
    (as "." they turned into "3@18": the width follows the glyph). GtkBackend
    creates every text label with wrap and `ellipsize = .end`, and then
    GtkLabel's minimum width for no height is the "…" width (10) while for a
    one-line height it is the glyph's. New P117 (the user asked for a new Pn)
    reproduces it with variant e: 3 warnings (4, 3 and 6 for " ", ".", "x"),
    the control d none. Fix in `updateTextView`: no ellipsis on a single
    character. P117 now 0 warnings in every variant; GTK P41 change-seconds
    and locale-switch pixel-identical to their earlier captures. A first
    version that also dropped the ellipsis for 2-3 characters narrower than
    "…" broke P41's clock ("10"-"12" and "AM" wrapped and drew as "…");
    caught by that comparison and narrowed. Open: SoftPCB-W11 to re-count on
    tab 8 (the 2 "7@18" lines) and tab 4 (the "7@14" line) with this build.
    2026-11-14,找到 21 行「4@18」的原因並修正。SoftPCB-W11 逐一拿掉 tab 8 的部分：不是 TextEditor,而是 BubbleText 的空段落，放在
    `.frame(width: 640)` 裡的 `Text(" ")`(改成 "." 後變成「3@18」:寬度跟著字形走)。GtkBackend 建立的每個文字 label 都開了換行與
    `ellipsize = .end`,於是 GtkLabel 不限高度時的最小寬度是「…」的寬度(10),給定一行高度時卻是字形的寬度。新的 P117(使用者要求新增
    Pn)以變體 e 重現:3 則警告(" "、"."、"x" 各為 4、3、6),對照組 d 沒有。修正在 `updateTextView`:單一字元不加省略號。P117 現在每個
    變體 0 則警告;GTK 的 P41 change-seconds 與 locale-switch 與先前截圖逐像素相同。第一版對 2-3 個比「…」窄的字元也拿掉省略號，弄壞了
    P41 的時鐘(「10」到「12」與「AM」折行，畫成「…」),靠那次比對抓到並縮小範圍。待辦：請 SoftPCB-W11 用這個建置重新計數 tab 8(2 行
    「7@18」)與 tab 4(「7@14」那 1 行)。
  - 2026-11-14, **closed** (SoftPCB-W11; SoftPCB-UI 08f52f2 now pins
    604f1755): a debug build at 604f1755, tabs 1-8 for 12 s twice each, prints
    0 min-width lines on every tab, against 23 on tab 8 and 1 on tab 4 before.
    The two "7@18" and the tab 4 "7@14" lines were single-character labels
    too. Tab 9 with the field matrix: 0, same update pattern as before.
    2026-11-14,**結案**(SoftPCB-W11;SoftPCB-UI 08f52f2 已釘在 604f1755):604f1755 的 debug 建置，tab 1-8 各跑 12 秒兩次，每個分頁
    都是 0 行 min-width 警告，之前 tab 8 是 23 行、tab 4 是 1 行。兩行「7@18」與 tab 4 的「7@14」也都是單一字元的 label。tab 9 開欄位
    矩陣:0,更新模式與之前相同。

### Windows App SDK 2.6.5 follow-up / 升級後續 (2026-11-06, Windows)

**Checked 2026-12-08: all thirteen items done.** False today: swift-winui is not taken "by path" (Package.swift:323
pins the tag 0.2.4; the comment at :286-294 still says "branch develop", "URL plus revision" and is stale);
9f6f6736 was pushed, rebased as 86064487, which is on develop; the CI submodule step has run green (develop
fc36c7f7, 2026-12-07); compile.zsh no longer copies Microsoft.Graphics.Canvas.dll (Win2D gone since 9cb09c05,
so the win2d NuGet cache may go, the user's call); "still open after three cycles" is superseded. **Open:**
deleting the console's backdrop-noise filter (Console.swift:369) as its own change. Not covered: projects
built without compile.zsh (SoftPCB-UI) and WebView2.Core.dll; whether P27 still draws needs a Windows run.
**2026-12-08 核對：十三項皆已完成。** 今天已不成立：swift-winui 不是以路徑引用(Package.swift:323 釘標籤 0.2.4;:286-294 的
註解仍寫 branch develop、URL 加 revision,已過時);9f6f6736 已推送(rebase 為 86064487,在 develop 上);CI 的子模組步驟已在
develop fc36c7f7 通過;compile.zsh 不再複製 Microsoft.Graphics.Canvas.dll(Win2D 自 9cb09c05 移除，win2d 的 NuGet 快取可刪，由使用者
決定);「三輪後仍未完成」一段已被取代。**仍未完成：** 刪除主控台的背景除錯訊息過濾(Console.swift:369),另成一次修改。
未涵蓋：不經 compile.zsh 建置的專案(SoftPCB-UI)的 WebView2.Core.dll;P27 是否仍畫得出來需要在 Windows 上跑。
**2026-12-08:** the filter is gone (a360107f, branch winui-console-cleanup): 0 backdrop lines from P132 too,
whose see-through window sets a system backdrop. P27's WebView draws (example.com, scrolled by its action file).
**2026-12-08:** 過濾已移除(a360107f,分支 winui-console-cleanup):會設定 system backdrop 的 P132 也是 0 行。P27 的 WebView
畫得出來(example.com,動作檔的捲動有效)。

WinUIBackend moved to Windows App SDK 2.6.5 in d4920949 (swift-winui fork
4263ba6). Worked in three cycles, each one: do items, review the diff, update
this list. P41-WinUI (debug) built and ran on 2.6.5 before cycle 1.
WinUIBackend 已在 d4920949 改用 Windows App SDK 2.6.5(swift-winui fork 4263ba6)。分三輪處理，每輪：完成項目、
審查差異、更新本清單。第 1 輪之前，P41-WinUI(debug)已在 2.6.5 上建置並執行。

- [x] **1. `Locale.windowsCurrent` kept the terminating NUL.** `getLocaleInfoString`
  sliced `size` characters, and `size` counts the NUL, so the script was "Latn;"
  plus a NUL, the `;` trim missed, and P41 showed "en-Latn;_US@...". Unchanged
  since 467feecb (2026-08-17), so not from the SDK. Fixed in cycle 1; verified
  in cycle 2 on a rebuilt P41, which now reads "en-Latn_US@calendar=...".
  `Locale.windowsCurrent` 把結尾的 NUL 留在字串裡。第 1 輪修正，第 2 輪在重建的 P41 上驗證，現在顯示 "en-Latn_US@calendar=..."。
- [x] **2. A stale `swift-winui_CWinAppSDK.resources` in testapp/output.**
  Initialize.swift searches `.resources` before `.bundle`, and a 1.5 copy made
  the 2.6.5 P41 ask for Runtime 2.6. compile.zsh now refreshes the other name
  with the same files when it exists (cycle 1; tested cp -Rf over a read-only
  file).
  testapp/output 殘留的 `.resources` 會比 `.bundle` 先被載入。compile.zsh 現在會把另一個名字也更新成相同檔案(第 1 輪)。
- [x] **3. Untracked `Info.plist` at the fork's root** after a build: ignored
  in the fork's .gitignore (cycle 1).
  建置後 fork 根目錄多出 `Info.plist`:已加入 fork 的 .gitignore(第 1 輪)。
- [x] **4. Other WinUI apps on 2.6.5.** Build P80 and P81 and look at them; P81
  has 1.5-era screenshots (`p81b-WinUI`, `p81-desk-WinUI`) for a UI comparison.
  A 1.5 build cannot run here any more (item 8), so old screenshots are the
  only 1.5 side.
  其他 WinUI app 在 2.6.5 上的狀況。建置 P80、P81;P81 有 1.5 時期的截圖可比較。
  Done 2026-11-07, both release on 2.6.5, 0 errors and 0 warnings. P80 drew every
  control (cursor targets, the context-menu box, key and scroll readouts) and
  exited 0. P81 opened its second Window, its popover flyout, and passed
  P81-sheet-from-window-b. The 1.5 comparison was dropped with item 8.
  2026-11-07 完成，兩者都以 release 在 2.6.5 上建置，0 錯誤 0 警告。P80 畫出所有控制項並以 0 結束；P81 開出第二個
  Window、popover flyout,並通過 P81-sheet-from-window-b。與 1.5 的比較隨第 8 項一併取消。
- [x] **5. Host tests after the upgrade.** SwiftCrossUITests, command as in the
  2026-10-29 section below.
  升級後的 host 測試。
  Done 2026-11-07 (Swift 6.4.2, develop 8a108128 + local edits):
  `SCUI_HOST_BACKENDS_ONLY=1 swift test -j 1 --scratch-path C:\scui-ht` -> 393 tests
  in 53 suites passed with 1 known issue, plus 15 tests in 1 suite, rc 0.
  2026-11-07 完成(Swift 6.4.2):393 個測試、53 組通過(1 個已知問題),另 1 組 15 個測試通過，rc 0。
- [x] **6. Is `Console.swift`'s backdrop filter (#204) still needed on 2.6.5?**
  The SDK is no longer a preview. Run an app with an acrylic backdrop with the
  filter bypassed and count BVI-* lines.
  2.6.5 上是否還需要 `Console.swift` 的 backdrop 過濾(#204)。
  Checked 2026-11-07: WinUIBackend sets no system backdrop, so the old lines came
  from the 1.5-preview Xaml itself. With stdout and stderr redirected to files
  (which is how the filter is bypassed: `attachToParentConsole` returns at once
  for a file or pipe), P81-WinUI and P41-WinUI each ran 10 s and were closed
  normally; both streams held 0 lines, 0 of them BVI-*/rcBackdropLocal=. No
  positive control, since these apps print nothing to stdout themselves.
  *(That run opened no flyout, which the cycle 3 note below says is needed.)*
  Rerun the same day with one: test.zsh -n --actionfile (output goes to
  testapp/output/p81-actionfile.log, so the filter is bypassed) tapped P81's
  "popover", a WinUI Flyout; the final capture shows "popover from window A"
  open. The log held 20 lines, P81's own -actionfile: lines (the positive
  control), and 0 BVI-*/rcBackdropLocal=. The filter now has nothing to remove;
  deleting it is left as a separate change.
  2026-11-07 查證:WinUIBackend 沒有設定 system backdrop,舊的那些行是 1.5 預覽版 Xaml 自己印的。stdout 與 stderr 導向檔案
  (這正是繞過過濾的方式：遇到檔案或管線時 `attachToParentConsole` 立刻返回),P81-WinUI 與 P41-WinUI 各跑 10 秒後正常關閉，
  兩個串流都是 0 行，其中 BVI-*/rcBackdropLocal= 為 0。沒有正向對照(這些 app 本身不印任何東西到 stdout)。
  *(那次沒有開 flyout,而下方第 3 輪的說明指出需要開。)*同日開 flyout 重跑:test.zsh -n --actionfile(輸出寫到
  testapp/output/p81-actionfile.log,因此繞過過濾)點了 P81 的「popover」(WinUI Flyout),最終截圖可見「popover from
  window A」已開啟。log 有 20 行，都是 P81 自己的 -actionfile: 行(正向對照),BVI-*/rcBackdropLocal= 為 0。過濾已無東西可濾；
  要不要刪掉它另案處理。
- [x] **7. Release build on 2.6.5.** Only debug has been built; the release
  build of all dependencies hit the one-hour background limit on 2026-11-05.
  2.6.5 的 release 建置。目前只建過 debug。
  Done 2026-11-07: P81-WinUI (1814 s, run in the user's own terminal) and
  P114-WinUI were built release ("Building for production") on 2.6.5, 0 errors;
  P81 opened its second window and P114's Back tests passed on them.
  2026-11-07 完成:P81-WinUI(1814 秒，在使用者自己的終端機跑)與 P114-WinUI 都以 release 在 2.6.5 上建置成功，0 個錯誤；
  P81 開出第二個視窗、P114 的 Back 測試都在這些執行檔上通過。
- [x] **8. Windows App Runtime 1.5 Main/DDLM are gone from this machine.**
  Get-AppxPackage lists only the 1.5 framework (5001.373); a 10-30 P80-WinUI.exe
  asks for Runtime 1.5. When and why is not known. Needs the user: reinstall
  1.5 only if a side-by-side 1.5 comparison is wanted.
  本機已沒有 Windows App Runtime 1.5 的 Main/DDLM。需要使用者決定是否重裝。
  Closed 2026-11-07 by the user: 1.5 is not to be considered any more, and items
  about it are closed. 2026-11-07 使用者決定結案：不再考慮 1.5,相關項目一律結案。
- [x] **9. The six `Support/*/generate-bindings.ps1` in the fork** are superseded
  by generate-bindings.zsh. Deleting them needs the user's go-ahead.
  fork 裡六支 ps1 已被 generate-bindings.zsh 取代；刪除需使用者同意。
  Done 2026-11-07 with the user's go-ahead: swift-winui c4225f8 removes them and
  points the VS Code task at Support/generate-bindings.zsh.
  2026-11-07 經使用者同意完成:swift-winui c4225f8 刪除它們，並把 VS Code task 指向 Support/generate-bindings.zsh。
- [x] **10. CI never checked out the submodule.** Found in the cycle 1 review
  of d4920949: Package.swift takes swift-winui by path on every host, and
  `actions/checkout@v4` leaves submodules empty, so the macos, linux and
  windows jobs cannot resolve the package. A `git submodule update --init
  --depth 1 Vendor/swift-winui` step was added to those three jobs (lint runs no
  SwiftPM). Not yet seen on a CI run: the GitHub API timed out from here.
  第 1 輪審查 d4920949 時發現:CI 沒有取出 submodule,而 Package.swift 在每個主機上都以路徑引用 swift-winui,
  三個 job 都無法解析套件。已在三個 job 加上取出 submodule 的步驟；尚未在 CI 上看到結果(此處 GitHub API 逾時)。
- [x] **11. WinUI P1-P40 build and run on 2.6.5** (the user's goal, 2026-11-06).
  Built in batches of ten with BUILD_CONFIG=debug and run with
  `TEST_BACKEND=WinUI zsh testapp/test.zsh Pn -win --no-build`; each batch's
  exes are deleted afterwards (user's choice: about 18 GB for all forty, 13 GB
  free on C:).
  WinUI 的 P1-P40 在 2.6.5 上建置並執行(使用者的目標)。每批十支，跑完刪除該批 exe(使用者選擇；全部約 18 GB,C: 只剩 13 GB)。
  Batch 1 (P1-P10) on 2026-11-06: all built, all ran (rc 0) and drew their
  window; the final captures were checked by eye. Every run printed `!!` lines,
  none a failure: the pre-run notice that `remoting_host.exe` (Chrome Remote
  Desktop) is up, and a missed 1 s capture because a debug WinUI window is not up
  yet at 1 s. P4's blue title bar is P4's own `appWindow.titleBar` colour
  (P4.swift:230), so that API works on 2.6.5. Stripped sizes are recorded in
  `matrix_coverage/executable-size.csv2` (`windows_winui_debug_bytes`).
  第一批(P1-P10):全部建置、全部執行(rc 0)並畫出視窗，最終截圖已目視檢查。`!!` 行都不是失敗：遠端桌面提示，與 debug
  視窗 1 秒時尚未出現。P4 的藍色標題列是它自己設的 `appWindow.titleBar` 顏色。strip 後大小記在 executable-size.csv2。
  Batches 2 and 3 (P11-P30): all built and drew their window. Sizes 233.4-233.6
  MB stripped. Two things looked like failures and are not WinUI's:
  - P26 exited 1 because its wrapper first runs the appCache checks in **WSL**
    (GTK), and step 1 wrote no artifact (it fetches httpbin.org); the GUI run is
    then skipped. `test.zsh P26 --skip-cache -win` ran the WinUI window: RENDER
    COMPLETE. The WSL cache failure is open, not looked into.
    *(Looked into 2026-11-07: a cold-start timing problem, not a cache bug. Right
    after a full WSL rebuild on Swift 6.4.2, `test.zsh P26 --cache-only` failed
    step 1 (0 artifacts, 0 index lines) and the two checks that compare against
    it, while every later step found the artifact; WSL reached httpbin.org (200,
    0.77 s) and the index held the record. An immediate rerun passed all seven.
    test_P26.zsh now launches P26 once without the action file before step 1;
    after a relink it passed all seven. The original full-rebuild cold start was
    not reproduced with the warm-up in place.)*
    *(2026-11-07 查明：是冷啟動的時序問題，不是快取的缺陷。WSL 在 Swift 6.4.2 全部重建之後，第 1 步失敗(0 個 artifact、
    索引 0 行)以及依賴它的兩項，之後每一步都找得到 artifact;WSL 連得到 httpbin.org(200,0.77 秒),索引裡也有紀錄。
    緊接著重跑則七項全過。test_P26.zsh 現在在第 1 步之前先不帶動作檔啟動一次 P26;重新連結後七項全過。全部重建後的
    原始冷啟動情境，在加了暖機之後沒有重現測試。)*
  - P27's WebView box stays empty, also after 15 s. P27.swift records the same on
    WinUIBackend on 2026-08-27 (four msedgewebview2.exe up, nothing drawn) and
    leaves whether the page draws to P38.
  第二、三批(P11-P30):全部建置並畫出視窗，strip 後 233.4-233.6 MB。兩個看似失敗的都不是 WinUI 的問題:P26 的 wrapper
  先在 WSL(GTK)跑 appCache 檢查，第 1 步沒寫出 artifact 就跳過 GUI;`--skip-cache -win` 的 WinUI 視窗 RENDER COMPLETE。
  WSL 的快取失敗未查。P27 的 WebView 框空白，P27.swift 記載 2026-08-27 在 WinUIBackend 上就是如此，頁面是否畫出交給 P38。
  Batch 4 (P31-P40): all built and drew their window, except that P38's page
  stayed empty -- item 13, fixed. All 41 sizes are in executable-size.csv2
  (233.4-234.3 MB stripped). Done 2026-11-06.
  第四批(P31-P40):全部建置並畫出視窗，只有 P38 的頁面空白——第 13 項，已修。41 支的大小都在 executable-size.csv2。
- [x] **13. WebView2 drew nothing on 2.6.5 (P38).** Navigations stayed 0, no
  `msedgewebview2.exe` started for P38, and `EnsureCoreWebView2Async` neither
  completed nor failed; on 1.5 (2026-10-20) P38 reported 3 navigations. Cause:
  `Microsoft.Web.WebView2.Core.dll` sits in the Windows App Runtime 1.5
  framework package and is absent from 2.6.5's (Get-AppxPackage, both
  InstallLocations listed). With the WebView2 SDK 1.0.4314.35 `native_uap` DLL
  beside the exe, P38 loads example.com; `WebView2Loader.dll` is not needed.
  Fixed in swift-winui 08b5f91 (a CWinAppSDK resource, x64 and arm64) and
  compile.zsh (copied beside WinUI exes); P38 rebuilt through compile.zsh shows
  the page. Other apps that embed WinUI's WebView2 need the same copy.
  2.6.5 上 WebView2 什麼都沒畫(P38)。原因:`Microsoft.Web.WebView2.Core.dll` 在 1.5 的 framework 套件裡,2.6.5 的沒有。
  把 WebView2 SDK 1.0.4314.35 的 native_uap DLL 放在 exe 旁邊後 P38 載入 example.com。已在 swift-winui 08b5f91 與 compile.zsh 修正。
- [x] **12. NuGet and download caches** (user's request): about 2.1 GB removed
  with the user's approval -- the scratch 2.6.5 download, the fork's
  `Support/.packages` (re-fetched by generate-bindings.zsh), every
  `~/.nuget/packages` entry except `microsoft.graphics.win2d` (compile.zsh copies
  `Microsoft.Graphics.Canvas.dll` from it), NuGet's v3-cache, and three old
  moreSwift swift-winui checkouts under `.build*/checkouts`.
  NuGet 與下載快取：經使用者同意刪除約 2.1 GB;`~/.nuget/packages` 只保留 compile.zsh 會用到的 win2d。

Cycle 1 review (2026-11-06): d4920949's `try!` sites match what 0.5.0 did
inside the bindings, so they crash where they crashed before and nowhere new.
Item 10 is the one defect found.
第 1 輪審查(2026-11-06):d4920949 的 `try!` 與 0.5.0 在 bindings 內部所做的相同，當機點與以前一樣，沒有新增。找到的缺陷是第 10 項。

Cycle 2 review (2026-11-06): cycle 1's three changes re-read; no defect. The
CI step needs the fork to be public, and it is (anonymous HTTPS 200).
9f6f6736 is committed but not pushed: the gh token lacks the `workflow` scope
that a change to ci.yml needs (`gh auth refresh -h github.com -s workflow`).
第 2 輪審查(2026-11-06):重讀第 1 輪的三處修改，沒有缺陷。CI 步驟需要 fork 是公開的，確認是(匿名 HTTPS 200)。
9f6f6736 已 commit 未 push:gh token 沒有修改 ci.yml 所需的 `workflow` scope。

Cycle 3 review (2026-11-06): the size copy lived in a scratch script, so the
numbers in executable-size.md could not be re-derived; it is now
`testapp/test_support/record_winui_sizes.zsh`. Its first run failed with
`read-only variable: status` -- `status` is reserved in zsh, the trap
~/.claude/CLAUDE.md lists -- renamed to `exit_code`, and batch 3 was recorded
with the committed copy.
第 3 輪審查(2026-11-06):大小的複製原本在 scratch 腳本裡，executable-size.md 的數字無法重現；現在是
`testapp/test_support/record_winui_sizes.zsh`。第一次執行就以 `read-only variable: status` 失敗——`status` 是 zsh
的保留名稱，~/.claude/CLAUDE.md 列過這個陷阱——已改名為 `exit_code`,第三批用已提交的版本記錄。
Cycle 3 also found the one regression of the upgrade, item 13. Still open after
three cycles: 5 (host tests), 6 (Console filter; needs a flyout opened, and a
remote session was up), 7 (release build), 8 and 9 (the user's call), the WSL
appCache failure of P26, and the push of 9f6f6736 and later (needs the
`workflow` scope). Whether P27's WebView box now draws with the DLL beside it
was not checked; its exe was already deleted.
第 3 輪也找到這次升級唯一的回歸，即第 13 項。三輪後仍未完成：5(host 測試)、6(Console 過濾；需開 flyout,且有遠端連線)、
7(release 建置)、8 與 9(使用者決定)、P26 在 WSL 的 appCache 失敗，以及 9f6f6736 之後的 push(需 `workflow` scope)。
P27 的 WebView 框在放了 DLL 之後是否會畫出，尚未查；它的 exe 已先刪除。
*(2026-11-07: P27-WinUI rebuilt release through compile.zsh, which put
Microsoft.Web.WebView2.Core.dll beside it; the final capture shows example.com's
text in the WebView box, so the box now draws. The P26 WSL appCache item is
followed below.)*
*(2026-11-07:P27-WinUI 經 compile.zsh 以 release 重建，旁邊已放好 Microsoft.Web.WebView2.Core.dll;最終截圖中 WebView
框顯示 example.com 的文字，現在會畫出了。P26 的 WSL appCache 項目見下文。)*

### Code review follow-up / 程式碼審查待辦 (2026-10-29, Windows)

**Checked 2026-12-08: all eight items done in code.** Never measured or forced, and code reading cannot settle
it: a D3D leak count, and the console set-up failure paths. The adapter watch on WinUI adopts `present.first`,
the first adapter listed, not one found to be in use. / **2026-12-08 核對：八項程式皆已完成。** 從未量測或觸發、讀程式碼
也無法判定的:D3D 是否洩漏，以及主控台設定的失敗路徑。WinUI 的顯示卡監看採用 `present.first`(清單第一張),而不是確認在用的那張。
**Run 2026-12-08 (Windows, develop fc36c7f7 + a360107f):** console paths with testapp/console_probe.cpp on
P39-WinUI: attached to a console, all 5 lines reached it; to a file, 3 lines and stdin reopened on NUL; no
console at all, 12 s without a crash. A redirect failing after the attach still needs a forced failure.
D3D: no device leaks (GPU memory flat over 2700 Mesh3DView creations), but one handle leaks per view; see
"WinUI Mesh3DView leaks a handle per view" in Now.
**2026-12-08 實測(Windows):** 以 console_probe 測主控台各路徑：附加到主控台時 5 行全部出現；導向檔案時 3 行，stdin 改接 NUL;
完全沒有主控台時 12 秒不當掉。附加後重導失敗仍需強制製造。D3D:device 沒有洩漏(2700 次 Mesh3DView 建立，顯示卡記憶體持平),
但每個 view 漏 1 個 handle,見「現在」中的「WinUI Mesh3DView leaks a handle per view」。

Eight review findings, checked against 0ee42a2f and all still present there;
fixed on top of 69997aa6. Items 1-3 are reproduced on the old code and pass on
the new. Items 4-8 are fixed from the source, and 6 was not seen to happen.
SwiftCrossUITests on Windows: 380 tests in 52 suites passed, 1 known issue, with
`SCUI_HOST_BACKENDS_ONLY=1 swift test --scratch-path .build-hosttest
--test-product swift-cross-uiPackageTests --filter SwiftCrossUITests`. Built:
WinUI P6, P41, P86; Windows GTK P41; WSL GTK P41.

八項審查發現，以 0ee42a2f 核對時全部仍在；修正建立在 69997aa6 之上。第 1-3 項已在舊程式上重現，在新程式上通過。第 4-8 項
依原始碼修正，其中第 6 項沒有觀察到實際發生。Windows 上的 SwiftCrossUITests:52 個 suite 共 380 個測試通過，1 個 known
issue(指令同上)。已建置:WinUI 的 P6、P41、P86;Windows GTK 的 P41;WSL GTK 的 P41。

- [x] **1. P6: children inherited every inheritable handle.** `P6WindowlessProcess`
  used `CreateProcessW(bInheritHandles: true)` with a plain STARTUPINFOW, so
  ffmpeg, spawned while the zstd -> ffmpeg pipe's write end was open, held a copy
  of it and its stdin never reached end-of-stream. Now a
  `PROC_THREAD_ATTRIBUTE_HANDLE_LIST` of the three std handles. Reproduced: a 2 s
  `.y4m.zst` with `-f <file> -autoplay`, then `tasklist` every 3 s. Old build:
  2 ffmpeg still running at 15 s. New build: 0 from 6 s on.
  P6 子行程繼承了每一個可繼承的 handle,ffmpeg 因此持有 zstd -> ffmpeg 管線寫入端的副本，等不到 EOF。現在以 handle 清單
  只交出三個標準 handle。已重現：舊版 15 秒時仍有 2 個 ffmpeg,新版 6 秒起為 0。
- [x] **2. A tween cancelled during a frame came back.** `AnimationDriver.tick`
  walks a snapshot, and on a tween's first frame wrote it back unconditionally.
  Each tween now has a serial, and the loop skips an entry that is no longer the
  stored one. Test: "A tween cancelled in the frame of its first tick stays
  cancelled" (AnimationLifetimeTests) failed on the old code with 2 issues and
  passes on the new.
  一幀之內被取消的補間會復活。現在每個補間有序號，迴圈跳過已不是存著那一個的項目。新測試在舊程式上失敗(2 個 issue),新程式通過。
- [x] **3. The adapter watch stayed at `nil` after an empty list.** Re-armed
  with `present.first` of an empty list, it never fired again. `update` now takes
  a required `adopting:` and follows the adapter in use once one is back. The
  old test "Nothing identified in use never fires" had pinned the defect; it is
  now "..., and nothing to adopt, never fires", next to a new test for the
  return.
  介面卡清單清空後監看停在 `nil`。`update` 現在必須帶 `adopting:`,介面卡回來後就跟著它。舊測試把這個缺陷當成預期固定下來，
  已改名，旁邊加了新測試。
- [x] **4. Android: a save read the whole file into memory.** `copyStaged` used
  `readBytes()`, and the OutOfMemoryError it throws for a large document is an
  Error, which `catch (Exception)` does not catch. Now streamed in 64 KB chunks
  through a DigestInputStream. Built and run on the Mac (2026-10-29, API 36
  emulator, heap limit 192 MB): compileReleaseKotlin and compileDebugKotlin
  pass; P75 saves read back "saved by P75" in release and debug. A 300 MB staged
  file written with `run-as dd` reached the document in about 4 s with a
  matching SHA-256 and the app still running; the same bytes renamed over it
  were not copied again (document mtime unchanged); a later small write was.
  Android 存檔把整個檔案讀進記憶體。現在以 64 KB 分塊經 DigestInputStream 串流。2026-10-29 在 Mac 上建置並執行(API 36
  emulator,heap 上限 192 MB):compileReleaseKotlin 與 compileDebugKotlin 通過;P75 存檔讀回 "saved by P75"。300 MB 的
  代用檔約 4 秒抵達文件,SHA-256 相符,app 仍在執行；相同位元組換名蓋回時不再複製，之後的小檔寫入照常複製。
- [x] **5. GTK warm-up called GTK 4.14 API without a guard.** The path part
  moved to `scui_snapshot_append_warmup_paths` in GtkCHelpers, behind
  `GTK_CHECK_VERSION(4, 14, 0)`. None of the three targets is older than 4.14
  (Windows 4.24.1, Ubuntu 26.04), so this is a build fix for other hosts. It
  was not compiled against an old GTK.
  GTK 預熱直接呼叫 4.14 API。路徑部分移到 GtkCHelpers,包在 `GTK_CHECK_VERSION(4, 14, 0)` 之後。三個目標都不舊於 4.14,
  這是給其他主機的建置修正；未對舊版 GTK 編譯過。
- [x] **6. WinUI min/max limits written before WinUI's own procedure.** Now
  WinUI's procedure runs first, then the limits, and the message returns 0.
  **Not seen to happen.** With the old order, SetWindowPos to 120 x 120 on P41
  gave 1681 x 120 (the minimum width held). The new order gives the same.
  WinUI 的大小限制在 WinUI 自己的 procedure 之前寫入。現在順序相反並回傳 0。**沒有觀察到實際發生**:舊順序下 P41 的
  最小寬度也成立，新順序結果相同。
- [x] **7. Console set-up could leave stdout at NUL or on an unread pipe.** The
  buffer size is now best effort. A failed redirect falls back to an unfiltered
  console. `CONOUT$` is opened before stdout moves onto the filter pipe, and the
  pipe ends are closed on failure. Not exercised: the failures cannot be
  induced from here, and the normal path ran in every WinUI launch above.
  Console 初始化可能讓 stdout 停在 NUL 或沒人讀的管線上。失敗路徑無法在此誘發，未實際執行；一般路徑在上述每次 WinUI 啟動中都有跑到。
- [x] **8. Swap chain and device leaks on error paths.** `setSwapChain` failure
  now releases the new swap chain, in both `RawD3D11Device` and
  `D3D11VideoSurface`. Init releases a lone device or context, and releases both
  when the factory fails. Beyond the report: `RawD3D11Device` had no `deinit` at
  all, so every Mesh3DView device leaked its device, context, factory and swap
  chain. It has one now. P86 builds; not measured with a leak counter.
  Swap chain 與 device 在錯誤路徑上洩漏，已補上釋放。報告之外:`RawD3D11Device` 完全沒有 `deinit`,Mesh3DView 的每個
  device 都會洩漏，現已補上。P86 可建置；未用洩漏計數量測。

### Code review follow-up / 程式碼審查待辦 (2026-10-22, Windows)

**Checked 2026-12-08: all four items done.** Still open, needs a run: whether anything in a real view tree
holds a repeatForever's storage (item 3). / **2026-12-08 核對：四項皆已完成。** 仍待實際執行：真實 view 樹中是否還有
東西持有 repeatForever 的儲存(第 3 項)。

Four review findings. Items 2-4 were reproduced and verified by regression
tests in October; item 1's equal-length-save case is now covered by the JVM
tests added on 2026-12-04. Details and commands are recorded with each item.
The original WSL verification on 2026-10-22 ran 381 tests in 53 suites, with
one known GridLayoutTests issue. Host tests now use SCUI_HOST_BACKENDS_ONLY=1.
四項審查發現。第 2-4 項在十月已有回歸測試；第 1 項相同長度存檔的情境已於 2026-12-04 補上 JVM 測試。
2026-10-22 原始 WSL 驗證為 53 個 suite、381 項測試及一項已知 GridLayoutTests 問題；
目前主機測試使用 SCUI_HOST_BACKENDS_ONLY=1。

- [x] **4. check_action_files.zsh read the device column as the note.** It read
  `row[8]`; f1f8fbb0 put `device` at position 9, so a missing action file
  passed. It now finds `note` by header name. Verified: a copy of the tree with
  an invented citation returns 1 (the old script 0), the real tree 0.
  check_action_files.zsh 把 device 欄當成備註讀：改以表頭名稱找 `note`。驗證：加入捏造引用的樹副本回傳 1(舊版 0),
  實際的樹回傳 0。
- [x] **1. Android: a save could be skipped as already copied.** The staged
  copy uses SHA-256, and explicit saves always write. The implementation is
  shared with `StagedFileCopyTest` in `testapp/androidUnitTests`.
  **Regression tests added and passed 2026-12-04:** three different equal-length
  contents with an identical modification timestamp all reach the document;
  an explicit save restores a document edited elsewhere; failed writes and
  missing output streams can be retried; large files copy in bounded chunks.
  The Android CI job runs these five JVM tests before its emulator sweep.
  P75's ContentResolver integration was exercised on the M4 Mac on 2026-10-22;
  the new JVM results do not claim another device run.
  Android：存檔去重使用 SHA-256，明確存檔一律寫入。2026-12-04 新增五項直接測試正式實作的 JVM 回歸測試，
  驗證相同長度與修改時間的連續存檔、外部修改後重寫、失敗後重試及固定大小分塊複製，全部通過。
  Android CI 在 emulator sweep 之前執行；ContentResolver 的裝置整合仍由 P75 驗證。
- [x] **2. Cancelling an animation could delete the one its completion started.**
  `AnimationDriver.cancel` ended the group (which can run the completion
  synchronously) before removing the key. Now removed first; `start` places the
  new tween before ending the replaced one's group (also stops a shared group
  touching zero mid-replace), and `finishAllImmediately` removes before
  `finish`. **Test: AnimationLifetimeTests.completionSurvivesCancel**, on
  `AnimationDriver.manualClock`, a clock the test steps (DummyBackend has none,
  and giving it one would change every test relying on instant animations).
  With the old `cancel` restored on the WSL copy it fails (`activeTweenCount`
  0, "second done" missing); with the fix it passes.
  取消動畫可能刪掉 completion 剛啟動的動畫。改為先移除再結束群組。測試:AnimationLifetimeTests.completionSurvivesCancel,
  使用測試手動推進的 `AnimationDriver.manualClock`;在 WSL 副本上還原舊的 `cancel` 時失敗，修正後通過。
- [x] **3. A repeatForever tween outlived its view.** The tween's closure held
  the state storage strongly and nothing cancels it when the view goes away.
  Now held weakly; a tween whose storage is gone cancels itself on its next
  frame. The closure is `StateImpl.tweenApply` so a test can hold it: on Linux,
  Swift Testing runs main-actor tests off the main thread, where assigning a
  `@State` does not animate. **Test: AnimationLifetimeTests.
  repeatForeverEndsWithItsStorage**: with a strong capture restored it fails
  (storage not released, tween still running); with the fix it passes. Not
  covered: whether anything else in a real view tree still holds the storage.
  repeatForever 的補間比它的 view 活得久。改為弱參照 storage。閉包獨立為 `StateImpl.tweenApply` 以便測試持有：在 Linux
  上 Swift Testing 於主執行緒之外執行 main-actor 測試，那裡對 `@State` 賦值不做動畫。測試:AnimationLifetimeTests.
  repeatForeverEndsWithItsStorage;還原強參照時失敗，修正後通過。未涵蓋：真實 view 樹中是否還有別的東西持有 storage。

### Code review follow-up / 程式碼審查待辦 (2026-10-14, Windows)

**Checked 2026-12-08 against land-p132 (5509e629): all five items are done and ticked.** The intro
below ("Five open review items", "awaiting runtime reproduction") is history. Paths have moved:
the checker is Scripts/check_action_files.zsh (was .sh), WM_QUIT is at WinUIBackend+InputTargets.swift:665,
the SVG fix at SVGRasterizer.swift:217 and :256. "Windows GTK4 still draws no mesh" is contradicted further
down by the five captures of 2026-10-21. Not run today: the test suites and both data checks.
**2026-12-08 對照 land-p132 核對：五項都已完成並打勾。** 下方開頭的「五項未完成」「仍需 runtime 重現」已是歷史。路徑已變動：
檢查腳本改為 check_action_files.zsh,WM_QUIT 在 WinUIBackend+InputTargets.swift:665,SVG 修正在 SVGRasterizer.swift:217、:256。
「Windows GTK4 仍畫不出網格」與下方 2026-10-21 的五張擷圖矛盾。今天沒有執行測試或資料檢查。

Five open review items, ordered by severity. Items 1-4 are source-review
findings awaiting runtime reproduction; item 5 was reproduced by running the
checks on Windows. Do not close an item from a code change alone: record the
regression test and its result.

五項未完成的 review 待辦，依嚴重度排序。第 1-4 項為原始碼審查發現，仍需 runtime
重現；第 5 項已在 Windows 執行檢查重現。不能只因改了程式就結案，須記錄 regression
test 與結果。

- [x] **P1: SVG large-coordinate crash / SVG 大座標可能造成 crash.**
  `Sources/SwiftCrossUI/SVG/SVGRasterizer.swift:242` converts coordinates to
  `Int` before clipping to the canvas. A finite coordinate such as `1e20`
  still exceeds the integer range. Clip in floating point before conversion;
  add tests for extreme positive/negative coordinates and fully off-canvas
  shapes, ensuring rendering does not trap.
  先以浮點數裁切，再轉成 `Int`；補極大正負座標與完全位於畫布外的圖形測試，確認不會中止程式。
  **Done 2026-10-14 (Windows, Swift 6.4.0).** Reproduced first: the new
  `Tests/SwiftCrossUITests/SVGExtremeCoordinateTests.swift` crashed the test
  process at SVGRasterizer.swift:242:31 with "Double value cannot be converted
  to Int because the result would be less than Int.min" (and "greater than
  Int.max"). Fixed by clamping in Double before the conversion. A second path
  was found on the way: an edge from -1.7e308 to 1.7e308 overflowed its span,
  the slope became NaN and so did the crossing; the slope is now taken on
  halves, a NaN crossing falls back to the edge's x0, and a non-finite span is
  skipped before `Int()`. After: the 5 new tests and all 112 other SVG tests
  pass (`swift test --filter SVG`: 117 tests in 11 suites, rc=0).
  **2026-10-14(Windows,Swift 6.4.0)完成。**先重現：新增的測試讓測試行程在 SVGRasterizer.swift:242:31 中止。
  改為先在 Double 裡夾值再轉換。途中另發現一條路：跨度溢位使斜率與交點成為 NaN;現以一半計算斜率，NaN 交點
  退回 x0,非有限的跨度在 `Int()` 之前略過。修正後 117 個 SVG 測試全數通過(rc=0)。

- [x] **P1: Android save reports success before write-back / Android 儲存可能錯誤回報成功.**
  `Sources/AndroidBackend/Kotlin/AndroidBackendHelpers.kt:1318` writes the
  cached file back asynchronously and only logs provider failures, while
  `saveDocument()` returns success after the cache write. Propagate actual
  write-back completion/errors to the caller. Test provider write failure,
  revoked permissions and insufficient space; failure must return false and
  successful saves must be read back from the selected document, not the cache.
  將原文件寫回完成與錯誤傳回呼叫端；驗證 provider 寫入失敗、權限失效與空間不足不會回報成功，
  且成功案例須從使用者選定的原文件讀回，而非只讀 cache。
  **Done 2026-10-14 (Mac, API 36 emulator, P62).** `saveDocument()` now waits for
  `commitStagedSave` (new `BackendFeatures.FileWriteBack`), which copies the staged
  file into the document under the same lock as the FileObserver. Measured, by
  pressing the buttons over adb and reading `/sdcard/Download` itself:
  saved through CREATE_DOCUMENT -> `save -> true`, the document reads `AA`;
  the document replaced by a directory of its name -> `save -> false`, logged
  `EISDIR`; disk filled -> `save -> false`, but at the cache write (ENOSPC), which
  shares the partition, so the write-back is not what failed there. **Revoked
  permission:** in Downloads it did not happen -- deleting the document in the Files
  app left the grant in place and the next save recreated it (true, correct
  contents); shell cannot reach the Downloads provider. Saved instead to Documents
  on the device storage (ExternalStorageProvider), deleting it in Files revoked the
  grant (no entry left in `dumpsys activity permissions`), and the next save gave
  `save -> false` with "SecurityException: Permission Denial" from the write-back.
  The old behaviour, re-run the same day on a
  HEAD build with the same steps: the directory case gave `save -> true` while logcat said
  "could not copy the save to content://...document/21"; the new build, rebuilt right
  after, gave false. P75 (writes the file itself, observer only) still lands.
  **2026-10-14 完成(Mac,API 36 emulator,P62)。** `saveDocument()` 現在會等 `commitStagedSave`(新增的
  `BackendFeatures.FileWriteBack`)把代用檔複製進文件。以 adb 按按鈕、直接讀 `/sdcard/Download` 實測：經
  CREATE_DOCUMENT 存檔 -> true,文件為 `AA`;文件換成同名資料夾 -> false,記錄 `EISDIR`;磁碟塞滿 -> false,
  但失敗在寫 cache(ENOSPC,同一分割區),不是寫回。**權限失效：在 Downloads 重現不出來**:在「檔案」app 刪除文件後授權仍在，
  下一次存檔把它重建(true、內容正確);shell 碰不到 Downloads provider。**稍後重現**:改存到裝置儲存空間的 Documents
  (ExternalStorageProvider),在「檔案」app 刪除後授權被撤銷(授權清單剩 0 筆),下一次存檔寫回時拋出
  `SecurityException: Permission Denial`,回報 false。舊行為已於同日以 HEAD 建置、同樣步驟重跑:
  資料夾那個情況回報 `save -> true`,logcat 卻寫著「could not copy the save to content://...document/21」;緊接著重建的
  新版回報 false。
  P75(自己寫檔、只靠 observer)照常寫到。

- [x] **P2: GTK 3D projection uses stale allocation / GTK 3D 投影使用舊 allocation 尺寸.**
  `Sources/GtkBackend/GtkBackend+Mesh3DView.swift:75` reads allocation during
  layout commit, but the render path does not recompute projection from the
  actual drawable size. Recalculate at render/allocation time. Verify a static
  non-square scene at first display and after repeated resizes: WSLg first,
  then Windows GTK4, with screenshot geometry measurements.
  依實際繪製尺寸重算投影；先 WSLg、再 Windows GTK4，量測靜態非正方形場景首次顯示及多次 resize
  後的截圖幾何，確認沒有拉伸變形。
  **Status 2026-10-20:** fixed in code by f191f46c (projection from the drawable
  size at every draw). **macOS GTK verified** with P95: three corner drags
  (520x448 -> 820x528 -> 570x727 -> 970x727) logged 80 drawable sizes and the
  circle's box stayed 1.000-1.002; grow mode on 2026-10-14 gave 1.000 eight times.
  WSLg: the drawable follows (2026-10-19) but squareness is not measured on a
  capture; Windows GTK4 not measured. Separate finding, checked later that day:
  a size set through System Events (`set size`) reverted on the second try with
  only the window moved is GDK 4.24.1 -- GTK answers `compute-size` with a default
  size it brings up to date later in the same frame, and GDK sets that stale size
  back. `gtk4-widget-factory` shows it every time (every second resize undone).
  P95 and P53 did not, re-run afterwards (4 consecutive resizes, 2 rounds each,
  idle, all cores loaded, and with the Android emulator running); the morning
  P95 failure did not come back, so no workaround is in the code. Drags always follow.
  **狀態 2026-10-20:** f191f46c 已修(每次繪製依 drawable 尺寸重算投影)。**macOS GTK 已驗證**:P95 拖曳
  視窗角三次，記到 80 個 drawable 尺寸，圓的外框比例維持 1.000-1.002。WSLg 的圓形比例未量;Windows GTK4 未量。
  另一項發現(當天稍後查證):用 System Events `set size` 改大小時，第二次被 GDK 復原、視窗只移動，是 GDK 4.24.1
  的行為——GTK 回答 `compute-size` 時用的預設尺寸要到同一幀稍後才更新，GDK 便把過期的大小設回去。`gtk4-widget-factory`
  每次都重現(每隔一次被復原)。P95 與 P53 之後重測都沒有發生(4 次連續改大小、各 2 輪，一般負載、滿載 CPU 與
  Android 模擬器運作中皆然),早上 P95 的失敗未能重現，因此沒有加入繞過的程式;拖曳一直正常。
  **2026-10-14 (Windows): code fixed, NOT verified -- left open.** The view
  projection is no longer baked at commit time: GtkBackend hands the frame a
  function of the aspect ratio, and Mesh3DGLView calls it on every draw with
  the drawable's own size. Compiled and launched in WSLg with Swift 6.4.0 (P76),
  but WSLg was in "[WARN:COPY MODE]" and both captures were 0.0% non-black, so
  there is no geometry to measure yet; it needs WSL restarted (`wsl --shutdown`,
  run by hand only). Windows GTK4 still draws no mesh (WGL, 2026-10-08).
  **2026-10-14(Windows):程式已修，尚未驗證——保持未完成。**投影改為每次繪製時以 drawable 自己的尺寸計算。
  已在 WSLg 以 Swift 6.4.0 編譯並啟動 P76,但 WSLg 處於「[WARN:COPY MODE]」,兩張截圖皆全黑，尚無幾何可量；
  需重啟 WSL(`wsl --shutdown`,只能手動執行)。Windows GTK4 仍畫不出 mesh(WGL,2026-10-08)。
  **First display measured 2026-10-14 (WSLg, after `wsl --shutdown`).** P76's
  drawable is 360x300. The cyan helix ring, measured on both captures the same
  way: before (350b66f8) 360 px wide and cut off at both edges of the drawable,
  143 px high; after (f191f46c) 314 px wide with even margins (x 103..416), 143
  px high. Height unchanged, width only: the old projection used an aspect of
  1 on a 1.2 drawable, and 314 x 1.2 = 377 > 360 is why it was clipped. Still
  open: repeated resizes, and Windows GTK4.
  **2026-10-14 量測首次顯示(WSLg)。**P76 的 drawable 為 360x300。青色螺旋環以同一方法量兩張擷取：修正前寬
  360 px、兩側被 drawable 切掉、高 143 px;修正後寬 314 px、左右留白對稱、高 143 px。只有寬度改變：舊投影以
  長寬比 1 畫在 1.2 的 drawable 上,314 x 1.2 = 377 > 360,所以被切掉。仍未做：多次縮放，以及 Windows GTK4。
  **Repeated resizes measured 2026-10-14 (Mac, GtkBackend on macOS, GTK 4.24).**
  P76's mesh view has a fixed frame, so a resize never reaches its drawable; new
  testapp/P95.swift fills the window with one circle facing the camera. The corner
  dragged six times (`measure/drag_at.swift`), each capture measured with
  `measure/colour_bbox.swift`: the circle's box was 390, 532, 890, 462 and 676 px
  square at drawables 2420x542, 1220x742, 1620x1242, 1020x642 and 2620x942 -- ratio
  1.000 -- and its height was 0.715-0.717 of the drawable's height at all six; the
  sixth, 1020x1542, is clipped at the sides (1024x1104, ratio 0.928) with the same
  0.715, not stretched. P95 logged each new drawable size. A size set through System
  Events instead did not redraw the GL area (see measure/README.md). Still open:
  resizes on WSLg, and Windows GTK4.
  **2026-10-14 量測多次縮放(Mac,macOS 上的 GtkBackend,GTK 4.24)。** P76 的 mesh view 是固定 frame,縮放到不了
  它的 drawable;新增的 testapp/P95.swift 以一個正對鏡頭的圓填滿視窗。拖曳視窗角落 6 次(`measure/drag_at.swift`),
  每張擷圖以 `measure/colour_bbox.swift` 量測：圓的外框在 5 種 drawable 下皆為正方形(比例 1.000),高度 6 次都是
  drawable 高度的 0.715–0.717;第 6 次 1020x1542 左右被切掉(1024x1104,比例 0.928),高度比例同為 0.715,不是變形。
  以 System Events 設定尺寸則 GL area 不會重繪(見 measure/README.md)。仍未做:WSLg 上的縮放，以及 Windows GTK4。
  **Windows check (done 2026-10-21, below):** run `zsh testapp/test.zsh P95 --wsl` and `TEST_BACKEND=gtk4
  zsh testapp/test.zsh P95 --windows`, resize the window by dragging its corner several
  times, and photograph each size. Pass: the circle's box is square at every size and
  its height keeps one share of the drawable's height. `measure/colour_bbox.swift` is
  macOS-only (CoreGraphics); copy the captures to the Mac, or measure there with any
  real image reader. Sample the circle's colour first -- see measure/README.md.
  **Windows 驗證步驟(2026-10-21 已完成，見下方):** 執行 `zsh testapp/test.zsh P95 --wsl` 與 `TEST_BACKEND=gtk4 zsh testapp/test.zsh P95
  --windows`,拖曳視窗角落改變大小數次，每種尺寸都拍一張。通過條件：圓的外框在每種尺寸下都是正方形，高度占 drawable
  高度的比例固定。`measure/colour_bbox.swift` 只能在 macOS 上用(CoreGraphics);把擷圖複製到 Mac,或在那邊用任何真正的
  影像讀取工具量。先取樣圓的顏色——見 measure/README.md。

  **Verified 2026-10-21 on WSLg and Windows GTK -- closed.** P95 with SCUI_P95_GROW=1 (the content,
  and so the window, alternates 360 and 720 wide every 3 s; on WSL pass it as TEST_APP_ENV, the only
  variables the WSL launcher forwards): p95-mesh.log shows the drawable following, 360x300 <->
  720x300, and the circle's box measured in every capture (scratchpad circle_ratio.py, which skips
  the header's cyan swatch) was 216x216, ratio 1.000 -- five captures on Windows GTK, six on WSLg.
  Separate, not part of this item: in both, once the window had grown to 748 px it was never
  captured narrow again and every capture showed the mesh 360 wide -- either the window does not
  shrink back with `.contentSize`, or the capture lags; see todo "P95 grow window".
  **2026-10-21 已在 WSLg 與 Windows GTK 驗證——結案。**成長模式下 drawable 隨內容在 360 與 720 間切換，每張截圖的圓都是
  216x216、比例 1.000。另一件事(不屬本項):視窗長到 748 後就沒再被拍到變窄，網格也一直是 360 寬，待查。
- [x] **P2: WinUI snapshot may consume WM_QUIT / WinUI snapshot 可能吞掉退出訊息.**
  `Sources/WinUIBackend/WinUIBackend+InputTargets.swift:484` removes messages
  and dispatches them without handling `WM_QUIT`. Preserve/repost the quit
  message and stop the nested pump. Test closing the app while a snapshot is
  pending, checking the process exits and the quit exit code is preserved.
  保留或重新送出 `WM_QUIT` 並停止巢狀 pump；驗證 snapshot 等待期間關閉 app 能正常結束行程，
  且退出碼不遺失。
  **2026-10-14 (Windows): code fixed, NOT verified at runtime -- left open.**
  The pump now re-posts `WM_QUIT` with its exit code (`PostQuitMessage`) and
  returns. It compiles (the Windows host test build includes WinUIBackend).
  Not reachable from the public API today: the only caller of snapshotWidget is
  Mesh3DView, and a WinUI mesh is snapshotted through Mesh3DD3DView's own read
  -back, which never enters this pump. The runtime test asked for above needs a
  test-app hook that snapshots a plain widget while a quit is posted.
  **2026-10-14(Windows):程式已修，尚未 runtime 驗證——保持未完成。**已能編譯。目前公開 API 走不到這裡：唯一
  呼叫者 Mesh3DView 在 WinUI 上走 Mesh3DD3DView 自己的讀回。要做上述 runtime 測試，需要測試 app 的專用觸發。
  **2026-10-20 (Windows): verified, closed.** The hook is `SCUI_WINUI_SNAPSHOT_QUIT_TEST=1`
  (WinUIBackend.show(window:)): the app is asked to exit and a snapshot is taken while the exit is
  pending. P17 ended 3-4 s after launch, rc 0, with this pump and with one that swallowed WM_QUIT
  alike; a bare `PostQuitMessage` ends no WinUI app either way, so WinUI's exit never depended on it.
  **2026-10-20(Windows):已驗證，結案。**以 `SCUI_WINUI_SNAPSHOT_QUIT_TEST=1` 在結束待處理時截圖:P17 在 3-4 秒後結束、rc 0,新舊 pump 皆然。

- [x] **P2: Test-data checks fail / 兩項測試資料檢查失敗 (reproduced / 已重現).**
  Coverage: seven `macos/appkit` or `macos/gtk4` rows have no matching matrix
  column (`matrix_coverage/coverage.zsh:180`). Reconcile platform/backend names
  and columns without deleting evidence; confirm all seven results appear.
  Action references: `Scripts/check_action_files.sh:85` reads the wildcard
  `P84-*-gtk4.csv` as missing `gtk4.csv`, although all seven matching files
  exist. Handle wildcard references correctly or cite the exact files; retain
  detection of genuinely missing references. Both checks must exit 0.
  Coverage 的七筆結果須統一平台/backend 命名或補對應欄位，不刪除證據，確認全數出現在矩陣。
  Action 引用檢查須正確處理 wildcard 或改列實際檔名，同時保留對真正缺檔的檢查；兩項檢查皆須 exit 0。
  **Done 2026-10-14 (Windows), both exit 0.** Re-run on e1dc7101 first: it was
  wider than written. check_action_files also failed on P91's `focusable.csv`
  rows, which name the file without its app prefix. The checker now matches a
  wildcard with fnmatch (pass if it matches at least one file) and retries a
  bare name as `<row's app>-<name>`. Negative control: two appended rows citing
  `nothere.csv` and `P84-*-nosuch.csv` were both reported (rc=1), then removed;
  results.csv2 restored byte-identical. Coverage: seventeen rows matched no
  column, not seven -- `macos` spelled out (2 appkit, 5 gtk4), seven `mac/gtk4`
  with no column at all, and three `-/-` note rows. `macos` is aliased to `mac`,
  a seventh column `macos_gtk4` is added last, and note rows are not reported.
  P10 and P41 now show their 2026-10-10 AppKit runs; P10, P84, P91 and others
  fill the GTK column. No evidence row was edited.
  **2026-10-14(Windows)完成，兩項皆 exit 0。**實際範圍比描述大:P91 以省略 app 前綴的 `focusable.csv`
  引用也失敗;對不到欄位的是十七列而非七列。檢查器改以 fnmatch 比對 wildcard、對裸名稱補上該列 app 前綴
  再試一次；以兩列故意缺檔的引用做反向驗證，兩者皆被抓到。coverage 把 `macos` 當成 `mac`,新增最後一欄
  `macos_gtk4`,註記列不再回報。未修改任何證據列。

### #123 external verification / 外部驗證 (2026-09-17)

- [x] P69 WSLg AT-SPI: external readback now exists, but the original `X` child
  remains after the button is renamed `Close`. Label/hint/value and hidden
  decorative checks pass; the no-original-label assertion fails. Investigate
  child exposure and screen-reader traversal, rather than closing this from
  in-process properties. 外部探針已完成，但 `X` 子節點仍存在，尚未結案。
  **Fixed 2026-09-17:** the depth dump showed `button 'Close' -> panel -> panel ->
  label 'X'`; a labelled BUTTON now marks its content HIDDEN (unlabelled buttons keep
  their content-derived names). External probe: all five checks true, exit 0; `Close`
  has no children, `Delete`/`Volume` unchanged. Orca speech itself still not heard.
  **2026-09-17 已修:** 設了標籤的按鈕會把內容標為 HIDDEN;外部探針 5 項全過、exit 0。
  Orca 實際朗讀仍未聽過。
- [x] P69 WinUI: external UIA output contains `X` and `decorative`; verify the
  control/content views and Narrator speech. The available tree omits ItemStatus,
  so it cannot validate the value. 尚需確認 UIA filter、ItemStatus 與 Narrator。
  **2026-09-17: a real defect, and fixed.** A new probe (`p69_uia.zsh`) names
  the view it walks. Both nodes were in the CONTROL view, the one Narrator uses,
  and in the content view. `AccessibilityView.raw` applies only to the element
  it is set on, and UIA promotes that element's children. WinUIBackend now sets
  the whole subtree, and does the same for a labelled button's content. After
  the fix: 14/14 in both views, and ItemStatus reads `40 percent`. Narrator
  speech itself has still not been heard.
  **2026-09-17:真缺陷,已修。** 新探針指明 view;兩個節點都在 Narrator 走的 control view 裡。
  `AccessibilityView.raw` 只作用於單一元素、子節點會被提升;改為設定整個子樹。修後兩個 view 14/14,
  ItemStatus 讀得到。Narrator 實際朗讀仍未聽過。
- [x] **WinUI: an unlabelled button has an EMPTY UIA Name.** **Fixed the same
  day:** the name is derived from the first text, as AppKit does, and the content
  is hidden once the button is named. Probe 18/18. P67 on WinUI reads
  plain label / padded label / two / (empty), identical to AppKit and iOS.
  **同日已修**:比照 AppKit 從第一段文字命名並隱藏內容;探針 18/18;P67 與 AppKit/iOS 相同。 In the same dump,
  `button name='' help='Removes the file permanently'` and
  `button name='' status='40 percent'` each have their text only as a child
  `text 'Delete'` / `text 'Volume'`. AppKit names such a button from its first
  text (`firstTextFieldValue`), and GTK computes it from content. On WinUI the
  Button's content is a UIElement, so XAML derives nothing. P67, the app that
  asks how names are derived, has never been run on Windows.
  **WinUI:沒設標籤的按鈕,UIA Name 是空的。** 文字只以子節點存在。AppKit 以第一段文字命名、GTK 由內容
  計算;WinUI 的 content 是 UIElement,XAML 推導不出來。P67 從未在 Windows 上跑過。
- GtkBackend on Windows has no accessibility at all: moved to
  **Lowest priority** at the end of this file, by a
  2026-09-17 decision.
  Windows 上的 GtkBackend 完全沒有無障礙:2026-09-17 決定移到本檔末尾的**最低優先**。

Evidence and local commit split: `testapp/plan/verification-followup-20260917.md`.

### 2026-09-12 Windows handover / Windows 接續工作

Current source takes precedence over the older dated notes below. Track the
requested ten work items in `testapp/plan/plan-backend-followup-20260912.md`.
In particular, #128 already uses Double EdgeInsets; GTK #117 is an unconnected
ListView draft, and WinUI #117 still owes a visual and scrolling regression test.

以下舊紀錄須以目前原始碼為準。這次十項工作的進度與驗收條件記錄於
`testapp/plan/plan-backend-followup-20260912.md`。#128 已使用 Double；GTK #117
尚為未接入 backend 的雛形，WinUI #117 的記憶體量測不代表畫面與捲動已通過。

**Superseded 2026-09-16 -- GTK #117 is no longer a draft.** `GtkBackend+LazyListRows.swift:4`
conforms to `LazyListRowLifetimes`, which refines `LazyListRows`; the plan file's verification log
records Win-gtk4 at 1 / 400 / 10,000 rows on 2026-09-14. The line above is kept because it was true
when written. Open Windows work as of today, checked against code and results.csv2: P38 WebView2,
P41 graphical DatePicker write-back, #128 fractional-padding visual check, #32 magnify/rotate.
**Update 2026-09-17:** P38 fixed (Grid-held WebView2 + backend-owned single-threaded
startup) and #128 verified on both backends (56/57/58 px). Still open: P41 and #32, both
waiting for a window in which pointer injection reaches the desktop -- see results.csv2.
**Later the same day:** #32 and P41 both driven on both backends, with defects found and
fixed on the way (WinUI gesture handlers multiplying, GTK rotation reading the wrong angle,
WinUI `.hourMinuteAndSecond` degrading and zeroing seconds at launch). The four Windows
items from 2026-09-16 are closed. ~~One path is in code but not driven: a WinUI hour/minute
edit keeping the bound seconds.~~ Driven the same morning by keyboard: 09:46:42 -> 10:46:42.

**2026-09-16 起已過期——GTK #117 不再是雛形。** `GtkBackend+LazyListRows.swift:4` conform
`LazyListRowLifetimes`(它 refine 了 `LazyListRows`);計畫檔的驗證紀錄記有 2026-09-14 Win-gtk4 的
1 / 400 / 10,000 列。上一段保留,因為寫下時為真。截至今日、對照程式碼與 results.csv2 確認仍開著的
Windows 工作:P38 WebView2、P41 圖形版 DatePicker 寫回、#128 小數 padding 畫面驗證、#32 縮放/旋轉。
**2026-09-17 更新:** P38 已修好(以 Grid 持有 WebView2 + backend 自行以單執行緒啟動),#128 已在
兩個 backend 驗收(56/57/58 px)。仍開著:P41 與 #32,兩者都在等一個「指標注入確實到達桌面」的時段
——見 results.csv2。
**同日稍晚:** #32 與 P41 都已在兩個 backend 驅動完成,途中找到並修掉缺陷(WinUI 手勢 handler 不斷
加掛、GTK 旋轉讀錯角度、WinUI `.hourMinuteAndSecond` 降級並在啟動時把秒歸零)。2026-09-16 列出的
四項 Windows 工作全部結案。~~有一條路徑已寫進程式碼但**未驅動**:WinUI 修改時/分時保留綁定的秒數。~~
同日上午已用鍵盤驅動:09:46:42 → 10:46:42。

### 2026-09-17 (Mac) — 一個 8dp 的手勢奪取、兩個回報缺口、以及 iOS 的第一支外部無障礙探針

全部已修並以動作檔在裝置上驅動過。列在此處,是因為其中兩項在**其他 backend 上可能同形**,
而那部分在 Mac 上驗不了。

- [x] **Android:會捲動的祖先在一個 touch slop 處奪走手勢(8dp = 420 dpi 下 21 px)。**
      `ContinuousGestureContainer` 把隨之而來的 `ACTION_CANCEL` 當成結束回報,其後每個 move 都靜靜
      落在 `tracking` 守衛外。縮放停在 1.194(62 步的第 12 步,該接觸點移動 20.3 px),旋轉停在
      0.633 rad(31 步的第 25 步,水平移動 20.4 px)——兩個手勢、兩個比例、同一個門檻。修法:
      `ACTION_DOWN` 時 `requestDisallowInterceptTouchEvent(true)`。修後 `magnify ENDED: 2.000`、
      `rotate ENDED: 0.785 rad`,正是那兩列所要求的。
- [x] **同一個奪取也吃掉滑桿,而且更容易遇到。** `actions/android/P11-drag-the-first-slider.actions`
      (新增;既有的 P11 檔只**點擊**滑桿,從未拖曳過)。修之前:讀數仍是 `minimum 20`、
      `writes: min 0`,`uiautomator` 給滑塊 319..445 對上起於 368 的軌道(最起點、沒動),而**整頁**
      向右捲了。修之後:`minimum 44`、`writes: min 8`,軌道 0..1078 沒有捲動,滑塊在 378..504。
      **Material 的 `BaseSlider` 確實會自己呼叫 `requestDisallowInterceptTouchEvent`,而那不夠**
      ——它那一次發生在它判定拖曳是水平的之後,那時水平捲動的父節點已經拿走了。垂直拖曳會把手勢
      還回去,所以滑桿底下的清單仍捲得動。
- [x] **(給 Windows / GTK / WinUI)同形的檢查還沒人做:** 「一個跟隨手指的子 view,在會捲動的容器
      之內,會不會在幾個 px 之後被容器接手?」GTK 有 `GtkGestureSingle` 的 propagation phase 與
      `gtk_gesture_set_state(GTK_EVENT_SEQUENCE_CLAIMED)`;WinUI 有 `ManipulationMode` 與
      `CapturePointer`。**Mac 上沒有那兩個平台,無法驗。** 檢查方式與這裡相同:拖一個滑桿、拖遠一點,
      看值有沒有跟到底、以及頁面有沒有反而捲動。
      **Windows 結果(2026-09-17):兩個 backend 都沒有被搶。** `P11 --nested-slider`(新旗標)把滑桿
      分別放進水平與垂直 `ScrollView`,以單指合成觸控拖曳。WinUI:水平 29 次寫入到 100、垂直 30 次到
      100。GTK:水平到 98 且容器不動、垂直 10/10 到 100。**對照組**(在滑桿外滑動,容器確實會捲)兩邊
      都做了,排除「容器根本捲不動」。**途中找到 GTK 4.22.4 的崩潰**:觸控裝置在手勢剛結束時被移除,
      GDK 釋放了手勢仍握著的裝置,`_gdk_win32_get_cursor_pos` 存取違規(交錯 A/B:立即移除 4/6 崩、
      延後 3 秒 0/6)。真機上等同拔掉觸控螢幕或遠端桌面移除觸控裝置。已在
      `GtkCHelpers/gtk_device_lifetime.c` 防護,修後 10/10 存活。細節見 results.csv2。
      ~~WSL 未驅動。~~ **WSL 已補(2026-09-18):** `GDK_BACKEND=x11` 下以 xdotool 拖曳(WSLg 沒有合成觸控裝置,
      所以是**滑鼠**拖曳;`GtkScrolledWindow` 只對**觸控**做平移,因此這裡只回答滑桿那一半,容器搶不搶仍以
      Windows 的量測為準)。座標另外在 WSLg 上擷圖量過(視窗 760x710),水平到 99、垂直到 97,app 存活,沒有被搶。
      **回報上游那一項改記在 `todo-Gtk.md`**(2026-09-18 決定):那是 GTK 自己的缺陷,而且對外回報
      要先取得同意。
- [x] **Android WebView 少報一次導覽。** `CustomWebView` 只從 `shouldOverrideUrlLoading` 回報,而
      Android 只就**頁面自己**發起的導覽詢問它;第一次載入由 backend 自己的 `loadUrl` 發起,因此從未被回報:
      P38 畫出了 example.com 而旁邊寫著 `Navigations reported: 0`,AppKit 與 UIKit 都寫 1。改用
      `onPageStarted`(等同兩個 Apple backend 的 `didCommit`)。之後:1,並列出 URL。
- [x] **iOS:每一段文字都不在無障礙樹上。** 新增的外部探針(`test_ios.zsh --dump-tree`,印 XCUITest
      解析的樹)第一份輸出就顯示**整支 app 只有一個 `StaticText`,而它屬於測試載具自己的按鈕**;
      SwiftCrossUI 畫的每段文字都是沒有名字的 `Other`——VoiceOver 對這個 backend 上任何文字都無話
      可說,而任何截圖都看不出來。原因:`UIKitBackend.TextView` 以 TextKit 自繪,是普通 `UIView`。
      已修(設定文字時發布 `isAccessibilityElement`/`accessibilityLabel` + `.staticText` trait,
      並讓 `namedChild` 認得它)。修後:七個 `StaticText` 各帶內容。
- [x] **#123 複驗(應 Windows 之請):macOS 與 Android 乾淨。** macOS 的 `ax_dump` 新增 `--children`,
      印出每顆具名按鈕**底下**有什麼:`Close`/`Delete`/`Volume` 三者皆無子節點,樹裡沒有 `X`、
      沒有 `decorative`。Android 未壓縮的 dump 看得到 `Close → … → TextView 'X'`,**那不是缺陷**
      ——普通 `uiautomator dump` 會設 `FLAG_INCLUDE_NOT_IMPORTANT_VIEWS`;`--compressed`(與輔助技術
      所走訪者相符的那一份)給的是 `Close` 0 個子節點、`decorative` 不存在。兩份同一次執行取得。
- [x] **(給 Windows / GTK)** AT-SPI **沒有**那種「不重要」過濾,所以 GTK 上看到的樹就是 AT 走訪的樹
      ——`X` 在裡面就是真的在。線索(不是結論,在 Mac 上無法驗):GTK4 可把內層 label 的 accessible role
      設為 `NONE`/presentation,或對它
      `gtk_accessible_update_state(... GTK_ACCESSIBLE_STATE_HIDDEN, TRUE ...)`。Narrator 的實際朗讀
      也仍未驗。
      **Windows 結果(2026-09-17):用了第二個線索,已修並以外部探針驗過。** 帶層級的 dump 顯示 `X` 是
      按鈕的**子孫**(button → panel → panel → label)。設了標籤的 BUTTON 角色會把直接子元件標為
      HIDDEN;不限定條件會讓沒設標籤的按鈕失去名字(`Delete`、`Volume` 的名稱正是由內容算出),也會讓加在
      容器上的標籤藏掉容器裡的控制項,所以兩個條件都加了。修後 `Close` 零個子節點,5 項檢查全過。
      WinUI 那一項仍開著,見上方。
- [x] **(給 Mac:AppKit / UIKit / Android)兩段文字的按鈕,名字應是兩段都唸,不是只唸第一段。
      —— 三個都跟進了,2026-09-17 Mac 端,三支外部探針各讀一次。**
      `ax_dump`(macOS):`plain label / padded label / two texts / (空)`;
      `uiautomator dump --compressed`(Android,emulator-5554):同樣四項;
      `test_ios.zsh --dump-tree`(iOS,XCUITest 解析的樹):同樣四項。三者現在都與畫面上的預期一致,
      也與 GTK 的 AT-SPI 與 WinUI 的 UIA 一致。改法與 WinUI 相同:走訪標籤底下**全部**文字、依序以空白串接;
      `.accessibilityLabel(_:)` 仍然覆蓋它。原文保留於下——

      P67 第三顆 `HStack { Text("two"); Text("texts") }`:WSLg 的 GtkBackend 以 AT-SPI 讀到 `two texts`
      (GTK 由全部內容計算),SwiftUI 的 VoiceOver 也唸兩段;AppKit 的 `firstTextFieldValue` 只取第一段,
      得到的 `two` 是截斷。WinUIBackend 已改為依序串接全部 TextBlock(UIA:`two texts`,P69 探針仍 18/18),
      P67 畫面上的預期字串也已改成 `two texts`。**AppKit / UIKit / Android 在跟進前會與畫面上的預期不符**——那是
      刻意留下的訊號。Windows 端 2026-09-17。
- [x] **還沒問的那一半:`.accessibilityLabel` 加在 `Text` 上——四個都到得了,AppKit 需要一個修正
      (2026-09-17 Mac 端)。** AppKit 原本只把標籤設在 description 上,而靜態文字是**由 value** 被宣讀的,
      因此 `12:30` 仍坐在閱讀器會讀的那個屬性裡(`ax_dump` 原本只印 value,所以連這件事都看不見——
      探針同日加印 description)。**第一次的修法靜默失敗**:在 `NSTextField` 上呼叫
      `setAccessibilityValue(_:)` 會被接受然後忽略(那個分支執行了十二次、從分支內印出來,而樹依然說
      `12:30`),因為 control 的值來自它的 cell。改用 `NSCustomTextField` 持有覆寫值作答——與
      `NSCustomButton` 對它的標籤所用的形狀相同。修後 `ax_dump` 讀到
      `AXStaticText 'Half past twelve' desc='Half past twelve'`。**Android 不需要改**:
      `uiautomator --compressed` 給 `TextView text='12:30' content-desc='Half past twelve'`,
      而 contentDescription 正是輔助技術會用來取代 text 的那一個;`text` 保留畫面上的字,是因為 Android
      對 TextView 一律如此回報。原文保留於下—— 這次只在 iOS 上被問到(並在該處補上 `namedChild` 認得 `TextView`)。
      **Windows 結果(2026-09-17):GTK 與 WinUI 都到得了。** P69 新增 `Text("12:30")
      .accessibilityLabel("Half past twelve")`,兩支外部探針各加兩項檢查(名稱出現、`12:30` 不出現)。
      WSLg AT-SPI:`label 'Half past twelve'`,7 項全過。WinUI UIA(control 與 content view):
      `text 'Half past twelve'`,無 `12:30`。**但 Windows 上的 GTK 沒有任何無障礙後端**(見上方),
      那一格無從談起。**AppKit / Android 還沒問**——P69 已經帶著這段文字,跑 `ax_dump` 與
      `uiautomator dump --compressed` 就能回答。
- [x] **(給 Windows / WinUI)WinUI 的 UIA 輸出裡 `decorative` 也在——那可能與 Android 是同一件事,
      不是同一個缺陷。** 這裡的教訓很具體:Android 普通 `uiautomator dump` 會設
      `FLAG_INCLUDE_NOT_IMPORTANT_VIEWS`,列出螢幕閱讀器抵達不了的 view,而 `--compressed` 才是
      對的那一份——同一次執行、同一支 app,一份看得到 `X` 與 `decorative`,另一份兩者都沒有。
      Windows 端的 plan 檔自己也寫了「this client does not expose ItemStatus or identify its UIA tree
      filter」。**先確定那支客戶端走的是哪一棵樹(raw / control / content)**,再據以判斷
      `setAccessibilityView(.raw)` 有沒有生效;raw 樹本來就會看到被排除的節點。
      AT-SPI 那邊沒有這個出口,所以 GTK 的 `X` 仍然是真的。
      **Windows 結果(2026-09-17):不是同一件事,是真缺陷,已修。** 新探針 `p69_uia.zsh` 指明 view:
      `X` 與 `decorative` 都在 Narrator 走的 **control** view 裡。`AccessibilityView.raw` 只作用於
      單一元素、子節點會被提升;改為設定整個子樹後 18/18。細節見本檔上方 #123 一節。

### 2026-09-17 (Mac) — #109 落在三個 backend 上,並留下一個排版問題

- [x] **#109 `PopoverArrowEdges` 在 AppKit / UIKit / Android 全部實作並成對驅動**,細節與擷圖名列在
      queue.md 的 M3b 條目裡。五個 backend 現在都 conform。
- [x] **找到了,而且不是 AppKit 的:一顆按鈕在「被提議高度 0」時會被壓成只剩 padding,而視窗正是
      以那個最小尺寸開啟的(2026-09-17 Mac 端;修在 `Views/Button.swift`,影響五個 backend)。**
      `WindowReference.update` 以 `max(minimumWindowSize, proposedWindowSize)` 決定視窗大小,而
      `minimumWindowSize` 是「內容在被提議 .zero 時的尺寸」。`Button.computeLayout` 會把
      「提議高度減去 padding」傳給標籤,於是提議 0 時標籤答 0、按鈕只剩 padding——加了儀器的視窗流程
      回報 `minimum (82, 797)`,比同一份內容真正需要的高度少約 150 點,而視窗就開在那裡,按鈕因此是
      三像素高的長條。改為**不把高度提議給標籤**(`childProposal.height = nil`):在此處每一個 backend 上,
      按鈕的高度本來就是「標籤高度加 padding」,沒有任何一個會垂直拉伸或壓縮按鈕。P50 的
      `.frame(minHeight:)` 繞道已移除,按鈕在無繞道下正常繪製;P52(96 顆按鈕)與 iOS 的 P50 也各拍過一張。
      **這是共用程式碼的改動,需在 GTK 與 WinUI 上確認按鈕的高度(結果見下一段)。**
      **Windows 結果(2026-09-18):那一行是對的,但單獨存在時在 Windows 上把視窗撐爆,已在其上補完。**
      只有該改動時,23 支基準 app 中有 8 支開得遠高於先前(P50 782x918 → 782x**2198**、P70 592 → 1282、
      P23 652 → 1141、P34 661 → 1109、P5 412 → 1106);GTK 相同(P50 808x1005 → 1228)。原因是把高度留空之後,
      `Text` 在寬度 0、無高度限制時會**一行一個字元**(`Text.swift` 檔頭自己點名了這個情況),而那個高度
      就是視窗的最小高度——P50 五個按鈕標籤共 110 字元,正好是多出來的 1280 點。**補法**:在**寬度為零**的
      探詢下,連寬度也不提議,於是按鈕的最小尺寸是「標籤理想尺寸 + padding」。之後 23 支中 20 支與基準一致,
      P36 與 P50 的差異在把改動完全還原時同樣存在(與此無關),唯一真正的改變是 **P5 的最小寬度**
      (WinUI 482→526、GTK 508→582)——視窗不再能比它最寬的按鈕更窄。測試 101 項全過。
      **AppKit / UIKit 的 P50 與 P52 覆驗**:見下方「2026-09-18 (Mac)」一節;寬度那一側在 Windows 上無法量。
- [x] **順帶查明:AppKit 儲存的視窗框會蓋過 `.defaultSize`。** `createWindow` 會呼叫
      `setFrameAutosaveName(id)`,而被還原的 frame 會覆寫剛設定的預設尺寸——這正是先前把
      `.defaultSize` 從 700 改成 900 卻毫無變化的原因(`defaults delete P50` 之後才生效)。
      **量測新視窗尺寸時要先清掉那個 domain**,否則量到的是上一次執行留下的東西。
- [x] **新增一支可留下的儀器**:`SCUI_DEBUG_WINDOW_SIZE=1` 會讓每一次視窗更新印出
      `proposed / minimum / maximum / resizability`。這三行就是上面兩項的證據來源。
- [x] ~~**(留給排版的人,AppKit)`P50` 的內容回報的理想高度,比它能正常繪製的高度少約 150 點。**~~
      **已於隔日查明並修在 `Views/Button.swift`,見上方那一節;此條保留原文以便對照。**
      症狀不是溢出也不是裁切,而是**壓扁**:視窗以理想尺寸 780x825 開啟,而第 2 區塊的三顆按鈕被畫成
      三像素高的長條,周圍每一個 `Text` 都正常。手動改成 780x1020 就正常;改成**更寬**的 1400x825 則
      沒有,所以是高度、不是換行。`.defaultSize(width:height:)` 蓋不過它(第一次排版後視窗會被改成
      內容的理想尺寸),把 AppKit 儲存的視窗框從 user defaults 清掉也沒有改變任何事。
      目前以 P50 自己 `.frame(minHeight: 1000)`(僅 AppKit)繞過,那是繞過、不是修好。
- [x] **(留給 Windows / GTK / WinUI)`.trailing` 那一半值得在 Windows 上也檢查。** Android 上
      上/下這一對分辨不出東西(下方放不下,平台一律往上移),真正做得出差別的是左右;GTK 的
      `GtkPopover.position` 與 WinUI 的 `Flyout.placement` 是否也有同樣的「不可證偽的一對」風險,
      要看 Windows 視窗裡那顆錨點的位置。
      **Windows 結果(2026-09-17):兩邊都有那個風險,換了位置之後兩邊都分得出來。**
      - **WinUI:** 在預設的 782 寬視窗裡,這一對**分不出來**:第一顆按鈕左側只有約 127 px,而面板約
        285 px 寬,於是 `.leading` 被翻到右邊,兩張圖一模一樣。把視窗拉寬到 1500 後(內容置中)就分得出來:
        leading 在左、trailing 在右。
      - **GTK:** popover 受的是**螢幕**限制,所以要看視窗在螢幕上的位置。主視窗固定在 x=600 時,以視窗
        矩形量兩輪都一致:leading 在左(右緣 = 按鈕左緣)、trailing 在右、none 在下方。
      - **途中找到的真缺陷(WinUI):沒設 arrowEdge 的 popover 根本不會出現。** 那是 `.auto`,
        它不顯示、也不擲錯,而 log 照樣寫 `shown`。已改為 `.bottom`,與 Mac 端同日把 AppKit 改到下方
        (cf4a4a88)的一致性決定相同;修後 ALPHA 在下方、BETA 放不下而翻到上方。見 mistakes #21。
        **cf4a4a88 註解裡「WinUI 的 Flyout 自動放在放得下的下方」這句不成立**——`.auto` 什麼都不顯示。
      - **WinUI 的 popover 沒有箭頭(2026-09-17 實機觀察),已補上。** `Flyout` 不畫尖角,swift-winui
        也沒投影 `TeachingTip`。`PopoverArrow` 依面板**實際落點**判斷側邊,用獨立 `Popup` 畫三角形,
        顏色取 presenter 自己的筆刷;面板以 `translation` 讓出箭頭的空間,不影響 XAML 的翻轉。四個方向的
        合成截圖:`p50w-popover-arrow-final.png`。
- [x] **WinUI:popover 內的按鈕按不到(以合成輸入而言)。** P50 的 `press me` 在 flyout 裡,動作檔點擊與
      觸控點擊各 0/2;**沒有箭頭的舊版建置同樣 0/2**,所以不是箭頭造成的。GTK 那邊 2026-09-09 已記過
      「重放器點不到 popover 內部」(`P50-press-inside-popover.actions`)。尚未區分是合成輸入到不了 flyout 的
      popup,還是真的按不下去——**需要一次真人點擊**才能定案。
      **同日定案並修正:真的按不下去,而且不限於 popover。** 真實滑鼠點擊也沒反應;UIA Invoke 同一顆按鈕則記下
      `popover counter 1`,所以壞的是點擊判定。原因:`.border` 是疊在上方的 `Rectangle().stroke(...)`,
      而 WinUI 的 `renderPath` 把看不見的填色設成**透明**筆刷——XAML 會對透明筆刷做點擊判定。改為 `nil` 後,
      觸控 2/2、真實滑鼠點擊 3/3。~~**待查:GTK 的「重放器點不到 popover 內部」是否其實也是同一件事。**~~
      **查過,不是(2026-09-17):** Windows -gtk4 上以**觸控**點 popover 內的 `press me`,log 記下
      `popover counter 1`、`2`(popover 擷圖 `p50g-popover-20260917-213155.png`)。GTK 的點擊判定沒有問題;
      9/9 那份動作檔點不到,是滑鼠合成(SetCursorPos + SendInput)這條路的限制,與描邊無關。

### 2026-09-18 (Mac) — Windows 請求的覆驗:`a0f1e94c` 之後的最小寬度,AppKit 與 UIKit

量在 `testapp/measurements/window-sizes-appkit-20260918.csv2`,同一台機器、同一支儀器
(`SCUI_DEBUG_WINDOW_SIZE=1`)、每次都先 `defaults delete <app>`(AppKit 會用儲存的視窗框蓋過
`.defaultSize`),並以 `f751f7b8~1` 的 `Button.swift` 重建一次作為「修改前」。

- **AppKit:寬度有一支跟著變,高度三支都沒變。**
  - `P5` **480x408 → 551x408**:最小尺寸 `120x121 → 551x166`,而它的 `.defaultSize` 是 480x380,
    因此新的最小寬度直接決定了視窗寬度。與 Windows 端在 WinUI(482→526)與 GTK(508→582)量到的同向。
  - `P50` 780x928 → 780x928(最小 `82x374 → 299x434`,兩軸都仍低於 780x900 的提議)。
  - `P52` 1000x928 → 1000x928(最小 `724x0`,兩次完全相同——它的按鈕只有一個字元寬)。
- **UIKit:`P50` 與 `P52` 逐像素相同**(只有狀態列時鐘與 home indicator 那幾列變了),
  **但 `P5` 變了,而且是壞的方向**:手機視窗長不大,於是寬度變成裁切——那三顆 alert 按鈕原本各自
  折成兩行、整排放得進 440 點的視窗;現在每個標籤都是一行,整排比視窗寬,**兩端都被切掉**
  (`…lert A`、`Show Alert C (stacks o…`)。擷圖 `p5-ios-final-20260918-082215.png`(前)
  對 `-081830.png`(後)。
- **更正:那張 23 支 app 的量測表就在 repo 裡**(`testapp/measurements/window-sizes-winui-sta-20260917.csv2`
  與 `-20260918.csv2`),先前記為「只在 Windows 端」是錯的。以 multissh 連上 Win11 查過:
  HEAD 相同(`3cbf45a9`)、工作區乾淨、measurements 目錄裡也只有那三份,沒有更新的東西。
- **兩張表逐支比對:23 支裡有 3 支動了。** `P5` 寬 +44(482→526)、`P36` 高 +65(732→797)、
  `P50` 高 +14(918→932);其餘 20 支完全相同。
- **同樣那三支在 AppKit 上:只有 P5 動。** `P5` 480→551(+71);**`P36` 兩次都是 820x728**
  (最小高度 466→481,但仍遠低於 700 的提議);`P50` 780x928 不變(它今天的內容本來就在 Mac 與 Windows 兩端各被改過,
  所以那 +14 不宜直接歸給這次 Button 改動)。也就是說:**寬度那一側兩個桌面 backend 同向,
  高度那一側只有 WinUI 會長——差別在「那支 app 的視窗是不是正好坐在它的最小尺寸上」。**
- [x] **已做,但條件不是「手機」而是「視窗長不大」(2026-09-18 Mac 端)。** 新增環境值
      `windowSizeIsFixed`,由 `WindowReference` 從 `isWindowProgrammaticallyResizable(_:)` 設定
      ——那正是它自己判斷 `windowSizeIsFinal` 時所用的同一個答案,所以是「一個事實、一個地方」,
      而不是再猜一次哪些平台是手機。`Button.computeLayout` 在該旗標為真時維持**舊有**的提議
      (寬高都減去 padding,標籤可被壓縮、會折行);為假時走 Windows 端 2026-09-18 的新規則。
      - **iOS P5 回到原樣**:藍色按鈕文字占據的列 1474..1788、欄 74..1234,與**兩次 Button 改動之前
        完全相同**(被裁切的那一版是 1508..1754 的單行);與修改前擷圖的差異是 3209 個像素、
        沒有任何一個超過 60/255,是反鋸齒而不是版面。
      - **Android P5 三顆按鈕照樣折行、完整在畫面內**(`isWindowProgrammaticallyResizable` 回答 false,
        與 UIKit 同一條路)。
      - **AppKit 不受影響**:P5 仍是 551x408、最小 551x166;P50 780x928、最小 299x434。
      - **Windows 待確認:** GTK 的 `isWindowProgrammaticallyResizable` 在**全螢幕**時回答 false,
        因此全螢幕的 GTK 視窗現在也會走「可壓縮」那一條——那與這條規則的用意一致(視窗長不大),
        尚待在 Windows 全螢幕下確認。WinUI 一律回答 true,不受影響。
- **原提案(保留原文,已由上一項的 `windowSizeIsFixed` 取代):給 Windows 的一個選項:** 目前「一顆按鈕的最小寬度 = 標籤在理想寬度下的寬度」。
  若改成「= 標籤的**最小**寬度(最長單詞)」,桌面端的高度爆炸依然被擋住(最小高度仍是一行),
  而手機端可以繼續折行、不會被切(現在 P5 在 iPhone 上是兩端被裁掉的)。當時未採用,因為那會再一次
  改變五個 backend 的最小尺寸,而那需要在 Windows 上重跑一次那 23 支的表才算數。

### 2026-09-18 (Mac) — 用 `SCUI_DEBUG_WINDOW_SIZE` 掃過 72 支 app 的視窗尺寸

新工具 `testapp/window_sizes_mac.zsh`(`window_sizes.zsh` 的 AppKit 對應版本),每支 app 印出
**視窗 / 提議 / 最小**,並在「視窗被最小尺寸決定」時標記出來;每次啟動前先 `defaults delete <app>`,
否則量到的是上一次執行留下的視窗框。表在
`testapp/measurements/window-sizes-appkit-sweep-20260918.csv2`。

72 支裡只有兩支被標記,另有一支數字看似對不上:

- **P5**:寬度由最小尺寸決定(480 → 551)。那是 2026-09-17 Button 改動的已知後果,已記錄。
- **P27:高度由最小尺寸決定,而且框架自己在抱怨。** `.defaultSize(760, 520)` 比內容的最小高度
  539 還小,於是視窗開在 539,而 SwiftCrossUI 印出
  `vertical stack ran out of space: 8 children were offered 503 and took 533.
  At least one child was offered zero`,底部的 web view 被視窗邊緣切掉。
  **P27 一顆 Button 都沒有**,所以與前一天的 Button 工作無關——那個數字只是比內容需要的小,而且已經
  小了一陣子。已改為 620:視窗 760x648、警告歸零。
- **P53 看似對不上(視窗 600、提議 548),是它自己的 toolbar**——多出來的 52 點是視窗外框,不是異常。

**另外有 8 支的最小高度是 0(P21、P22、P46、P47、P48、P51、P52、P54)——驗過了,不需要修。**

- 7 支各自含有 `ScrollView`(P51 三個、P54 五個),那是「最小高度為零」正當的來源。
- **只有 P46 兩者都沒有**(`ScrollView` 與 `List` 都是零命中),因此它是唯一需要另外看的。
- **驗法是把視窗強制壓到 600x300 再看**:8 支全部 `ran out of space` 警告 **0 次**、SwiftCrossUI 警告
  總數 **0**;畫面上是**被視窗裁切**(P46 還帶著捲軸、P52 的文字被下緣切掉),而不是內容被壓扁——
  按鈕、Stepper、Gauge 都維持正常尺寸。
- **陽性對照**:同一個警告在同一天的 P27 上**確實會印**(`8 children were offered 503 and took 533`),
  因此「這 8 支沒有印」是有意義的零,不是一個永遠不會響的檢查。

### In flight on the WINDOWS side, 2026-09-09 — resume here

**Read this before starting anything in this file, and delete the entries as
they land.** A section like this goes stale faster than anything else here, so
every entry is dated and says what would prove it done. If an entry is more than
a couple of days old, check it against the code before believing it.

| what | state | what finishes it |
| --- | --- | --- |
| **WinUIBackend did not compile** — `startBringIntoView` throws and the call had no `try` (`WinUIBackend+ScrollTo.swift`) | **verified 2026-09-17**: WinUIBackend has been built many times since; the `do/catch` with `DebugFeatures.log` is in place | — |
| `WinUIBackend` gained a `DebugFeatures` dependency so the above can report a failure instead of swallowing it | **verified 2026-09-17**, and the four named files are done: Alerts (`getResults`), AngularGradient (`invalidate`), Button (four `clearValue`), ButtonPressState (the property-changed registration), plus a `clearValue` added to Accessibility the same day, now log instead of `try?`. The one left, AngularGradient's `pixelBuffer.buffer`, already logs through `logger.warning`. Regression: P69 UIA 18/18, P54 refresh, P50 press inside the popover, P31 alert OK handler ran. | the rest of task #48 outside these files |
| **WinUI `setRefreshHandler(to: nil)` left the button behind** and re-enabling nested another Grid | **verified 2026-09-17** with the new opt-in `P54 --toggle-refreshable`, which passes a nil `onRefresh` to the SAME ScrollView. Six toggles through UIA read 0/1 Refresh buttons alternately, never 2. After the third re-enable, pressing Refresh moved `refreshes` from 0 to 1. | — |
| #119 adaptive columns ignored fixed columns | **fixed by the MAC side** in `bdf09534` while this side was writing a test for it — third collision in one day | nothing; four extra cases were folded into their `GridLayoutTests.swift` and this side's duplicate suite was deleted |
| #120 Grid mis-arranges a static cell beside a `ForEach` | **pinned** by the Mac side as a `withKnownIssue`, deliberately not fixed. **Re-run 2026-09-18** (`--filter GridLayoutTests`, 12 tests in 2 suites): still reproduces, still recorded as the known issue, `mixed 68.0 vs all-ForEach 42.0`. | a way for a child to say "I expand into n cells". `LayoutSystem.LayoutableChild` is an opaque pair of closures and cannot answer; the only comparable flattener is `View/_asMenuItems`. Do NOT special-case `ForEach` at the grid |

**Running the tests on Windows — the invocation is in `Package.swift`, line 81,
and it is not the obvious one:**

```sh
SCUI_HOST_BACKENDS_ONLY=1 swift test --scratch-path 'C:\scui-ht'
```

`SCUI_HOST_BACKENDS_ONLY=1` drops the targets this host cannot compile —
on Windows that is AppKitBackend, UIKitBackend **and the whole Gtk group**
(`GtkBackend`, `Gtk`, `GtkExample`, `GtkCHelpers`, `CGtk`). The separate scratch
path keeps it from clobbering the ordinary build.

~~"Running the tests on Windows needs the GTK include flags", followed by a
recipe that harvests 14 `-Xcc -I…` flags from `pkg-config`.~~ **That was written
into this file earlier the same day and it is wrong.** It came from watching a
plain `swift test` die at `GtkCHelpers` with `'gtk/gtk.h' file not found`,
supplying the missing includes, and getting further — to
`'no such module UIKit'`, at which point the conclusion drawn was "`swift test`
cannot complete on Windows". Neither the flags nor the conclusion were needed:
the manifest already has `unbuildableOnHost`, with a Windows branch, and
documents the invocation at its own line 81. **The remedy was in the file being
read at the time.** Kept struck through because a wrong command in a plan file
costs the next reader a build, and this one had already been acted on.

Two things that are still true regardless: it takes well over ten minutes from
cold, and **you must not start a second build while one is running** — a
concurrent `swift test` died with `error: fatalError` at step 10 of 554, which
looks nothing like a lock conflict and reads as a broken package.

**在 Windows 上跑測試——正確的呼叫方式寫在 `Package.swift` 第 81 行,而且不是那個顯而易見的作法**
(見上方程式碼區塊)。`SCUI_HOST_BACKENDS_ONLY=1` 會丟掉本主機編不動的 target;在 Windows 上那是
AppKitBackend、UIKitBackend,**以及整組 Gtk**(`GtkBackend`、`Gtk`、`GtkExample`、`GtkCHelpers`、
`CGtk`)。另設 scratch path 則可避免弄髒一般的建置產物。

~~「在 Windows 上跑測試需要 GTK 的 include 旗標」以及隨後那段從 `pkg-config` 收集 14 個 `-Xcc -I…`
的作法~~——**那是同一天稍早被寫進本檔的,而它是錯的。** 它來自這樣的過程:看到純 `swift test` 在
`GtkCHelpers` 以 `'gtk/gtk.h' file not found` 死掉、補上缺的 include、於是走得更遠——遠到
`'no such module UIKit'`,並就此得出「`swift test` 在 Windows 上跑不完」的結論。**那些旗標與那個結論
都不需要**:manifest 早已有 `unbuildableOnHost`,而且有 Windows 分支,並在它自己的第 81 行寫明了
呼叫方式。**解法就在當時正被閱讀的那個檔案裡。** 此處劃線保留,因為**一個寫在計畫檔裡的錯誤指令,
會讓下一位讀者付出一次建置的代價**,而這一個已經被照著做過了。

**Windows 側進行中,2026-09-09——從這裡接手。** 開始本檔中任何工作之前請先讀這一段,並在各項落地時
**刪除**對應的列。這種段落比本檔其他任何東西都更快過期,因此每一列都標了日期,也寫明「什麼才算完成」。
若某一列已超過兩三天,請先對照程式碼再相信它。

上表由上而下(2026-09-17/18 查證):WinUIBackend 先前**根本無法編譯**(`startBringIntoView` 會 throw 而呼叫端
沒有 `try`),已修，之後已建置多次;`WinUIBackend` 新增的 `DebugFeatures` 依賴讓失敗被記錄而不是被 `try?` 吞掉,
表中四個檔案已完成，任務 #48 在這些檔案以外的部分仍開著;WinUI 的 `setRefreshHandler(to: nil)` 已修並以
`P54 --toggle-refreshable` 驗證;#119 已由 Mac 端在 `bdf09534` 修好(本側重複的測試套件已刪除);#120 以
`withKnownIssue` 釘住、刻意未修。

無論如何仍成立的兩件事:冷啟動要**十分鐘以上**;**切勿在一個建置執行時再啟動另一個**:一次並行的
`swift test` 在 554 步中的第 10 步以 `error: fatalError` 死亡,那看起來完全不像鎖衝突,而像是套件壞掉。

---

### Style protocols: follow SwiftUI's shape wherever SwiftUI has one (Windows)

Audited 2026-08-27. The project is not inconsistent with SwiftUI so much as
inconsistent with itself — one style already follows SwiftUI's protocol shape
and the rest do not:

| SwiftUI has | ours | follows |
|---|---|---|
| `PickerStyle` protocol | `public protocol PickerStyle: Sendable`, with `Default`/`Inline`/`Menu`/`RadioGroup` structs and an internal `_BuiltinPickerStyle` | yes |
| `DatePickerStyle` protocol | protocol since 2026-08-27 — the enum lives on as `BackendDatePickerStyle` | yes |
| `ListStyle` protocol | protocol since 2026-08-27 — the enum lives on as `BackendListStyle`, and GtkBackend now reads it | yes |
| `ToggleStyle` protocol | protocol since 2026-08-27 — the nested `Style` enum lives on as `BackendToggleStyle` | yes |
| `ShapeStyle` protocol | protocol since 2026-09-02 (`git log --diff-filter=A` on `Views/Styles/ShapeStyle/ShapeStyle.swift`) — resolves to `ResolvedFillStyle`, no associated `Body` | yes |
| `LabelStyle` protocol | protocol since 2026-09-08 — `makeBody(configuration:)`, `LabelStyleConfiguration`, and `Default`/`TitleAndIcon`/`TitleOnly`/`IconOnly` structs. Touches no backend | yes |
| `ButtonStyle` protocol | protocol since 2026-09-08 — `makeBody(configuration:)`, `ButtonStyleConfiguration` with `label`/`isPressed`/`role`. Upstream's struct of the same name became `PrimitiveButtonStyle`; `isPressed` is fed by `BackendFeatures.ButtonPressState` | yes |
| `TextFieldStyle` protocol | protocol since 2026-09-08 — `makeView(placeholder:text:environment:)`, `_BuiltinTextFieldStyle`, and `Automatic`/`Plain`/`RoundedBorder`/`SquareBorder` structs. **Deliberately open, unlike SwiftUI's**, whose `TextFieldStyle` is a closed empty protocol an application cannot usefully conform to. `TextField` routes its body through it, the old `ElementaryView` body is now `_BuiltinTextFieldImplementation`, and the shape reaches a backend as `BackendTextFieldStyle` on the environment. All five backends implement it: Gtk `Entry.hasFrame` + CSS radius, WinUI `borderThickness`/`cornerRadius` + `TextControl*` theme resources, AppKit `bezelStyle`, UIKit `borderStyle`, Android `GradientDrawable` | yes |
| `ProgressViewStyle` | this row used to read ``TextFieldStyle`, `ProgressViewStyle` \| absent — 0 declarations and 0 references each`. **That was already false for `TextFieldStyle` when it was split out on 2026-09-08, and it is false for `ProgressViewStyle` too**: `Sources/SwiftCrossUI/Views/Styles/ProgressViewStyle/` holds `ProgressViewStyle.swift`, `BuiltinProgressViewStyles.swift` and a `_BuiltinProgressViewStyle` protocol. Not dated here because that is not this change's subject — re-derive with the loop below rather than trusting this cell | re-check |

**Two corrections to the row above, dated 2026-09-08 and kept rather than
silently rewritten**, because both are the exact failure the paragraph below
this table was written about.

The row used to read ``ButtonStyle`, `LabelStyle`, `ShapeStyle` | absent — 0
declarations and 0 references each`. By 2026-09-08 that was false for two of the
three: `ShapeStyle` had been a protocol since 2026-09-02 (#66) and measures 1
declaration and 32 references, while this section still calls it "still
unwritten" further down — see the `ShapeStyle` paragraph below, which has not
been corrected here because it is not this change's subject. The count nobody
re-ran was the giveaway.

The row was also a **wrong denominator**, which is subtler and survived longer:
`TextFieldStyle` and `ProgressViewStyle` are SwiftUI style protocols this project
also lacks, and they had never been listed at all. So "four absent" was never
four names — it was four of the six that happened to be written down. Re-derive
both halves with counts, never with a truncated listing:

    for n in ButtonStyle LabelStyle ShapeStyle ToggleStyle ListStyle \
             PickerStyle DatePickerStyle TextFieldStyle ProgressViewStyle; do
      printf '%-18s decls=%s refs=%s\n' "$n" \
        "$(grep -rn "\(struct\|enum\|protocol\) $n\b" Sources/ --include=*.swift | wc -l)" \
        "$(grep -rn "\b$n\b" Sources/ --include=*.swift | wc -l)"
    done

Measured 2026-09-08, immediately **before** `LabelStyle` landed: five present
(`PickerStyle`, `DatePickerStyle`, `ListStyle`, `ToggleStyle`, `ShapeStyle`) and
four absent (`ButtonStyle`, `LabelStyle`, `TextFieldStyle`, `ProgressViewStyle`)
— not the 4-of-6 this table used to imply. **After** it landed: six present and
three absent.

**A correction, kept rather than quietly fixed.** The first version of this table
said all four of `ButtonStyle`, `LabelStyle`, `ShapeStyle` and `ToggleStyle` were
absent. `ToggleStyle` is not: it has one declaration and ten references, and
`Toggle.body` switches on it. The audit that produced the row piped a `grep`
through `head -10` and read the truncated output as the whole answer. Re-derive
with counts, which cannot be truncated into looking complete:

    for n in ButtonStyle LabelStyle ShapeStyle ToggleStyle ListStyle; do
      printf '%-12s %s %s\n' "$n" \
        "$(grep -rn "\(struct\|enum\|protocol\) $n\b" Sources/ --include=*.swift | wc -l)" \
        "$(grep -rn "\b$n\b" Sources/ --include=*.swift | wc -l)"
    done

The cost is specific and easy to miss, which is why it belongs beside #34 rather
than on a feature checklist. An enum keeps the *call sites* compiling —
`.datePickerStyle(.compact)` is fine — and breaks only when someone writes their
own style. `struct MyStyle: DatePickerStyle` compiles against SwiftUI and does
not compile here, and nothing in the API surface hints at why.

Decided: follow the protocol shape everywhere, including adding the ones that do
not exist. `PickerStyle` is the worked example to copy — protocol, an internal
`_Builtin` protocol for the cases a backend must recognise, and one named struct
per style.

`DatePickerStyle`, `ToggleStyle` and `ListStyle` are done (2026-08-27, Windows),
`ShapeStyle` (2026-09-02), `LabelStyle` (2026-09-08, Windows) and `ButtonStyle`
(2026-09-08, Windows) after them. `TextFieldStyle` and `ProgressViewStyle` are
simply not started.

**The `_Builtin` half of that recipe is not mandatory, and `LabelStyle` is the
case that shows why.** `_BuiltinPickerStyle` and `_BuiltinListStyle` exist to
translate a style into a backend's own vocabulary. A label style has no such
vocabulary to translate into — `Label` is `HStack`, `Text` and `Image`, and no
backend is consulted at any point — so `LabelStyle` has neither a `_Builtin`
companion nor an `isSupported(backend:)`, and its four built-ins are ordinary
conformers. Copying those two members anyway would have produced a query whose
only possible answer is `true`, which is the cost `_BuiltinToggleStyle`'s comment
already records.

**`ButtonStyle` was blocked on `Button`. Done 2026-09-08 (Windows), both halves
of the blocker having expired.** The original entry is kept below rather than
replaced, because it names the two conditions that had to be met and both were
met literally — it is a good record of what a correctly-stated blocker looks
like. What it said:

> **`ButtonStyle` cannot be written yet, and the blocker is `Button`.** SwiftUI's
> `ButtonStyle.makeBody(configuration:)` receives `configuration.label` as a
> *view* and `configuration.isPressed` as a Bool. Neither exists here.
> `Button.label` is a `String` — the codebase says so itself, in the comment on
> `Button._buttonWidth`: "a temporary button width solution until arbitrary labels
> are supported". And press state is nowhere: `grep -rn "isPressed" Sources/`
> returns nothing in any backend. A `ButtonStyle` built on top of today's `Button`
> would hand every style an empty label and an `isPressed` that is always false,
> which is a worse outcome than not having it. Arbitrary button labels first.

Half one expired without anyone editing this file: upstream's #590 made
`Button.label` a `() -> Label` over any `View`, and `_buttonWidth` is deprecated.
Half two was closed deliberately, by `BackendFeatures.ButtonPressState` — a
backend feature whose only caller is `ButtonStyleConfiguration.isPressed`.

The same change renamed upstream's `ButtonStyle` *struct* to
`PrimitiveButtonStyle`, which is SwiftUI's name for a closed set of built-in
styles that own their interaction, and gave the freed name to the protocol.
`.buttonStyle(.bordered)` is unchanged at the call site; `struct MyStyle:
ButtonStyle` now compiles.

Re-derive with
`grep -rn "protocol ButtonStyle\|struct PrimitiveButtonStyle\|isPressed" Sources/SwiftCrossUI/ --include=*.swift`.

**`LabelStyle` had nothing to style. Done 2026-09-08 (Windows), the day the
blocker expired.** The original entry read: *"`LabelStyle` has nothing to style.
There is no `Label` view — it is one of the missing views under SwiftUI parity
below."* That was true when written and stopped being true in two steps, neither
of which touched this file — which is exactly how a blocker outlives its blocker.
`Label` landed as `public struct Label<Title: View, Icon: View>`, and
`Label(_:systemImage:)` landed with the symbol API on 2026-09-08. Re-derive with
`grep -n "public struct Label\|systemImage" Sources/SwiftCrossUI/Views/Label.swift`.

What was added: `LabelStyle` with SwiftUI's `makeBody(configuration:)`,
`LabelStyleConfiguration`, `View.labelStyle(_:)` propagating through the
environment so the innermost call wins, and `DefaultLabelStyle` (`.automatic`),
`TitleAndIconLabelStyle`, `TitleOnlyLabelStyle`, `IconOnlyLabelStyle`.

**Nothing that renders a label changes appearance, and that is a property of the
diff rather than a hope.** `Label.body` was `HStack(spacing: 6) { icon; title }`;
that expression was *moved* into `TitleAndIconLabelStyle.makeBody`, and
`DefaultLabelStyle` calls `TitleAndIconLabelStyle().makeBody(configuration:)`
rather than repeating it — so `.automatic`, the environment default, cannot drift
from `.titleAndIcon` or from the old body. Two copies of that `HStack` would have
been two things able to disagree in silence.

Modelled on `ToggleStyle` for the routing (`Label.body` is now
`AnyView(labelStyle.makeBody(...))`, as `Toggle.body` is) and on `ListStyle` for
the departures (a style protocol here does not have to carry every member
`PickerStyle` carries). `LabelStyleConfiguration.Title` and `.Icon` are
`typealias`es for `AnyView`, not opaque wrapper structs as in SwiftUI; the reason
is on the type — a wrapper struct picks up `View.defaultAsWidget`, which adds a
`VStack` per child to hide a type that is erased one line later anyway.

**`ShapeStyle` is blocked below the protocol too, on what a backend can paint.**
`BackendFeatures.Paths.renderPath` takes two resolved `Color`s —
`strokeColor:` and `fillColor:` — and `StyledShape` stores `Color?` for each.
`Shape.fill(_:)` and `Shape.stroke(_:style:)` take a concrete `Color`. The whole
point of SwiftUI's `ShapeStyle` is that `Color`, `LinearGradient` and `Material`
are interchangeable there, and nothing but a flat colour can reach a backend
from here.

A `ShapeStyle` that only `Color` conforms to would be `Color` with extra steps,
and it would pin a `resolve(in:) -> Color` signature that has to break the day a
gradient fill arrives. The real work is `renderPath` accepting something richer
than two colours, across six backends, plus a gradient fill in each — which is
its own project and not a matter of following a protocol shape.

**That project is done on all five backends: four by 2026-09-02, Android on 2026-09-04.**
`renderPath` gained a `ResolvedFillStyle`-taking overload with a flattening
default, so the signature change broke nothing: GtkBackend opted in first with
Cairo, then WinUIBackend with XAML brushes, then AppKitBackend and UIKitBackend
with `CGGradient`, the last two written **and measured on a Mac** rather than
blind. Verified with P43 on macOS and iOS on 2026-09-02: the gradient circle is
round, the flat control is unchanged, the rectangle runs red to blue, and the
stroked circle is a ring with an empty middle. AndroidBackend, the last gap,
followed on 2026-09-04 (`56ef8dd5`: a `Shader` on top of the flat colour, in
`AndroidBackend+PathGradients.swift`), so all five backends now draw gradient fills
and AndroidBackend no longer takes the flattening default. `ShapeStyle` was written afterwards:
it exists as a protocol (`Views/Styles/ShapeStyle/ShapeStyle.swift`).

`ToggleStyle` was the one of the three that could be done, and it was the
tidiest starting point of any style here: already a struct with `.switch`,
`.button` and `.checkbox` statics and an `@_spi(Backends)` nested enum, so the
split between application vocabulary and backend vocabulary predated the
protocol. Its label is a `String` for the same reason `Button`'s is, and that is
recorded on the protocol rather than worked around.

**`ListStyle` was inert, and converting it first would have published a no-op.**
Done 2026-08-27, both halves in one change, exactly as this section asked for.
The paragraphs below are the reasoning as it stood before the work and are kept
so the ordering argument survives; what changed is recorded after them.

Measured 2026-08-27: `grep -rn listStyle Sources/ Tests/` returns exactly two lines —
`EnvironmentValues` declaring the entry, and `SplitView` setting it to `.sidebar`
for its sidebar column. **No backend reads it.** Not GtkBackend, not
WinUIBackend, not AppKit, UIKit, Android or Dummy; the count across all six is
zero.

So the shape is not the first problem. Giving it SwiftUI's protocol shape and a
public `.listStyle(_:)` modifier would hand applications a call that provably
does nothing, which is worse than the enum: today it is at least hidden behind
`@_spi(Backends)` and promises nobody anything. That is the exact failure
`testapp/gtk-silent-noops.md` exists to catalogue.

Do the two together instead — the conversion in the same change that makes at
least one backend honour it, so the public API is real on the day it appears.
For GtkBackend the likely mechanism is the `navigation-sidebar` CSS class that
GTK 4 and libadwaita already style; check first whether `List` reaches a
`GtkListBox` at all, since `SelectableListViews` is an opt-in feature.

**What was found, and what it cost.** `navigation-sidebar` was the mechanism —
but GtkBackend was *already* adding it, in `createSelectableListView`, to every
list unconditionally. So the bug was not "the style does not reach the backend";
it was that the backend had one hard-coded appearance and it was the sidebar
one. Every `List` in every app was drawn as a sidebar, and nothing said so,
because there was no second appearance to compare against. The styling moved to
`updateSelectableListView`, which receives the environment and can switch on
`backendListStyle`.

Verified on Windows/GtkBackend by driving `actions/win/P7-list-selection.actions`,
which selects a row in each of P7's two lists. Before, both selections were the
same muted grey. After, the plain `List` fills the selected row with GTK's blue
accent across the full row width, and the `NavigationSplitView` sidebar keeps
the inset grey. Re-run with:

    SCUI_DEBUG=1 zsh testapp/compile.zsh -gtk4 P7
    ( cd testapp/output && ./P7-gtk4.exe -actionfile "$(cygpath -m "$PWD/../actions/win/P7-list-selection.actions")" & )

`SCUI_DEBUG=1` is not optional: without it `DebugFeatures` strips `-actionfile`,
the app launches and ignores the flag in silence, and the capture shows the
untouched baseline. That cost three launches here before the empty log was read
as the answer rather than as a missing feature.

The protocol half followed `PickerStyle`, with one departure recorded on the
protocol itself: `ListStyle` has no `makeView`. A list style changes how the
backend draws its own list widget rather than substituting a view for it, so
there is no custom-style-out-of-ordinary-views case to support, and every
conformer is a built-in.

One build failure worth keeping, because the error names neither file:
deleting the old `Environment/ListStyle.swift` was required, not tidiness.
Emptying it to a pointer comment left two files named `ListStyle.swift` in one
target, and SwiftPM derives object names from the basename —
`couldn't build ListStyle.swift.o because of multiple producers`. `DatePickerStyle`
and `ToggleStyle` never hit this: their old definitions lived inside
`DatePicker.swift` and `Toggle.swift`.

Still open, and not a blocker on the protocol: WinUIBackend builds and links
against it but does not read `backendListStyle`, so a WinUI `List` looks the
same either way. Same for AppKit, UIKit, Android and Dummy. `.listStyle(_:)` is
therefore honest on GtkBackend and a no-op elsewhere — which is the ordinary
state of a backend feature here, not the "public API that does nothing anywhere"
this section was written to prevent.
**WinUI half done 2026-10-08 (Windows):** `.sidebar` draws the list as a
NavigationView pane -- the `NavigationViewDefaultPaneBackground` resource, 36 px
rows and 12/6 padding (eager and lazy rows alike) -- against the default's
transparent background and 40 px rows. Checked with a temporary P4 edit
(reverted): the two lists side by side differ as described. AppKit, UIKit and
Android still ignore it (Mac side).
**Mac side done 2026-10-08:** AppKit sets `NSTableView.style = .sourceList`
(the sidebar background, inset rounded rows); UIKit, whose table style is fixed
at init, draws it -- `systemGroupedBackground`, no separators, a rounded inset
selection; Android draws a Material navigation drawer -- the theme's
`colorBackgroundFloating`, no dividers, a pill selector in
`colorControlHighlight` (`setListSidebar`). P83 puts a default and a `.sidebar`
list side by side: macOS and the iOS simulator show the difference (before the
change on macOS the two were identical). Android, seen 2026-10-08 after the
emulator restart: the first version changed nothing visible (colorBackgroundFloating
equals the window background there, and the selected row's highlight is the
adapter's per-row foreground, not the ListView selector), so the panel now lays
colorControlHighlight over it and CustomListAdapter draws the selected row as an
inset pill. P83: panel, no dividers, pill moves with a tap. The pill's right
inset was clipped at the panel edge -- FIXED 2026-10-09: the selector's InsetDrawable
reported its insets as padding, which AbsListView adds to the list padding, so
every row shifted 8 dp right; it now reports none (pill 582..1012 px in a
561..1033 panel, 21 px each side).

### Swift 6 language mode, module by module (Windows)

**2026-12-10: the user said finish it.** Left on v5 (from `swift package dump-package` on Windows): six Swift targets, _SwiftCrossUIPortingKit, GtkExample, GtkCodeGen, LayoutPerformanceBenchmark, InputEventTests and SwiftCrossUITests (75 files); and three C targets, SwiftCrossUIMetadataSupport, GtkCHelpers and WinUIInterop, where a language mode means nothing. Done when every Swift target is on v6, the v5 sweep is gone, and CI (10 jobs) is green on a topic branch landed into develop.
**2026-12-10:使用者要求完成。** 仍在 v5 的(Windows 上以 `swift package dump-package` 列出):六個 Swift target——_SwiftCrossUIPortingKit、GtkExample、GtkCodeGen、LayoutPerformanceBenchmark、InputEventTests 與 SwiftCrossUITests(75 個檔案);以及三個 C target——SwiftCrossUIMetadataSupport、GtkCHelpers、WinUIInterop,語言模式對它們沒有意義。所有 Swift target 都在 v6、v5 的掃描移除、且主題分支在 CI(10 個 job)全綠後併入 develop 時完成。
**2026-12-10, done on Windows; waiting for CI.** All six were added, then the v5 pin and the `migratedToSwift6` list removed (Package.swift now notes where the history is). Two fixes: DragAndDropTests is `@MainActor` as a type, like 13 other suites (Swift Testing creates the suite off the main actor); CoreStateLayoutTests shares its `publisher` across threads on purpose and marks it `nonisolated(unsafe)`. `SCUI_HOST_BACKENDS_ONLY=1 swift build --build-tests -j 2 --toolset <VS clang 22>`: Build complete, 0 errors; `swift package dump-package` shows no Swift target pinned. Not built here: GtkExample and the Linux/macOS-only code (GTK targets are removed on Windows), so CI is the check. Tests were compiled, not run (Windows CI runs none).
**2026-12-10:Windows 上完成，等 CI。** 六個都已加入，接著移除 v5 釘選與 `migratedToSwift6` 清單(Package.swift 留有歷史查詢方式)。兩處修正:DragAndDropTests 改為整個型別 `@MainActor`,與其他 13 個 suite 相同(Swift Testing 在 main actor 以外建立 suite);CoreStateLayoutTests 刻意跨執行緒共用 `publisher`,標為 `nonisolated(unsafe)`。`SCUI_HOST_BACKENDS_ONLY=1 swift build --build-tests -j 2 --toolset <VS clang 22>`:建置完成,0 個錯誤;`swift package dump-package` 顯示沒有任何 Swift target 被釘選。此處沒有建置到:GtkExample 與只在 Linux/macOS 編譯的程式碼(Windows 上 GTK target 被移除),所以要靠 CI 檢查。測試只編譯、未執行(Windows CI 不執行測試)。

`Package.swift` declares `swift-tools-version:6.0`, so an older toolchain is
refused — that half is done. Every target is then pinned back to `.v5` by the
sweep at the bottom of that file. Lifting a target means adding its name to
`migratedToSwift6` and fixing what the compiler then says.

**That instruction changed on 2026-08-27, and the old one never worked.** It
used to say "delete it from `stillOnSwift5`", but `stillOnSwift5` was
`Set(package.targets.map(\.name))` — a derived set with no entries to delete. So
nobody could have followed it. The list is now the *migrated* targets rather
than the remaining ones, which also means a target added later defaults to v5
instead of silently landing on v6 and breaking the build for whoever added it. A
name in the list that matches no target now fails the manifest, because a typo
there is otherwise silent: the target stays on v5 and reads as done.

| target | errors when first measured | now |
|---|---|---|
| SwiftCrossUI | 1 site | **migrated** |
| GtkBackend | 98 | **migrated — 0, without touching the target at all** |
| WinUIBackend | 1274 | **migrated — 10 real errors after the SwiftCrossUI fix, all fixed** |
| AppKitBackend | 5 | still v5; needs a Mac |
| UIKitBackend | still unmeasured | needs an iOS-SDK build |

**The 98 and the 1274 were almost entirely one defect, in a third module.**
`Core` declares `runInMainThread` `nonisolated` inside an otherwise `@MainActor`
protocol and the default implementation in `BaseStubs` did not repeat the
keyword, so every conformance in every backend reported the mismatch. Two
`nonisolated` keywords in `SwiftCrossUI` took GtkBackend from 98 to **0** with
no change to GtkBackend whatsoever, and WinUIBackend from 1274 to 10.

That is worth remembering before sizing the two remaining backends. AppKitBackend's
five were measured on the Mac *before* this fix, and two of them are named
`runMainLoop` and `runInMainThread` — the same shape. The number to re-measure
against is not 5.

WinUIBackend's ten were four distinct problems, and the annotations are the
answer for three of them because the invariant is Win32's rather than
Swift's:

- `windowsByHWND` is read from a `WNDPROC`, a C function pointer that cannot
  carry isolation. `nonisolated(unsafe)`, because what keeps it safe is that
  Win32 delivers a window's messages only on the thread that created it.
- three drag-and-drop captures (`self`, `args`, `deferral`) cross into a
  `Task { @MainActor }` from a WinRT completion handler. `nonisolated(unsafe)`
  locals: the other thread only *captures* the references, every line that uses
  them is inside the task.
- the incoming-URL handler could not be stored in a `Mutex` at all.
  **`nonisolated(unsafe)` on a local does not help for a closure** — it works
  for a reference being passed along but does not strip isolation from a
  function value's type. That one needed an `@unchecked Sendable` box.

**Verify the mode is on before trusting a count of zero.** `swift build -v |
grep -c "swift-version 6"` counts every invocation including dependencies —
measured, a single build of this package showed 22 at v5 and 271 at v6. The
question is what flag the *named module* got:

    swift build --target <T> -v 2>&1 | grep -- "-module-name <T> " \
      | grep -oE '\-swift-version [0-9]+' | sort | uniq -c

Touch the target's sources first or the build is a no-op and prints nothing,
which reads as "not found" rather than "not rebuilt". Check it against a target
still on the pin, so a wrong answer cannot look like a right one.

AppKitBackend measured 2026-08-27 on the Mac, by lifting it alone and building
it. Five diagnostics, and they are one shape and a
half rather than five problems:

- three are the same conformance-isolation error, `AppKitBackend.swift:22:35`,
  once each for `AngularGradients`, `LinearGradients` and `RadialGradients` --
  the plain `public final class` conforming to `@MainActor` protocols, exactly
  the shape GtkBackend's 98 and WinUI's 1274 mostly are;
- two are `sendability of function types ... does not match requirement in
  protocol 'Core'`, on `runMainLoop` and `runInMainThread(action:)`.

So AppKitBackend is small, and it is small in the same way the others are large.
It is a candidate for going first: whatever fixes those three conformances is
the pattern the other two backends need hundreds of times.

UIKitBackend is still unmeasured, and not for want of a Mac. A host build cannot
resolve `import UIKit`, and `SCUI_HOST_BACKENDS_ONLY=1` -- which is what makes
this package configure on macOS at all -- deletes the target outright. Measuring
it needs an iOS-SDK build through xcodebuild with the target present, which is a
different setup rather than a longer wait.

**A second measurement trap, in the same family as the one below.** The first
attempt at the number above used `swift build --target AppKitBackend -Xswiftc
-swift-version -Xswiftc 6` and reported 8. That number was from `ImageFormats`,
a dependency: `-Xswiftc` is global, so it flipped every target and the build
failed before it reached AppKitBackend. Lifting the one target in the manifest
is the mechanism that measures that target. Counting is its own
trap -- grepping `error:` over the raw output gave 12, because the compiler's
caret rows and the build system's two summary lines match too. Five is the
count of lines naming a file in `Sources/AppKitBackend/`, and it equals the
number of distinct diagnostics.


**SwiftCrossUI is migrated — done 2026-08-27, Windows.** It was two `nonisolated`
keywords, and the paragraph below, which is kept because it was confidently
wrong, predicted something else entirely:

> The one SwiftCrossUI site is the hard one. [...] Both of the compiler's fix-its
> fail: an isolated conformance is rejected because the protocols inherit
> `SendableMetatype`, and marking the requirements `nonisolated` would be a false
> claim about the whole backend protocol. That one needs a decision about the
> protocols, not a local edit — do not read "1 error" as "1 minute".

What was actually wrong had nothing to do with `BaseStubsTest`, which is why
every fix aimed at `BaseStubsTest` failed. `Core` declares `runInMainThread`
`nonisolated` inside an otherwise `@MainActor` protocol — correctly, since the
point of that method is to be callable off the main thread — and the default
implementation in `BaseStubs` did not repeat the keyword. An extension on a
`@MainActor` protocol is main-actor isolated, so the witness was isolated where
the requirement was not, and the diagnostic surfaced at the only conformance
that exists.

`@MainActor` on `BaseStubsTest` was tried and does not work, for a reason worth
keeping: it isolates *that* witness too, so it moves the error rather than
removing it. The reading that misled the earlier estimate was of the direction
of the crossing — the type was assumed to be the un-isolated side.

Two keywords: `nonisolated` on the `runInMainThread` default, and on the
`todo()` helper it calls. Verified with `swift build --target SwiftCrossUI`
under `migratedToSwift6: ["SwiftCrossUI"]`. A whole-package `swift build` is not
the check on Windows — it fails on `DefaultBackend` for the pre-existing reason
recorded under test infrastructure below.

Most of GtkBackend's 98 and probably most of WinUI's 1274 come from one shape:
the backends are plain `public final class`es with no isolation annotation
conforming to `@MainActor` protocols.

**A measurement trap, recorded so it is not repeated.** `swift build -Xswiftc
-swift-version -Xswiftc 6` is *not* the language mode. It is global, so it
recompiles dependencies too — the first probe reported 17 errors, every one of
them inside `.build/checkouts/swift-image-formats` and none in this repository's code. Size
this job with `swiftLanguageMode`, never with `-Xswiftc`.

### Action files are tied to the display scale — done 2026-08-27

`GtkBackend` now passes `gtk_widget_get_scale_factor` to the synthesiser, so a
coordinate is scaled by what the toolkit laid out with rather than by what
`GetDpiForWindow` reports. Kept here as the record of what was and was not
verified, because one half could not be.

Verified: no change at 100% on Windows (P21's counter reads 3, GTK reports 1.0),
and the *differing* case on Linux, where `GDK_SCALE=2` makes GTK report 2.0 and
lay out 820x720 → 1640x1080, and the same one-line file lands exactly 410,400
further into the window than at scale 1.

Not verified: Windows at any scale other than 100%. `GDK_SCALE` cannot stand in
for it — measured 2026-08-27, GTK 4 on Windows **ignores it entirely**, producing
a pixel-identical window and still reporting 1.0. WinUIBackend keeps
`GetDpiForWindow` on the reasoning that a DIP framework scales fractionally;
nothing has ever been driven against it at another scale, so that is reasoning
rather than a measurement.

The Linux path needed a fix of its own to make this safe, and it was one this
change introduced. `XdotoolSynthesiser` reported a *physical* window origin
while `screenPosition` multiplies the whole sum by the scale, so passing a scale
other than 1 doubled the origin along with the point. Invisible while the scale
was hard-coded to 1. Found by solving for the origin under both models and
seeing which reproduced the reparenting inset this file already documented:
`(origin + point) * scale` gave -38,-59 at both scales, `origin + point * scale`
gave -38,-59 at one and 154,-6 at the other.

---

## WinUIBackend gaps / WinUIBackend 的缺口

Found 2026-10-20 by the new actions/win files (rows in matrix_coverage/results.csv2 of that date).
2026-10-20 由新的 actions/win 動作檔發現(結果列見 matrix_coverage/results.csv2 同日)。

- [x] **P101: START reads no rows on WinUI.** 2026-10-19 and again 2026-10-21: TO10 and CENTER3
  measure 20 rows with error 0, but START, taken right after the list appears, sees 0 rows -- the
  rows are not laid out yet when the first scroll-visibility pass runs. GTK and WSL see 20 at START.
  Find which WinUI layout pass the scroll observers run in, or make START wait for the first layout.
  P101:WinUI 上 START 量到 0 列(列還沒排版)。GTK 與 WSL 在 START 時都有 20 列。
  **Done 2026-10-21:** not a layout pass to find -- the measurement gave up. ScrollTrackingModifier
  measured each row once at layout settle and retried once; on WinUI both came before XAML had laid
  the rows out, so they stayed unmeasured until a scroll committed them again. It now retries every
  50 ms for up to two seconds. START: 20 rows, err 0, identity rows 0-5 on WinUI and Windows GTK.
  **已完成 2026-10-21:** 量測只重試一次就放棄;現在每 50 毫秒重試、最多兩秒。WinUI 與 Windows GTK 的 START 皆為 20 列、誤差 0。

- [x] **zh_TW does not reach DatePicker / TimePicker.** P90: heading zh_TW, pickers still read
  August 24 2025 / 9 46 AM. Tried and reverted: `FrameworkElement.Language` set to `zh-TW` on the
  controls, both on the live controls and on fresh ones before they load (rebuilt on a locale
  change) -- no visible change either way. WinUI's pickers appear to format from the app's
  languages, not the element's. Next: `MonthFormat`/`DayFormat`/`YearFormat` patterns and
  `ClockIdentifier`, or drawing the wheels ourselves as GtkBackend does.
  zh_TW 傳不到 DatePicker/TimePicker。試過並已還原：在控制項上設 `FrameworkElement.Language`(已上畫面的、
  以及載入前新建的都試過)皆無變化。下一步：格式字串與 ClockIdentifier,或像 GtkBackend 一樣自己畫滾輪。
  **Done 2026-10-20 (decision: draw the wheels in the backend):** WinUIBackend+LocaleWheels.swift.
  The wheel style is LocaleDateWheel -- year, month and day as three WheelPicker columns in the
  order `DateFormatter.dateFormat(fromTemplate: "yMMMMd")` gives, month names from
  `calendar.monthSymbols` -- and every time row is LocaleTimeRow (hour, minute, optional second,
  AM/PM from `calendar.amSymbol`/`pmSymbol`, in the `jm` pattern's order). updateDatePicker puts
  `\.locale` on the calendar, as GtkBackend's does. P90 zh_TW: 2025 / 8月 / 24 and 上午 09 : 46;
  P41 en_US: August / 24 / 2025, bound values unchanged at launch (09:46:40 kept).
  Not yet checked under another locale: `.compact` (CalendarDatePicker, still WinUI's), `.clock`
  and `.rows`. GtkBackend's TimeRow puts AM/PM last whatever the locale; WinUI now follows the
  pattern (上午 first in zh_TW) -- align one way or the other.
  已完成(決定自己畫滾輪):日期為三欄 WheelPicker,依 locale 排序、月名取自 calendar;時間列依 `jm` 樣式，上午/下午
  取自 calendar。P90 zh_TW 顯示 2025/8月/24 與上午 09:46。`.compact`、`.clock`、`.rows` 在其他 locale 下尚未檢查；
  GtkBackend 的上午/下午固定放最後，WinUI 依樣式放前面——要統一。
  **Follow-up, same day:** checked with P41 under SCUI_P41_LOCALE=zh_TW (new env var) on WinUI
  and Windows GTK. `.clock` and `.rows` were already right (SwiftCrossUI's own views read
  `\.locale`; 上午 placed by the pattern). `.compact` on WinUI drew 8/24/2025: its
  CalendarDatePicker now gets a `dateFormat` built from the locale's numeric pattern
  (LocaleDateFormat) and reads 2025/8/24. AM/PM order: decided by the locale's `jm` pattern on
  every backend -- GtkBackend's TimeRow now matches (上午 first in zh_TW; WinUI, WSL, Windows GTK
  checked on P90). WinUI's wheels centre the selection (WheelPicker.centre). GtkBackend's wheels
  could stay at 1925 at launch: one retry chain at a time now, quick then slow, until the year
  column can scroll. Not localised anywhere: the `.graphical` grid's month and weekday names
  (WinUI CalendarView, GTK GtkCalendar take the app's or the C locale) -- a known limit of both.
  後續(同日):以 P41 的 SCUI_P41_LOCALE=zh_TW 在 WinUI 與 Windows GTK 檢查。.clock/.rows 本來就正確；WinUI 的
  .compact 改用依 locale 數字樣式產生的 dateFormat(2025/8/24);上午/下午一律依 `jm` 樣式擺放，GtkBackend 已跟進；
  WinUI 滾輪選取置中；GtkBackend 滾輪啟動時停在 1925 的問題已修。.graphical 的月份/星期名稱兩邊都不在地化，屬已知限制。
  **2026-10-29: WinUI half fixed, so "known limit" was wrong** -- CalendarView had never been given a
  Language. It now takes the locale's BCP-47 tag, and P41's locale buttons switch it live (en_US,
  zh_TW, ja_JP, de_DE checked); see knowledge/windows/winui-controls.md for the launch-time blank
  weekday row it also fixed. **Still open: GtkBackend's GtkCalendar** stays in the process locale
  (English here under zh_TW). GtkCalendar has no per-widget locale, so it needs either the grid drawn
  in Swift, as the wheels were, or the process locale -- a gap the project rule does not allow.
  **2026-10-29:WinUI 修好一半，「已知限制」是錯的**——CalendarView 從沒被設過 Language。現在它取 locale 的 BCP-47 標記，
  P41 的 locale 按鈕可即時切換(已查 en_US、zh_TW、ja_JP、de_DE);一併修好的啟動時空白星期列見
  knowledge/windows/winui-controls.md。**仍未解決:GtkBackend 的 GtkCalendar** 仍依行程的 locale(本機在 zh_TW 下仍是英文)。
  GtkCalendar 沒有逐元件的 locale,所以要嘛像滾輪那樣以 Swift 畫格線，要嘛改行程 locale——專案規則不允許這個缺口。
  **2026-10-30: GtkBackend fixed by drawing the grid in Swift.** `.graphical` and the compact
  popover are now MonthGrid (GtkBackend+MonthGrid.swift): GtkCalendar computes its names once per
  process from the C locale and its first weekday is a private field set only at init
  (gtkcalendar.c:303-304, :246), so it could not be fixed in place. Checked under WSLg with P41's
  buttons, xdotool clicks and X11 captures: ja_JP shows 2025年8月 and 日..土 from Sunday, de_DE
  shows Mo..So from Monday (no de_DE locale installed in WSL), and the selected day is filled. The
  same widget keeps the browsed month apart from the selection, disables days outside `range` and
  follows a non-Gregorian calendar. The win/wsl GTK pick-day files now use `taplabel 13`; WSL passes
  (`.graphical -> 2025-08-13`), and so does Windows GTK (taplabel 13 at (551,401)); a Windows GTK capture after the ja_JP button shows 2025年8月 and 日..土 as on WSL.
  **2026-10-30:GtkBackend 以 Swift 畫格線修好。**`.graphical` 與精簡樣式的彈出框現在是 MonthGrid
  (GtkBackend+MonthGrid.swift):GtkCalendar 每個行程只依 C locale 算一次名稱，一週第一天是只在 init 設定的私有欄位
  (gtkcalendar.c:303-304、:246),無法就地修正。已在 WSLg 以 P41 的按鈕、xdotool 點擊與 X11 擷圖檢查:ja_JP 顯示
  2025年8月、從週日起的 日..土;de_DE 顯示從週一起的 Mo..So(WSL 未安裝 de_DE locale);選取的日子有底色。同一元件也把
  瀏覽月份與選取分開、停用 `range` 以外的日子、遵循非公曆。win/wsl 的 GTK 選日檔改用 `taplabel 13`;WSL 通過
  (`.graphical -> 2025-08-13`),Windows GTK 也通過(taplabel 13 位於 (551,401));按 ja_JP 後的 Windows GTK 擷圖與 WSL 相同,顯示 2025年8月 與 日..土。
- [x] **onContinuousHover reports nothing.** P88: drags count, but no hover report (pointer: not
  yet, hover reports: 0). With --debug the handler's diagnostics (WinUIBackend+InputTargets.swift,
  `createPointerHoverTarget`) logged nothing, so `PointerMoved` never reaches the hover target,
  although the same Canvas-with-transparent-background shape works for `onHover`'s
  PointerEntered. First run of this code on Windows (it was written on macOS 2026-10-10).
  onContinuousHover 完全沒有回報。--debug 下 handler 的診斷什麼都沒記，所以 `PointerMoved` 根本沒到 hover target。
  **Closed 2026-10-20 -- not a backend defect.** The conclusion above was drawn before the log
  channel was checked; confirmed afterwards with a positive control (a log line at target creation
  appeared in output/p88-actionfile.log, the per-move line did not) plus probes: PointerEntered
  fired once, and the inner drag target saw moves only while the button was held. Cause: the
  file's `move` rows, which Win32Synthesiser performs with SetCursorPos when no button is held --
  a cursor jump, not pointer input. With `hover` rows (ten SendInput steps) P88 reads hover
  reports 44, pointer x=153 y=100, last with cmd x=123 y=120 (so the Windows key also reaches
  `.command`), drags 1. / **已結案，不是 backend 缺陷。**上面的結論是在確認紀錄管道之前下的；之後以對照組
  與探針證實：沒按鍵時 `move` 用 SetCursorPos 把游標跳過去，WinUI 不當成指標輸入。改用 `hover` 列後懸停回報 44 次，
  Windows 鍵也回報為 `.command`。
- [x] **A sheet asked for from window B does not appear.** P81: window B opens, the click on its
  sheet button lands in window B (Win32Synthesiser hitRoot), no sheet over B or A in a desktop
  capture during the hold. Same on Windows GTK. The WinUI desktop capture was mistimed; redo it.
  從視窗 B 要求的 sheet 沒出現(WinUI 與 Windows GTK 皆然)。WinUI 的桌面擷取時機不對，要重拍。
  **Closed 2026-10-20 -- it does appear; the capture could not see it.** uia_rects during the hold
  found, under window B, a Popup (WinUI) or an owned window (Windows GTK) reading "sheet from window
  B" with its close button -- nothing under window A. A window-by-title capture does not include
  the popup, and the harness pins window A above B. / 已結案：sheet 其實有出現在視窗 B 上(UIA 證實),
  只是擷取看不到彈出視窗。
- [x] **Edit menu items chosen by mouse do nothing.** P92 with SCUI_P92_MENU=1 and
  actions/win/P92-edit-menu.actions: 66 rows replayed, last command none, field still hello.
  Whether the menu opened at all is not in the final capture.
  以滑鼠選 Edit 選單項目沒有作用(P92);選單是否有打開，最終擷取看不出來。
  **Closed 2026-10-20 -- the replay, not the backend:** same cause as P88, `move` rows are
  SetCursorPos jumps. With `hover` rows p92-commands.log reads field hellohello, field hello, field
  hellohello, command AFTER-undoRedo, and the screen field hellohello. / 已結案：與 P88 同因，改用 `hover` 後全部項目都有效。
- [x] **P60's settings window is not in evidence.** The main window loses the foreground after open
  settings on both backends, but test.zsh captures the main window only. Capture by title
  (`screenshot.zsh -w`) during the hold.
  P60 的設定視窗沒有證據：主視窗失去前景，但只擷取了主視窗。改以標題擷取。
  **Closed 2026-10-20:** uia_rects found the window titled Settings with its own count and +1 on
  both backends; the action files now focus it and press +1, and the main window's final capture
  reads count: 1 on WinUI and Windows GTK (P60's log: settings incremented to 1). / 已結案：兩個
  backend 都有獨立的 Settings 視窗，在裡面按 +1 後主視窗 count 變成 1。

- [x] **P41-change-seconds needs a taller screen.** 2026-10-21: actions/win/P41-change-seconds.actions
  was retargeted to the seconds column of the .rows picker, which sits below the bottom of this
  laptop's desktop, so the replay cannot reach it here. Run it on a taller display, or scroll first.
  P41-change-seconds 需要較高的螢幕：改點 .rows 的秒數欄後，它在這台筆電的桌面上落在畫面底部之外。
  **2026-10-29,一半做完**:P41 放進 ScrollView,且 SwiftCrossUI 依視窗在螢幕上的空間封頂(`maximumSizeOnScreen`,
  五個 backend 都實作),P41 在 125% 下止於工作列上方。剩下：捲到底後 + 的高度跟著視窗高度走，而 WinUI 每開一個視窗就往
  右下錯開 32 px,所以點擊仍會落空(見該動作檔)。
  **2026-10-29, half done**: P41 is in a ScrollView and SwiftCrossUI caps a window at the room on its
  screen (`maximumSizeOnScreen`, all five backends), so P41 ends above the taskbar at 125%. Left: after
  scrolling to the bottom the + follows the window height, and WinUI cascades each window 32 px, so
  the click still misses (see the action file).
  **2026-10-30, done.** `taplabel` takes an optional x,y offset in points from the text's centre
  (desktop replay loop, AndroidSynthesiser, the iOS runner), and the file now clicks
  `taplabel,236,28,,,.rows seconds`: the label moves with its row, so the window height no longer
  matters. Passed three times on WinUI, with two different window heights: `.rows seconds -> 09:46:41`
  and nothing before the click. The drawn + sits at (230,28), but a sweep showed it takes clicks at
  234-238 (see the action file).
  **2026-10-30,完成。**`taplabel` 可選帶 x,y 位移(自文字中心起算的點數;桌面重放、AndroidSynthesiser、iOS runner),
  檔案改點 `taplabel,236,28,,,.rows seconds`:標籤跟著它那一列移動，視窗高度不再有影響。WinUI 上通過三次，涵蓋兩種視窗
  高度:`.rows seconds -> 09:46:41`,點擊前沒有任何變更。畫出的 + 在 (230,28),但掃描顯示它在 234-238 接受點擊(見動作檔)。
  **Correction, 2026-10-30 later:** "takes clicks at 234-238" is not a WinUI offset. The capture-to-points conversion counted the invisible resize border wincap crops (about 7.2 DIP); without it the drawn + is at (236,28) too. The TextBlock and its tap target coincide (read from the visual tree). **稍後更正:**「在 234-238 接受點擊」不是 WinUI 的偏移：擷圖換算成點數時多算了 wincap 會裁掉的隱形調整邊框(約 7.2 DIP);不算它，畫出的 + 也在 (236,28)。TextBlock 與點擊目標位置一致(讀自 visual tree)。

---

## GtkBackend gaps / GtkBackend 的缺口

- [x] **Root widget left its child attached when freed (Windows).** 2026-11-18, reported by SoftPCB-UI on
  GTK 4.24.1: `Finalizing GtkCustomRootWidget ..., but it still has children left`, then 42 s later an access
  violation in `gtk_widget_get_ancestor` under `updatePicker`. `GtkCustomRootWidget` had no `dispose`, so
  nothing called `gtk_widget_unparent`. Fixed in `gtk_custom_root_widget.c`. Measured with a temporary
  self-driving app (40 cycles of sheet and split view toggles plus picker colour changes, 3 runs each):
  40 warnings per run before, 0 after, no GTK criticals. **The crash itself was never reproduced**, not even
  with freed blocks overwritten, so its link to this warning is inferred from the stack; the dump was not opened.
  Root 釋放時子元件仍掛在上面(Windows)。`GtkCustomRootWidget` 沒有 `dispose`,因此沒有人呼叫 `gtk_widget_unparent`。
  暫時的自動測試程式(40 輪、各 3 次):修正前每次 40 則警告，修正後 0 則。**當機本身從未重現**，與警告的關聯是由堆疊推論，dump 未開啟。
  **Guard: P119** (2026-11-18, `P119_SEQUENCE=1`, exit 0 = PASS or SKIP). Windows GTK 4.24.1: unfixed widget FAIL 3 of 3
  (22 warnings each), fixed PASS 3 of 3. WSL GTK 4.22.4 under Xvfb: fixed PASS 3 of 3. WinUI: SKIP 3 of 3. M4 at 04f041c2: macOS GTK 4.24.1 unfixed FAIL 3 of 3, fixed PASS 3 of 3; AppKit, iOS 27 Simulator
  and Android emulator SKIP 3 of 3. **Android then aborted after every verdict** (exit() ran static destructors under HWUI's
  threads). M4 fixed it in 0d925b6c (`_exit` after 500 ms) and added `ci_p119_mobile.zsh` to the ios and android jobs; run 44422330442 is green.
  防護：P119。Windows GTK：未修正 3 次皆 FAIL(各 22 則)，修正後 3 次皆 PASS。WSL GTK：修正後 3 次皆 PASS。WinUI：3 次皆 SKIP。M4(04f041c2):macOS GTK 未修正 3 次皆 FAIL、修正後 3 次皆 PASS;AppKit、iOS 模擬器、Android 模擬器 3 次皆 SKIP。**Android 每次在結果之後中止**(exit() 在 HWUI 執行緒仍運作時執行靜態解構子)。M4 在 0d925b6c 修正(等 500 毫秒後 `_exit`),並把 `ci_p119_mobile.zsh` 加進 ios 與 android 工作；run 44422330442 全綠。
  **In CI since 2026-11-19:** P119 joined SWEEP_APPS in the macos, linux and windows jobs, replayed from `actions/*/P119-root-teardown.actions`. Linux sweep in WSL: fixed row pass, unfixed row fail (`expect UNMET: P119 PASS:`, 22 warnings). Only linux checks the widget on CI; macos and windows report SKIP. Since the same day P119 also fails if a sheet it opened is still on screen at the end: reverting either half of 9798d0f8 on iOS gives FAIL (7 and 9 of 10 sheets closed).
  **2026-11-19 起納入 CI:** P119 加入 macos、linux、windows 工作的 SWEEP_APPS，重放 `actions/*/P119-root-teardown.actions`。WSL 的 Linux sweep：修正後該列 pass，未修正該列 fail(`expect UNMET: P119 PASS:`，22 則警告)。CI 上只有 linux 真正檢查這個 widget，macos 與 windows 回報 SKIP。同日起，P119 結束時若畫面上還留著它開過的 sheet 也會判 FAIL：在 iOS 上拿掉 9798d0f8 的任一半都得到 FAIL(10 張只關了 7 張與 9 張)。

- [x] **P95 grow window: does it shrink back?** 2026-10-21, Windows GTK and WSLg, SCUI_P95_GROW=1: the
  mesh drawable alternates 360x300 and 720x300 (its log), but after the window grew to 748 px no
  capture showed it narrow again, and every capture showed the mesh 360 wide, centred. Either
  `.windowResizability(.contentSize)` grows the window and never shrinks it, or the window capture
  of a GL surface returns a stale frame. Capture the desktop instead of the window to tell.
  P95 成長模式：視窗長到 748 後沒再被拍到變窄，網格一直是 360 寬。是視窗不縮回，還是擷取到舊畫面，待以桌面擷取分辨。
  **Done 2026-10-21 -- neither guess was the whole answer.** Recorded the desktop at 2 fps instead of
  capturing the window. (1) The window did not shrink because nothing asked it to: the header row's
  `Spacer()` gave the content an unbounded maximum width (`SCUI_DEBUG_WINDOW_SIZE=1` logged maximum
  Int.max), so `.contentSize` had no maximum to shrink to. P95 now leaves the Spacer out in grow mode.
  (2) With a finite maximum, WSLg shrinks and grows (360 <-> 720), but Windows GTK still stayed 720
  with the content in its left half: GDK win32 records the HWND's current size as the configured size
  and takes `MAX(minimum, configured)`, so a mapped window can grow and never shrink. GtkBackend's
  `setSize` now presents the window when asked for a smaller size (`Window.applyDefaultSizeNow`,
  Windows only); it alternates 360/720 with the circle centred. P0, P44 and P51 recaptured after the
  change at the same sizes. Rows in matrix_coverage/results.csv2 (2026-10-21, P95).
  **2026-10-21 完成——兩個猜測都不是完整答案。**改以 2 fps 錄桌面。(1) 視窗沒縮，是因為沒有東西要它縮：標題列的
  `Spacer()` 讓內容的最大寬度沒有上限(記到 Int.max),`.contentSize` 沒有可縮回的最大值;P95 成長模式現在不放 Spacer。
  (2) 最大值有限後,WSLg 會縮放(360 <-> 720),Windows GTK 仍停在 720、內容擠在左半：GDK win32 把 HWND 目前大小當成
  configured size 並取 `MAX(minimum, configured)`,已顯示的視窗只長不縮。GtkBackend 的 `setSize` 在要求較小尺寸時改為
  present 視窗(`Window.applyDefaultSizeNow`,僅 Windows),之後 360/720 交替、圓保持置中。P0、P44、P51 重拍尺寸不變。

- [x] **Windows GTK stalls its main thread for about half a second at startup.** P97, 2026-10-21:
  every row reached 1 on time (linear 1.16 s, as on WinUI), so the clock ran from about 0.16 s,
  but nothing was sampled or drawn before 0.53 s, and speed(2) logged a jump. The Windows action
  files already warn that a fresh exe's first launch stalls about 3 s; this is a smaller stall on
  every launch. WSL does not show it (start 0.16, no jumps). Profile the first frames (shader or
  font cache?) before changing anything.
  Windows GTK 啟動時主執行緒停頓約半秒:P97 各列準時抵達，但 0.53 秒前沒有取樣也沒有繪製,speed(2) 記到一次跳躍。WSL 沒有。
  **Done 2026-10-21 -- the first GPU frame, not fonts.** Launched P97-gtk4.exe directly, interleaved
  rounds: `GSK_RENDERER=cairo` started at 0.17-0.19 while gl, ngl, vulkan and the default all started
  at 0.39-0.45, so the stall is the GPU renderer's first frame (compiling its programs). Realizing the
  window early alone saved 15-30 ms (start 0.36-0.38); drawing one offscreen frame of the common node
  types with the window's renderer took 155-187 ms (750 ms on an exe's very first launch) and moved
  the start to 0.19 with no jumps. GtkBackend now does that in `createWindow`, on Windows only
  (`GtkBackend+RendererWarmUp.swift`; `SCUI_GTK_WARMUP=0` turns it off). Through test.zsh with the
  action file: start 0.22, speed(2) reach 0.62, no jumps -- as WinUI. P0, P44, P51, P95 recaptured at
  the same sizes; P92's edit-menu replay unchanged. The ~3 s stall on an exe's very first launch is
  not this and is not addressed.
  Side finding, not yet looked into: this GTK runtime prints `Unrecognized value "dcomp"` for the
  `GDK_DEBUG=dcomp` GtkBackend appends, so that switch may no longer do anything here.
  **2026-10-21 完成——是第一個 GPU 幀，不是字型。**直接啟動 P97 交錯量測:`GSK_RENDERER=cairo` 起點 0.17–0.19,gl、ngl、
  vulkan 與預設都是 0.39–0.45,停頓來自 GPU renderer 的第一幀(編譯程式)。只提前 realize 省 15–30 毫秒;以視窗的 renderer
  在螢幕外畫一幀常見節點花 155–187 毫秒，起點移到 0.19、沒有跳躍。GtkBackend 現在於 `createWindow` 這麼做(僅 Windows,
  `SCUI_GTK_WARMUP=0` 可關閉)。經 test.zsh:起點 0.22,與 WinUI 相同。P0、P44、P51、P95 重拍尺寸不變,P92 重放結果不變。
  exe 第一次啟動的約 3 秒停頓不是這個，未處理。另發現：此 GTK runtime 對 `GDK_DEBUG=dcomp` 回報 Unrecognized，待查。

- [x] **A menu-style Picker does not take arrow keys on WSL (X11).** Measured 2026-10-20 with
  actions/wsl/P74-choose-in-every-style.actions: the click on the drop-down lands (the button
  draws pressed) but downArrow, downArrow, return leave "menu -> Apple" where the file expects
  Cherry. Every other style in the same run changed (segmented Three, radioGroup Blue, wheel Thu,
  the disabled group refused). The capture cannot show the popup -- WindowsGraphicsCapture takes
  the toplevel only, and on WSLg the popup is a window of its own -- so whether it opened at all
  is not yet known. Next: AT-SPI dump with the popup open, then the same file on Windows GTK.
  WSL 上 menu 樣式的 Picker 不吃方向鍵。點擊有落在下拉鈕上，但 downArrow×2、return 之後仍是 Apple(預期 Cherry);
  同一次執行中其他樣式都變了。擷取拍不到彈出視窗，所以它是否真的開了還不知道。下一步：彈出時做 AT-SPI 傾印，再在 Windows GTK 上跑同一份檔。
  **2026-10-21:** P19's popover menu takes no keys on WSL either -- actions/wsl/P19-keyboard.actions
  (Down + Return, Up + Return, Return) chose nothing, while the same steps on Windows GTK chose
  Button item, then Second button item, then nothing, as on macOS (queue item 24(a)). So it is not
  the DropDown alone: keys do not reach GTK popovers under X11 on WSLg.
  2026-10-21:WSL 上 P19 的 popover 選單也不吃鍵盤，而同樣步驟在 Windows GTK 上正確。問題不只在 DropDown,而是 WSLg 的 X11 下按鍵到不了 GTK popover。
  **Done 2026-10-21.** The keys did reach the popover: GtkMenuKeyboardStart's controller logged
  Down and Return. What failed was its use of the item remembered at opening -- the menu rebuilt
  its GtkModelButtons between the opening and the first key, so the remembered one was no longer
  in the menu (position -1; a pointer kept from it later read <NULL-class>), and selecting or
  focusing it changed nothing; Up, left to GTK, started from the same stale focus. Down and Up now
  select the menu's current first or last item, the position is kept, and Return activates the
  selected (or focused, or remembered-by-position) item through its action. P19-keyboard on WSL:
  button item, second button item, nothing -- three runs of three (the first run after a build
  chose nothing; a slow first launch, not reproduced). Windows GTK unchanged. P74's misses were
  stale positions: since Segoe UI (8f0fcad6) the rows below the segmented control sit 16 px lower;
  re-aimed, P74 passes on WSL (Cherry, Three, Blue, Thu, the disabled group refused).
  已完成：按鍵其實到得了 popover;失敗在於使用打開時記下的項目——選單在打開與第一個按鍵之間重建了項目。現在 Down/Up
  當場取第一/最後一項並記住位置，Return 透過 action 觸發。P19 在 WSL 上三次皆正確;P74 的失誤是字型改變後座標過時，已重量。
- [x] **Super held during a hover is not reported on WSL.** P88 on WSLg 2026-10-20: pointer, drags
  and hover reports all counted, but "last with cmd" stayed never. The X server does carry it -- xev
  under the same xdotool keydown Super_L shows the next key with state 0x40 (Mod4) and Control with
  0x4 -- so the loss is between X and `gtk_event_controller_get_current_event_state` in
  GtkBackend+PointerHover.swift. / WSL 上懸停時按住 Super 不會回報。X 伺服器有帶 Mod4(xev 實測 state 0x40),
  所以遺失發生在 X 與 GtkBackend+PointerHover.swift 的 `gtk_event_controller_get_current_event_state` 之間。
  **Done 2026-10-21.** xev under the same xdotool keydown Super_L showed every MotionNotify with
  state 0x40, but the state GTK's motion controller passed on read 0x0: GDK turns Mod4 into SUPER
  only when the keymap puts a Super key on Mod4. The Super_L key press itself does arrive, so
  GtkHeldSuperKey (GtkBackend+SuperKey.swift) watches Super/Meta pressed and released on every
  window (cleared when the window goes inactive) and eventModifiers adds `.command` while held.
  P88 on WSL: last with cmd x=130 y=146, "modifier change without moving: seen (cmd)", 15 hover
  reports, 1 drag.
  已完成:X 伺服器的移動事件帶 Mod4,但 GTK 傳出的狀態是 0。改由 GtkHeldSuperKey 依按鍵事件追蹤 Super,P88 在 WSL 上記到 cmd。
- [x] **zh_TW wheels write months in English on GTK.** P90 on WSLg 2026-10-20: the order is right (year,
  month, day) but the month column reads August where zh_TW writes 8月. The wheel names its months from
  something other than the locale it was given. / GTK 的 zh_TW 滾輪月份是英文(August 而非 8月),順序正確。
  **Done 2026-10-20 (Windows GTK):** two causes. `updateDatePicker` passed `environment.calendar`,
  whose locale does not follow `\.locale`; it now sets it. And the date-only wheel's `Contents`
  carried no calendar at all, so a locale change never differed and never rebuilt it -- it does
  now. A rebuilt wheel then sat at 1925, because it had no row heights to scroll by; `DateWheel`
  re-applies the date until it has. P90 on Windows GTK now reads 2025 / 8月 / 24 and 上午 in both
  wheels, and so does WSL (same day, after rebuilding there). / 已完成(Windows GTK 與 WSL):calendar 的 locale 沒有跟著 `\.locale`,只有日期的滾輪
  的 Contents 不帶 calendar 所以不會重建；重建後的滾輪還沒列高而停在 1925,現在會重試捲動。
- [x] **Redo in the Edit menu does nothing on Windows GTK.** P92 with SCUI_P92_MENU=1,
  actions/win/P92-edit-menu-gtk4.actions, 2026-10-20: Select All, Copy, Paste (field hellohello),
  Undo (field hello) and the app's AFTER-undoRedo all ran from the menu, but Redo left the field at
  hello -- p92-commands.log goes from "field hello" straight to "command AFTER-undoRedo".
  Windows GTK 的 Edit 選單「重做」沒有作用；同一次中全選、複製、貼上、復原與 app 自己的項目都有效。
  **Done 2026-10-21 -- every standard Edit item, not only Redo.** A log in performStandardCommand
  showed focus=GtkPopoverMenuBarItem for Select All, Copy, Paste, Undo and Redo: a click on the
  menu bar moves the window's focus onto it and GTK leaves it there, so each command went to the
  menu bar. The earlier "all but Redo worked" run was luck in which window the replay chose.
  GtkContentFocus (GtkBackend+ContentFocus.swift) remembers each menu-bar window's last focus
  outside the menu bar, weakly, and the commands go there. P92 replayed: hellohello / hello /
  hellohello / AFTER-undoRedo; by hand: Select All, Copy, Paste, Undo, Redo,
  then Select All + Delete emptied the field.
  已完成——不只重做，而是所有 Edit 標準項目。點選單列會把焦點移到選單列且不還回，指令都送到了選單列。GtkContentFocus
  記住選單列以外的最後焦點，指令改送給它。重放與手動點擊都驗證通過。
- [x] **Nine font weights draw as two on WSL.** P22 on WSLg 2026-10-20: ultraLight to regular are
  one weight and medium to black another -- the installed face has Regular and Bold only. Part of
  making GTK on WSL/Windows look like GTK on the Mac; compare with the Mac capture before changing
  anything. / WSL 上九種字重只畫出兩種(已安裝字型只有 Regular 與 Bold);屬於「讓 WSL/Windows 的 GTK 外觀與 Mac 一致」。
  **Done 2026-10-20:** under WSL GtkBackend adds Windows' Segoe UI files to fontconfig and makes it
  the default family (gtk_wsl_fonts.c), and follows Windows' dark/light setting through reg.exe.
  P22 now draws five weights (light, regular, semibold, bold, black) in Segoe UI on dark, the face
  Windows GTK uses. Still four short of the Mac's nine: the backend's weight table is offset by
  100 for AppKit (`.regular` asks for 500), which Segoe UI has no face for. The title bar stays
  WSLg's own. / 已完成：WSL 下改用 Windows 的 Segoe UI 並跟隨 Windows 深淺色,P22 現在畫出五種字重。

- **An app asking for a 900x600 window gets 900x561 of content on GTK, and
  900x600 on WinUI.** Measured 2026-09-01 with P16 on WSLg.

  `GtkBackend.createWindow` hands the requested size straight to
  `window.defaultSize` (GtkBackend.swift:994-997), i.e. to
  `gtk_window_set_default_size` (Sources/Gtk/Widgets/Window.swift:63). In GTK4
  that sizes the **whole window including the client-side-decoration header
  bar**, so a request for 600 of height yields 561 of content. On Windows the
  title bar is non-client area — the same app measures a 916x639 frame around a
  900x600 client — so WinUI delivers what was asked for.

  The evidence is a wincap capture of the WSLg window: surface exactly 900x600,
  a 39px header bar inside it, content 900x561. The layout system's own
  diagnostic shows the consequence — `leadingContent` height 485 on the first
  commit and 446 on the second, differing by exactly 39. **The first pass is
  the one that honours the request**; the second is the layout system correctly
  reacting to a window that turned out smaller. Nothing in the layout code is
  at fault.

  The fix cannot be a one-liner: GTK4 has no set-content-size call, and the
  header height is not known before the window is realized. It has to be a
  single correction after the window is mapped — compare the content widget's
  allocation against the request and grow the window by the shortfall. Verify
  by re-running P16 on WSLg and checking that the settled figure becomes
  485/486 with no second pass. ~~Also worth checking whether width is affected
  where side decorations exist, and whether GTK4 on Windows (gvsbuild,
  server-side decorations) shows it at all.~~ What SwiftUI does is **unverified**
  and needs a Mac; the expectation to measure there is that `.defaultSize` maps
  to the content rect, which would put AppKit on WinUI's side.

  **Answered 2026-09-03, and the answer is not the one the struck-through line
  expected.** GTK4 on Windows (gvsbuild) shows it too, identically: P16 logs
  `leadingContent=200.0x480.0` twice then `200.0x441.0` — a drop of **39**, the
  same number WSLg gives, with a later pass correcting an earlier one the same
  way. So this is a `GtkBackend` property, not a WSLg one, and the parenthetical
  guess that Windows has server-side decorations and would therefore be exempt
  was wrong. Width is unaffected on both. Regenerate with
  `SCUI_DEBUG_SPLIT=1 zsh testapp/run.zsh P16` and read `splitview-debug.log`
  **in the repo root** — `SplitView.swift:215` uses `currentDirectoryPath`.

  **This item is open, and `correctContentSizeIfNeeded` is not evidence that it
  is closed.** That function is in `Sources/GtkBackend/GtkBackend.swift` and is
  called from `updateWindow`, i.e. it was present in the tree that produced the
  480/480/441 above, and the shortfall is still there. `UI-test-plan-en.md#results-log`
  said on 2026-09-01 that this "is now fixed"; that line is annotated rather
  than deleted. Verify by the numbers, not by the presence of the function.

  **一支要求 900x600 視窗的 app，在 GTK 上只拿到 900x561 的內容，在 WinUI 上拿到 900x600。**
  2026-09-01 以 P16 於 WSLg 量測。

  `GtkBackend.createWindow` 把要求的尺寸直接交給 `window.defaultSize`
  （GtkBackend.swift:994-997），亦即 `gtk_window_set_default_size`
  （Sources/Gtk/Widgets/Window.swift:63）。在 GTK4 中它設定的是**含 CSD 標題列的整個視窗**，
  因此要求 600 的高度只得到 561 的內容。Windows 上標題列屬 non-client 區域——同一支 app 量得
  916x639 的外框包著 900x600 的 client——所以 WinUI 交付了所要求的尺寸。

  證據是一張 WSLg 視窗的 wincap 截圖：表面恰為 900x600，其內有 39px 標題列，內容 900x561。
  版面系統自身的診斷顯示了後果——`leadingContent` 高度第一次 commit 為 485、第二次為 446，
  相差正好 39。**第一輪才是遵守要求的那一次**；第二輪是版面系統正確地反應「視窗實際比要求小」。
  版面程式碼本身沒有問題。

  修法不可能是一行：GTK4 沒有「設定內容尺寸」的 API，而標題列高度在視窗 realize 之前並不可知。
  必須在視窗 map 之後做一次修正——比對內容 widget 的配置與原始要求，再依差額放大視窗。驗證方式：
  在 WSLg 重跑 P16，確認安定值變成 485/486 且不再有第二輪。~~另外值得確認：有側邊裝飾時寬度是否
  也受影響，以及 GTK4 on Windows（gvsbuild，server-side decorations）是否根本不會發生。~~
  SwiftUI 的行為**尚未驗證**、需要 Mac；待量測的預期是 `.defaultSize` 對應 content rect，
  那會讓 AppKit 站在 WinUI 這一邊。

  **2026-09-03 已有答案，而答案並非上面那句刪除線所預期的。** Windows 上的 GTK4（gvsbuild）
  同樣會發生，且完全一致：P16 記錄 `leadingContent=200.0x480.0` 兩次，接著 `200.0x441.0`
  ——落差 **39**，與 WSLg 相同的數字，也同樣有一輪修正前一輪。因此這是 `GtkBackend` 的性質，
  不是 WSLg 的；而括號中「Windows 使用 server-side decorations 所以應可豁免」的猜測是錯的。
  兩邊的寬度都不受影響。重新產生：`SCUI_DEBUG_SPLIT=1 zsh testapp/run.zsh P16`，再讀取
  **repo 根目錄下**的 `splitview-debug.log`——`SplitView.swift:215` 使用 `currentDirectoryPath`。

  **本項為未結案，而 `correctContentSizeIfNeeded` 的存在並不構成已結案的證據。** 該函式位於
  `Sources/GtkBackend/GtkBackend.swift` 並由 `updateWindow` 呼叫，也就是說它確實存在於產生上述
  480/480/441 的那份原始碼中，而短少依然存在。`UI-test-plan-en.md#results-log` 在 2026-09-01 寫下
  「現已修正」；該行以註記保留而未刪除。請以數字驗證，而非以「函式存在」驗證。

- **WinUIBackend's WebView: diagnosed, half fixed, and the remaining half is
  characterised.** Investigated 2026-08-28 with P38.

  **Wrong premise found and corrected.** The class documentation said the control
  starts its rendering process on demand the first time it is asked to navigate,
  so nothing had to call `EnsureCoreWebView2Async`. That is false, and it is why
  the web view has drawn nothing for as long as it has existed. `updateWebView`
  now calls it, once, and **observes the completion instead of discarding it** —
  `_ = try? ensureCoreWebView2Async()` cannot fail visibly, which is how a
  never-starting browser looked exactly like an empty rectangle.

  **Still open: the async action never completes.** ~~Measured … at +2 s and
  +6 s~~ — **that window was too short to prove anything, and is superseded
  below.** `coreWebView2` stays nil, the completion handler never fires with any
  status, and `WebView2` got far enough to create
  `P38.exe.WebView2/EBWebView/EBWebViewMetrics` next to the binary with no
  browser profile, so initialisation begins and stalls.

  **RE-MEASURED 2026-09-10, and three of the four candidate causes are now
  refuted.** Still open, but the search space is much smaller:

  | Hypothesis | Verdict | Evidence |
  | --- | --- | --- |
  | The element is not `Loaded` when `EnsureCoreWebView2Async` is called | **TRUE, fixed** | `isLoaded` logged **false** from `updateWebView`. Being in the visual tree is not being loaded. Necessary but NOT sufficient — the frame is still empty with the wait in place |
  | The `IAsyncAction` is released before it completes | Plausible, **fixed** | It was a local. Now held in `corePromise`. Did not change the outcome either |
  | It completed and `promise.completed` never registered the handler | **REFUTED** | A `Task` polled `coreWebView2` directly, bypassing the handler: nil at **every one of 40** one-second samples, from a deleted user-data folder |
  | The WebView2 Runtime is missing | **REFUTED** | Registry reports **152.0.4191.66**; three versions installed. `msedgewebview2.exe` **does** start and one process reaches **96 MB** — the browser runs |

  **Where that leaves it.** Host and browser process both start and never
  complete their handshake. `EBWebView/` holds only `EBWebViewMetrics` — no
  `Default/`, no `Local State` — so the profile is never created. That is
  downstream of process start and upstream of `CoreWebView2` existing.

  **CAUSE FOUND, same day: the UI thread is MTA and WebView2 needs STA.**
  `CoInitializeEx(nil, COINIT_APARTMENTTHREADED)` on that thread returns
  `0x80010106` — `RPC_E_CHANGED_MODE`, meaning it is already in another
  apartment and the request was refused. Not an inference: COM saying which
  apartment it is in.

  Why: `SwiftApplication.main()` in **swift-winui** wraps the entire app in
  `WindowsAppRuntimeInitializer(threadingModel: .multi)`. The UI thread is MTA
  by construction, in a dependency, before any SwiftCrossUI code runs.

  Why it breaks this and nothing else: `EnsureCoreWebView2Async` finishes by
  posting a completion back to the caller's apartment. An STA has a message
  queue to post into; an MTA does not. Every symptom follows from that:

  | Symptom | Explained by MTA |
  | --- | --- |
  | No error anywhere | Nobody failed — nobody was told |
  | Completion never fires | There is no queue to deliver it on |
  | `msedgewebview2.exe` starts, reaches 96 MB | That is the loader, which is apartment-agnostic |
  | `EBWebView/` never gets a profile | Written after the handshake completes |
  | Every other WinUI control works | XAML has its own `DispatcherQueue`; WebView2 goes through COM |

  **The fix is upstream and is one word: `.multi` → `.single`.** Tried here on
  2026-09-10 by editing the checkout, and **the experiment did not run** —
  SwiftPM never recompiled the module (`Compiling WinUI` zero hits, and the
  object file was a day OLDER than the edited source; `compile.zsh` builds in
  `.compile-work-*`, not the `.build` that was cleared). Checkout restored.
  So: **cause confirmed, fix identified, fix not yet verified.**

  **成因已找到,同一天:UI 執行緒是 MTA,而 WebView2 需要 STA。** 在該執行緒上呼叫
  `CoInitializeEx(nil, COINIT_APARTMENTTHREADED)` 回傳 `0x80010106`——`RPC_E_CHANGED_MODE`,
  意思是它**已經**處於另一種 apartment,該請求被拒絕。**這不是推論,是 COM 自己說的。**
  成因在 **swift-winui**:`SwiftApplication.main()` 以
  `WindowsAppRuntimeInitializer(threadingModel: .multi)` 包住整個 app。
  `EnsureCoreWebView2Async` 的最後一步是把「完成」**回投到呼叫端的 apartment**,而 STA 有訊息
  佇列、MTA 沒有——上表每一個症狀都由此推導而出。**修法在上游,只有一個字:`.multi` → `.single`;
  曾嘗試但那次實驗並未真正執行**(SwiftPM 沒重編該模組,目的檔比原始檔還舊一天),
  checkout 已還原。**成因已確認、修法已指認、修法尚未驗證。**

  **The +2 s / +6 s figure above is the lesson.** Two samples inside six seconds
  cannot separate "never completes" from "slow cold start", and for two weeks
  this paragraph read as though they had. Forty samples can, and do.

  **2026-09-10 重新量測,四個候選成因中已有三個被推翻。** 問題仍未解決,但搜尋空間小了很多:
  「元素尚未 `Loaded`」**為真、已修**(`isLoaded` 記錄為 false;**在視覺樹中不等於已載入**——
  必要但不充分);「`IAsyncAction` 提前被釋放」已修、同樣未改變結果;「它完成了、只是 handler
  沒註冊上」**已推翻**(直接輪詢 `coreWebView2`、繞過 handler,40 次取樣**全部**為 nil);
  「Runtime 沒裝」**已推翻**(152.0.4191.66,且 `msedgewebview2.exe` 確實啟動,其中一個行程
  達到 96 MB)。**現況**:host 與瀏覽器行程都啟動,卻從未完成交握;profile 從未建立。
  **而上面那個「+2 秒 / +6 秒」正是教訓所在**——六秒內取兩個樣本,分不出「永不完成」與
  「冷啟動很慢」,而這一段卻以那副口吻寫了兩週。四十個樣本分得出來。

  **Two measurement traps, both worth keeping:** a WinUI app's `releaseConsole()`
  reopens stdout onto `NUL:` before anything runs, so the first version of the
  diagnostic produced an empty log and read as "`updateWebView` is never called";
  it has to write to a file. And `actualWidth` read inside `updateWebView` is 0
  for *every* widget, because that runs in commit before WinUI arranges anything
  — sampling it there nearly produced a confident wrong diagnosis of a sizing
  bug. Sampled from a delayed `@MainActor` Task it reads 760x420.

  Next: find why the action never completes. Likely candidates are the apartment
  or message pump the WinRT async machinery needs, since the same
  `promise.completed` pattern works for alerts and file dialogs elsewhere in this
  backend.

- **WinUIBackend 的 WebView：已診斷、修好一半，另一半已被刻畫清楚。** 2026-08-28 以 P38 調查。

  **找到並更正了一個錯誤前提。** 該類別的文件說：控制項會在第一次被要求導覽時按需啟動其繪製行程，
  因此無須任何人呼叫 `EnsureCoreWebView2Async`。那是錯的，而這正是這個 web view 自存在以來什麼都
  畫不出來的原因。`updateWebView` 現在會呼叫它一次，並且**觀察其完成結果而非丟棄** ——
  `_ = try? ensureCoreWebView2Async()` 不可能明顯地失敗，而那正是「永遠啟動不了的瀏覽器」看起來
  與「一個空白矩形」一模一樣的原因。

  **仍未解決：該非同步動作永遠不會完成。** 在元素已位於樹中、可見、且已正確排版為 760x420 的情況下
  實測：`coreWebView2` 在 +2 秒與 +6 秒時皆為 nil，而完成處理器從未以任何狀態觸發——既非成功也非
  失敗。它是卡住，而不是失敗。`WebView2` 進展到足以在執行檔旁建立
  `P38.exe.WebView2/EBWebView/EBWebViewMetrics`（24 KB，且無瀏覽器設定檔），因此初始化確實開始了，
  然後停滯。Edge WebView2 runtime 已安裝（151.0.4129.107）。

  **兩個值得保留的量測陷阱：** WinUI app 的 `releaseConsole()` 會在任何程式碼執行前把 stdout 重新
  導向到 `NUL:`，因此本診斷的第一版得到空白 log，讀起來像是「`updateWebView` 從未被呼叫」——它必須
  寫入檔案。以及，在 `updateWebView` 內讀取的 `actualWidth` 對**每一個** widget 都是 0，因為該處在
  commit 中執行、早於 WinUI 進行 arrange——在那裡取樣，差一點就給出一個自信而錯誤的「尺寸 bug」
  診斷。改由延遲的 `@MainActor` Task 取樣，讀到的是 760x420。

  下一步：找出該動作為何永不完成。可能的方向是 WinRT 非同步機制所需的 apartment 或訊息幫浦，因為
  同樣的 `promise.completed` 模式在本 backend 的警示框與檔案對話框中都能正常運作。

- **Follow the desktop's light/dark change while running.** The binding defects
  are fixed (`addNotificationSignal`, and `Settings.default` caching its
  wrapper). What remains is six changes in `GtkBackend.swift`, listed in the
  task history. **Cannot be verified in WSL at all**: measured, a
  `gsettings set` produces zero notifications across all 55 `GtkSettings`
  properties, because WSLg has no `xdg-desktop-portal`, no XSettings manager and
  no libadwaita. Needs a real GNOME desktop.
- **Done 2026-08-27: returning to the ambient colour scheme left Gtk in the
  overridden one.** `updateWindow` compared `preferredColorScheme` against
  `ambientColorScheme`, so a request that *matched* ambient wrote nothing — and
  after an earlier request had already moved Gtk away, nothing moved it back.
  Reproduced on Windows with the desktop in dark mode by driving
  `actions/win/P15-colour-scheme.actions`, which presses Light then Dark: P15 ended
  up reporting `Requested: dark  Resolved: dark` over a light window with
  dark-scheme (light) text, almost entirely illegible. Now compared against what
  the backend last told Gtk to draw, so the round trip writes. An app that never
  overrides still writes nothing after the startup sample, which is the property
  the old comparison was there for. Pressing Dark alone on a dark desktop passes
  either way — the round trip is the test.
- **`windowScaleFactor` never propagates**, and `WinUIBackend` has the identical
  gap. `computeWindowEnvironment` never computes it and the Gtk module has no
  binding for it. Window *activation* already propagates correctly — the issue's
  original "window environment changes never propagate" was too broad.
- **DatePicker `.wheel`: done 2026-08-27, and the reason it was skipped was
  wrong.** The old comment said GTK "has no wheel widget of any kind, and faking
  one out of a scrolled list would be a worse lie than the fallback". But
  SwiftUI's own documentation describes `.wheel` as showing "each component as
  columns in a scrollable wheel", and on iOS it is a `UIPickerView` — N columns
  of scrollable text. A scrolled list per component is not a fake of the wheel,
  it *is* the wheel; neither AppKit nor UIKit has a single "wheel widget"
  either. `DateWheel` is three scrollable single-selection columns, and it
  scrolls the selection to the middle, without which a hundred years of rows
  opened showing 1925 while the date was 2025.

  What GTK genuinely lacks is momentum and snapping: there is no scroll-snap in
  GTK 4, so a column settles where it is left rather than clicking to the
  nearest row. Cosmetic difference in the same widget, recorded rather than
  hidden.

  P41 is the app, and it did not exist before: **nothing on this side used
  `DatePicker` at all** — only P11, which is macOS-scoped — so no date picker
  question had a picture anywhere.

- **WinUIBackend `.graphical`: fixed, and the fix exposed a second defect.**
  Found 2026-08-27 with P41 on WinUI: `.graphical` was a blank sliver while the
  other three styles drew. The cause was the guess in the earlier note — a
  `CalendarView` reports 0x0 before its template has rendered, and SwiftCrossUI
  committed that. `WinUIBackend.swift` now substitutes a default month-view size
  in that case. Verified: the month grid draws.

  ~~**Still open, and only visible now that it draws: the calendar ignores its
  binding.** It opens on August 2026 with the 27th selected — today — while the
  bound date is 2025-08-24, which `.automatic`, `.compact` and `.wheel` all show
  correctly in the same window. So the view renders and does not follow the
  state it was given. Not diagnosed.~~

  **WRONG, and fixed the same day this was written. Struck through rather than
  deleted, because the misdiagnosis is the useful part.** The calendar never
  ignored its binding — `SelectedDates` was set correctly all along. Selecting a
  date does not SCROLL to it, so the only mark on screen was the calendar's own
  ring around today, and "shows the wrong date" and "shows today's ring while
  the bound date is off-screen" look identical. The fix is one line,
  `2788ba3e` (2026-08-27): `try? calendarView.setDisplayDate(dateTime)` at
  `WinUIBackend.swift:3710`. Verified the same day —
  `matrix_coverage/results.csv2:26` reads *".graphical now opens on the bound
  month with the bound day ringed"*, and it is the last WinUI P41 row in the
  file. The reverse direction has a live handler too
  (`WinUIBackend.swift:3586-3605`).

  Re-verified 2026-09-10: this paragraph had said "Still open … Not diagnosed"
  for two weeks while the commit sat under it.

  ~~**仍未解決，且唯有在它能繪製之後才看得見：該日曆忽略它的綁定值。**~~

  **錯的，而且在寫下這段的**同一天**就修好了。此處劃線而非刪除，因為誤診本身才是有用的部分。**
  該日曆從未忽略它的綁定值——`SelectedDates` 一直都設定正確。**選取**一個日期並不會**捲動**到
  該日期，於是螢幕上唯一的標記就只剩日曆自己畫在「今天」的那個圈；而「顯示了錯誤的日期」與
  「顯示著今天的圈、綁定日期在畫面之外」，看起來完全一樣。修法只有一行，`2788ba3e`
  （2026-08-27）：`WinUIBackend.swift:3710` 的 `try? calendarView.setDisplayDate(dateTime)`。
  當天即已驗證——`matrix_coverage/results.csv2:26` 寫著「`.graphical` 現在會開在綁定的月份、
  且綁定日帶圈」，而那是全檔中**最後**一列 WinUI P41。反方向亦有現行的 handler
  （`WinUIBackend.swift:3586-3605`）。

  **2026-09-10 重新查證**：這一段寫著「仍未解決……未診斷」達兩週之久，而那個 commit 就躺在它下面。

- **WinUIBackend `.graphical`：已修復，而該修復暴露了第二個缺陷。** 2026-08-27 以 P41 於 WinUI
  發現：`.graphical` 只是一條空白細條，而其餘三種樣式都能繪製。原因正如先前註記的猜測——
  `CalendarView` 在其樣板尚未繪製前會回報 0x0，而 SwiftCrossUI 直接採信了。`WinUIBackend.swift`
  現在會在該情況下代入預設的月曆尺寸。已驗證：月份格線可正常繪製。

  **仍未解決，且唯有在它能繪製之後才看得見：該日曆忽略它的綁定值。** 它開在 2026 年 8 月並選取
  27 日——也就是今天——而綁定的日期是 2025-08-24，同一個視窗中的 `.automatic`、`.compact` 與
  `.wheel` 都正確顯示了該日期。也就是說，這個 view 畫得出來，卻不跟隨它被賦予的狀態。未診斷。

- **WinUIBackend `.automatic` and `.wheel` are the same control**, both
  `CustomDatePicker.DateViewType.datePicker`. Arguably correct rather than a
  defect: WinUI's `DatePicker` fields open looping selectors, so it *is* the
  wheel, and it is also what a Windows app shows by default. Worth knowing when
  comparing screenshots, since two styles being identical is elsewhere the
  signature of a silent fallback.
- **21 catalogued silent no-ops**, ranked by severity × cheapness in
  `testapp/gtk-silent-noops.md`, with a seven-entry appendix of things that look
  like no-ops and are not. Findings 1, 3, 4, 6 and 9 are fixed; each keeps its
  original text behind a `<details>` so the ranking argument stays readable.
  Re-derive the remaining count rather than trusting this sentence:
  `grep -c '^## [0-9]' testapp/gtk-silent-noops.md` counts every heading, and
  the fixed ones are the `~~struck~~` half of each pair.
- **Diagnostics are compiled out of the builds this project tests.**
  `debugLogOnce` is `#if DEBUG` while `compile.zsh` builds release by default,
  so both of GtkBackend's diagnostic call sites print nothing in the one
  configuration everything is actually run in. `DatePickerStyleModifier`'s
  `assertionFailure` has the same shape. The project already has `SCUI_DEBUG`
  and `DebugFeatures` for exactly this. Check first whether any diagnostic is
  deliberately DEBUG-only before moving it.

---

## Test infrastructure / 測試基礎設施

- [x] **CI windows: MSVC 14.52 refuses Swift 6.4.2's clang (Windows).** 2026-11-19: image win25-vs2026 20261116.315 brought MSVC
  14.52.37025, whose STL stops clang before 22 with STL1000; Swift 6.4.2 ships clang 21.1.6, so run 44439590435 failed in
  WinUIInterop's hide_others.cpp. CC, CXX and PATH did not change the clang SwiftPM ran; `--toolset` did. The windows job now writes a
  toolset for Visual Studio's own clang (22.1.3 here) with `test_support/vs_clang_toolset.zsh`, and compile.zsh passes
  `SCUI_SWIFT_TOOLSET` on. Locally a full WinUI rebuild of P119 with it passed in 2451 s and recompiled hide_others.o.
  **This machine is exposed too**: its WinUIInterop objects predate MSVC 14.52, so a clean build without the toolset fails.
  CI windows:MSVC 14.52 拒絕 Swift 6.4.2 的 clang 21.1.6(STL1000)。CC、CXX、PATH 都無效，`--toolset` 有效；windows 工作改用 Visual Studio 的 clang 22。**本機也一樣**:沒有 toolset 的乾淨建置會失敗。
  **Follow-up 2026-11-20:** run 44625530908 failed every Windows capture the same way, in screenshot.zsh's wincap build, which used the clang++ on PATH (Swift's 21). It now takes Visual Studio's clang++ when PATH's is older than 22; locally Swift's clang reproduced STL1000 on wincap.cpp and the new path built it.
  **2026-11-20 後續：** run 44625530908 每張 Windows 擷圖都同樣失敗，在 screenshot.zsh 建置 wincap 時，它用的是 PATH 上的 clang++(Swift 的 21)。現在 PATH 上的比 22 舊時改用 Visual Studio 的 clang++;本機以 Swift 的 clang 重現 wincap.cpp 的 STL1000，新路徑則建置成功。

- [x] **A buttonless `move` is invisible to WinUI's pointer events.** (Windows) Win32Synthesiser
  performs it with SetCursorPos, a cursor jump: WinUI raises PointerEntered once and no
  PointerMoved, so onContinuousHover (P88) and menu items (P92) did nothing until their files used
  `hover` rows (ten SendInput steps) -- 2026-10-20. Every actions/win file that hovers with `move`
  is suspect on WinUI. Decide: make a buttonless `move` stepped SendInput too (one change, but it
  moves the cursor through every point on the way), or audit the files. Note the GTK side: the
  same switch on P92-edit-menu-gtk4 broke its menu, so the answer may differ per backend.
  沒按鍵的 `move` 對 WinUI 的指標事件不可見(SetCursorPos 是跳躍)。P88、P92 改用 `hover` 才通過。用 `move`
  懸停的 Windows 動作檔在 WinUI 上都值得懷疑。待決定：改合成器，或逐檔檢查；GTK 上同樣的改法反而壞了 P92。
  **Done 2026-10-21 -- the synthesiser, WinUI windows only:** a buttonless `move` (and so every
  `click` with a point, which moves first) is ten SendInput steps when the window under test is
  `WinUIDesktopWin32WindowClass`, falling back to SetCursorPos if the cursor does not land; GTK keeps
  SetCursorPos. Checked with the pre-`hover` P88 and P92 files (`move` rows only): hover reports
  43 with last with cmd recorded, and p92-commands.log hellohello / hello / hellohello /
  AFTER-undoRedo; twelve other WinUI files replayed as before (P79 P81 P60 P59 P6 P15-DARK P27 P38
  P75 P74 P90 P49). Each click costs about 100 ms more, so a long file needs more showtime.
  已完成(合成器，只限 WinUI 視窗):沒按鍵的 `move` 與帶座標的 `click` 改為 10 段 SendInput,游標沒到位才退回
  SetCursorPos;GTK 不變。只用 `move` 的舊版 P88、P92 皆通過，其他十二個 WinUI 檔照常。

- **`SetForegroundWindow` is now requested on the mouse path but never
  verified.** (Windows) In `Win32Synthesiser.prepareForReplay` the call was
  moved above the keyboard guard, while the read-back loop that confirms it
  stayed below:

      SetForegroundWindow(window); BringWindowToTop(window)
      guard actions.contains(where: \.needsKeyboardFocus) else { return }
      ... 500 ms loop comparing GetForegroundWindow() == window ...

  So a mouse-only action file asks for the foreground and returns without ever
  learning whether it got it. **Request and verification were a pair**, and #46
  is the record of what the unpaired form costs: the synthesiser drove the wrong
  application because `SetForegroundWindow` was unchecked.

  Not yet observed failing, and the reason is worth stating so nobody upgrades
  this by accident: `SetWindowPos(HWND_TOPMOST)` still runs first, so clicks
  land on the intended window whether or not the foreground switch took. That
  makes this a latent hazard rather than a live bug — the failure would appear
  only where focus matters, and would look like the application ignoring input.

  **Decide between two shapes, do not leave the third.** Either move the
  read-back above the guard and let a mouse file *warn* while a keyboard file
  throws — focus is required for one and merely nice for the other — or drop the
  request from the mouse path and let TOPMOST do the work alone. What should not
  survive is asking for something and not looking.

  While there, two comments went stale in the same move: the `AttachThreadInput`
  note says "attaching to the foreground thread **before this call**" while the
  call it means is now above the guard and separated from it by the whole
  comment; and the deleted `SM_XVIRTUALSCREEN` block took with it the measured
  reason it existed — using the primary monitor instead of the virtual desktop
  put every click on the wrong screen. `SetCursorPos` takes physical coordinates
  so multi-monitor still works, but that lesson is now recorded nowhere.

  **`SetForegroundWindow` 現在會在滑鼠路徑上被請求，卻從不驗證。**（Windows）在
  `Win32Synthesiser.prepareForReplay` 中，該呼叫被移到鍵盤 guard 之上，而確認它是否生效的
  讀回迴圈仍留在下方（見上方程式碼）。因此純滑鼠的動作檔會要求前景，然後直接返回，從未得知
  自己是否取得。**請求與驗證原本是成對的**，而 #46 正是「拆開之後的代價」的紀錄：合成器驅動了
  錯誤的應用程式，原因就是 `SetForegroundWindow` 未經檢查。

  目前尚未觀察到它失敗，而理由值得寫明，以免有人誤把它當成已修好：`SetWindowPos(HWND_TOPMOST)`
  仍在其之前執行，因此無論前景切換是否成功，點擊都會落在預期的視窗上。這使它成為潛在風險而非
  現行缺陷——失敗只會出現在「焦點真正重要」之處，而且看起來會像是應用程式忽略了輸入。

  **在兩種形狀之間選一個，不要留下第三種。** 要嘛把讀回迴圈移到 guard 之上，讓滑鼠檔**警告**、
  鍵盤檔拋出——焦點對後者是必要條件，對前者只是加分；要嘛把該請求從滑鼠路徑移除，單靠 TOPMOST
  完成工作。唯一不該存活的，是「要求了某件事，卻不去看它有沒有發生」。

  順帶，同一次移動讓兩段註解過時：`AttachThreadInput` 那段寫著「在**此呼叫**之前附加至前景
  執行緒」，而它所指的呼叫如今在 guard 之上、且被整段註解隔開；另外被刪除的 `SM_XVIRTUALSCREEN`
  區塊，也一併帶走了它存在的實測理由——使用主螢幕而非虛擬桌面，會讓視窗不在其上時每一次點擊都
  落在錯誤的螢幕。`SetCursorPos` 採實體座標，多螢幕仍然正確，但那個教訓現在沒有任何地方記著。

- **Make GTK 4 render with hardware on WSL. It does not today, and the fallback
  is silent.** (WSL) GTK reports `GskVulkanRenderer`, which reads like hardware,
  while lavapipe draws every frame on the CPU. Measured 2026-08-29:

      libEGL warning: MESA-LOADER: failed to retrieve device information
      MESA: error: ZINK: failed to choose pdev
      Not using GL: renderer is llvmpipe
      Using renderer 'GskVulkanRenderer' for surface 'GdkWaylandToplevel'

  **Two absences, not a misconfiguration.** Eight Vulkan ICD manifests are
  installed and every one is for hardware that is not present, leaving `lvp`
  (lavapipe, software) as the only one that can answer. `dzn` — Mesa's
  Vulkan-on-D3D12 driver, the only one that could reach a GPU through
  `/dev/dxg` — is not built into Ubuntu's `mesa-vulkan-drivers` at all, so
  `libvulkan_dzn.so` does not exist. Separately, `/usr/lib/wsl/lib` holds CUDA,
  NVENC/NVDEC and OptiX and **no GL or Vulkan userspace whatsoever**. Full entry
  in `bugs/Gtk4-bugs.md` §2; detect with `zsh testapp/diagnose_wsl_gpu.zsh`.

  Everything reachable without installing anything was tried and none of it
  helped: `GALLIUM_DRIVER=d3d12`, `MESA_LOADER_DRIVER_OVERRIDE=d3d12`, explicit
  `LD_LIBRARY_PATH=/usr/lib/wsl/lib`. `/dev/dxg` exists, `/dev/dri` does not.
  The rest of the plumbing is intact — `libdxcore.so` and `libd3d12core.so` are
  in the loader cache, `d3d12_dri.so` is installed — so this is a missing
  userspace driver, not missing hardware.

  **Two routes, neither a code change**: a Windows NVIDIA driver that publishes
  GL/Vulkan userspace into WSL, or a Mesa built with `dzn`. Try the driver
  first; it is the cheaper of the two and the more likely to be maintained.

  **What it costs while unfixed.** UI tests stay valid — the pixels are correct,
  they were simply drawn by the CPU. Anything measuring GPU presentation, frame
  time or renderer performance on WSL is measuring lavapipe. In particular
  **"Vulkan is the hardware path, so it must be faster than Cairo" is false
  here**: both run on the CPU, and lavapipe additionally emulates a whole GPU
  pipeline on top. Any Cairo-versus-Vulkan comparison run on WSL today measures
  two software rasterisers, one of which is carrying an emulated GPU.

  **讓 GTK 4 在 WSL 上以硬體繪製。目前並非如此，而且退回是無聲的。**（WSL）GTK 回報
  `GskVulkanRenderer`，讀起來像硬體，實際上每一格都由 CPU 上的 lavapipe 繪製。

  **這是兩項「缺席」，不是設定錯誤。** 已安裝八個 Vulkan ICD manifest，而每一個都對應到不存在
  的硬體，只剩 `lvp`（lavapipe，軟體）能回應。`dzn`——Mesa 的 Vulkan-on-D3D12 驅動，也是唯一
  能透過 `/dev/dxg` 觸及 GPU 的那個——根本未被 Ubuntu 的 `mesa-vulkan-drivers` 編入，因此
  `libvulkan_dzn.so` 並不存在。另一方面，`/usr/lib/wsl/lib` 內有 CUDA、NVENC/NVDEC 與 OptiX，
  **完全沒有任何 GL 或 Vulkan userspace**。完整條目見 `bugs/Gtk4-bugs.md` §2；偵測方式為
  `zsh testapp/diagnose_wsl_gpu.zsh`。

  所有「不必安裝任何東西」的途徑都試過且全部無效：`GALLIUM_DRIVER=d3d12`、
  `MESA_LOADER_DRIVER_OVERRIDE=d3d12`、顯式 `LD_LIBRARY_PATH=/usr/lib/wsl/lib`。`/dev/dxg`
  存在，`/dev/dri` 不存在。其餘管線都是完整的——`libdxcore.so` 與 `libd3d12core.so` 位於
  loader cache，`d3d12_dri.so` 也已安裝——因此這是**缺少 userspace 驅動，而非缺少硬體**。

  **兩條路，皆非程式碼變更**：換一份會把 GL/Vulkan userspace 發布進 WSL 的 Windows NVIDIA
  驅動，或換一份編入 `dzn` 的 Mesa。先試驅動——那是兩者中較便宜、也較可能持續被維護的一條。

  **未修好期間的代價。** UI 測試仍然有效——像素是正確的，只是由 CPU 畫的。但任何在 WSL 上量測
  GPU 呈現、frame time 或繪製器效能的工作，量到的都是 lavapipe。尤其**「Vulkan 是硬體路徑，
  所以一定比 Cairo 快」在此為假**：兩者都跑在 CPU 上，而 lavapipe 還額外在其上模擬了一整條
  GPU pipeline。今天在 WSL 上做的任何 Cairo 對 Vulkan 比較，量的都是兩個軟體光柵化器，
  其中一個還背著一顆模擬的 GPU。

- ~~**Keyboard action files cannot run on Windows at all.** `prepareForReplay`
  refuses any file containing `key`/`keydown`/`keyup` [...] Options, in order:
  `PostMessage`; retry `AttachThreadInput` now that the window is pinned
  topmost; or make `run.zsh` say so up front.~~ **Already working — the
  description was stale in two ways.**

  `prepareForReplay` does not refuse such a file. It attempts the foreground
  and throws only if the window has not become foreground within 500 ms, and
  here it does become foreground. What fixed it is the
  `SetWindowPos(HWND_TOPMOST)` pin, which landed *after* this was written.

  Measured 2026-08-27, with the control run rather than by reading the code.
  `AttachThreadInput` was implemented as the task suggested and made no
  difference: P10 driven by a new `P10-ctrl-q.actions` quit with it and quit
  without it, so it was taken back out and the finding recorded in
  `Win32Synthesiser` beside the call.

  The real gap was that **no Windows keyboard action file existed** — the
  capability was there and untested, and believed broken. `P10-ctrl-q.actions` now
  exercises it, and the instrument is the process rather than a screenshot:
  P10 quits on Ctrl-Q, so success is the process being gone. P21's tab
  traversal and the text-entry checks are still unwritten.
- **`ui-lock.zsh`'s locked-desktop gate reads `LogonUI.exe`**, which does not
  track lock state — it has been seen running while input was being delivered.
  The direct signal is `SendInput` failing with `ERROR_ACCESS_DENIED` (5), which
  is the capability actually being gated. That would also be cheaper: `tasklist`
  costs ~195 ms and the gate runs it on every acquire. Seen again 2026-08-27:
  the workstation locked itself mid-session and a replay reported
  `SendInput exited with status 5`, with a desktop capture showing the PIN
  screen — so the proposed signal does fire, and it named the cause where a
  window capture did not. `screenshot.zsh -w` went on returning a correct
  picture of the window throughout, because BitBlt reads a window that is not
  on screen; only the desktop capture showed the lock.
- **P10 launches on Windows, registers a title, and shows no window.** Not
  diagnosed. Rule out a leftover GTK process and a locked workstation before
  forming any hypothesis — both produce exactly this appearance.
- **Refuted: `allowsHitTesting(false)` works on GtkBackend.** The task list
  carried "P10 expects `Hidden clicks: 0` and gets `1`". That has the direction
  backwards, and 1 is the working state.

  P10 puts an opaque `Color.orange.allowsHitTesting(false)` over a Button in a
  `ZStack`. The modifier means the orange layer does not take hits, so the click
  passes through to the button and the counter rises — which is what SwiftUI
  does, and what P10's own comment describes: "if the counter rises, the click
  reached a button nobody could see, which is the whole claim". If the modifier
  were ignored, the opaque layer on top would absorb the click and the counter
  would stay at 0.

  Measured 2026-08-27 with a control rather than by argument. `setHitTesting`
  was temporarily replaced with a no-op, P10 rebuilt and driven, and the counter
  read **0**; restored, it reads **1** again. So the modifier is causally
  responsible and the working value is 1. `gtk_widget_set_can_target` needs no
  change.
- **The same diagnostics defect is still in UIKitBackend and WinUIBackend.**
  `Sources/SwiftCrossUI/` and `Sources/GtkBackend/` were done 2026-08-27;
  UIKitBackend still has three `debugLogOnce` call sites and two bare
  `assertionFailure`s, and WinUIBackend has a `debugLogOnce`. Same fix, same two
  mechanisms: an unconditional `logger.warning` where the message is for the
  author, `DebugFeatures.isEnabled` where the check costs something per event.
- **`logger.warnOnce(...)` already exists** in `Sources/SwiftCrossUI/Logging.swift`
  — release-visible, keyed by source location, Mutex-guarded. Prefer it to a
  hand-rolled `Set` of already-warned values. The two style modifiers cannot use
  it as-is because they must key by *style* rather than by call site (one call
  site can be reached with several styles), which is worth fixing in the helper
  rather than working around twice.
- **A WinUI build cannot be tested through its own output, by construction.**
  `WinUIBackend.Console.attachToParentConsole()` calls `releaseConsole()` first,
  and that does `freopen_s(&fp, "NUL:", "w", stdout)` and the same for `stderr`
  before `FreeConsole()`; `redirectConsoleIO()` only runs if the following
  `AttachConsole(-1)` succeeds. So `./Pn.exe > log 2>&1` is **guaranteed** empty
  however much the app prints. Verified 2026-08-27 by driving all 25 apps: every
  WinUI build reported "no line" for its `-actionfile:` result while launching
  and running perfectly.

  What this costs is the class of tests where the app's own *words* are the
  instrument — the `-actionfile:` result line, P21's click counter, every `[Pn]`
  diagnostic.

  It does **not** cost the visual evidence, and the first reading of this run
  said it did. The desktop fallback capture turns out to photograph the WinUI
  window perfectly, because a freshly launched window is in front: P8's capture
  shows the rendered app *and* shows the outer list at rows 5-8 rather than 0,
  which is the scroll its action file performs. So the replay ran and had its
  effect while reporting "no line". On WinUI the picture is the instrument and
  the log is not.

  The caveat that remains is that a desktop capture photographs whatever is in
  front, so it is evidence only while nothing covers the window — which is why
  the sweep drives one app at a time.

  Worth fixing rather than working around, because it makes one of the two
  Windows backends untestable. The narrow version is to keep the caller's
  redirection when there is one: check whether stdout is already a file or pipe
  before reopening it on `NUL:`.
- **Not every Pn builds on every backend, and a sweep that assumes so reports a
  false regression.** P4 fails a `-gtk4` build with `missing required module
  'CWinRT'`, and that is by design: it is the WinUI escape-hatch app (#156,
  #204, #470) and imports `WinUI` behind `#if canImport(WinUIBackend)`. That
  condition is **true even in a `-gtk4` build** — the flag forces the default
  backend, it does not remove the target — so the import happens and the gtk4
  build tree has no swift-winui C module. Its WinUI build is fine. Measured
  2026-08-27, found by a sweep that built all 25 apps both ways. A sweep needs a
  per-app backend policy, not one flag for everything.
- **`BackendFeatures.Tables` exists in GtkBackend alone, and two apps abort on
  WinUI because of it.** Not WinUI, not AppKit, not UIKit. `@CastBackend`
  expands to a `fatalError`, so P23 and P26 — both of which use `Table` — die on
  launch under WinUIBackend. Measured 2026-08-27 across all 25 apps: 25 build,
  23 launch and stay up, those two exit inside 14 seconds. Running them *without*
  an action file is what ruled out the replay as the cause; they die either way.
  Implementing Tables in WinUIBackend would make two more apps testable there,
  and is the concrete price of the backend lag noted below.
- **`swift test` does not run on Windows at all.** `SCUI_HOST_BACKENDS_ONLY=1
  swift test` fails with `missing required modules: 'CGtk', 'GtkCHelpers'` while
  emitting `DefaultBackend` — so the flag that deletes the unbuildable targets
  does not stop `DefaultBackend` from importing GtkBackend. Measured
  2026-08-27, with and without `PKG_CONFIG_PATH=/c/gtk4/lib/pkgconfig`, and
  **verified pre-existing**: the same failure appears on a stashed, unmodified
  tree, so it is not a consequence of any change made that day. The suite does
  run on WSL, which is presumably why this went unnoticed — "55 tests in 10
  suites pass" was true there and untested here.
- **`testapp/run.zsh` documents an action-file path that does not work.** Its
  own example says `actions/win/...`; the app resolves against the repo root, so
  it must be `testapp/actions/win/...`. Consider making the script resolve the
  short form rather than only correcting the comment.

---

## SwiftUI parity / 與 SwiftUI 的落差

Nine areas from a protocol-and-platform audit. Each is a category, not a task:
animation and transitions (no protocol at all); visual effects and transforms;
focus, accessibility and keyboard shortcuts; style protocols (`ButtonStyle`,
`TextFieldStyle`, `ProgressViewStyle` — this said `LabelStyle` and `ShapeStyle`
until they landed on 2026-09-08 and 2026-09-02); gestures beyond tap and hover;
missing common views
(`Form`, `Section`, `Label`, `Stepper`, lazy containers); API shapes that do not
compile from SwiftUI code; state wrappers and scene composition; presentation
and container modifiers.

The API-shape one is worth doing first and is the least visible: the types exist
and only the initialisers differ, so the gap never shows on a feature checklist.

### Inventory, measured 2026-09-01 / 盤點

Counted by grepping `Sources/SwiftCrossUI/` for each name, so it says whether a
type or modifier **exists**, not whether it behaves like SwiftUI's. Re-derive
with `grep -rl "public struct Form\b" Sources/SwiftCrossUI/` and the like.

| area | present | absent |
|---|---|---|
| **focus, accessibility, shortcuts** | *nothing* | `FocusState`, `focused`, `keyboardShortcut`, and every `accessibility*` modifier |
| **style protocols** (re-measured 2026-09-08, three times) | `DatePickerStyle`, `ListStyle`, `PickerStyle`, `ToggleStyle`, `ShapeStyle`, `LabelStyle`, `ButtonStyle`, `TextFieldStyle`, `ProgressViewStyle` | *nothing* — **9 of 9 present**. This cell has now been wrong twice on the same day, in the same direction, and both readings are kept because the pattern is the point. The first put `ButtonStyle` in the absent column and was right that morning; it landed later the same day, together with `PrimitiveButtonStyle` (the rename of upstream's struct) and `BackendFeatures.ButtonPressState`. The second read "`TextFieldStyle`, `ProgressViewStyle` — **7 of 9 present**", and `TextFieldStyle` landed that evening (`Views/Styles/TextFieldStyle/`, open rather than SwiftUI's closed protocol, all five backends) while `ProgressViewStyle` was **already present when that reading was written** (`Views/Styles/ProgressViewStyle/`). A row that names what is absent goes stale the moment someone implements one, and nothing makes them open this file — re-run the loop above the first table |
| **gestures** | tap and hover, at backend level | `DragGesture`, `LongPressGesture`, `MagnificationGesture`, `RotationGesture`, `simultaneousGesture` |
| **common views** (re-measured 2026-09-09) | `Form`, `Section`, `Label`, `Stepper`, `LazyVStack`, `LazyHStack`, `Gauge`, `DisclosureGroup`, `LabeledContent`, `Link`, `Grid`, `ControlGroup`, `GroupBox`, `LazyVGrid`, `ColorPicker`, `ScrollViewReader` | `LazyHGrid` — **16 of 17 present** (regenerate: the shape-agnostic loop under "Re-derived 2026-09-09" below; do not quote this number without running it). ~~`ScrollViewReader` — **15 of 16 present**~~ — both halves moved on 2026-09-09: `ScrollViewReader` landed, and `LazyHGrid` was added to a hand-written list of sixteen that had never contained it, so every earlier reading of this row surveyed one name fewer than it appeared to. ~~**14 of 16**, `ColorPicker` absent~~ — wrong from `e6165e8a` (2026-09-08 04:36) onward, which is when `ColorPicker` landed at `Views/ColorPicker.swift:39`. The 2026-09-01 reading of this row was "`Form`, `Section`, `Label`, `Stepper`, `LazyVStack`, `LazyHStack`, `LazyVGrid`, `Grid`, `ScrollViewReader`, `ControlGroup`, `GroupBox`, `Gauge` — twelve checked, twelve absent", kept here because *how* it went wrong is the useful part: see the note below the table |
| **state wrappers** (re-measured 2026-09-08) | `State`, `Binding`, `Environment`, `AppStorage`, `Published`, `StateObject`, `ObservedObject`, `EnvironmentObject` | `SceneStorage` — **3 of the 4 that were absent have landed**. The 2026-09-01 reading of this row listed `StateObject`, `ObservedObject`, `EnvironmentObject` and `SceneStorage` as absent, and is kept here because it is still quoted elsewhere: `StateObject` and `ObservedObject` landed before this re-measure, `EnvironmentObject` in it. Do not repeat the phrasing "only a Settings scene remains" from the #35 entry — see the note below the table |
| **scenes** | `WindowGroup`, `SceneBuilder` | `Settings`, `DocumentGroup` |
| **presentation** (re-measured 2026-09-09) | `sheet`, `alert`, `presentationDetents`, `confirmationDialog`, `safeAreaInset`, `popover`, `navigationTitle`, `fullScreenCover`, `toolbar`, `refreshable` | none — **10 of 10 present** (regenerate: `for n in sheet alert presentationDetents confirmationDialog safeAreaInset popover navigationTitle fullScreenCover toolbar refreshable; do printf '%-22s %s\n' "$n" "$(grep -rlE "public func $n\b\|public func $n<" Sources/SwiftCrossUI/ \| wc -l)"; done` — control it with `padding` → 1 and `ZZZNotAModifier` → 0). ~~`fullScreenCover`, `toolbar`, `refreshable` absent — **7 of 10**~~: `fullScreenCover` was already present when that was written (`22e53afc`, see the struck-through divergence #4 below), `refreshable` is `Modifiers/Handlers/RefreshableModifier.swift:23` (`e7c7afc0`), and `toolbar` is `Modifiers/ToolbarModifier.swift:14` with all five backend files present (`064b9458`). Presence here is the modifier, not per-backend behaviour — see divergence #4 for what `fullScreenCover` actually does on each. The reading kept above the re-measure was "`popover`, `confirmationDialog`, `fullScreenCover`, `toolbar`, `navigationTitle`, `safeAreaInset`" absent, which was wrong on two counts *before* today's work: `confirmationDialog` (`ConfirmationDialogModifier.swift:50`) and `safeAreaInset` (`SafeAreaInsetModifier.swift:39`) were already implemented, and `refreshable` was absent but had left the list. `popover` and `navigationTitle` landed 2026-09-08 |

Three things this makes visible that the category list did not:

- **Focus and accessibility are not partial, they are absent.** Every other row
  has something in the left column. This one has nothing, which makes it the
  only area where an application cannot even express the intent.
- **Drop targets are not gestures.** P25's drag and drop is
  `BackendFeatures.DragAndDrop` and works; `DragGesture` — dragging *within* an
  application — does not exist. The two read as the same feature on a checklist
  and share no code.
- **The style protocols already have a shape to copy.** As measured on
  2026-09-01 that read "four exist … the five missing ones are the same job
  again, and two of them are already tracked as blocked". Re-measured
  **2026-09-08**: six exist — `ShapeStyle` landed 2026-09-02 and `LabelStyle`
  2026-09-08 — and three are missing, of which only `ButtonStyle` is blocked, on
  arbitrary `Button` labels. `TextFieldStyle` and `ProgressViewStyle` are the
  same job again with no blocker at all.

  **That reading expired the same day it was written.** `ButtonStyle` landed
  later on 2026-09-08, so seven exist and two are missing. The blocker sentence
  is kept above because it is a correct account of *why* it was blocked and of
  what closed it: arbitrary `Button` labels (upstream #590) and press state
  (`BackendFeatures.ButtonPressState`). Nothing else in the paragraph changed —
  `TextFieldStyle` and `ProgressViewStyle` are still the same job again with no
  blocker at all.

  **The `style protocols`, `common views` and `state wrappers` rows were
  re-derived on 2026-09-08; the remaining four rows are still the 2026-09-01
  measurement and have not been re-run.** (This sentence previously named only
  `common views` and still said "the remaining four", which did not add up: the
  `style protocols` row above it was already re-measured on the same day, so
  five rows were stale, not four. Kept visible because a count that no longer
  matches its own table is exactly the failure this section is about.)

- **`state wrappers` is where the fractions went wrong, and the #35 entry still
  says so.** Re-measured **2026-09-08**: `StateObject`
  (`State/StateObject.swift:49`), `ObservedObject`
  (`State/ObservedObject.swift:40`) and now `EnvironmentObject`
  (`Environment/EnvironmentObject.swift`) are all declared; only `SceneStorage`
  is absent. The #35 todo entry's summary — *"StateObject and ObservedObject
  done, only a Settings scene remains"* — was wrong in both halves when
  `testapp/plan/parity-gaps-survey.md` checked it on 2026-09-08: three things
  were missing, not one (`EnvironmentObject`, `SceneStorage`, `DocumentGroup`,
  besides the `Settings` scene itself). `EnvironmentObject` has since been
  implemented; `SceneStorage`, `Settings` and `DocumentGroup` are scene-level
  and remain open. Re-derive with
  `grep -rl "public struct EnvironmentObject\b" Sources/SwiftCrossUI/` and the
  same for each name — and note that the control matters: a pattern that finds
  nothing because it is wrong looks identical to a feature that is missing.

  The old `common views` reading is kept in the table because the way it failed
  is worth more than the corrected number. It said "twelve checked, twelve
  absent" while `Label` was already present — `LabelStyle` could not have been
  written otherwise — and it listed a *twelve*-name denominator that had quietly
  shed three names. `Grid`, `ControlGroup` and `GroupBox` were counted absent on
  2026-09-01, then dropped out of the denominator without ever being
  implemented, which is how a downstream note came to claim "8 of 11 done". That
  fraction was never true and should not be restated; the real figure on
  2026-09-08 was **10 present of 16**.

  **Re-derived 2026-09-09. This is the regeneration command — it lives next to
  the number on purpose, because a number nobody can re-derive is guaranteed to
  be wrong later and the next reader will not know it.**

  ```
  for n in Form Section Label Stepper LazyVStack LazyHStack Gauge \
           DisclosureGroup LabeledContent Link Grid ControlGroup GroupBox \
           LazyVGrid LazyHGrid ScrollViewReader ColorPicker \
           VStack ZZZNotARealType; do
      printf '%-18s %s\n' "$n" \
        "$(grep -rlE "public [a-z ]*(struct|class|enum|protocol) $n\b" \
             Sources/SwiftCrossUI/ | wc -l)"
  done
  ```

  Two controls are inside the loop deliberately, so nobody can run it without
  them: `VStack` must return 1 and `ZZZNotARealType` must return 0. A pattern
  that is simply wrong looks exactly like a feature that is missing, and this
  table has been caught by that once already.

  ~~`grep -rl "public struct $n\b"`~~ was the earlier recipe, and it is
  **shape-bound**: it can only see a `struct`. A view that ships as a `final
  class`, an `enum` or a `protocol` reads as absent, and nothing says so. The
  pattern above asks for any of the four. The string-level control (`VStack`)
  does not catch this, because `VStack` is a struct too — a control has to
  exercise the same *shape* as the thing that might be missed, not just the
  same *string*.

  `Grid`, `ControlGroup`, `GroupBox` and `LazyVGrid` landed **2026-09-08** as
  pure composition — `Views/Grid.swift`, `Views/ControlGroup.swift`,
  `Views/GroupBox.swift`, and `LazyVGrid` in ~~`Views/LazyStacks.swift`~~
  **`Views/LazyVGrid.swift:97`**, its own file. (`parity-gaps-survey.md` was
  corrected on the same point; this copy was not, which is the cost of writing
  a file path twice.) `ColorPicker` landed **2026-09-08** in `e6165e8a` at
  `Views/ColorPicker.swift:39`. That is ~~**15 of 16**~~ **16 of 17**, measured
  by running the loop on 2026-09-09; BOTH halves of the fraction moved that day,
  for two unrelated reasons — `ScrollViewReader` landed, and `LazyHGrid` was
  added to a list it had never been on.

  ~~**15 of 17**~~ was written here first, by counting the names by hand while
  the regeneration command sat four lines above. The loop says 16. Recorded
  rather than quietly corrected, because this row's entire history is one of
  hand-derived numbers being wrong, and the fix has always been the same one:
  **run the loop, do not count the list.**

  `LazyHGrid` was NEVER IN THE LOOP. Added 2026-09-09, and the number it
  produces is worse than it would otherwise be. The list of sixteen was assembled by
  hand, `LazyHGrid` was not on it, and so every reading of this row since
  2026-09-01 — including "15 of 16 present", written the same day this was
  found — reported a survey that had not looked. Nothing was wrong with the
  loop; the loop answered exactly what it was asked. **A denominator chosen by
  hand is a claim about coverage, and it ages like any other claim.** The
  paragraph below warns against growing the denominator to flatter the
  fraction; this is the same edit in the honest direction, and it is the reason
  that warning cannot be read as "never touch the list".

  `GridRow` (`Views/Grid.swift:124`) and `GridItem` (`Views/LazyVGrid.swift:33`)
  shipped with them ~~and the `GridCellsProviding` helper~~ — **that third name
  does not exist. Measured 2026-09-09: `grep -rn GridCellsProviding Sources/`
  → 0.** `parity-gaps-survey.md` recorded its disappearance in `dea9ccff` and
  carries the same regeneration command; this line was never updated to match,
  so one document has said for over a week that a type exists while another
  documents that it does not. Neither is wrong about the code — one of them is
  simply older, and nothing marks which.
  (`Views/GridItem.swift` is gone too; `GridItem` lives in `LazyVGrid.swift`.)
  These are deliberately **not** added to the name list — growing the denominator
  to flatter the fraction is the exact move that produced the wrong number
  above. Adding a name that is ABSENT is the opposite move and is always
  allowed.

  Two remain, and they are not the same kind of work:

  - `ScrollViewReader` — **done 2026-09-09**, and it was the one that is not
    composition: it needed a new `BackendFeatures` requirement on all five
    backends (`ScrollContainers` had no programmatic scroll at all). Driven and
    verified on Win-gtk4 by `actions/win/P34-scroll-to-row-50.actions`.
  - `LazyHGrid` — still absent. It IS pure composition, and the design is below.

  Re-derive the whole table with the loop above before quoting any of it.

#### `LazyHGrid`: the transpose of `LazyVGrid` / `LazyVGrid` 的轉置

  **Upstream `issues.csv` row 176** ("Alternatives for SwiftUI's Grid,
  LazyVGrid, and LazyHGrid", 2025-06-03, `unaddressed`) covers all three; two of
  the three are now done, so this closes the last of it.

  `Sources/SwiftCrossUI/Views/LazyVGrid.swift` is 506 lines and is the template.
  The work is a transpose, not a new design:

  | `LazyVGrid` | `LazyHGrid` |
  | --- | --- |
  | `init(columns: [GridItem], ...)` | `init(rows: [GridItem], ...)` |
  | `resolve(columns:proposedWidth:)` | `resolve(rows:proposedHeight:)` |
  | fills a row, wraps downward | fills a column, wraps rightward |
  | `GridItem.alignment: HorizontalAlignment?` | must be `VerticalAlignment?` |

  `GridItem` itself is reused unchanged in everything except that last row —
  `.fixed`, `.flexible(minimum:maximum:)` and `.adaptive(minimum:maximum:)`
  all mean the same thing rotated 90°, and `spacing: Int?` is unaffected.

  **The `alignment` type is the one real decision, and SwiftUI made it already.**
  SwiftUI's `GridItem.alignment` is `Alignment?` — the two-axis type — not
  `HorizontalAlignment?`, precisely so that one `GridItem` serves both grids.
  Ours is `HorizontalAlignment?`, so `LazyHGrid` cannot use it as it stands.
  Three options, in the order they should be considered:

  1. **Widen `GridItem.alignment` to `Alignment?`**, matching SwiftUI. Source-
     breaking for anyone passing `.leading`, which today is P48 and P51 in this
     tree and nothing else. This is the SwiftUI-shaped answer.
  2. A separate `HGridItem` — no source break, but it is a second type SwiftUI
     does not have, and `#34 API shapes` exists to remove exactly those.
  3. Ignore `alignment` in `LazyHGrid` and document the divergence — cheapest,
     and the CLAUDE.md rule at the top of this repository rules it out.

  **Verification, and it must be a running one.** `testapp/P34.swift` already
  says on screen `Still missing: LazyHGrid` — that line is the assertion, and it
  is the last name left in a list that was once five. When this lands, P34's text
  changes and every coordinate in `actions/win/P34-*.actions` is invalidated by the
  same mechanism recorded in those files' headers. Re-run them; do not re-reason
  about them.

  **上游 `issues.csv` 第 176 列**(「Alternatives for SwiftUI's Grid, LazyVGrid, and LazyHGrid」,
  2025-06-03,`unaddressed`)涵蓋三者;其中兩者現已完成,因此這一項會把它結掉。

  `Sources/SwiftCrossUI/Views/LazyVGrid.swift` 有 506 行,即為樣板。這件工作是**轉置**,不是新設計:
  `columns:` → `rows:`、`resolve(columns:proposedWidth:)` → `resolve(rows:proposedHeight:)`、
  「填滿一列後向下換行」→「填滿一行後向右換列」、`GridItem.alignment` 由
  `HorizontalAlignment?` 改為 `VerticalAlignment?`。

  `GridItem` 本身除最後一項外原封不動地沿用——`.fixed`、`.flexible(minimum:maximum:)` 與
  `.adaptive(minimum:maximum:)` 旋轉 90° 後意義相同,`spacing: Int?` 不受影響。

  **`alignment` 的型別是唯一真正的決定,而 SwiftUI 早已做過。** SwiftUI 的 `GridItem.alignment` 是
  `Alignment?`——雙軸型別——而非 `HorizontalAlignment?`,正是為了讓同一個 `GridItem` 同時服務兩種
  grid。本專案的是 `HorizontalAlignment?`,因此 `LazyHGrid` 無法照現狀使用它。三個選項,依應考慮的
  順序:(1) **把 `GridItem.alignment` 放寬為 `Alignment?`**,與 SwiftUI 一致;對傳入 `.leading` 的
  程式碼是破壞性變更,而在本樹中那只有 P48 與 P51,別無其他——這是符合 SwiftUI 形狀的答案。
  (2) 另立 `HGridItem`,不破壞既有程式碼,但那是一個 SwiftUI 沒有的第二型別,而 `#34 API shapes`
  的存在正是為了消除這一類東西。(3) 在 `LazyHGrid` 中忽略 `alignment` 並記錄此分歧——最便宜,而本
  倉庫頂層的 CLAUDE.md 規則排除了它。

  **驗證,而且必須是「跑得動」的驗證。** `testapp/P34.swift` 畫面上已經寫著
  `Still missing: LazyHGrid`——那一行就是斷言,也是一份原本有五個名字的清單裡僅存的最後一個。
  這一項落地時,P34 的文字會改變,而 `actions/win/P34-*.actions` 中的每一個座標都會因為那些檔案標頭
  所記載的同一個機制而失效。**請重跑它們,不要重新推理它們。**

**A behavioural divergence, found 2026-09-01 and not visible in the table
above.** `overlay` exists on both sides, so the inventory calls it present, and
it does something different:

`OverlayModifier.computeLayout` returns
`max(contentSize, overlaySize)` on both axes, so **an overlay can grow its
host**. SwiftUI's cannot — the host keeps its own size and the overlay is
positioned within it. Code that compiles unchanged therefore lays out
differently, which is worse than a name that is simply missing: nothing points
at it.

It has already cost a working app. Wrapping a `NavigationSplitView` pane —
a `VStack` holding a greedy `Spacer` — in an overlay so a `GeometryReader` could
measure the pane made P16 stop producing a window at all. The same shape over a
`List`, whose size is its own, is fine and is what P7 uses. The split view
probes its panes at a proposed width of 0 to find their minimums, so anything
that changes what a pane answers changes the whole layout.

**存在但行為不同的一例，2026-09-01 發現，且上表看不出來。** `overlay` 兩邊都有，所以盤點會把它算成
「存在」，而它做的事並不相同：`OverlayModifier.computeLayout` 在兩個軸向都回傳
`max(contentSize, overlaySize)`，因此 **overlay 有可能撐大它的宿主**；SwiftUI 的不會——宿主保有
自己的尺寸，overlay 只是被定位於其中。於是「原封不動就能編譯」的程式碼會排出不同的版面，而那比
「某個名稱不存在」更糟：沒有任何東西會指出它。

它已經讓一個可運作的 app 失效過：為了讓 `GeometryReader` 能量到窗格，把 `NavigationSplitView` 的
一個窗格（內含貪婪 `Spacer` 的 `VStack`）包進 overlay，結果 P16 完全不再產生視窗。同樣的形狀套在
尺寸由自己決定的 `List` 上則沒問題，那正是 P7 的用法。分割視圖會以「提議寬度 0」探詢各窗格以求出
最小值，因此任何改變窗格回答的東西，都會改變整個版面。

**A second behavioural divergence, and this one has two independent
witnesses.** `List` is not greedy vertically. Measured 2026-09-01 in P7's
`#556` split view, whose panes are pinned to `.frame(width: 420, height: 180)`:
a `List` of five rows fills its 200 of width but answers **140** for height,
which is five rows at a 28px pitch, and the framework then centres it.

SwiftUI's `List` fills its container on both axes. The reason this is filed
under parity rather than under GtkBackend is that **AppKitBackend answers 140
too** — two backends written independently, giving the same number, puts the
behaviour in the shared layout code. Neither backend can be blamed and neither
can fix it alone.

Not to be confused with #556, which is about the pane *ratio* and stands
settled: the sidebar really is 200 of 420.

**第二筆行為性差異，而且有兩個彼此獨立的見證。** `List` 在垂直方向不貪婪。2026-09-01 於 P7 的
`#556` split view 中量得——該處窗格被固定在 `.frame(width: 420, height: 180)`：一個五列的 `List`
填滿了 200 的寬度，高度卻回答 **140**，也就是五列乘以 28px 的列距，框架隨後將它置中。

SwiftUI 的 `List` 兩個軸向都會填滿容器。此事歸在 parity 而非 GtkBackend 之下，理由是
**AppKitBackend 同樣回答 140**——兩個各自獨立撰寫的 backend 給出相同數字，就把該行為定位在共用的
版面程式碼。兩個 backend 都不該被歸咎，也都無法獨力修正。

不要與 #556 混淆：後者關乎窗格**比例**，且結論維持成立——側欄確實是 420 中的 200。

**API shapes cannot be measured this way.** A `grep` finds a type whose
initialiser has the wrong label just as readily as one that matches, so that row
is absent from the table on purpose. Settling it means compiling SwiftUI
snippets against this package, which is the audit below.

以上為 2026-09-01 以 grep 盤點的結果，回答的是「某個型別或修飾符**是否存在**」，而非「它的行為是否
與 SwiftUI 相同」。三件原本的分類清單看不出來的事：**焦點與無障礙並非部分支援，而是完全不存在**
（其餘每一列的左欄都有東西，只有這一列全空，因此它是唯一連「表達意圖」都做不到的領域）；
**放置目標不是手勢**（P25 的拖放是 `BackendFeatures.DragAndDrop` 且可運作，而「在應用程式**內**
拖曳」的 `DragGesture` 並不存在，兩者在檢查表上看起來是同一項功能，卻不共用任何程式碼）；
以及**樣式 protocol 已經有可照抄的形狀**（四個已存在並已改為 SwiftUI 形式，缺的五個是同一份工作的
重複，其中兩個另有各自的阻礙）。

**API 形狀無法用這種方式量測**：`grep` 找得到「初始化器標籤不對」的型別，就跟找得到正確的一樣容易，
因此該列刻意不列入上表。要了結它，必須拿 SwiftUI 的程式碼片段對本套件編譯——也就是下方那份稽核。

### API shapes: audited 2026-08-27, all ten claims still stand

Re-checked against the code rather than trusted, because several claims of this
kind in this project have gone stale (`.wheel` was skipped for a reason that was
wrong; `ToggleStyle` was reported absent when it had ten references). These did
not: every one is still true.

| # | claim | state |
|---|---|---|
| 1 | `Picker` has only `init(of:selection:)`, selection must be Optional, no label, no `.tag()` | still true |
| 2 | `Button` is label-String only; ~~no `ButtonRole` anywhere~~ | **HALF FALSE, re-derived 2026-09-09.** `ButtonRole` is at `Values/ButtonRole.swift`, `Button` takes `role:` (`Views/Button.swift:20`), and `EnvironmentValues` carries it. The String-label half stands |
| 3 | `Text` is String only; no LocalizedStringKey, markdown, `+`, underline/strikethrough/kerning | **half true, 2026-09-09.** `.textCase` EXISTS (`Modifiers/Style/TextCaseModifier.swift`) and has been struck from the list; the rest stand |
| 4 | ~~`Image` has no `systemName:`~~ and no bundle asset init | **HALF FALSE, 2026-09-09.** `public init(systemName: String)` is at `Views/Image.swift:62` and takes both SF Symbols names and this toolkit's own. The bundle-asset half stands |
| 5 | all six `List` inits require `selection:` and `Data.Index == Int`; ~~no `Section`~~, no `.onDelete`, `.onMove`, `.swipeActions`, `.listRow*` | **half true, 2026-09-09.** `Views/Section.swift` exists; the four row modifiers stand |
| 6 | `Table` has no selection, sortOrder or column width | still true, re-checked 2026-09-09 |
| 7 | `TextField` lacks `axis:`, `prompt:`, `value:format:`~~, `.textFieldStyle`~~ | **half false, 2026-09-09.** `.textFieldStyle` exists on all five backends -- that is task #31, closed. The other three stand |
| 8 | `Slider` lacks label, step, onEditingChanged | still true |
| 9 | `GeometryProxy` has only `size` | still true |
| 10 | `padding`/`cornerRadius`/stack `spacing`/`Spacer(minLength:)` are Int while `frame` is Double | still true |

**Order to take them in.** 2 first — ~~a `Button(action:label:)` plus a role that
backends may ignore~~ **just the `Button(action:label:)` trailing closure now:
the role landed, so half of item 2 is done and this sentence was describing work
that no longer exists.** Not 9, and not 10; both look cheap and are not, which is
recorded below because "cheapest first" is exactly the judgement that gets made
from a list without reading the code.

**THIS PARAGRAPH WAS CORRECTED WHILE THE ROWS ABOVE IT WERE NOT**, and that is
worth more than either correction. Someone re-derived the ORDER — "not 9, and
not 10" is right, and matches what a re-check on 2026-09-09 found independently
— and left every row saying "still true". Four of them were false by then.
`parity-gaps-survey.md` had already been corrected for three of the four, with
file and line, so the tree contained a right answer and a wrong answer to the
same question, in two files, with nothing marking which was older.

Same shape as `GridCellsProviding` earlier the same day. **When you correct a
claim, grep for it: the copy you are looking at is rarely the only one.**

**上方那些列沒有被更正,而這一段被更正了**,而這件事本身比任何一項更正都更值得記。有人重新推導了
**順序**(「不是 9、也不是 10」是對的,且與 2026-09-09 的獨立重查結果一致),卻讓每一列都停在
「still true」——而其中四列在那時已經是假的。`parity-gaps-survey.md` 對其中三項早已更正、且附上檔案
與行號,於是**這棵樹裡對同一個問題同時存在正確答案與錯誤答案,分在兩個檔案,而沒有任何東西標示
哪一個比較舊**。

與同一天稍早的 `GridCellsProviding` 是同一種形狀。**更正一項主張時,請 grep 它:你眼前這一份,很少是
唯一的一份。**

**9 is not fields on a struct.** `frame(in:)` needs three things that do not
exist. There is no `CoordinateSpace` type anywhere — 0 hits across `Sources/`.
The proxy is built in `GeometryReader.computeLayout` from the **proposed size**,
before the view has been placed, so no position is available to make `.global`
mean anything; `.local` would be the only honest answer and a `frame(in:)` that
silently gives local coordinates for a global request is worse than not having
it. And `safeAreaInsets` has no route to the view layer: safe area exists only
inside AndroidBackend and UIKitBackend, which apply it to the window themselves
and never surface it. Doing 9 properly means a coordinate-space registry
resolved after placement, which is a design, not an addition.

**9 並非只是在 struct 上補欄位。** `frame(in:)` 需要三樣並不存在的東西。整個 `Sources/` 裡沒有任何
`CoordinateSpace` 型別——0 次命中。該 proxy 是在 `GeometryReader.computeLayout` 中，由**被提議的
尺寸**建立的，此時 view 尚未被放置，因此沒有任何位置資訊能讓 `.global` 具有意義；`.local` 會是唯一
誠實的答案，而一個「對 global 請求默默回傳 local 座標」的 `frame(in:)`，比沒有它更糟。至於
`safeAreaInsets`，它沒有通往 view 層的路徑：安全區域只存在於 AndroidBackend 與 UIKitBackend 之內，
由它們自行套用到視窗上，從未向外揭露。要把第 9 項做對，意味著一套「在放置之後才解析」的座標空間
註冊機制——那是一項設計，而非一項增補。

**10 is NOT the mechanical one it looks like, and that is worth stating before
someone starts it.** `frame` migrated cleanly because layout sizes are already
`Double` end to end and only round at the widget boundary through
`LayoutSystem.roundSize`. Padding does not have that property: `EdgeInsets` is a
**public struct whose four fields are `Int`**, and `padding` feeds them into the
layout as `Double(insets.leading + insets.trailing)`. So adding a `Double`
overload that rounds immediately would accept fractional padding and silently
discard it — the API would claim something it does not do, which is the exact
failure this project keeps cataloguing.

Real fractional padding means changing `EdgeInsets` to `Double`, which is a
source-breaking change to a public type, and letting the fraction survive until
`setPosition`/`setSize`, which take `SIMD2<Int>`. Feasible, and a different size
of job from adding an overload. The pattern to copy either way is
`FrameModifier`'s: `@available(*, deprecated, renamed:)` plus
`@_disfavoredOverload` on the Int version, forwarding to the Double one, which
also keeps a bare `.padding()` unambiguous.

### API 形狀：2026-08-27 稽核，十項主張全部仍然成立

此處是對照程式碼重新查證，而非直接採信——因為本專案這一類主張已經有數次過時（`.wheel` 當初被略過
的理由是錯的；`ToggleStyle` 曾被回報為不存在，實際上有十處引用）。這一批則沒有：每一項都仍然成立
（明細見上表）。

**處理順序。** 先做第 9 項：`GeometryProxy` 只需從 `GeometryReader` 補上欄位，完全不需要動 backend。
其次是第 2 項，需要 `Button(action:label:)` 與一個 backend 可忽略的 role。

**第 10 項並不是它看起來的那種機械式工作，這一點必須在有人動手之前講明。** `frame` 能乾淨遷移，是
因為版面尺寸本來就全程是 `Double`，只在 widget 邊界透過 `LayoutSystem.roundSize` 取整。padding 沒有
這個性質：`EdgeInsets` 是一個**四個欄位皆為 `Int` 的公開 struct**，而 `padding` 是以
`Double(insets.leading + insets.trailing)` 餵進版面。因此若加上一個「立即取整」的 `Double` 多載，
等於接受了小數 padding 再默默丟棄它——API 宣稱了它做不到的事，而那正是本專案一再編錄的失敗樣態。

真正的小數 padding 意味著把 `EdgeInsets` 改為 `Double`，那是對公開型別的破壞性變更，並讓小數一路
存活到接受 `SIMD2<Int>` 的 `setPosition`／`setSize` 為止。可行，但與「加一個多載」是不同量級的工作。
無論走哪條路，要照抄的樣板都是 `FrameModifier`：在 Int 版本加上
`@available(*, deprecated, renamed:)` 與 `@_disfavoredOverload` 並轉呼叫 Double 版本——這同時也讓
不帶引數的 `.padding()` 不致產生歧義。

Working order agreed 2026-08-27: protocol level first, then GtkBackend for
WSL/Windows; AppKit, UIKit and Android are done on the Mac side. So each
item lands as a `BackendFeatures` protocol plus one implementation, and the
other backends follow separately.

### Compositing effects: done 2026-08-27 (opacity, blur, colour adjustment)

`BackendFeatures.VisualEffects` plus `VisualEffect`, and the seven modifiers
SwiftUI names: `.opacity`, `.blur(radius:)`, `.saturation`, `.brightness`,
`.contrast`, `.grayscale`, `.hueRotation`. P39 is the app.

**One value, not one method per effect.** Every backend has to turn the
combination into a single thing -- GTK into one CSS `filter`, AppKit into one
`CIFilter` chain -- so recombining them per backend would be the same work done
six times. Composition comes from nesting containers, which is why
`.opacity(0.5).opacity(0.5)` is 0.25 without anything multiplying it.

**GtkBackend does all seven**, verified against an identity control in the same
window. Opacity goes through `gtk_widget_set_opacity` rather than CSS `opacity`,
because the widget property composites the subtree as a group the way SwiftUI
does, while the CSS property is inherited per child and lets two overlapping
half-transparent children show through each other.

**WinUIBackend does opacity only, and says so**, via `logger.warning` naming the
fields it dropped. Conforming with a partial implementation was deliberate:
`@CastBackend` turns a *missing* conformance into `fatalError`, so declining
would abort every app calling `.opacity(_:)` on the default Windows backend
rather than render it un-blurred. The rest needs a `Microsoft.UI.Composition`
effect graph.

**Superseded 2026-09-02: WinUIBackend now does all seven.** The paragraph above
is kept, not deleted, because it was a correct reading of the binary of its date
and is what a plausible-but-now-false verification looks like; the code changed,
the measurement did not. `WinUIBackend+VisualEffects.swift` builds a real Win2D
effect graph -- `Win2DEffectGraph` -- with `GaussianBlurEffect` for blur,
`ColorMatrixEffect` for saturation and brightness, `ContrastEffect`,
`GrayscaleEffect` and `HueRotationEffect`; opacity stays a `needsOnlyOpacity`
fast path that skips the graph entirely. `Microsoft.Graphics.Canvas.dll` ships
in `testapp/output/`. It is Win2D, not the `Microsoft.UI.Composition` graph the
old paragraph predicted. Verified 2026-09-02: `applied=8 failed=0 total=8`,
regenerate with `cd testapp/output && SCUI_DEBUG_VISUAL_EFFECTS=1
./P39-WinUI.exe` and read `winui-visual-effects-debug.log`. Verified 2026-09-02
at pixel level from a wincap screenshot, mean HSV saturation per cell:
saturation 0 → 0.000, saturation 0.5 → 0.515, control (=1) → 0.818,
saturation 2.5 → 0.992 — a monotonic ladder, which the earlier all-zeros result
could not have produced. One thing WAS genuinely broken until 2026-09-02:
`saturation 2.5` failed with `0x80070057` `E_INVALIDARG`, because Win2D's
`SaturationEffect` cannot oversaturate; it was switched to `ColorMatrixEffect`.

**2026-09-02 起已被取代：WinUIBackend 現在七項全部實作。** 上一段刻意保留而不刪除，因為它在當時
確實是對該版 binary 的正確判讀，正是「看似合理但如今已為假」的查證長什麼樣子；改變的是程式碼，
不是量測方法。`WinUIBackend+VisualEffects.swift` 已建立真正的 Win2D effect graph——
`Win2DEffectGraph`——blur 用 `GaussianBlurEffect`，saturation 與 brightness 用
`ColorMatrixEffect`，另有 `ContrastEffect`、`GrayscaleEffect`、`HueRotationEffect`；opacity 則保留
為 `needsOnlyOpacity` 快速路徑，完全跳過 effect graph。`Microsoft.Graphics.Canvas.dll` 隨
`testapp/output/` 一起出貨。用的是 Win2D，而非舊段落所預測的 `Microsoft.UI.Composition` graph。
2026-09-02 驗證：`applied=8 failed=0 total=8`，重跑指令為
`cd testapp/output && SCUI_DEBUG_VISUAL_EFFECTS=1 ./P39-WinUI.exe`，再讀
`winui-visual-effects-debug.log`。2026-09-02 亦以 wincap 截圖做像素層級驗證，各 cell 的
mean HSV saturation：saturation 0 → 0.000、saturation 0.5 → 0.515、control（=1）→ 0.818、
saturation 2.5 → 0.992——一條單調遞增的階梯，先前那組全為 0 的結果不可能產生它。在 2026-09-02
之前確實有一項是真的壞的：`saturation 2.5` 會以 `0x80070057` `E_INVALIDARG` 失敗，因為 Win2D 的
`SaturationEffect` 無法過飽和；已改用 `ColorMatrixEffect`。

`.border(_:width:)` and `.hidden()` are done too, 2026-08-27, and needed **no
backend protocol at all**. A border is an overlaid stroked `Rectangle`, inset by
half the stroke width so the line falls inside the bounds rather than half
outside where a clipping ancestor would eat it; `.hidden()` is
`.opacity(0).allowsHitTesting(false)`, the second half being the one that is
easy to forget — an invisible view that still swallows clicks is worse than
either a visible or an absent one. Adding a protocol for either would have given
six backends a method to implement for something they can all already express.

Still open in this area, all still with no protocol: `.shadow` (needs a `Shadow`
value type), `.blendMode`, `.position` and `.zIndex`. Also absent:
`.clipShape`, `.mask`, `.compositingGroup`, `.drawingGroup`.

**~~AppKitBackend implements neither family. The `fatalError` is fixed; the
conformances are still missing.~~ Superseded 2026-09-02: AppKitBackend
implements both families now, and so does UIKitBackend. See the end of this
section for what each does and what was measured.** Both modifiers degraded
first -- 2026-09-01, see below.
Measured 2026-09-01 on the Mac: P30 and P39 abort at launch with
`VisualEffectModifier.swift:89: Fatal error: 'AppKitBackend' does not implement
'BackendFeatures.VisualEffects'`, and P40 with the same shape from
`GeometricEffectModifier.swift:168` for `GeometricEffects`. Three of the
forty-two test apps have no window on macOS at all, which is how this was
found -- `measure_macos.zsh` reported "no window owned by P30 after 20s".

The missing conformances are expected; a `fatalError` for a missing optional
feature is the part worth arguing about. Every other unsupported thing in this
tree degrades and says so -- `datePickerStyle(_:)` downgrades an unsupported
style to `.automatic`, and the geometric-effects section below argues at length
for declining to render rather than rendering wrongly. Both of those leave a
running app. This aborts the process, so a view used anywhere in an app takes
the whole app down on a backend that has not implemented it yet, and the app
cannot fall back to anything because it never gets to run.

**AppKitBackend 兩個系列都未實作，而其退路是 `fatalError`。** 2026-09-01 於 Mac 上量測：P30 與
P39 在啟動時即中止，訊息為 `VisualEffectModifier.swift:89: Fatal error: 'AppKitBackend' does
not implement 'BackendFeatures.VisualEffects'`，而 P40 則是來自
`GeometricEffectModifier.swift:168`、針對 `GeometricEffects` 的同樣形狀。四十二支測試 app 中有
三支在 macOS 上根本沒有視窗，而這正是它被發現的方式——`measure_macos.zsh` 回報
「no window owned by P30 after 20s」。

**Fixed 2026-09-01.** `VisualEffectModifier` and `GeometricEffectModifier` no
longer go through `@CastBackend` for the unsupported case. They warn once and
return the child's widget unwrapped, so the view renders plainly and the app
runs. Verified on the Mac: all three apps now open a window --
P30 860x648, P39 860x648, P40 900x697 -- and each prints
`AppKitBackend doesn't support visual effects; showing the view unmodified`
or the geometric equivalent.

The macro is unchanged. Its `fatalError` is right where there is no fallback,
which GtkBackend's WebView and AngularGradient both rely on; only the two
modifiers that have somewhere to fall back to were changed.

~~Still open: AppKitBackend implements neither conformance. Degrading means P30,
P39 and P40 show unmodified views, which is a truthful result rather than a
correct one.~~ **Closed 2026-09-02.** The sentence is kept rather than deleted
because it names the exact difference the fix had to close: a truthful result is
not a correct one.

**已於 2026-09-01 修復。** `VisualEffectModifier` 與 `GeometricEffectModifier` 在不支援的情況下
不再經由 `@CastBackend`。它們會警告一次，並回傳未經包裝的子 widget，因此 view 平實地算繪，
app 也能執行。已在 Mac 上驗證：三支 app 現在都會開出視窗——P30 860x648、P39 860x648、
P40 900x697——並各自印出
`AppKitBackend doesn't support visual effects; showing the view unmodified`
或幾何效果的對應訊息。

macro 未做更動。在沒有退路之處，它的 `fatalError` 是對的，而 GtkBackend 的 WebView 與
AngularGradient 都倚賴這一點；只有那兩個確實有退路可走的 modifier 被改動。

~~仍未解決：AppKitBackend 兩個 conformance 都未實作。降級意味著 P30、P39 與 P40 顯示的是未經修飾
的 view——那是一個誠實的結果，而不是一個正確的結果。~~ **已於 2026-09-02 關閉。** 這句話保留而不
刪除，因為它正好點名了那次修正必須關閉的差距：誠實的結果不等於正確的結果。

缺少 conformance 是預期之中的事；當時真正值得爭論的，是「對一個缺失的選用功能使用 `fatalError`」
這一點。這棵樹裡其他每一項不受支援的東西都會降級並說明——`datePickerStyle(_:)` 會把不支援的樣式
降級為 `.automatic`，而下方的 geometric-effects 一節更是長篇論證「寧可拒絕算繪，也不要算繪錯誤」。
那兩者都讓 app 繼續執行。這一個則會中止行程，因此只要 app 中任何一處用到該視圖，在尚未實作它的
backend 上就會拖垮整個 app，而 app 也無從退回任何替代方案，因為它根本沒有機會執行。

**Implemented 2026-09-02: `VisualEffects` on AppKitBackend and on
UIKitBackend.**

**AppKitBackend** is one `CIFilter` chain on a layer-backed container.
`CIColorControls` carries saturation, brightness and contrast together, because
that one filter takes all three; grayscale is a separate `CIColorMonochrome` so
it can land halfway and so it does not fight `.saturation`; hue is `CIHueAdjust`,
in radians. Opacity goes through `alphaValue` rather than through a filter or
`layer.opacity`, for the same reason GtkBackend uses `gtk_widget_set_opacity` --
it composites the subtree as a group, which is what SwiftUI's `.opacity` does.
`layerUsesCoreImageFilters` is set only when there is a filter to run; set
unconditionally it blanked every cell, the identity control included. Verified
against P39: all nine cells render and every effect is visibly distinct from the
control.

**UIKitBackend is not the same implementation, and the reason is a measurement
that is still true.** `CALayer.filters` does not composite on iOS. The property
exists in the headers on both platforms and only the AppKit compositor reads it,
and that was measured twice rather than looked up: on the iPhone 16 simulator,
`opacity 0.35` was visibly faded while `blur 3`, `saturation 2.5`,
`brightness 0.4`, `grayscale 1` and `hueRotation 120` came back pixel-identical
to the control. One of seven.

What was wrong was the conclusion drawn from that measurement -- *therefore six
effects have no path on iOS* -- and not the measurement itself. The route iOS
does offer is to apply the filters to a **rendering** of the subtree rather than
to the live layer: `CALayer.render(in:)` draws the child into a bitmap, the
`CIFilter` chain runs over the bitmap, and the result becomes the contents of a
layer laid over the child. The child is hidden with an **empty `CALayer` mask**
rather than with `alpha` or `isHidden`, because `UIView.hitTest` skips a view at
or below alpha 0.01 and both of those are stored on the layer, so there is no
way to set them for drawing only; a mask layer with no content is transparent
everywhere and hit testing does not know the difference. Measured on P39,
2026-09-02: all nine of its cells now differ from the control.

The cost is written into `Sources/UIKitBackend/UIKitBackend+VisualEffects.swift`
rather than left implicit. The visible pixels are a rendering taken at a moment,
refreshed whenever the container lays out -- which is every time the view graph
writes a size or a position, so a state change inside a filtered container does
reach the screen -- but an animation driven by Core Animation rather than by the
view graph would freeze at whatever frame the last layout caught. `opacity` does
not take this path and stays live.

**"This platform has no API for this" survived a real measurement here and was
still wrong.** That is the part worth carrying rather than the fix;
`bugs/bug-UIkit.md` keeps it.

**Still stale in the source tree, and not fixed by this document:**
`Sources/UIKitBackend/UIKitBackend+GeometricEffects.swift` carries a doc comment
saying `VisualEffects` is deliberately not implemented on iOS, with the
`CALayer.filters` reasoning. It was true when written and is not now.

**2026-09-02 實作：AppKitBackend 與 UIKitBackend 的 `VisualEffects`。**

**AppKitBackend** 是一條套在 layer-backed container 上的 `CIFilter` 鏈。`CIColorControls` 一次
承載 saturation、brightness 與 contrast，因為該 filter 三者都收；grayscale 另用
`CIColorMonochrome`，如此它能停在中途，也不會與 `.saturation` 互相打架；hue 則是以弧度為單位的
`CIHueAdjust`。opacity 走 `alphaValue`，而非 filter 或 `layer.opacity`——理由與 GtkBackend 使用
`gtk_widget_set_opacity` 相同：它把子樹當作一組來合成，那正是 SwiftUI 的 `.opacity` 的語意。
`layerUsesCoreImageFilters` 只在確實有 filter 要跑時才設定；無條件設定會讓每一格都變空白，連
identity 對照格也不例外。已對 P39 驗證：九格全部算繪，且每一種效果都與對照格有可見差異。

**UIKitBackend 不是同一份實作，而理由是一項至今仍然為真的量測。** `CALayer.filters` 在 iOS 上
不參與合成。該屬性在兩個平台的標頭中都存在，但只有 AppKit 的合成器會讀取它；而這是量出來的、
量了兩次，不是查來的：在 iPhone 16 模擬器上，`opacity 0.35` 明顯變淡，而 `blur 3`、
`saturation 2.5`、`brightness 0.4`、`grayscale 1` 與 `hueRotation 120` 與對照格逐像素相同。
七項中只有一項有效。

錯的是由該量測所推出的結論——*因此 iOS 上有六項效果無路可走*——而不是量測本身。iOS 確實提供的
路徑，是把 filter 套用在子樹的**算繪結果**上，而非套用在活的 layer 上：`CALayer.render(in:)` 把
子元件畫進一張點陣圖，`CIFilter` 鏈在該點陣圖上執行，結果成為一個覆蓋在子元件之上的 layer 的
內容。子元件則以一個**空的 `CALayer` mask** 隱藏，而非使用 `alpha` 或 `isHidden`，因為
`UIView.hitTest` 會跳過 alpha 小於等於 0.01 的 view，而那兩者都儲存在 layer 上——沒有辦法只為
繪製而設定它們；一個沒有內容的 mask layer 處處透明，hit testing 察覺不到差別。2026-09-02 於 P39
量測：九格全部與對照格不同。

代價寫在 `Sources/UIKitBackend/UIKitBackend+VisualEffects.swift` 裡，而不是留給人猜。看得見的
像素是「某一刻的算繪結果」，會在容器每次排版時重新產生——而那是 view graph 每次寫入尺寸或位置
時都會發生的事，因此被過濾的容器內部若有狀態變更，確實會反映到畫面上——但若容器內有一個由
Core Animation 而非 view graph 驅動的動畫，它會凍結在最後一次排版所捕捉到的那一格。`opacity`
不走這條路，維持即時。

**「這個平台沒有對應的 API」在此處通過了一次真實的量測，卻依然是錯的。** 值得帶走的是這一點，
而不是那次修正本身；`bugs/bug-UIkit.md` 保存了它。

**原始碼樹中仍然過期、且本文件並未修正之處：**
`Sources/UIKitBackend/UIKitBackend+GeometricEffects.swift` 的 doc comment 仍寫著 iOS 上刻意不實作
`VisualEffects`，並附上 `CALayer.filters` 的理由。那在撰寫當時為真，如今不是。

### Geometric effects: done 2026-08-27, and GTK cannot render them

`BackendFeatures.GeometricEffects` plus `GeometricEffect`, and `.offset(x:y:)`,
`.rotationEffect(_:anchor:)`, `.scaleEffect(_:anchor:)` and
`.transformEffect(_:)`. P40 is the app. Separate from `VisualEffects` because
these change *where* pixels land rather than what they look like, which also
means they affect hit testing; a backend can support one family and not the
other, and GTK is exactly that case.

The anchor is resolved into an `AffineTransform` at commit time, where the
view's size is known, so a backend receives one matrix about the widget's origin
and never has to reproduce SwiftUI's anchor arithmetic.

**WinUIBackend renders them correctly** -- rotation, scale and offset all
verified in P40.

**AppKitBackend and UIKitBackend render them too, 2026-09-02.** AppKit's is a
`CATransform3D` and it needs two conversions, neither of which is optional: the
transform arrives in a top-left, y-down space; a `CALayer` under a non-flipped
`NSView` is bottom-left and y-up; and CoreAnimation applies a layer's transform
about `anchorPoint` rather than about the origin. Both derivations are written
out in the file. Verified against P40: offset moves right and down, rotation is
clockwise, and "rotate 30 centre" and "rotate 30 topLeading" differ -- which is
the signal that the anchor arithmetic is right, since a wrong one makes them
identical or throws the tile off screen.

UIKit's needs one conversion fewer, a UIKit layer already being top-left and
y-down, but the same anchor-point correction. Both containers pin their child on
all four edges, and that took two wrong guesses to find: the modifier's commit
sizes the container and nothing sizes what is inside it, so with no constraints
every cell was blank and the probe read `container=(0,0,200,109)` against
`child=(0,109,0,0)`. Invisible on GTK, where a container sizes its child, and
absent in the ordinary case, where the layout system owns both ends. Measured on
P40 on the iPhone 16 simulator, 2026-09-02: all seven cells render correctly.

**GtkBackend conforms and deliberately declines.** GTK 4 renders a transformed
widget as a flat rectangle of hotpink, `rgb(255, 105, 180)`, losing its content
completely; that is GSK's documented indicator for a render node it cannot
handle. Four things were ruled out before blaming the platform: the mechanism
(CSS `transform` and `gtk_fixed_set_child_transform` fail identically despite
being unrelated paths), the renderer (`GSK_RENDERER=cairo` and the GL renderer
agree), this backend's own code (a no-op control that built the container and
skipped only the transform call rendered every tile perfectly), and the content
(a bare `Text` goes hotpink too). Upgrading is not available: this is 4.22.4,
the current stable, and Windows and WSL are on the same version.

Declining beats applying it here. An untransformed view is legible and
clickable; a hotpink rectangle has lost everything. This is the one case so far
where "apply what you can and say so" loses to "apply nothing and say so".

Untested: whether Linux GTK behaves the same. Same version, so probably, but
nobody has run it -- the WSL box has no screenshot tool installed and the WSLg
window was not reachable from the Windows capture path.

---

## Needs another machine / 需要另一台機器

### Six items the Windows host had been tracking OUTSIDE this file — written down 2026-09-09

**These existed only in an uncommitted task list on the Windows host. They were never
a file, never committed, and could not be found by anyone else.** The Mac side
searched `todo.md`, all of `testapp/plan/`, and `matrix_coverage/` for the
numbers being quoted at them and correctly found nothing: a third numbering
scheme was being cited as if it were shared, and it never had been. Three
numbering spaces are in play and only two of them are real —
`testapp/plan/parity-gaps-survey.md`'s local numbers (up to 88) and upstream
GitHub issues. The third was ephemeral. It is written here so that it stops
being a private list, and the numbers are deliberately dropped: what identifies
an item is what it says, not an integer nobody else can resolve.

| Item | Who can verify it | Checked on the Mac, 2026-09-09 |
| --- | --- | --- |
| Swift 6 language mode: nine targets migrated; **AppKit and UIKit remain** | Mac | **done** — both are in `migratedToSwift6`, `Package.swift:861-862` |
| **AppKit and UIKit pin foreground colours**, so disabled controls stay bright | Mac | **done** — `resolvedForegroundColor` has 8 uses across the two backends |
| Design question: what `-GPU` should mean on macOS, including an external GPU | Mac | **open**, and it is a decision rather than an implementation |
| `.onHover` **kills the process** on AndroidBackend — `HoverGestures` has no conformance | Android device | **done** — `Sources/AndroidBackend/AndroidBackend+HoverGestures.swift` exists |
| UIKit is the **only** backend still suppressing `.popover`'s `onDismiss` | Mac/iOS | **done** — `UIKitBackend+Popover.swift:44` assigns `popover.onDismiss` |
| `.navigationTitle` **renders nothing** on UIKit and Android | Mac/iOS, Android | **done** — both toolbar files render it, and each says what it used to do instead |

**Five of the six were already done when this table was read on 2026-09-09**, and
the table's own warning is why they were checked rather than started: *"If an
entry is more than a couple of days old, check it against the code before
believing it."* A list of work is a claim about the code, and it drifts in the
one direction nobody notices -- towards describing work that no longer needs
doing. Only the `-GPU` question is still open, and it is a decision, not code.

**這六項當中有五項，在 2026-09-09 讀到這張表時就已經完成了**，而表格自身的警告正是「先查證、不要
直接開工」的理由：*「若某項條目已超過一兩天，請先對照程式碼再相信它。」* 一份工作清單是一項關於程式碼
的主張，而它會往「沒有人會注意到」的那個方向漂移——漂向描述「已經不需要做的工作」。此處只剩 `-GPU`
那個問題仍然開著，而它是一個決定，不是程式碼。

The foreground-colour one is the most actionable and needs no number to start:
grep AppKit and UIKit for a hardcoded `foregroundColor`, and compare against
what GtkBackend and WinUIBackend do now that task "Backend CSS should suggest a
default, not enforce it over the theme" has landed on both.

### 六項 Windows 主機一直在本檔**之外**追蹤的項目——2026-09-09 寫下

**它們只存在於 Windows 主機上一份未提交的任務清單中：從未成為檔案、從未提交，別人也無從尋獲。**
Mac 端搜遍了 `todo.md`、`testapp/plan/` 全部與 `matrix_coverage/`，尋找被引用的那些編號，而正確地一無所獲：
有第三套編號被當成共享編號在引用，但它從來就不是。同時存在三個編號空間，其中只有兩個是真實的——
`testapp/plan/parity-gaps-survey.md` 的本地編號（最大到 88）與上游 GitHub issue。第三套是易逝的。
此處寫下它們，正是為了讓它不再是一份私人清單；而編號被刻意捨棄：辨識一個項目的是它說了什麼，
不是一個別人無從解析的整數。

| 項目 | 誰能驗證 |
| --- | --- |
| Swift 6 語言模式：九個 target 已遷移，**AppKit 與 UIKit 仍待處理** | Mac |
| **AppKit 與 UIKit 把前景色寫死**，以致 disabled 的控制項仍然是亮的 | Mac |
| 設計問題：`-GPU` 在 macOS 上該是什麼意思，含外接 GPU | Mac |
| `.onHover` 在 AndroidBackend 上**會殺掉行程**——`HoverGestures` 沒有 conformance | Android 裝置 |
| UIKit 是**唯一**仍在抑制 `.popover` `onDismiss` 的 backend | Mac／iOS |
| `.navigationTitle` 在 UIKit 與 Android 上**什麼都不畫** | Mac／iOS、Android |

其中「前景色寫死」最可著手，且不需要任何編號即可開始：在 AppKit 與 UIKit 中 grep 寫死的
`foregroundColor`，並與 GtkBackend、WinUIBackend 現在的做法對照——「Backend CSS 應建議預設值，
而非凌駕主題」那一項在這兩個 backend 上都已落地。

### Six divergences from SwiftUI, measured 2026-09-08, assigned to the Mac side

Full tables with `file:line` for every claim are in
`testapp/plan/parity-gaps-survey.md`. Listed here because this file is the one
that gets read, and because four of the six **cannot be verified from the
Windows host** -- they are AppKit, UIKit or Android behaviour.

**The first four are silent: the code compiles, runs, and does something other
than what a SwiftUI author expects. No warning reaches the caller.** That is why
they are grouped as one job rather than filed as six unrelated defects.

1. **`sheet(onDismiss:)` never fires on programmatic dismissal, on all five
   backends.** SwiftUI runs `onDismiss:` however the presentation ended. Two
   backends suppress it with a named flag (`WinUIBackend+Sheets.swift:16`,
   `UIKitBackend+Sheet.swift:232`); **three suppress it structurally**, with no
   flag to find -- AppKit's `endSheet`, GTK's `destroy()`, and Android's Kotlin
   overriding only `onCancel`. Grepping for the flag finds two backends and
   misses three that are equally wrong. Separately, the three backends that
   support nesting at all -- AppKit, GTK and WinUI -- *do* call `onDismiss` for
   the **children** of a dismissed sheet (`AppKitBackend+Sheet.swift:98`,
   `GtkBackend.swift:4700`, `WinUIBackend+Sheets.swift:170`), so a nested-sheet
   test passes while the sheet you actually dismissed stays silent. Note WinUI
   is in both sets -- named flag *and* nested call -- so "flagless" is not the
   line that divides them; UIKit and Android simply have no nested sheets
   (`grep -rc nestedSheet Sources/UIKitBackend Sources/AndroidBackend` -> 0).
   **Done on all five 2026-10-20.** GTK and WinUI in c1138e51 (2026-09-08); AppKit (`dismissSheet` runs the sheet's own onDismiss once after `endSheet`), UIKit (the flag removed; it runs once when the sheet is really being dismissed) and Android (`onDismiss` overridden instead of `onCancel`, configuration changes excluded) today. Measured with `*/P49-close-the-cover.actions` on AppKit, UIKit, Android and GTK (macOS): cover 1/1 and sheet dismissals 2 (Close once, Escape or a swipe once). Before: AppKit cover 0; UIKit cover 0 and sheet 1; Android no cover dismissal. Kept below as the record.
2. **`.navigationTitle` renders nothing on UIKit and Android.** It writes the OS
   window title; those two have no visible one. An iOS app loses every screen
   title, silently. Verified working on Win-gtk4 (`gtk4-P50-20260908-082937.png`).
   **Done:** 5798e1fa (2026-09-09) draws `.navigationTitle` on iOS and Android (the table above says done too). Kept below as the record.
3. ~~**`@Environment(Model.self)` compiles but never redraws.**~~ **Fixed here,
   2026-09-08, run on Win-gtk4.** It was only a `DynamicProperty` -- it read, it
   did not observe -- so it rendered once with correct data and stayed stale
   forever. Closed by making it observe: `Environment` now keeps its value in a
   class carried across updates and gains a *conditional*
   `ObservableProperty` conformance, `where Value: ObservableObject`
   (`Environment/Environment.swift`). Conditional because `ViewGraphNode` finds
   observable properties with a runtime cast, which honours it, so
   `@Environment(\.colorScheme)` still matches nothing and pays nothing.
   **The same commit fixes a second defect in the same eight lines**: the
   object lookup was `as!`, so a *missing* object was a force-cast of `nil` and
   the process died inside `update(with:previousValue:)`, before
   `wrappedValue`, with `Could not cast value of type
   'Swift.Optional<SwiftCrossUI.ObservableObject>' … ` and two hex addresses --
   naming neither `@Environment` nor the `.environmentObject(_:)` that was
   forgotten. It is now `as?`, and the read reports
   `no <Type> in the environment. A view declared '@Environment(<Type>.self)
   var …' and read it, but no ancestor view or scene ever called
   '.environmentObject(_:)' …`, through `logger.critical` before the trap so it
   reaches logcat on Android as well as stderr.
   Verified by running, not by compiling -- both defects compiled clean before
   and after. A scratch app read a globally-owned model out of the environment
   and mutated it at t+3s: before, body evaluations stopped at #11 and never saw
   the new value; after, `BODY #12 count = 1` lands immediately on the mutation.
   The model is deliberately **not** owned by an `@State` on the `App`, because
   that would make the App's own subscription refresh the whole scene graph and
   the bug would look fixed before it was.
4. ~~**`fullScreenCover` is a sheet with pinned options**, so on macOS, GTK and
   WinUI it appears inset rather than covering. The fix is sizing, in
   `SheetModifier`, not in any backend.~~

   **Kept, struck through, because it was false on the day it was written --
   not stale.** This entry is `557143fe` (2026-09-08 09:33). The sizing fix it
   asks for is `22e53afc` (2026-09-08 07:55), which is an **ancestor** of it,
   one hour thirty-eight minutes earlier:

   ```
   git show -s --format=%ci 22e53afc   # 2026-09-08 07:55:31 +0800
   git show -s --format=%ci 557143fe   # 2026-09-08 09:33:15 +0800
   git merge-base --is-ancestor 22e53afc 557143fe && printf 'ancestor\n'
   ```

   That is the part worth keeping. A document that decays can be caught by
   re-reading it; this one could not, because it was never true, and its age
   would never have made it suspect. The guard is to check the code **before
   writing a gap down**, not only before acting on one.

   What was right: **"a sheet with pinned options" is exact.**
   `FullScreenCoverModifier.swift:33` calls `sheet(isPresented:onDismiss:)` and
   pins five things at `:46-50`.

   What is already fixed: **the sizing half.** `22e53afc` added the second
   layout pass at `SheetModifier.swift:221-232`, gated on `fillsPresentation`
   (`:76`), which is true for `.large` and for `.fraction(>= 1)` (`:82`). The
   entry's own prescription was itself only half right: the proposal alone did
   nothing until `.frame(maxWidth: .infinity, maxHeight: .infinity)` was added
   at `FullScreenCoverModifier.swift:46`. A proposal is an **offer** -- a VStack
   takes its ideal size and leaves the rest, which is how the cover came out at
   431x128 inside a 780x620 window.

   What actually remains is **per-backend mechanism, not sizing**:

   | backend | mechanism | state |
   | --- | --- | --- |
   | Gtk | a separate undecorated top-level window (`Sheet: Gtk.Window`, `GtkBackend.swift:66`) | covers, but 782x583 measured against a 780x581 parent content area. The 2 points are the **unconditional** 1px border at `GtkBackend.swift:4726-4728`, which no detent turns off |
   | AppKit | `beginSheet` (`AppKitBackend+Sheet.swift:84`) | reported covering by screenshot on the Mac side, 2026-09-08; not re-verifiable from a Windows host |
   | WinUI | `ContentDialog` sized to the window | **never run.** It also silently drops `cornerRadius` (`WinUIBackend+Sheets.swift:103`) and `interactiveDismissDisabled` (`:107`) -- both are *named* parameters the body never reads, unlike `detents _:` and `dragIndicatorVisibility _:` beside them, which at least say so |
   | UIKit | `.pageSheet` (`UIKitBackend+Sheet.swift:10`) | cannot reach the top of the screen. On iOS 15 a `.fraction` detent degrades to `.medium()` (`:153`, `:164`) |
   | Android | a Material bottom sheet | `updateSheet` ignores detents outright, with a TODO at `AndroidBackend+Sheets.swift:49-51` |

   **This needs a human decision before anyone implements it.** The gap cannot
   be closed inside `FullScreenCoverModifier.swift`, because that file's
   founding premise -- no new backend requirement, each backend's own sheet is
   what appears (`:4-10`) -- is precisely what produces the three non-covering
   mechanisms. Closing it means either a new `BackendFeatures` requirement on
   all five backends, or accepting that `fullScreenCover` means "the platform's
   most covering presentation" rather than "covers". That is a scope call, not
   a bug fix.

The last two are not silent, and are cheaper:

5. **UIKit `popover.onDismiss` was the only backend gap** — **done**.
   `UIKitBackend+Popover.swift` now assigns `popover.onDismiss`; this paragraph
   is retained as historical context, not as an open task.
6. **`GridItem` fractional sizes were an API gap** — **implemented**.
   `GridItem.Size` and `EdgeInsets` now retain `Double` values through layout;
   remaining work is cross-platform build and screenshot verification, not
   changing either public type back to an integer.

**A correction that belongs with these, not buried.** While merging `dea9ccff`
the Windows side described the Mac side's "pass the anchor widget rather than an edge"
popover design as *aligning with SwiftUI*. That was wrong. SwiftUI has
`attachmentAnchor` and `arrowEdge`; this project has neither. The argument for that
design still stands -- a pinned edge would be honoured off the edge of the
monitor, and a popover nobody can see has shown nothing -- but it is a
deliberate divergence, not conformance, and it was recorded as the opposite.

### 六項與 SwiftUI 的分歧，2026-09-08 實測，交由 Mac 端處理

每一項主張的 `file:line` 完整表格在 `testapp/plan/parity-gaps-survey.md`。此處列出，
是因為這個檔案才是真正會被讀到的那一份，也因為六項中有四項**無法從 Windows 主機驗證**
——它們是 AppKit、UIKit 或 Android 的行為。

**前四項是靜默的：程式編得過、跑得動，然後做出與 SwiftUI 作者預期不同的事，而呼叫端收不到任何
警告。** 這正是把它們歸為同一件工作、而非六個不相干缺陷的原因。

1. **`sheet(onDismiss:)` 在五個 backend 上都不會於程式化關閉時觸發。** SwiftUI 是「無論
   presentation 以何種方式結束，`onDismiss:` 都會執行」。其中兩個 backend 以具名旗標壓制
   （`WinUIBackend+Sheets.swift:16`、`UIKitBackend+Sheet.swift:232`）；**另外三個是結構性壓制**，
   沒有旗標可找——AppKit 的 `endSheet`、GTK 的 `destroy()`，以及 Android 的 Kotlin 只覆寫了
   `onCancel`。用旗標名去 grep 只會找到兩個，漏掉同樣有錯的三個。另外，真正支援巢狀的那三個
   backend——AppKit、GTK 與 WinUI——**確實會**為已被關閉之 sheet 的**子** sheet 呼叫
   `onDismiss`（`AppKitBackend+Sheet.swift:98`、`GtkBackend.swift:4700`、
   `WinUIBackend+Sheets.swift:170`），因此用巢狀 sheet 去測會通過，而你真正關掉的那一個依然沉默。
   注意 WinUI 同時屬於兩個集合——既有具名旗標，也有巢狀呼叫——所以劃分兩者的界線並不是「有沒有
   旗標」；UIKit 與 Android 則單純沒有巢狀 sheet
   （`grep -rc nestedSheet Sources/UIKitBackend Sources/AndroidBackend` → 0）。
   **2026-10-20 五個都完成。** GTK 與 WinUI 於 c1138e51(2026-09-08);AppKit(`dismissSheet` 在 `endSheet` 後執行該 sheet 自己的 onDismiss 一次)、UIKit(拿掉旗標，在 sheet 真的被關閉時執行一次)與 Android(改覆寫 `onDismiss`,排除設定變更)於本日。P49 的 `*/P49-close-the-cover.actions` 在四個 backend 上實測:cover 1/1、sheet 計數 2(Close 一次、Escape 或滑掉一次);修改前 AppKit cover 為 0,UIKit cover 0、sheet 1,Android cover 不計。以下保留為紀錄。
2. **`.navigationTitle` 在 UIKit 與 Android 上什麼都不畫。** 它寫的是 OS 視窗標題，而那兩個平台
   沒有可見的標題列。一支 iOS app 會靜默地失去每一頁的標題。已在 Win-gtk4 上驗證可運作
   （`gtk4-P50-20260908-082937.png`）。
   **已完成**:5798e1fa(2026-09-09)把 `.navigationTitle` 畫在 iOS 與 Android 上(上方表格亦記為 done)。以下保留為紀錄。
3. ~~**`@Environment(Model.self)` 編得過但永遠不會重繪。**~~ **已於本側修正，2026-09-08，
   在 Win-gtk4 上實跑驗證。** 它原本只是 `DynamicProperty`——會讀，不會觀察——因此以正確資料畫
   一次之後就永久停滯。修法是讓它觀察：`Environment` 現在把值放在一個跨更新沿用的 class 中，
   並取得一個**條件式**的 `ObservableProperty` conformance，條件為 `Value: ObservableObject`
   （`Environment/Environment.swift`）。之所以是條件式，是因為 `ViewGraphNode` 以執行期轉型
   尋找 observable 屬性，而該轉型會遵守條件式 conformance，於是
   `@Environment(\.colorScheme)` 依然不會命中、也不必付出任何代價。
   **同一次修改在同樣那八行裡一併修掉了第二個缺陷**：物件查找原本用的是 `as!`，因此當該物件
   **不存在**時，那就是一次對 `nil` 的強制轉型，行程會死在
   `update(with:previousValue:)` 之中、在 `wrappedValue` 之前，訊息為
   `Could not cast value of type 'Swift.Optional<SwiftCrossUI.ObservableObject>' …`
   外加兩個十六進位位址——既沒指出 `@Environment`，也沒指出被遺忘的
   `.environmentObject(_:)`。現在改為 `as?`，而讀取端會回報
   `no <Type> in the environment. A view declared '@Environment(<Type>.self)
   var …' and read it, but no ancestor view or scene ever called
   '.environmentObject(_:)' …`，並在中止前先經 `logger.critical`，好讓它除了 stderr 之外
   在 Android 上也能抵達 logcat。
   驗證方式是實跑而非編譯——兩個缺陷在修正前後都編得過。一支臨時 app 從 environment 讀取一個
   由全域持有的 model，並於 t+3 秒時修改它：修正前，body 求值停在 #11，從未看見新值；修正後，
   `BODY #12 count = 1` 在修改的當下立刻出現。該 model 刻意**不**由 `App` 上的 `@State` 持有，
   因為那會讓 App 自身的訂閱刷新整個 scene graph，於是缺陷在被修好之前就會看起來像是修好了。
4. ~~**`fullScreenCover` 是一個被釘死選項的 sheet**，因此在 macOS、GTK 與 WinUI 上呈現為內縮的
   對話框而非全幅覆蓋。修正點在 `SheetModifier` 的尺寸提案，不在任何 backend。~~

   **保留並劃掉，因為它在被寫下的那一天就已經是錯的——不是後來才過期。** 這一條出自 `557143fe`
   （2026-09-08 09:33）。它所要求的尺寸修正是 `22e53afc`（2026-09-08 07:55），而後者是前者的
   **祖先**，早了一小時三十八分：

   ```
   git show -s --format=%ci 22e53afc   # 2026-09-08 07:55:31 +0800
   git show -s --format=%ci 557143fe   # 2026-09-08 09:33:15 +0800
   git merge-base --is-ancestor 22e53afc 557143fe && printf 'ancestor\n'
   ```

   這才是值得留下的部分。會過期的文件，重讀一次就抓得到；這一條抓不到，因為它從來沒有真過，而它的
   「年紀」永遠不會讓人起疑。防線在於**在把一項缺口寫下來之前**就去查程式碼，而不是只在要動手做它
   之前才查。

   當時對的部分：**「一個被釘死選項的 sheet」完全正確。**
   `FullScreenCoverModifier.swift:33` 呼叫 `sheet(isPresented:onDismiss:)`，並在 `:46-50` 釘死五項。

   已經修好的部分：**尺寸那一半。** `22e53afc` 在 `SheetModifier.swift:221-232` 加了第二輪佈局，
   由 `fillsPresentation`（`:76`）把關——`.large` 與大於等於一的 `.fraction`（`:82`）為真。而這一條
   自己開出的處方也只對了一半：光有提議什麼都沒發生，直到
   `FullScreenCoverModifier.swift:46` 加上 `.frame(maxWidth: .infinity, maxHeight: .infinity)` 為止。
   提議終究只是**提議**——VStack 取它的理想尺寸、剩下的留著不用，這正是該 cover 在 780x620 的視窗中
   以 431x128 收場的原因。

   真正剩下的是**各 backend 的機制，不是尺寸**：

   | backend | 機制 | 狀態 |
   | --- | --- | --- |
   | Gtk | 另開一個無裝飾的頂層視窗（`Sheet: Gtk.Window`，`GtkBackend.swift:66`） | 確實覆蓋，但實測為 782x583，而父視窗內容區為 780x581。那 2 點來自 `GtkBackend.swift:4726-4728` 的**無條件** 1px 邊框，沒有任何 detent 關得掉它 |
   | AppKit | `beginSheet`（`AppKitBackend+Sheet.swift:84`） | Mac 端於 2026-09-08 以截圖回報確實覆蓋；無法從 Windows 主機複驗 |
   | WinUI | 尺寸設為視窗大小的 `ContentDialog` | **從未跑過。** 它同時靜默丟棄 `cornerRadius`（`WinUIBackend+Sheets.swift:103`）與 `interactiveDismissDisabled`（`:107`）——兩者都是**具名**參數，而函式本體從未讀取，不像旁邊的 `detents _:` 與 `dragIndicatorVisibility _:` 至少還明說了 |
   | UIKit | `.pageSheet`（`UIKitBackend+Sheet.swift:10`） | 到不了螢幕頂端。在 iOS 15 上，`.fraction` detent 會退化為 `.medium()`（`:153`、`:164`） |
   | Android | Material bottom sheet | `updateSheet` 直接忽略 detents，在 `AndroidBackend+Sheets.swift:49-51` 留有 TODO |

   **這件事在動手實作之前需要一個人的決定。** 這個缺口無法在 `FullScreenCoverModifier.swift` 內部
   收掉，因為該檔案的立基前提——不新增 backend 需求、出現的正是各 backend 自身的 sheet（`:4-10`）
   ——正是那三種不覆蓋之機制的來源。要收掉它，就得在五個 backend 上新增一項 `BackendFeatures`
   需求，或者接受 `fullScreenCover` 的語意是「該平台最接近覆蓋的呈現方式」而非「覆蓋」。那是一個
   範圍決定，不是一次 bug 修正。

後兩項不是靜默的，代價也較低：

5. **UIKit `popover.onDismiss` 原本是唯一的 backend 缺口——已完成。**
   `UIKitBackend+Popover.swift` 現在會設定 `popover.onDismiss`；本段只保留作為歷史背景，不是未完成待辦。
6. **`GridItem` 小數尺寸原本是 API 缺口——已實作。**
   `GridItem.Size` 與 `EdgeInsets` 現在會以 `Double` 保留數值直到版面計算；剩餘工作是跨平台建置與截圖驗證，
   不是把公開型別改回整數。

**一則應與上述並列、而非被掩埋的更正。** 在合併 `dea9ccff` 期間，Windows 端曾把 Mac 端「傳錨點 widget
而非傳邊」的 popover 設計描述為**與 SwiftUI 對齊**。那是錯的。SwiftUI 有 `attachmentAnchor` 與
`arrowEdge`，本專案兩者皆無。該設計的理由依然成立——釘死的一側會被忠實遵守到螢幕之外，而一個
沒人看得見的 popover 等於什麼都沒顯示——但那是刻意的偏離，不是對齊，而當初被記成了相反的事。

- **AppKitBackend and UIKitBackend conformances written but never compiled.**
  Clipping, DragAndDrop, WindowLevels and HitTesting were added against
  documented APIs on a Windows host. Review-ready, not verified.
  HitTesting has now been run on a Mac and does not work -- see below.
- **GtkBackend's font weight table collapses nine weights into about five.**
  Instrumented here and deliberately left unfixed, 2026-08-27. P22 gained a
  nine-row weight ladder and `actions/win/P22-weights.actions`; measured on
  Windows/GtkBackend, `light`/`regular` render byte-identically and so do
  `semibold`/`bold`/`heavy`. Numbers and the full argument are in finding 5 of
  `testapp/gtk-silent-noops.md`.

  It needs a Mac because every available fix moves a weight the source comment
  says was set by measuring against AppKit, and that measurement cannot be
  redone here. The ladder runs 200...900 -- eight hundred-steps for nine weights
  -- so some pair must collide unless the range extends to 1000 or the
  deliberate +100 shift is dropped. Note the catalogue's own suggested one-line
  fix, `case .semibold: 600`, is wrong: `.medium` is already 600, so it moves
  the collision rather than removing it.

### AppKit hit testing: fixed 2026-09-01 by restoring 9623ad67

`3bb0d320` puts back the implementation `e25b3a65` had reverted. `hitTest(_:)`
receives a point in the **superview's** space -- the AppKit header says so --
so one conversion is needed at the top and the same point then goes to every
child unchanged. Both wrong versions are correct only while the container sits
at its superview's origin, which is why P26's tab strip worked throughout and
ordinary controls did not.

Measured on the Mac after the restore:

    P21   Button - clicks: 1        (was 0; the disabled button correctly
                                     did not add a second)
    P28   underlying button clicked count=1, then count=2
    P0    the Reset click lands and the status line says so

**A second fault had the same symptom, and is fixed in `test_common.zsh`.**
P28 still missed after the hit-testing restore, and its coordinates were not
the reason either. Every test app ran as `dev.swiftcrossui.testapp.debugTarget`
-- one identifier from the shared template -- so they shared a UserDefaults
domain, and NSWindow frame autosave lives there under a name AppKitBackend
derives from the root view's type. Read out of that domain:

    "NSWindow Frame TupleView1<HotReloadableView>-0" = "620 65 1076 907 ..."

Most apps have that exact root view, so a window's size came from whichever Pn
was resized last. P28 opened 680x448 as a bare executable and 1076x907 from
the bundle, same binary and commit. `test.zsh` replays from the bundle;
`measure_macos.zsh` was measuring the bare one, so every coordinate it produced
described a window the replay would never see. Both now stamp a per-app
identifier, and both now agree.

The same shared domain held `p0LaunchCount`, so P0's AppStorage had been
counting every other app's launches as its own.

### AppKit hit testing：2026-09-01 以還原 9623ad67 修復

`3bb0d320` 把 `e25b3a65` 所反轉掉的實作放了回去。`hitTest(_:)` 收到的點位於 **superview** 的座標系
——AppKit 的標頭如此陳述——因此只需在最上方轉換一次，之後同一個點原封不動交給每一個 child。兩個
錯誤版本都只有在 container 恰好位於其 superview 原點時才會是對的，這正是 P26 的分頁列自始至終
可用、而一般控制項不可用的原因。

還原後於 Mac 上實測（數值見上方英文段落）。

**另有第二個故障具有相同症狀，已在 `test_common.zsh` 中修復。** 在 hit testing 還原之後 P28 仍然
落空，而原因也不是它的座標。每一支測試 app 都以 `dev.swiftcrossui.testapp.debugTarget` 執行——來自
共用 template 的單一 identifier——因此它們共用一個 UserDefaults domain，而 NSWindow 的 frame
autosave 就住在那裡，其名稱由 AppKitBackend 依 root view 的型別推得（見上方讀出的那一行）。

多數 app 的 root view 正是那一個，於是視窗尺寸取決於「最後被調整過大小的那一支 Pn」。P28 以裸執行檔
啟動是 680x448，自 bundle 啟動是 1076x907，同一個 binary、同一個 commit。`test.zsh` 是自 bundle
重放的；`measure_macos.zsh` 量的卻是裸執行檔，因此它產出的每一個座標，描述的都是重放永遠不會見到的
視窗。現在兩者都會寫入 per-app 的 identifier，也終於一致。

同一個共用 domain 裡還放著 `p0LaunchCount`，因此 P0 的 AppStorage 一直把其他每一支 app 的啟動
算成了自己的。

### AppKit hit testing: still not working as of 2026-09-01 (fixed the same day by `3bb0d320`, see above)

**The 2026-08-27 entry below records this as fixed. It was not, on the Mac.**
Re-measured 2026-09-01 with `e25b3a65` confirmed in the tree by
`git merge-base --is-ancestor` and with binaries built the same morning:

- P21, a plain button with no overlay: an action file clicking `59,206` with
  `origin=frame` -- the button's own centre, read off a window capture where the
  button spans x 26-90, y 196-216 -- replays cleanly and leaves
  `Button — clicks: 0`. Every toggle on that window is also unchanged.
- P28: same result, `p28-debug-events.log` has "clicked" zero times. Its shipped
  action file additionally has stale coordinates -- it clicks `168,151` which is
  above the blue overlay in a 680x448 window -- but correcting them to the
  overlay's centre `250,239` still leaves the counter at 0, so the coordinates
  were not what was stopping it.
- P26's tab click is the exception and still works: one artifact in a cache that
  an unclicked tab leaves empty.

Tab strip reachable, ordinary controls not -- the same split the probe table
below found. Whatever `e25b3a65` fixed, this path is not it.

**下方 2026-08-27 的條目記為已修復;2026-09-01 在 Mac 上並非如此(同日已由 `3bb0d320` 修好，見上方)。** 於 2026-09-01 重新量測，`e25b3a65`
已由 `git merge-base --is-ancestor` 確認在樹中，執行檔亦為當日上午建置：

- P21（純按鈕、無 overlay）：動作檔以 `origin=frame` 點擊 `59,206`——即該按鈕自身的中心，取自視窗
  擷取（按鈕範圍 x 26-90、y 196-216）——重放完整結束，而 `Button — clicks: 0`。該視窗上所有 toggle
  亦未改變。
- P28：結果相同，`p28-debug-events.log` 中「clicked」出現 0 次。其既有動作檔另有座標過期的問題
  ——它點的是 `168,151`，在 680x448 的視窗中位於藍色 overlay 上方——但改為 overlay 中心 `250,239`
  後計數器仍為 0，可見阻擋它的並非座標。
- P26 的分頁點擊是例外，且仍然有效：未被點擊的分頁會使快取為空，而該處抓到了 1 個 artifact。

分頁列可觸及、一般控制項不可——與下方探測表所發現的分界相同。無論 `e25b3a65` 修好了什麼，都不是
這條路徑。

### AppKit hit testing: ~~nothing but text fields can be clicked~~ — recorded as fixed on 2026-08-27; actually fixed 2026-09-01 by `3bb0d320`

**`e25b3a65 Fix AppKit hit testing and Swift 6 replay build` (2026-08-27) was
recorded as the fix and was not.** It treated `point` as already in the
container's own space and converted it into each child's space -- the shape
`9623ad67` had just removed -- under a comment asserting that premise. AppKit
passes `point` in the receiver's superview space. `3bb0d320` restored
`9623ad67` on 2026-09-01; see "AppKit hit testing: fixed 2026-09-01" above.

The investigation below is kept because it is what made the fix findable: the
per-control probe table is the thing that separated "the container is wrong"
from "the coordinates are wrong", and the arithmetic worked through for the
button is what identified the second error rather than only the first.

Measured on macOS 2026-08-27, after `882b43f8 Implement AppKit hit testing and
add P28 coverage`. Not fixed on macOS at that point.

`AppKitHitTestingContainer.hitTest` returns nil for almost everything. Probed
directly on a live window, points at the exact centre of each control:

| window point | control there | hitTest |
|---|---|---|
| (140, 225) | NSButton "TOP" (114, 212, 52, 27) | nil |
| (140, 195) | NSButton "BOTTOM" (99, 182, 82, 27) | nil |
| (140, 165) | text field (40, 155, 200, 21) | NSTextView |
| (140, 105) | NSScrollView (117, 65, 46, 80) | nil |

Confirmed with the project's own test, not only a scratch app:
`test.zsh P28 --macos --actionfile` replays
`testapp/actions/mac/P28-hit-testing.actions`, whose single click is the one P28
exists to check, and `p28-debug-events.log` contains "clicked" zero times.

The coordinates are not the problem, which was checked before blaming the
container. The full chain measured on the same window: screen 1920x1080 at
backing 2.0, geometry frameOrigin (820, 193) and clientOrigin (820, 221) at
scale 1, client (140, 105) resolving to screenPosition (960, 326) -- 820+140 and
221+105 -- and then to windowPoint (140.0, 195.0), which is exactly right. The
click lands where the file says and there is nothing there to receive it.

Text still arrives, and that is the trap: key events go to the first responder
without a hit test, so a file that clicks a field and types reports a partial
success and looks like a coordinate problem.

One fix was tried and is not the answer. `child.hitTest(childPoint)` looks wrong
against Apple's contract -- `hitTest(_:)` takes a point in the receiver's
*superview* coordinates, and childPoint has been converted into the child's own
space -- but passing `point` instead makes it worse: the text field stops
hit-testing too. So the container is self-consistent with a non-standard
convention and breaks where it meets real AppKit views. The reverted experiment
is recorded so nobody spends the same hour on it.

**The fix is `9623ad67`, written on the Windows host; `e25b3a65` replaced it and `3bb0d320`
restored it on 2026-09-01.** There were two frame-of-reference errors at once,
which is why the reverted experiment failed differently rather than worked:
`hitTest(_:)` takes its point in the receiver's *superview* space, so
`convert(point, to: child)` started from the wrong space, and
`child.hitTest(childPoint)` then passed a point in the child's own space where
the child's superview space was wanted. Passing `point` corrects the second and
leaves the first, so it is right only while the container sits at its
superview's origin.

The numbers in the table above are what make it a diagnosis. Button frame
(114, 212, 52, 27), point (140, 225): `childPoint` is (26, 13), genuinely inside
the button's bounds — so the containment check passed and hid the problem —
and then `button.hitTest((26, 13))` compared (26, 13) against x 114...166,
y 212...239 and correctly said nil.

Confirmed on macOS on 2026-09-01 after `3bb0d320`: P28 logs the underlying
button as clicked (count=1, then count=2) and P21 counts its click; see
"AppKit hit testing: fixed 2026-09-01" above. The flippedness of the container
did not need investigating.

- **Benchmark Metal's feature set on macOS**, then implement the useful subset
  on GtkBackend through GSK render nodes and GLSL rather than Metal shaders.
  Two things to settle first: which parts are reachable from GSK's public API at
  all, and whether the numbers justify a GPU path at UI sizes.
- **`#27` above needs a real GNOME desktop**, for the reason given there.

---

## Needs a decision / 需要決定

- ~~**WebKitGTK as a system dependency.** A real `WebView` on Linux and Windows
  needs `webkitgtk-6.0` in `Package.swift`, which changes the build requirements
  for everyone. The placeholder is in place until this is answered.~~

  **ANSWERED 2026-09-04, in the code rather than here** —
  `Sources/GtkBackend/GtkBackend+WebView.swift:29-49` carries the decision and
  the measurements behind it: Ubuntu 26.04 ships `libwebkitgtk-6.0-dev` 2.52.6,
  and `C:/gtk4` has no webkit at all because **WebKitGTK has no Windows port**.
  So it cannot be an unconditional dependency; it is a conditional one, and
  Windows GTK gets WebView2 hosted on the HWND GTK4 already hands out for its
  surface — the same control `WinUIBackend+WebView.swift` drives today.

  **Implemented 2026-09-17.** Windows GtkBackend hosts WebView2 in the GTK
  window (`a7a933ab`, `gtk_webview2.c`); Linux and WSL load WebKitGTK 6.0 with
  dlopen (`7fac786e`, `gtk_webkit.c`), so `Package.swift` gains no build
  dependency. The placeholder label is now only for Windows builds made
  without `WebView2.h`.

  ~~**WebKitGTK 作為系統相依。**~~ **2026-09-04 已回答，而且答案寫在程式碼裡、不在這裡**——
  `Sources/GtkBackend/GtkBackend+WebView.swift:29-49` 記載了該決定及其背後的量測：
  Ubuntu 26.04 隨附 `libwebkitgtk-6.0-dev` 2.52.6，而 `C:/gtk4` 裡完全沒有 webkit，
  因為 **WebKitGTK 沒有 Windows 移植版**。因此它不能是無條件相依，而是**條件式**相依；
  Windows 的 GTK 則改用 WebView2，寄宿於 GTK4 為其 surface 所交出的那個 HWND 之上——
  正是 `WinUIBackend+WebView.swift` 今天所驅動的同一個控制項。

  **已於 2026-09-17 實作。** Windows 的 GtkBackend 以 WebView2 寄宿於 GTK 視窗(`a7a933ab`,
  `gtk_webview2.c`);Linux 與 WSL 以 dlopen 載入 WebKitGTK 6.0(`7fac786e`,`gtk_webkit.c`),因此
  `Package.swift` 不需新增建置相依。佔位 label 現在只給沒有 `WebView2.h` 的 Windows 建置。

Verified 2026-09-10: this section said "Only one open decision" while that one
decision had been answered six days earlier, in a file it does not cite.
**2026-09-10 查證**：本節寫著「只剩一項待決」，而那一項在六天前就已回答，答案在一個它沒有引用的檔案裡。

Only one open decision, then. The AppKit `HitTesting` item that was here has
already been answered: it was implemented on the Mac side, in
`AppKitBackend+HitTesting.swift`, with a container subclass and a weak
`NSHashTable` registry — and it corrects the design that was recorded here, which
had the container return `nil` after `super.hitTest`. That stops AppKit
searching, so a disabled overlay would swallow the click rather than pass it
through; the shipped version walks its own subviews front to back instead.

只剩一項待決。原本列於此處的 AppKit `HitTesting` 已有答案：它已在 Mac 端以
`AppKitBackend+HitTesting.swift` 實作完成，採用 container 子類別搭配弱引用的 `NSHashTable` 登錄表
——而且它修正了先前記錄於此的設計，該設計讓 container 在 `super.hitTest` 之後回傳 `nil`。那會使
AppKit 停止搜尋，於是被停用的 overlay 會吞掉點擊而非讓它穿透；實際落地的版本改為自行由前到後
走訪自己的 subviews。

---

## Lowest priority / 最低優先

Set 2026-09-17. Pick these up only when nothing above is open.
2026-09-17 指定。上方沒有待辦時才處理。

- [x] **P52's window opens COLLAPSED on GtkBackend/Windows: 752x68, title bar and
  nothing else**, against `.defaultSize(width: 1000, height: 900)`. Measured
  2026-09-18. **FIXED the same day:** `gtk_custom_root_widget_preempt_allocated_size`
  wrote the size but left `has_been_allocated` false, so `getSize` kept answering
  0x0 and any window update before GTK's first allocation proposed ZERO. P52
  triggers one immediately. After: 1028x968, every arm drawn, all three passes
  proposing 1000x900, the same on WSLg; P50/P51/P54/P11/P23 unchanged; 101 tests pass.
  **同日已修:** `preempt_allocated_size` 沒有把 `has_been_allocated` 設為 true,於是 `getSize` 持續回答 0x0,
  任何發生在 GTK 第一次配置之前的視窗更新都會提議零尺寸。修後 1028x968、內容完整,WSLg 相同,其他五支 GTK
  視窗尺寸不變。 The app itself is fine -- resized by hand to 1000x900 it draws all
  three arms and its results (`p52g-resized-20260918-145444.png`), and the
  benchmark runs either way. Ruled out: the shared `Button.computeLayout` change
  (identical with `Button.swift` at `f751f7b8^`), the button count (`--buttons=4`
  and `48` both), the benchmark itself (752x68 at t+3s, before warm-up ends, and
  at t+30s), and "a ScrollView root" in general (P51 948x928 and P54 748x688 are
  both ScrollView roots and correct). GtkBackend never logs its
  `content size: requested ... allocated ...` line for P52, and that log is
  guarded by `allocated.height > 0`, so the content is allocated ZERO height.
  WinUI is correct: 1002x932 with every arm drawn.
  **P52 的視窗在 GtkBackend/Windows 上開成 752x68(只有標題列)**,而它要求的是 1000x900。手動放大後內容完全
  正常,基準測試兩種情況都會跑完。已排除:共用的 Button 改動、按鈕數量、量測過程本身,以及「root 是 ScrollView」
  (P51、P54 同樣是 ScrollView root 且正常)。GtkBackend 對 P52 從未印出 `content size:` 那行診斷,而該行有
  `allocated.height > 0` 的守衛——也就是內容被配置到**零高度**。WinUI 正常(1002x932)。

- [x] **GtkBackend on Windows has NO accessibility at all.** Measured 2026-09-17
  with `testapp/test_support/measure/p69_uia.zsh`: P69-gtk4.exe exposes one UIA
  node, the window, and nothing inside it (probe exit 1). `GTK_A11Y=help` on the
  installed bundle prints `accesskit - Disabled during GTK build` and
  `atspi - Not available on this platform`. GTK 4.22 CAN provide Windows UIA
  through its AccessKit backend, but the gvsbuild release installed by
  `install_gtk4_windows.zsh` is built without it. Every `.accessibility*`
  modifier is therefore a no-op on this target. The fix is a GTK build with
  AccessKit enabled, not a change in GtkBackend.

  **No prebuilt bundle has it** (checked 2026-09-17):
  - gvsbuild 2026.8.0: the Gtk4 recipe passes no `-Daccesskit`, and GTK
    defaults it to `disabled`.
  - MSYS2 `mingw-w64-gtk4` 4.24.0: no flag, and it is MinGW ABI anyway.
  - conda-forge `gtk4` 4.22.5: MSVC-built, no flag in `build.bat`.
  - vcpkg `gtk` 4.22.5: builds from source, no flag in `portfile.cmake`.
  - GTK's own GitLab CI MSVC job (`.gitlab-ci/test-msvc.bat`) DOES build with
    `-Daccesskit=enabled -Daccesskit-c:triplet=...`, installing rustup first,
    but its artifacts are `meson-logs` only, with no DLLs.

  **Likely cheapest path, NOT tried:** GTK's meson carries an `accesskit-c`
  subproject that cargo builds. So rebuilding only GTK 4.22.4 against the
  existing `C:/gtk4` dependencies and replacing `gtk-4-1.dll` may be enough,
  rather than a full gvsbuild run. This needs Rust with the MSVC target. The
  C: drive was 94% full (30 GB free) that day.

  **Windows 上的 GtkBackend 完全沒有無障礙。** P69-gtk4.exe 只有視窗一個 UIA 節點;安裝的 bundle 回報
  `accesskit - Disabled during GTK build`。**網路上沒有開 AccessKit 的預編版本**:gvsbuild、MSYS2、
  conda-forge、vcpkg 都沒開;GTK 官方 CI 的 MSVC 工作有開,但只保存 log。**可能最便宜、尚未試過的路**:
  沿用 `C:/gtk4` 既有依賴,只重編 GTK 4.22.4(meson 內建 `accesskit-c` 子專案,需 Rust MSVC target),
  換掉 `gtk-4-1.dll`。

  **DONE 2026-09-18, and that cheapest path was the one that worked.** GTK 4.22.4
  was rebuilt with `-Daccesskit=enabled` against the existing `C:/gtk4`
  dependencies, into `C:/gtk4-accesskit`, and the recipe is committed as
  `testapp/install_gtk4_accesskit_windows.zsh`. `GTK_A11Y=help` now reads
  `accesskit - Use the AccessKit accessibility backend`, and an out-of-process
  UIA dump of P69 holds the whole tree where it held one node. Five obstacles,
  each written into the script: vcvars in 8.3 form, the bundle's `pkgconf` (the
  `pkg-config` on PATH splits its search path on `:`), `C:/gtk4/bin` on PATH for
  the bundle's tools, **clang-cl instead of cl** (MSVC dies with `C1060 out of
  heap` on the 7.3 MB generated `gtkresources.c`), and two flags GTK gives only
  to `msvc` (`-D_USE_MATH_DEFINES`, `-Df16c=disabled`). One local source patch:
  `gtk/gtksvg.c`'s `<tgmath.h>` against the MSVC CRT's complex types.
  **2026-09-18 完成,而且走的就是上面那條最省的路。** 以現有 `C:/gtk4` 的依賴重建 GTK 4.22.4(開啟 AccessKit),
  安裝到 `C:/gtk4-accesskit`,配方已提交為 `testapp/install_gtk4_accesskit_windows.zsh`。

- [x] **AccessKit maps the NAME and the hidden state, and not the rest.** With
  the new build, `p69_uia.zsh` (now class-agnostic, so it grades both Windows
  backends; WinUI still 18/18) passes `label`, `hidden` and `derived_names` on
  GTK and fails four: `hint` (GTK's accessible DESCRIPTION does not arrive as
  UIA HelpText), `value` (VALUE_TEXT does not arrive as ItemStatus),
  `text_label`/`no_original_text` (a `Text` with `.accessibilityLabel` still
  reads `12:30`, while AT-SPI on WSLg reads `Half past twelve`), and
  `no_duplicate_text` (a named button keeps its label child, which AT-SPI also
  does). Whether each belongs to AccessKit's mapping, GTK's AccessKit context,
  or this backend is the open question.
  **AccessKit 只帶過來「名稱」與「隱藏狀態」。** 新建置下 GTK 通過 label、hidden、derived_names,
  另外四項未過:hint、value、`Text` 的標籤覆寫,以及具名按鈕仍保留文字子節點。是 AccessKit 的對應、GTK 的
  AccessKit context,還是本 backend 的責任,尚待釐清。

  **Answered 2026-09-19, and two of the four were the PROBE, not the backend.**
  - `hint` and `value` were arriving all along, in the other place: WinUI writes
    `AutomationProperties.HelpText`/`ItemStatus`, GTK through AccessKit sends
    `description`/`value`, and the Windows adapter surfaces those as
    `FullDescription` and the Value pattern. `uia_tree.c` now prints both pairs,
    and the dump reads `button name='Delete' fulldesc='Removes the file
    permanently'` and `button name='Volume' value='40 percent'`. Same shape as
    the raw/control view mix-up: a probe that reads one spelling grades the
    other backend as missing what it publishes.
  - `no_duplicate_text` was asking GTK to do something it must not: an
    unlabelled button's name is COMPUTED from its content there, so hiding the
    child would leave `Delete` and `Volume` nameless. The check now applies to a
    button the app labelled, which both backends satisfy.
  - What remains is one real gap, and it is not ours: a `Text` carrying
    `.accessibilityLabel` reads `12:30` through AccessKit and `Half past twelve`
    on AT-SPI. GTK maps the property to `accesskit_node_set_label` and then
    attaches the Pango layout as text runs, and the node reaching UIA is named
    from the runs. Recorded in `todo-Gtk.md` for upstream.
  - Score now: WinUI 18/18; GTK 14 of 18, the four failures being `text_label`
    and `no_original_text` in both views.

  **2026-09-19 已回答,而四項中有兩項是探針而非 backend 的問題。** `hint` 與 `value` 一直都有抵達,只是位置不同
  (GTK 經 AccessKit 是 `FullDescription` 與 Value pattern);`no_duplicate_text` 則是在要求 GTK 做一件它不該做
  的事(未設標籤的按鈕靠內容算名字)。真正剩下的一項是 `Text` 的標籤覆寫,已記入 `todo-Gtk.md` 交上游。
  目前計分:WinUI 18/18、GTK 18 項中 14 項通過。

- [x] **GTK 4.24.1 evaluation: three things to finish (Windows, 2026-10-29).**
  Measured with gvsbuild 2026.10.0 unpacked at `C:/gtk4-424` and selected with
  `GTK4_PREFIX=C:/gtk4-424`; that build has no AccessKit (0 symbols), so it is
  a test runtime, not a replacement for `C:/gtk4-accesskit` (4.22.4).
  - [x] **Emoji drawn as hex boxes, still on 4.24.1.** P103 under both runtimes
    (`p103-windows-final-20261029-005233.png` on 4.22.4,
    `p103-windows-final-20261029-013735.png` on 4.24.1): U+1F17F, U+2708 and
    U+2764 are boxes on both. All three default to text presentation, so the
    fix is ours (fix-list item 5): a U+FE0F, or a font fallback to Segoe UI
    Emoji. Also seen: 4.24.1 draws Segoe UI Emoji's COLRv1 glyphs (gradient,
    3D), 4.22.4 the flat ones.
    **Fixed 2026-10-29, and the fix proposed above was wrong.** U+FE0F is the
    cause, not the cure: `EmojiKeywordModel.displayed` already adds it, and
    Pango's win32 font map cannot draw a character followed by it (no `emoji`
    family; an explicit "Segoe UI Emoji" fails the same way). GtkBackend now
    defaults `PANGOCAIRO_BACKEND=fc` on Windows; P103 draws 🅿 ✈ ❤ in colour,
    Chinese as before, no fallback warning
    (`p103-windows-final-20261029-045945.png`).
  - [x] **P97 start, only 3 rounds.** Interleaved, minimum of 3 per cell: warm-up
    on 0.27 s on both versions, off 0.36 (4.22.4) / 0.34 (4.24.1); spread
    0.27-0.94. So 4.24 did not make the first frame faster and the warm-up
    stays, but 3 rounds is short of the 10 a load-bearing number needs. Script:
    scratchpad `p97_gtk_compare.zsh`; the starts are the `ROW linear 1s` lines
    of `testapp/debug-events/p97-timing.log` (the harness sets
    SCUI_DEBUG_EVENTS_DIR, so a caller's own value is overridden).
    **Ten rounds, 2026-10-29** (4.24.1 only, interleaved, scratchpad
    `p97_rounds.zsh`): warm-up on + fontconfig min 0.12, median 0.14; warm-up
    off + fontconfig 0.14 / 0.165; warm-up on + win32 0.20 / 0.22. Fontconfig
    was faster than win32 in every round, so the Pango switch costs nothing
    here; the warm-up won 7 rounds and tied 3, about 0.02 s -- kept, but it is
    no longer a large item.
  - [x] **The device use-after-free on 4.24.1**: settled later on 2026-10-29 -- not fixed in 4.24.1, the workaround stays; see `todo-Gtk.md`.
  - [x] **M4's held adapter watch (scui-m4held), one leak to report.** GUIDs and
    DXCore slots match the 10.0.22621.0 SDK headers; a WSL probe called list
    slot 5 (IsStale 0) and factory slots 5/6/7 (supported 1, register hr 0
    cookie 1, unregister hr 0). But `scui_dxcore_register` drops its cookie and
    never unregisters, so every stale list adds one registration.
    **Fixed 2026-10-29** (in M4's worktree, not committed): the cookie is kept in a static
    and revoked through factory slot 7, `UnregisterEventNotification`, before the list
    is replaced; `gcc -fsyntax-only -Wall -Wextra` in WSL is clean.

- [x] **GTK 4.24.1 評估：三件待完成(Windows,2026-10-29)。** 以 gvsbuild 2026.10.0(`C:/gtk4-424`,
  `GTK4_PREFIX=C:/gtk4-424`)量測；該建置沒有 AccessKit(0 個符號),只是測試用 runtime,不能取代 4.22.4 的
  `C:/gtk4-accesskit`。
  - [x] **emoji 畫成 hex 方框，4.24.1 依舊。** P103 兩個 runtime 下 U+1F17F、U+2708、U+2764 都是方框；三者預設都是
    文字呈現，修正在我們這邊(修正清單第 5 項):加 U+FE0F,或改走 Segoe UI Emoji 的字型後援。另外 4.24.1 畫的是
    Segoe UI Emoji 的 COLRv1 字形(漸層、立體),4.22.4 是平面的。
    **2026-10-29 已修，上面的修法寫錯了。** 方框正是 U+FE0F 造成的:`EmojiKeywordModel.displayed` 本來就會加上它，而
    Pango 的 win32 字型對應畫不出帶 U+FE0F 的字元(找不到 `emoji` 家族，連明確指定 Segoe UI Emoji 也一樣)。GtkBackend
    現在在 Windows 上預設 `PANGOCAIRO_BACKEND=fc`;P103 的 🅿 ✈ ❤ 以彩色繪製，中文照常，沒有 fallback 警告
    (`p103-windows-final-20261029-045945.png`)。
  - [x] **P97 start 只跑了 3 輪。** 交錯、各格取最小值:warm-up 開兩版皆 0.27 秒，關 0.36(4.22.4)/0.34(4.24.1);
    分布 0.27-0.94。4.24 沒有讓首幀變快,warm-up 保留；但 3 輪不足以支撐結論，要補到 10 輪。
    **2026-10-29 已補到 10 輪**(只剩 4.24.1,交錯，scratchpad `p97_rounds.zsh`):warm-up 開 + fontconfig
    最小 0.12、中位 0.14;warm-up 關 + fontconfig 0.14 / 0.165;warm-up 開 + win32 0.20 / 0.22。fontconfig 每輪都
    比 win32 快;warm-up 7 輪較快、3 輪持平，差距約 0.02 秒——保留，但已不是大項。
  - [x] **4.24.1 上的裝置 use-after-free**:已定案(2026-10-29 稍後),4.24.1 沒有修好、保護保留；見 `todo-Gtk.md`。
  - [x] **M4 暫存的介面卡監看(scui-m4held),有一個洩漏要回報。** GUID 與 DXCore 槽位都與 SDK 標頭相符,WSL 探針實際
    呼叫 list 槽 5 與 factory 槽 5/6/7 皆正常；但 `scui_dxcore_register` 丟掉 cookie、從不 unregister,每次清單
    stale 都多一個註冊。
    **2026-10-29 已修**(在 M4 的 worktree,未 commit):cookie 存成 static,清單更新前先以 factory 槽 7
    `UnregisterEventNotification` 撤銷;WSL 上 `gcc -fsyntax-only -Wall -Wextra` 無警告。
