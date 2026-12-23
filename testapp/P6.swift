import DefaultBackend
import Dispatch
import Foundation
import ImageFormats
@_spi(Backends) import SwiftCrossUI

#if os(Linux)
// Imported so `-maximized` can reach the backend's own window object, which
// arrives through the environment as `Any?`. `import DefaultBackend` alone is
// not enough: naming `Gtk.ApplicationWindow` in a cast requires the module.
// 為了讓 `-maximized` 能取用 backend 自己的視窗物件而 import；該物件經由 environment
// 以 `Any?` 傳入。僅有 `import DefaultBackend` 並不足夠：在轉型中指名
// `Gtk.ApplicationWindow` 需要該模組本身。
import Gtk
#endif

#if os(macOS)
import AppKit
import AppKitBackend
import Darwin
import Metal
import MetalKit
#endif

/// Command-line flags that drive the ffmpeg invocation rather than the window,
/// so they apply on every platform.
///
/// These used to live in ``P6WindowFlags``, which is inside `#if os(Windows)`
/// because most of it touches HWNDs, `VideoPixelFormat` and `GPUPreference` --
/// all Windows-only. The decoder arguments are built unconditionally, so
/// reading them from there stopped P6 compiling anywhere else with
/// "cannot find 'P6WindowFlags' in scope".
/// 這些是驅動 ffmpeg 呼叫（而非視窗）的命令列旗標，因此在所有平台皆適用。
/// 它們原本位於 ``P6WindowFlags``，而該 enum 因大量使用 HWND、`VideoPixelFormat`
/// 與 `GPUPreference` 等 Windows 專屬型別而被包在 `#if os(Windows)` 內。解碼器
/// 參數是無條件組出來的，從該處讀取會導致 P6 在其他平台無法編譯，錯誤為
/// 「cannot find 'P6WindowFlags' in scope」。
enum P6DecoderFlags {
    /// `-both-gpu` decodes on Nvidia and presents on whichever adapter owns the
    /// display. Only the decode half is meaningful off Windows.
    /// `-both-gpu` 由 Nvidia 解碼、由顯示器所屬的介面卡呈現。在非 Windows 平台上，
    /// 只有解碼那一半有意義。
    static let isBothGPU = CommandLine.arguments.contains("-both-gpu")

    /// `-pace` caps the decoder at playback speed with ffmpeg's `-readrate`.
    /// `-pace` 以 ffmpeg 的 `-readrate` 把解碼器限制在播放速度。
    static let isDecodePaced = CommandLine.arguments.contains("-pace")

    /// The ffmpeg hardware decoder to request, if any. Frames still come back
    /// to system memory because they leave through a pipe, so this only moves
    /// the decode itself off the CPU.
    /// 要求 ffmpeg 使用的硬體解碼器（若有）。影格仍會回到系統記憶體，因為它們要
    /// 經由管線送出，因此這只是把「解碼」本身移出 CPU。
    static var decodeHardwareAcceleration: String? {
        if isBothGPU || CommandLine.arguments.contains("-nvidia") { return "cuda" }
        if CommandLine.arguments.contains("-amd") { return "d3d11va" }
        return nil
    }

    /// `-seek <seconds>` starts playback partway in, so the same moment can be
    /// compared across runs without dragging the timeline by hand.
    /// `-seek <秒數>` 讓播放從中途開始，便於在不手動拖動時間軸的情況下比較不同執行
    /// 之間的同一個時間點。
    ///
    /// Lives here rather than in ``P6WindowFlags`` for the reason given above:
    /// it sets the decoder's start time, which is not a window concern. While
    /// it sat in the Windows-only enum it was never parsed off Windows and its
    /// one use site had to be wrapped in `#if os(Windows)`, so `-seek 90` was
    /// taken without complaint on Linux and macOS and then did nothing --
    /// unlike `-maximized`, `-topmost` and `-calib`, which are genuinely
    /// Windows-only and are absent on both sides.
    /// 放在此處而非 ``P6WindowFlags``，理由同上：它設定的是解碼器起始時間，並非視窗
    /// 層面的事。當它還在 Windows 專屬的 enum 裡時，在非 Windows 平台上根本不會被
    /// 解析，其唯一的使用處也必須包在 `#if os(Windows)` 內，因此 `-seek 90` 在 Linux
    /// 與 macOS 上會被照單全收卻毫無作用——這與 `-maximized`、`-topmost`、`-calib`
    /// 不同，那三者確實是 Windows 專屬，定義與使用處都不存在於其他平台。
    static let seekSeconds: Double? = {
        guard let index = CommandLine.arguments.firstIndex(of: "-seek"),
              index + 1 < CommandLine.arguments.count,
              let seconds = Double(CommandLine.arguments[index + 1]),
              seconds > 0
        else {
            return nil
        }
        return seconds
    }()
}

/// Window flags that more than one platform can act on.
///
/// Separate from ``P6DecoderFlags``, which is explicitly about the ffmpeg
/// invocation rather than the window, and from ``P6WindowFlags``, which cannot
/// be compiled off Windows because it also holds `VideoPixelFormat` and
/// `GPUPreference`. ``P6WindowFlags/isMaximizedRequested`` forwards here so the
/// argument is parsed in one place.
///
/// `-topmost` is deliberately absent. It is not an oversight or a gap left for
/// later: GTK4 has no always-on-top API at all -- `gtk_window_set_keep_above`
/// was GTK3 and was dropped, and under Wayland, which is what WSLg runs, a
/// client cannot raise itself above other windows by design. So `-topmost`
/// stays Windows-only rather than being given a Linux path that could not work.
/// 可由多個平台實際處理的視窗旗標。
///
/// 與 ``P6DecoderFlags`` 分開，因為後者明確只涵蓋 ffmpeg 呼叫而非視窗；也與
/// ``P6WindowFlags`` 分開，因為後者同時持有 `VideoPixelFormat` 與 `GPUPreference`，
/// 無法在非 Windows 平台編譯。``P6WindowFlags/isMaximizedRequested`` 轉發至此，
/// 使該引數只解析一次。
///
/// 此處刻意不含 `-topmost`。這不是疏漏、也不是留待日後補上：GTK4 根本沒有置頂
/// API——`gtk_window_set_keep_above` 屬於 GTK3 且已被移除——而在 WSLg 所使用的
/// Wayland 下，client 依設計無法把自己抬到其他視窗之上。因此 `-topmost` 維持
/// Windows 專屬，而不是給它一條無法運作的 Linux 路徑。
enum P6WindowRequests {
    static let isMaximized = CommandLine.arguments.contains("-maximized")
}

/// The home directory, or the sandbox container that stands in for one where
/// the platform has no user home.
///
/// `FileManager.homeDirectoryForCurrentUser` is not merely discouraged on iOS:
/// it is annotated unavailable there, so naming it is a compile error
/// ("'homeDirectoryForCurrentUser' is unavailable in iOS"), not a warning. An
/// iOS app does have a home -- its own container -- and `NSHomeDirectory()`
/// returns it, so the candidate paths built from this keep their shape and
/// simply do not exist there, which is the truthful answer on that platform.
/// 家目錄；在沒有使用者家目錄的平台上，則以 app 自己的沙箱容器代之。
/// `FileManager.homeDirectoryForCurrentUser` 在 iOS 上不只是不建議使用：它被標記為
/// 不可用，因此寫出它是編譯錯誤（「'homeDirectoryForCurrentUser' is unavailable in
/// iOS」）而非警告。iOS app 仍有自己的家——它的容器——`NSHomeDirectory()` 即可取得，
/// 因此以此組出的候選路徑維持原本形狀，只是在該平台上並不存在；那正是實情。
enum P6HomeDirectory {
    static var url: URL {
        #if os(iOS) || os(tvOS) || os(watchOS) || os(visionOS)
        return URL(fileURLWithPath: NSHomeDirectory())
        #else
        return FileManager.default.homeDirectoryForCurrentUser
        #endif
    }
}

#if os(Windows)
import UWP
import WinSDK
import WinUI
import WinUIBackend
import WindowsFoundation

/// Phase 0/1 spike view: activates a native `SwapChainPanel`, attaches a
/// D3D11 composition swap chain, and presents a solid clear color. This
/// exists only to visually confirm WinUI's compositor actually renders a
/// SwapChainPanel obtained via `RoActivateInstance` before real video frames
/// are wired in. See the plan at
/// C:\Users\lowei\.claude\plans\quizzical-jingling-music.md.
/// Shared handle to the D3D11 surface so the background decode task can write
/// frames into it directly.
///
/// D3D11 devices serialise immediate-context calls internally unless created
/// with SINGLETHREADED, so Map/CopyResource/Present are safe from the decode
/// thread. Keeping them off the main actor is deliberate: it removes the
/// per-frame main-thread hop and the view-graph update that the old
/// ImageFormats path required.
/// D3D11 裝置預設會在內部序列化 immediate context 的呼叫（除非以 SINGLETHREADED
/// 建立），因此可安全地從解碼執行緒呼叫 Map/CopyResource/Present。刻意不放在
/// 主執行者上：可省去每幀切回主執行緒，以及舊 ImageFormats 路徑所需的 view
/// graph 更新。
final class P6VideoSurfaceBox: @unchecked Sendable {
    private let lock = NSLock()
    private var surface: D3D11VideoSurface?

    func set(_ surface: D3D11VideoSurface?) {
        lock.lock()
        defer { lock.unlock() }
        self.surface = surface
    }

    func withSurface<T>(_ body: (D3D11VideoSurface) throws -> T) rethrows -> T? {
        lock.lock()
        defer { lock.unlock() }
        guard let surface else { return nil }
        return try body(surface)
    }
}

/// Result holder for the EnumThreadWindows callback, which is a C function
/// pointer and so cannot capture anything.
/// EnumThreadWindows 的 callback 是 C 函式指標、無法捕捉外部變數，因此用它來
/// 承接結果。
final class P6WindowSearch {
    var hwnd: HWND?
}

/// Applies `-maximized` once the XAML window exists.
///
/// There is no window handle at app start, so this is driven from the video
/// view's first update, which runs on the main actor after the window is up.
/// App 啟動當下還沒有視窗控制代碼，因此改由影片 view 的首次更新觸發：該時點在
/// 主執行者上執行，視窗已經存在。
enum P6WindowFlags {
    /// Forwarded from ``P6WindowRequests`` so both platforms read one parse,
    /// the same arrangement ``isBothGPU`` uses for ``P6DecoderFlags``.
    /// 由 ``P6WindowRequests`` 轉發，讓兩個平台共用同一次解析；``isBothGPU`` 對
    /// ``P6DecoderFlags`` 也是相同安排。
    static var isMaximizedRequested: Bool { P6WindowRequests.isMaximized }

    /// `-calib` fills the swap chain with a measurable pattern instead of
    /// video, so one screenshot gives the exact mapping from swap chain pixels
    /// to screen pixels. This is the regression check for the viewport maths.
    /// `-calib` 會以可量測的圖樣填滿 swap chain 而非影片，單張截圖即可得知 swap
    /// chain 像素與螢幕像素的精確對應；這是 viewport 計算的迴歸檢查方式。
    static let isCalibration = CommandLine.arguments.contains("-calib")

    /// `-pipe-mb <n>` overrides the decoder pipe's buffer size, to measure what
    /// the buffer is actually worth. Default is two frames, capped at 32 MB.
    /// `-pipe-mb <n>` 可覆寫解碼管線的緩衝區大小，用來實測緩衝區究竟值多少。
    /// 預設為兩張影格，上限 32 MB。
    static let pipeBufferBytes: Int? = {
        guard let index = CommandLine.arguments.firstIndex(of: "-pipe-mb"),
              index + 1 < CommandLine.arguments.count,
              let megabytes = Int(CommandLine.arguments[index + 1]),
              megabytes > 0
        else {
            return nil
        }
        return megabytes << 20
    }()

    /// The pixel format for the whole session, decided once because the
    /// decoder has to be told before it emits a single frame and the surface
    /// has to agree with it.
    ///
    /// NV12 is chosen automatically wherever the machine can convert it, which
    /// is a capability probe rather than a check for a particular GPU vendor.
    /// `-rgba` forces the old path as the A/B control; `-nv12` states the
    /// intent explicitly but still defers to the probe, because forcing a
    /// format the GPU cannot convert would only produce a black window.
    /// 整個 session 的像素格式只決定一次，因為解碼器在輸出任何影格之前就必須被
    /// 告知，且表面也必須與之一致。只要本機能轉換就自動採用 NV12 —— 這是能力
    /// 探測，而非判斷 GPU 廠商。`-rgba` 可強制走舊路徑作為對照組；`-nv12` 用來
    /// 明示意圖，但仍以探測結果為準，因為強制使用 GPU 無法轉換的格式只會得到
    /// 一片黑。
    static let pixelFormat: VideoPixelFormat = {
        // Calibration writes RGBA bytes by hand to measure geometry, which is
        // format-independent, so it stays on the simple path.
        // 校準圖樣是手寫 RGBA 位元組來量測幾何，而幾何與格式無關，因此維持在簡單
        // 的路徑上。
        if isCalibration || CommandLine.arguments.contains("-rgba") {
            return .rgba
        }
        return D3D11VideoSurface.nv12Support(for: presentationGPU).isSupported
            ? .nv12 : .rgba
    }()

    /// `-amd` / `-nvidia` / `-both-gpu` select which GPU does what.
    ///
    /// `-both-gpu` decodes on the Nvidia card and presents on the display's
    /// adapter, which is the only split that makes sense here: the swap chain
    /// has to be composed where the display is, and decoding is the only other
    /// stage that can move.
    /// `-amd`／`-nvidia`／`-both-gpu` 決定哪張 GPU 負責什麼。`-both-gpu` 由 Nvidia
    /// 解碼、由顯示器所屬的介面卡呈現，這也是此處唯一合理的分工：swap chain 必須
    /// 在顯示器所在的介面卡上合成，而解碼是唯一能搬動的另一個階段。
    /// Kept as an alias so the Windows-only members below read as before; the
    /// flag itself lives in ``P6DecoderFlags`` because the decoder needs it on
    /// every platform.
    /// 保留為別名，讓下方 Windows 專屬成員的寫法維持不變；旗標本身位於
    /// ``P6DecoderFlags``，因為解碼器在所有平台都需要它。
    static var isBothGPU: Bool { P6DecoderFlags.isBothGPU }

    static var presentationGPU: GPUPreference {
        if CommandLine.arguments.contains("-no-gpu") { return .software }
        if isBothGPU { return .display }
        if CommandLine.arguments.contains("-nvidia") { return .nvidia }
        if CommandLine.arguments.contains("-amd") { return .amd }
        return .display
    }

    private static var didLogMetrics = false

    /// Retried on every layout pass until it takes: the backend applies its
    /// own size after the window appears, which undoes an early maximize.
    /// 每次版面配置都重試直到生效：視窗出現後 backend 會再套用自己的尺寸，
    /// 過早的最大化會被蓋掉。
    /// `-topmost` keeps the window above others without needing focus, which
    /// is what makes an unattended screenshot capture it: a background process
    /// cannot take the foreground on Windows, so activating the window from a
    /// script does not work.
    /// `-topmost` 讓視窗不需焦點也保持在最上層，無人值守的螢幕擷取才能拍到它：
    /// Windows 不允許背景行程搶前景，因此由指令稿啟動視窗是行不通的。
    static let isTopmostRequested = CommandLine.arguments.contains("-topmost")

    static func applyIfNeeded() {
        guard let hwnd = topLevelWindow() else { return }
        logMetricsOnce(hwnd)
        if isTopmostRequested {
            // Re-applied every time rather than once: the backend resizes the
            // window with its own SetWindowPos, which drops the topmost state.
            // HWND_TOPMOST is `((HWND)-1)`, a macro Swift does not import.
            // 每次都重新套用而非只做一次：backend 會以自己的 SetWindowPos 調整
            // 視窗尺寸，那會清掉置頂狀態。
            // HWND_TOPMOST 是 `((HWND)-1)` 巨集，Swift 不會匯入。
            _ = SetWindowPos(
                hwnd, HWND(bitPattern: -1), 0, 0, 0, 0,
                UINT(SWP_NOMOVE | SWP_NOSIZE | SWP_NOACTIVATE)
            )
        }
        // Re-applied for the first few seconds rather than latched on the
        // first success: the backend applies its own window size a moment
        // after the window appears, which un-maximizes it again, and latching
        // as soon as IsZoomed was once true left the window at that size.
        // The window is stable by then, so after the grace period the user is
        // free to restore it without the app fighting back.
        // 在最初幾秒內持續重新套用，而不是成功一次就閂住：視窗出現後不久 backend
        // 會套用自己的尺寸而再次取消最大化，若在 IsZoomed 第一次為真時就閂住，
        // 視窗就會停在那個尺寸。過了寬限期視窗已經穩定，使用者要還原視窗時
        // app 也不會再跟他搶。
        hideOwnConsoleOnce()

        // The grace period runs from the moment the window first exists, not
        // from process start: the window takes several seconds to appear, so a
        // clock started at launch had already expired by the time there was
        // anything to activate or maximise.
        // 寬限期自「視窗首次存在」開始計時，而非從行程啟動：視窗要數秒才會出現，
        // 若從啟動就計時，等到有東西可以啟動或最大化時早已過期。
        let now = ProcessInfo.processInfo.systemUptime
        if windowFoundUptime == nil {
            windowFoundUptime = now
        }
        guard let since = windowFoundUptime, now - since < 5 else { return }

        // Retried until the window actually holds the foreground, then left
        // alone. Asserting it continuously (as -topmost does) breaks clicking
        // controls and puts the file picker behind the window.
        // 重試到視窗真正取得前景為止，之後不再干涉。持續強制（如 -topmost 的作法）
        // 會讓控制項無法點選，也會讓檔案對話框跑到視窗後面。
        if GetForegroundWindow() != hwnd {
            _ = SetForegroundWindow(hwnd)
            _ = BringWindowToTop(hwnd)
        }

        // Re-applied through the grace period rather than latched on the first
        // success: the backend applies its own window size a moment after the
        // window appears, which un-maximizes it again.
        // 在寬限期內持續重新套用，而非成功一次就閂住：視窗出現後不久 backend 會
        // 套用自己的尺寸，那會再次取消最大化。
        guard isMaximizedRequested, !IsZoomed(hwnd) else { return }
        _ = ShowWindow(hwnd, SW_MAXIMIZE)
    }

    private static var windowFoundUptime: Double?
    private static var didHideConsole = false

    /// Hides the console window, but only when this process owns it.
    ///
    /// SwiftPM builds a console-subsystem executable, so launching P6 from
    /// Explorer gives it a console window of its own. That window belongs to
    /// P6 and competes with the player for activation, which is what "it
    /// changed to the terminal" is: the terminal is P6's own console. When P6
    /// is started from a shell the console is the shell's, shared with other
    /// processes, and hiding it would take the user's terminal away -- so the
    /// process list decides.
    /// 隱藏主控台視窗，但僅限本行程擁有它時。SwiftPM 產生的是 console 子系統的執行
    /// 檔，因此從檔案總管啟動 P6 會給它一個自己的主控台視窗；該視窗屬於 P6，會與
    /// 播放器爭奪啟動狀態 —— 所謂「跳到 terminal」指的就是 P6 自己的主控台。若 P6
    /// 是從 shell 啟動，主控台是該 shell 的、且由多個行程共用，隱藏它等於奪走使用者
    /// 的終端機，因此以附加於主控台的行程數量來判斷。
    private static func hideOwnConsoleOnce() {
        guard !didHideConsole else { return }
        didHideConsole = true

        guard let console = GetConsoleWindow() else { return }
        var processes: [DWORD] = Array(repeating: 0, count: 4)
        let count = processes.withUnsafeMutableBufferPointer { buffer in
            GetConsoleProcessList(buffer.baseAddress, DWORD(buffer.count))
        }
        guard count == 1 else { return }
        _ = ShowWindow(console, SW_HIDE)
        P6Diagnostics.write("window: hid this process's own console")
    }

    /// The numbers needed to work out how a swap chain's pixels map onto the
    /// panel: the window's DPI, its client size in physical pixels, and the
    /// screen size this process sees (which is the virtualised size if the
    /// process is not per-monitor DPI aware).
    /// 用來推算 swap chain 像素如何對應到面板的數據：視窗 DPI、client 區的實體
    /// 像素尺寸，以及本行程看到的螢幕尺寸（若行程非 per-monitor DPI aware，這會
    /// 是虛擬化後的尺寸）。
    private static func logMetricsOnce(_ hwnd: HWND) {
        guard !didLogMetrics else { return }
        didLogMetrics = true
        var client = RECT()
        _ = GetClientRect(hwnd, &client)
        P6Diagnostics.write(
            "window metrics: dpi \(GetDpiForWindow(hwnd)) "
                + "client \(client.right - client.left)x\(client.bottom - client.top) px, "
                + "screen \(GetSystemMetrics(SM_CXSCREEN))x\(GetSystemMetrics(SM_CYSCREEN)) px, "
                + "systemDpi \(GetDpiForSystem()), "
                + "display mode \(displayMode().x)x\(displayMode().y) px, "
                + "virtualization \(virtualizationFactor), "
                + "monitor dpi \(monitorDPI(for: hwnd).map(String.init) ?? "unknown")"
        )
    }

    /// The display's real pixel mode, which `EnumDisplaySettingsW` reports
    /// regardless of the process's DPI awareness.
    /// `EnumDisplaySettingsW` 回報的是顯示器真實的像素模式，不受行程 DPI
    /// awareness 影響。
    private static func displayMode() -> SIMD2<Int> {
        // ENUM_CURRENT_SETTINGS is `((DWORD)-1)`, which Swift imports as an
        // unsigned constant while the parameter is signed, so spell it out.
        // ENUM_CURRENT_SETTINGS 是 `((DWORD)-1)`，Swift 會匯入成無號常數，但參數
        // 是有號型別，因此直接寫出數值。
        let currentSettings = DWORD.max
        var mode = DEVMODEW()
        mode.dmSize = WORD(MemoryLayout<DEVMODEW>.size)
        guard EnumDisplaySettingsW(nil, currentSettings, &mode) else {
            return SIMD2(0, 0)
        }
        return SIMD2(Int(mode.dmPelsWidth), Int(mode.dmPelsHeight))
    }

    /// How much DWM stretches this process's output to reach real pixels.
    ///
    /// A process that is only system-DPI aware is handed a virtualised screen
    /// size and its output is stretched to the monitor's real scaling. XAML's
    /// `rasterizationScale` describes DIPs to *process* pixels, while a D3D
    /// swap chain is composed in *real* pixels, so a swap chain has to be this
    /// much larger again to cover the same area.
    /// 僅具 system DPI awareness 的行程會拿到虛擬化的螢幕尺寸，其輸出再由 DWM
    /// 拉伸到顯示器真實的縮放比例。XAML 的 `rasterizationScale` 描述的是 DIP 對
    /// 「行程像素」，而 D3D swap chain 是以「真實像素」合成，因此 swap chain 還
    /// 要再放大這個倍率才能覆蓋同一塊區域。
    static var virtualizationFactor: Double {
        let real = Double(displayMode().x)
        let seen = Double(GetSystemMetrics(SM_CXSCREEN))
        guard real > 0, seen > 0 else { return 1 }
        return real / seen
    }

    /// The monitor's own effective DPI.
    ///
    /// `GetDpiForWindow` reports the DPI the *process* works in, which for a
    /// system-DPI-aware process is the system setting rather than the
    /// monitor's. A composition swap chain is composed against the monitor, so
    /// this is the number its pixels are measured in.
    ///
    /// Loaded from shcore.dll at runtime, matching how `HWNDInterop.swift`
    /// reaches APIs that aren't in a linked import library.
    /// `GetDpiForWindow` 回報的是「行程」所使用的 DPI；對僅具 system DPI
    /// awareness 的行程來說那是系統設定值，而非顯示器的值。composition swap
    /// chain 是對著顯示器合成，因此其像素是以此為單位。
    /// 以執行期載入 shcore.dll 取得，作法與 `HWNDInterop.swift` 取用未連結匯入
    /// 函式庫之 API 的方式一致。
    static func monitorDPI(for hwnd: HWND) -> UInt32? {
        typealias GetDpiForMonitor = @convention(c) (
            HMONITOR?, Int32, UnsafeMutablePointer<UINT>?, UnsafeMutablePointer<UINT>?
        ) -> HRESULT

        guard let library = "shcore.dll".withCString(encodedAs: UTF16.self, LoadLibraryW) else {
            return nil
        }
        defer { FreeLibrary(library) }
        guard let symbol = GetProcAddress(library, "GetDpiForMonitor") else { return nil }
        let getDpiForMonitor = unsafeBitCast(symbol, to: GetDpiForMonitor.self)

        guard let monitor = MonitorFromWindow(hwnd, DWORD(MONITOR_DEFAULTTONEAREST)) else {
            return nil
        }
        var x: UINT = 0
        var y: UINT = 0
        // MDT_EFFECTIVE_DPI == 0
        guard getDpiForMonitor(monitor, 0, &x, &y) >= 0, x > 0 else { return nil }
        return x
    }


    /// The player window's title, which is what identifies it. Matching by
    /// title rather than taking the thread's first visible window is what makes
    /// this reliable: the process owns other windows, and picking the wrong one
    /// meant maximising and activating something that was not the player.
    /// 播放器視窗的標題，用來辨識它。以標題比對、而非取執行緒的第一個可見視窗，才
    /// 是可靠的作法：本行程還擁有其他視窗，挑錯的結果就是把不是播放器的東西最大化
    /// 並帶到前景。
    static let windowTitle = "P6 stream player"

    private static func topLevelWindow() -> HWND? {
        let search = P6WindowSearch()
        _ = EnumThreadWindows(
            GetCurrentThreadId(),
            { hwnd, lParam in
                guard let hwnd, IsWindowVisible(hwnd) else { return true }
                guard let raw = UnsafeMutableRawPointer(bitPattern: Int(lParam)) else {
                    return true
                }

                var title = [WCHAR](repeating: 0, count: 256)
                let length = GetWindowTextW(hwnd, &title, Int32(title.count))
                guard length > 0,
                      String(decodingCString: title, as: UTF16.self)
                        == P6WindowFlags.windowTitle
                else {
                    return true
                }

                Unmanaged<P6WindowSearch>.fromOpaque(raw)
                    .takeUnretainedValue()
                    .hwnd = hwnd
                return false
            },
            LPARAM(Int(bitPattern: Unmanaged.passUnretained(search).toOpaque()))
        )
        // Never fall back to GetForegroundWindow: before the XAML window
        // exists that is whatever the user was using -- the terminal that
        // launched P6 -- and maximising or activating it is exactly what this
        // was meant to do to P6's own window. Returning nil just means trying
        // again on the next layout pass, by which time the window exists.
        // 絕不退回 GetForegroundWindow：XAML 視窗尚未建立時，那是使用者當下正在用的
        // 視窗 —— 也就是啟動 P6 的終端機 —— 而最大化與啟動本來是要作用在 P6 自己的
        // 視窗上。回傳 nil 只代表下一次版面配置再試一次，屆時視窗已經存在。
        return search.hwnd
    }
}

final class P6D3D11SpikeCoordinator {
    var device: RawD3D11Device?
    var panel: RawSwapChainPanel?
    var presentCount = 0
}

final class P6D3D11VideoCoordinator {
    var panel: RawSwapChainPanel?
    var surface: D3D11VideoSurface?
    /// Stops retrying after a genuine failure, so the log is not spammed on
    /// every layout pass.
    /// 真正失敗後不再重試，避免每次版面配置都寫入相同的 log。
    var setupFailed = false
    var configuredSize: SIMD2<UInt32>?
    var configuredViewport: VideoViewport?
}

/// Hosts the video SwapChainPanel over the video viewport.
///
/// A plain `WinUI.Canvas` is the representable element -- it is a projected
/// swift-winui type, so its wrapper works -- and the SwapChainPanel is added
/// as its child through raw COM.
/// 代表元件使用一般的 `WinUI.Canvas`：它是 swift-winui 已投影的型別，包裝可正常
/// 運作；SwapChainPanel 則以原始 COM 加入為其子元件。
struct P6D3D11VideoView: WinUIElementRepresentable {
    typealias WinUIElementType = WinUI.Canvas
    typealias Coordinator = P6D3D11VideoCoordinator

    var surfaceBox: P6VideoSurfaceBox
    var width: Int32
    var height: Int32
    /// The decoder's output size, which is what the swap chain has to match.
    /// 解碼輸出尺寸，swap chain 必須與其一致。
    var frameWidth: UInt32
    var frameHeight: UInt32

    func makeCoordinator() -> Coordinator {
        P6D3D11VideoCoordinator()
    }

    func makeWinUIElement(context: Context) -> WinUI.Canvas {
        WinUI.Canvas()
    }

    /// A `Canvas` never measures its children, so the default implementation
    /// -- which asks the element for its desired size -- reports 0x0 here.
    /// The layout then centres a zero-sized view, which put the top-left of
    /// the swap chain in the middle of the video area and let the rest be
    /// clipped away.
    /// `Canvas` 不會量測子元件，因此預設實作（詢問元件的 desired size）在此會回報
    /// 0x0。版面配置便把一個零尺寸的 view 置中，導致 swap chain 的左上角落在影片
    /// 區域的正中央，其餘部分則被裁切掉。
    func sizeThatFits(
        _ proposal: ProposedViewSize, winUIElement: WinUI.Canvas, context: Context
    ) -> ViewSize {
        ViewSize(Double(width), Double(height))
    }

    func updateWinUIElement(_ winUIElement: WinUI.Canvas, context: Context) {
        P6WindowFlags.applyIfNeeded()

        let coordinator = context.coordinator
        guard !coordinator.setupFailed else { return }

        do {
            if coordinator.surface == nil {
                let panel = try RawSwapChainPanel()
                P6Diagnostics.write(
                    "d3d11 surface: activated \(panel.runtimeClassName)"
                )
                try panel.setSize(width: Double(width), height: Double(height))
                try panel.attach(to: winUIElement)
                coordinator.panel = panel
                let surface = try D3D11VideoSurface(
                    panel: panel,
                    gpu: P6WindowFlags.presentationGPU,
                    format: P6WindowFlags.pixelFormat
                )
                coordinator.surface = surface
                P6Diagnostics.write(
                    "d3d11 surface: panel attached \(width)x\(height), "
                        + surface.adapterReport
                        + ", format \(surface.format.rawValue) "
                        + "(\(D3D11VideoSurface.nv12Support(for: P6WindowFlags.presentationGPU).report))"
                )
            }
            guard let surface = coordinator.surface else { return }

            // The swap chain is bound to the panel here, on the UI thread,
            // because SetSwapChain is UI-thread only. The decode thread only
            // maps textures and presents.
            // swap chain 在此處（UI 執行緒）綁定到面板，因為 SetSwapChain 僅能於
            // UI 執行緒呼叫；解碼執行緒只負責對映 texture 與呈現。
            // The swap chain is composed in the display's real pixels, so the
            // buffer has to be the panel's size in those, not in DIPs.
            // swap chain 以顯示器的真實像素合成，因此 buffer 要用面板在真實像素下
            // 的尺寸，而不是 DIP。
            guard let rasterizationScale = winUIElement.xamlRoot?.rasterizationScale,
                  rasterizationScale > 0
            else {
                return
            }
            let viewport = VideoViewport(
                width: Double(width),
                height: Double(height),
                pixelsPerDIP: rasterizationScale
            )

            let size = SIMD2(frameWidth, frameHeight)
            guard coordinator.configuredSize != size
                || coordinator.configuredViewport != viewport
            else {
                return
            }

            let needsRebuild = surface.needsRebuild(
                for: viewport, frameWidth: frameWidth, frameHeight: frameHeight
            )
            if needsRebuild {
                // Detach first: withSurface holds a lock the decode thread also
                // takes, so this waits for any frame currently being written
                // before the pool is torn down.
                // 先解除掛載：withSurface 與解碼執行緒共用同一把鎖，因此這裡會等待
                // 正在寫入的影格完成，才會釋放舊的 texture pool。
                surfaceBox.set(nil)
            }
            try surface.setViewport(
                viewport, frameWidth: frameWidth, frameHeight: frameHeight
            )
            coordinator.configuredSize = size
            coordinator.configuredViewport = viewport
            surfaceBox.set(surface)

            let actual = (try? coordinator.panel?.actualSize()) ?? SIMD2(0, 0)
            P6Diagnostics.write(
                "d3d11 surface: frame \(frameWidth)x\(frameHeight), "
                    + "viewport \(viewport.width)x\(viewport.height) dip "
                    + "(\(viewport.pixelSize.x)x\(viewport.pixelSize.y) px), "
                    + "panel actual \(actual.x)x\(actual.y) dip, "
                    + "rasterization scale \(rasterizationScale)"
            )

            if P6WindowFlags.isCalibration, needsRebuild {
                drawCalibrationPattern(
                    surface: surface, width: Int(frameWidth), height: Int(frameHeight)
                )
            }
        } catch {
            coordinator.setupFailed = true
            coordinator.surface = nil
            surfaceBox.set(nil)
            P6Diagnostics.write("d3d11 surface: setup failed (\(error))")
        }
    }

    /// Fills the swap chain with a pattern whose geometry is known exactly, so
    /// a single screenshot measures how swap chain pixels land on screen: the
    /// red edge marks the buffer's bounds, the green cross its centre, and the
    /// corner blocks say which corner survived any clipping.
    /// 以幾何完全已知的圖樣填滿 swap chain，單張截圖即可量出 swap chain 像素如何
    /// 落在螢幕上：紅色邊框標示 buffer 邊界、綠色十字標示中心，角落色塊則指出被
    /// 裁切後保留的是哪一角。
    private func drawCalibrationPattern(
        surface: D3D11VideoSurface, width: Int, height: Int
    ) {
        let edge = 8
        let corner = min(width, height) / 8
        do {
            try surface.writeFrame { destination, rowPitch, _ in
                for y in 0..<height {
                    let row = destination.advanced(by: y * rowPitch)
                        .assumingMemoryBound(to: UInt8.self)
                    for x in 0..<width {
                        var color: (UInt8, UInt8, UInt8) = (40, 40, 40)
                        if x < edge || y < edge || x >= width - edge || y >= height - edge {
                            color = (255, 0, 0)
                        } else if abs(x - width / 2) < edge || abs(y - height / 2) < edge {
                            color = (0, 255, 0)
                        } else if x < corner, y < corner {
                            color = (255, 255, 255)
                        } else if x >= width - corner, y >= height - corner {
                            color = (0, 160, 255)
                        }
                        let pixel = row + x * 4
                        pixel[0] = color.0
                        pixel[1] = color.1
                        pixel[2] = color.2
                        pixel[3] = 255
                    }
                }
            }
            try surface.present()
            P6Diagnostics.write("d3d11 surface: calibration pattern presented")
        } catch {
            P6Diagnostics.write("d3d11 surface: calibration failed (\(error))")
        }
    }

    static func dismantleWinUIElement(_: WinUI.Canvas, coordinator: Coordinator) {
        coordinator.surface = nil
        coordinator.panel = nil
    }
}

struct P6D3D11SpikeView: WinUIElementRepresentable {
    typealias WinUIElementType = WinUI.Canvas
    typealias Coordinator = P6D3D11SpikeCoordinator

    func makeCoordinator() -> Coordinator {
        P6D3D11SpikeCoordinator()
    }

    func makeWinUIElement(context: Context) -> WinUI.Canvas {
        let canvas = WinUI.Canvas()

        // Log between every step so a failure is attributable to one call.
        P6Diagnostics.write("d3d11 spike step 1: activating SwapChainPanel")
        let panel = try! RawSwapChainPanel()
        P6Diagnostics.write("d3d11 spike step 2: activated \(panel.runtimeClassName)")

        try! panel.setSize(width: 120, height: 90)
        try! panel.attach(to: canvas)
        P6Diagnostics.write("d3d11 spike step 3: panel added to canvas")

        let device = try! RawD3D11Device()
        P6Diagnostics.write("d3d11 spike step 4: D3D11 device created")

        try! device.attachSwapChain(to: panel.native, width: 120, height: 90)
        P6Diagnostics.write("d3d11 spike step 5: swap chain attached to panel")

        context.coordinator.device = device
        context.coordinator.panel = panel
        return canvas
    }

    func updateWinUIElement(_ winUIElement: WinUI.Canvas, context: Context) {
        // Present after layout rather than during creation: at creation time
        // the panel isn't in the visual tree yet, so a composition swap
        // chain presented then may never reach the screen.
        guard let device = context.coordinator.device else { return }
        try? device.clearAndPresent(r: 1, g: 0, b: 1, a: 1)
        context.coordinator.presentCount += 1
        P6Diagnostics.write(
            "d3d11 spike: present #\(context.coordinator.presentCount) "
                + "actualSize \(winUIElement.actualWidth)x\(winUIElement.actualHeight)"
        )
    }
}
#endif

// P6 stream player test app:
// - Select MP4, WebM, Y4M, or Y4M.ZST input.
// - Decode through FFmpeg; Zstd input is streamed through zstd first.
// - Exercise playback, stop, timeline seek, speed, output FPS, output
//   resolution controls, and audio playback for inputs with audio tracks.
//
// Runtime dependencies: ffmpeg, ffprobe, and (for .zst input) zstd on PATH.
// On macOS, Homebrew and MacPorts tool paths are searched even when PATH is
// minimal.
// Renderer flags: Metal is the default; -core selects Core Animation. If both
// flags are present, the last renderer flag wins.
// 渲染旗標：Metal 為預設值；-core 選擇 Core Animation。若同時提供兩者，
// 最後一個渲染旗標會生效。
// --debug enables full-frame duplicate checks and detailed frame diagnostics.
// --debug 會啟用完整影格重複檢查與詳細的逐幀診斷。
// --frame-drop drops video frames that miss the audio-anchored deadline.
// Frame dropping is disabled by default.
// --frame-drop 會丟棄錯過音訊基準期限的視訊影格；預設不丟棄影格。

enum P6RenderingBackend: String, Sendable {
    case metal
    case core

    // The last rendering flag wins; Metal is the default.
    // 最後一個渲染旗標會生效；Metal 是預設值。
    static func selected(from arguments: [String]) -> Self {
        arguments.reduce(.metal) { selected, argument in
            switch argument {
                case "-metal": .metal
                case "-core": .core
                default: selected
            }
        }
    }

    var label: String {
        switch self {
            case .metal: "Metal (default, -metal)"
            case .core: "Core Animation (-core)"
        }
    }
}

@main
@HotReloadable
struct P6StreamPlayerApp: App {
    var body: some Scene {
        WindowGroup("P6 stream player") {
            #hotReloadable {
                P6StreamPlayerView()
            }
        }
        .defaultSize(width: 1_120, height: 800)
    }
}

struct P6StreamPlayerView: View {
    @State var player = P6StreamPlayerModel()
    @State var didLoadStartupInput = false

    @Environment(\.chooseFile) var chooseFile

    #if os(macOS) || os(Linux)
    // The backend-owned window comes from the environment. This is reliable
    // during onAppear, unlike NSApp.keyWindow which may still be nil.
    // backend 所管理的視窗由 environment 提供；onAppear 執行時此方式可靠，
    // 不會遇到 NSApp.keyWindow 仍為 nil 的時序問題。
    //
    // Linux uses it for `-maximized`. Windows cannot: its window is found by
    // enumerating the thread's windows and matching the title, because the
    // maximize has to be re-applied for several seconds after the window
    // appears and so cannot hang off a single view update.
    // Linux 用它來處理 `-maximized`。Windows 無法沿用：該平台是列舉執行緒視窗並比對
    // 標題來取得視窗，因為最大化必須在視窗出現後持續重試數秒，無法只掛在單次 view
    // 更新上。
    @Environment(\.window) var enclosingWindow
    #endif

    let speedOptions = ["1x", "2x", "3x"]
    let fpsOptions = ["30", "45", "60"]
    let resolutionOptions = P6OutputResolution.allCases.map(\.label)

    var body: some View {
        VStack(spacing: 12) {
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 4) {
                    Text("P6: Zstd stream player")
                        .font(.system(size: 20))

                    Text(player.selectedFileName)
                        .frame(maxWidth: .infinity, alignment: .leading)

                    #if os(macOS)
                    Text("Renderer: \(player.renderingBackend.label)")
                        .frame(maxWidth: .infinity, alignment: .leading)
                    #endif
                }

                #if os(Windows)
                // Phase 0/1 spike: confirms the SwapChainPanel activation +
                // D3D11 device/swapchain/present path actually renders,
                // before wiring real video frames into it. Should show as a
                // solid magenta rectangle. See plan at
                // C:\Users\lowei\.claude\plans\quizzical-jingling-music.md.
                //
                // Gated behind -d3d-spike (default off): a crash was observed
                // right at first-frame publish while this was always-on, so
                // it's opt-in until the interaction with the normal video
                // path is root-caused.
                if CommandLine.arguments.contains("-d3d-spike") {
                    P6D3D11SpikeView()
                        .frame(width: 120, height: 90)
                }
                #endif

                Spacer()

                Button("Choose file") {
                    Task {
                        guard let file = await chooseFile(
                            title: "Choose MP4, WebM, Y4M, or Y4M.ZST stream",
                            defaultButtonLabel: "Open",
                            initialDirectory: P6StreamPlayerModel.suggestedInputDirectory,
                            allowSelectingFiles: true,
                            allowSelectingDirectories: false
                        ) else {
                            return
                        }
                        player.load(file)
                    }
                }
            }

            #if os(iOS) || os(tvOS) || os(watchOS) || os(visionOS)
            // Said here, not only in the status line at the bottom: P6's
            // layout is a fixed 960pt wide and taller than an iPhone screen,
            // so the status line is off the bottom edge and the reason would
            // never be read. Short lines because only the left ~40 characters
            // of each row are on screen.
            // 寫在此處而不只寫在底部的狀態列：P6 的版面固定為 960pt 寬且高於 iPhone
            // 螢幕，狀態列會落在畫面下緣之外，該原因將永遠不會被讀到。行文保持簡短，
            // 因為每一列只有左側約 40 個字元在畫面內。
            //
            // Width 960 like the rows below, not `maxWidth: .infinity`: a
            // row sized to infinity is laid out from a much wider origin here
            // and starts about 360pt in, i.e. past the right edge of a phone
            // screen. Measured -- the first attempt used .infinity and the
            // screenshot showed four characters of each line.
            // 與下方各列一樣採 960 寬，而非 `maxWidth: .infinity`：在此處以無限寬
            // 排版的列，其起點會落在約 360pt 之後，也就是超出手機螢幕右緣。這是實測
            // 結果——第一版用了 .infinity，截圖上每行只看得到四個字元。
            VStack(alignment: .leading, spacing: 2) {
                Text("Playback unavailable on iOS: an app here")
                Text("cannot start another program, and P6")
                Text("decodes by running ffmpeg. The rest of")
                Text("this screen still works.")
            }
            .frame(width: 960, alignment: .leading)
            #elseif os(Android)
            VStack(alignment: .leading, spacing: 2) {
                Text("Playback unavailable on Android: no")
                Text("ffmpeg is installed on the device, and P6")
                Text("decodes by running ffmpeg. The rest of")
                Text("this screen still works.")
            }
            .frame(width: 960, alignment: .leading)
            #endif

            ZStack(alignment: .center) {
                Color.black
                    .frame(width: 960, height: 540)

                #if os(macOS)
                if player.hasVideoFrame {
                    if player.renderingBackend == .metal {
                        P6MetalVideoView(store: player.frameStore)
                            .frame(width: 960, height: 540)
                    } else {
                        P6CoreVideoView(store: player.frameStore)
                            .frame(width: 960, height: 540)
                    }
                } else if player.isLoading {
                    ProgressView("Decoding frame...")
                } else {
                    Text("Choose a stream to begin")
                }
                #elseif os(Windows)
                // The SwapChainPanel draws the video itself; this view only
                // hosts it and keeps its swap chain sized to the decoder.
                // 影片由 SwapChainPanel 自行繪製，此 view 僅負責承載它，並讓其
                // swap chain 與解碼輸出尺寸保持一致。
                P6D3D11VideoView(
                    surfaceBox: player.surfaceBox,
                    width: 960,
                    height: 540,
                    frameWidth: UInt32(player.outputResolution.width),
                    frameHeight: UInt32(player.outputResolution.height)
                )
                .frame(width: 960, height: 540)
                #else
                if let frame = player.frame {
                    SwiftCrossUI.Image(frame)
                        .resizable()
                        .frame(width: 960, height: 540)
                } else if player.isLoading {
                    ProgressView("Decoding frame...")
                } else {
                    #if os(iOS) || os(tvOS) || os(watchOS) || os(visionOS)
                    // Leading rather than centred, and light rather than the
                    // default label colour: this box is 960pt wide on a 393pt
                    // screen, so its centre is off-screen, and its fill is
                    // black. Centred dark text here would have been present
                    // and invisible -- which is exactly the "silently does
                    // nothing" reading this notice exists to prevent. The full
                    // reason is in the line above the box and in the status
                    // line; this only keeps the black rectangle from looking
                    // like a broken video surface.
                    // 靠左而非置中、淺色而非預設標籤色：此方框在 393pt 寬的螢幕上有
                    // 960pt 寬，中心點落在畫面之外，且底色為黑。置中的深色文字會是
                    // 「存在但看不見」——正是本提示要避免的那種「看起來什麼都沒做」。
                    // 完整原因寫在方框上方那一行與狀態列；此處只是讓這個黑色矩形不
                    // 至於被誤讀成壞掉的影像表面。
                    Text("Playback unavailable on iOS")
                        .foregroundColor(.white)
                        .padding(12)
                        .frame(width: 960, alignment: .leading)
                    #elseif os(Android)
                    Text("Playback unavailable on Android")
                        .foregroundColor(.white)
                        .padding(12)
                        .frame(width: 960, alignment: .leading)
                    #else
                    Text("Choose a stream to begin")
                    #endif
                }
                #endif
            }
            .frame(width: 960, height: 540)
            .cornerRadius(4)

            VStack(spacing: 4) {
                Slider(
                    value: player.$seekPosition.onChange { value in
                        player.seekPositionChanged(to: value)
                    },
                    in: 0...player.seekUpperBound
                )
                .frame(width: 960)
                .disabled(!player.hasInput || player.seekUpperBound <= 0)

                HStack {
                    Text(
                        "Current: \(player.timeDescription) "
                            + "(\(player.progressDescription))"
                    )
                    .textSelectionEnabled()
                    Spacer()
                    Text("Seek target: \(player.seekDescription)")
                }
                .frame(width: 960)
            }

            HStack(spacing: 6) {
                Button("-5s") {
                    player.seek(by: -5)
                }
                .disabled(!player.hasInput || player.isLoading)

                Button(player.isPlaying || player.isLoading ? "Stop" : "Play") {
                    if player.isPlaying || player.isLoading {
                        player.stop()
                    } else {
                        player.play()
                    }
                }
                .disabled(!player.hasInput)

                Button("+5s") {
                    player.seek(by: 5)
                }
                .disabled(!player.hasInput || player.isLoading)

                Button("Seek") {
                    player.seek(to: player.seekPosition, shouldPlay: player.isPlaying)
                }
                .disabled(!player.hasInput || player.isLoading)

                Text("Speed")
                Picker(
                    of: speedOptions,
                    selection: player.$speedSelection.onChange { _ in
                        player.playbackSettingsChanged()
                    }
                )
                .pickerStyle(.menu)
                .frame(width: 84)

                Text("FPS")
                Picker(
                    of: fpsOptions,
                    selection: player.$fpsSelection.onChange { _ in
                        player.playbackSettingsChanged()
                    }
                )
                .pickerStyle(.menu)
                .frame(width: 84)

                Text("Resolution")
                Picker(
                    of: resolutionOptions,
                    selection: player.$resolutionSelection.onChange { _ in
                        player.playbackSettingsChanged()
                    }
                )
                .pickerStyle(.menu)
                .frame(width: 142)

                Toggle(
                    "Sound",
                    isOn: player.$soundEnabled.onChange { isEnabled in
                        player.soundSettingChanged(isEnabled: isEnabled)
                    }
                )
                .toggleStyle(.button)
                .toggleColor(.blue)
                .disabled(!player.hasInput)

                Toggle(
                    "Frame drop",
                    isOn: player.$frameDropEnabled.onChange { isEnabled in
                        player.frameDropSettingChanged(isEnabled: isEnabled)
                    }
                )
                .toggleStyle(.button)
                .toggleColor(.blue)

                Toggle(
                    "Show resolution",
                    isOn: player.$showsResolution.onChange { isShowing in
                        player.resolutionDisplayChanged(isShowing: isShowing)
                    }
                )
                .toggleStyle(.button)
                .toggleColor(.blue)
                .disabled(!player.hasInput || player.frameDropEnabled)
            }
            .frame(width: 1_040)

            Text(player.statusDescription)
                .frame(width: 960, alignment: .leading)

            if player.showsResolution {
                Text(player.resolutionDescription)
                    .frame(width: 960, alignment: .leading)
            }
        }
        .padding(18)
        .onAppear {
            guard !didLoadStartupInput else { return }
            didLoadStartupInput = true

            #if os(macOS)
            player.installCloseConfirmation(on: enclosingWindow)
            player.installTerminationSignalHandlers()
            P6Diagnostics.write("renderer \(player.renderingBackend.rawValue)")
            #endif

            #if os(Linux)
            // Logged either way, including the type actually found, because a
            // silently ignored flag is what this replaces: `-maximized` was
            // accepted on Linux and did nothing, since it lived in the
            // Windows-only P6WindowFlags. If the cast ever fails the log says
            // so rather than the window merely staying small.
            // 無論成功與否都記錄，並附上實際取得的型別，因為這正是要取代的情況：
            // `-maximized` 過去在 Linux 上被接受卻毫無作用，原因是它位於 Windows 專屬
            // 的 P6WindowFlags。若轉型失敗，日誌會明講，而不是只讓視窗維持原尺寸。
            if P6WindowRequests.isMaximized {
                if let window = enclosingWindow as? Gtk.ApplicationWindow {
                    window.maximize()
                    P6Diagnostics.write("maximize requested")
                } else {
                    P6Diagnostics.write(
                        "maximize skipped: window is "
                            + String(describing: enclosingWindow.map { type(of: $0) })
                    )
                }
            }
            #endif

            if let inputFile = P6StreamPlayerModel.fileFromCommandLine() {
                P6Diagnostics.write(
                    "auto-load \(inputFile.path) "
                        + "autoplay \(P6Diagnostics.isAutoplayEnabled ? "on" : "off") "
                        + "frame-drop \(P6Diagnostics.isFrameDropEnabled ? "on" : "off")"
                )
                player.load(inputFile)
                // Applied after load, which resets the position, and before
                // play so the first decoded frame is already at the requested
                // moment.
                // 在 load 之後套用（load 會重設位置），並在 play 之前完成，讓第一張
                // 解碼出來的影格就位於指定的時間點。
                // Set directly rather than through seekPositionChanged, which
                // clamps against the duration -- and the duration is probed
                // asynchronously, so at this point it is still nil and the
                // clamp collapsed every requested time to zero.
                // 直接設定而不經過 seekPositionChanged：後者會依總長度做 clamp，而
                // 總長度是非同步探測的，此刻仍為 nil，於是任何指定時間都會被壓成 0。
                //
                // This was wrapped in `#if os(Windows)` only because the flag
                // used to live in the Windows-only ``P6WindowFlags``; it has
                // moved to ``P6DecoderFlags``. The surrounding code was always
                // platform-neutral -- `seekPosition` and `currentTime` are
                // ordinary properties and `play()` starts the decoder at
                // `currentTime` on every platform.
                // 這裡原本包在 `#if os(Windows)` 內，純粹是因為該旗標過去位於
                // Windows 專屬的 ``P6WindowFlags``；現已移至 ``P6DecoderFlags``。
                // 周圍的程式碼一向是平台中立的——`seekPosition` 與 `currentTime` 只是
                // 一般屬性，而 `play()` 在所有平台上都從 `currentTime` 啟動解碼器。
                if let seconds = P6DecoderFlags.seekSeconds {
                    player.seekPosition = seconds
                    player.currentTime = seconds
                }
                if P6Diagnostics.isAutoplayEnabled {
                    player.play()
                }
            }
        }
        .onDisappear {
            player.shutdown()
        }
    }
}

@MainActor
final class P6StreamPlayerModel: SwiftCrossUI.ObservableObject {
    static var suggestedInputDirectory: URL? {
        for projectName in ["LZFSE2", "lzfse2"] {
            let candidate = P6HomeDirectory.url
                .appendingPathComponent("proj")
                .appendingPathComponent(projectName)
                .appendingPathComponent("swift_tar")
                .appendingPathComponent("images")
            if FileManager.default.fileExists(atPath: candidate.path) {
                return candidate
            }
        }
        return nil
    }

    /// Media extensions `-f` will match when searching by substring.
    private static let mediaExtensions: Set<String> = [
        "mp4", "webm", "y4m", "zst", "mkv", "mov",
    ]

    /// Resolves the `-f` flag, which avoids re-picking the same file through
    /// the file dialog on every launch.
    ///
    /// - `-f <path>` loads that path directly.
    /// - `-f <substring>` loads the first media file whose name contains that
    ///   substring, searched in the current directory, then the default input
    ///   directory.
    /// - `-f` with no value falls back to `defaultFilePattern`.
    static let defaultFilePattern = "耶利米"

    static func fileFromCommandLine() -> URL? {
        let arguments = CommandLine.arguments.dropFirst()
        guard let flagIndex = arguments.firstIndex(of: "-f") else {
            // No -f: keep supporting a bare positional path.
            guard let path = arguments.first(where: { !$0.hasPrefix("-") }) else {
                return nil
            }
            return URL(fileURLWithPath: path)
        }

        let next = arguments.index(after: flagIndex)
        let value: String
        if next < arguments.endIndex, !arguments[next].hasPrefix("-") {
            value = arguments[next]
        } else {
            value = defaultFilePattern
        }

        if FileManager.default.fileExists(atPath: value) {
            return URL(fileURLWithPath: value)
        }
        return findMediaFile(containing: value)
    }

    private static func findMediaFile(containing substring: String) -> URL? {
        var directories = [
            URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
        ]
        // Also look beside the executable, so -f works no matter which
        // directory P6 was launched from (test_P6.zsh runs it from the repo
        // root, while the sample videos live next to the binary).
        // 同時搜尋執行檔所在目錄，讓 -f 不受啟動目錄影響（test_P6.zsh 由 repo
        // 根目錄啟動，但範例影片放在執行檔旁邊）。
        if let executablePath = CommandLine.arguments.first {
            let executableDirectory = URL(fileURLWithPath: executablePath)
                .deletingLastPathComponent()
            directories.append(executableDirectory)
        }
        if let suggested = suggestedInputDirectory {
            directories.append(suggested)
        }

        for directory in directories {
            let contents = try? FileManager.default.contentsOfDirectory(
                at: directory,
                includingPropertiesForKeys: nil
            )
            let match = contents?
                .filter { mediaExtensions.contains($0.pathExtension.lowercased()) }
                .sorted { $0.lastPathComponent < $1.lastPathComponent }
                .first { $0.lastPathComponent.contains(substring) }
            if let match {
                return match
            }
        }
        return nil
    }

    @SwiftCrossUI.Published
    var frame: ImageFormats.Image<RGBA>?

    #if os(macOS)
    @SwiftCrossUI.Published
    // Publish only the empty/non-empty transition. Publishing every large frame
    // would repeatedly rebuild the view graph and can leave the native view stale.
    // 只發布「沒有影格／已有影格」的狀態轉換。若每個大型影格都發布，會反覆
    // 重建 view graph，並可能讓原生 view 停留在舊影格。
    var hasVideoFrame = false

    let renderingBackend = P6RenderingBackend.selected(from: CommandLine.arguments)
    let frameStore = P6FrameStore()
    private var terminationSignalSources: [DispatchSourceSignal] = []
#endif

    @SwiftCrossUI.Published
    var selectedURL: URL?

    @SwiftCrossUI.Published
    var currentTime: Double = 0

    @SwiftCrossUI.Published
    var seekPosition: Double = 0

    @SwiftCrossUI.Published
    var duration: Double?

    @SwiftCrossUI.Published
    var isPlaying = false

    @SwiftCrossUI.Published
    var isLoading = false

    @SwiftCrossUI.Published
    var status = P6StreamPlayerModel.initialStatus

    /// What the status line says before anything has been loaded. Where P6
    /// cannot run its tools at all, it says so and why up front, rather than
    /// leaving the reason to be discovered by pressing Play.
    /// 尚未載入任何內容時狀態列的內容。在 P6 完全無法執行其外部工具的平台上，它會
    /// 一開始就說明「不能」與原因，而不是留待使用者按下播放才發現。
    static let initialStatus: String = {
        #if os(iOS) || os(tvOS) || os(watchOS) || os(visionOS)
        return
            "Playback is unavailable on this platform: an app here cannot start "
            + "another program, and P6 decodes by running ffmpeg. Everything else "
            + "on this screen still works."
        #elseif os(Android)
        // Android can start a process, but no ffmpeg ships on the device, so the
        // outcome is the same as on iOS and is said up front the same way (user,
        // 2026-10-09). Android 可以啟動行程，但裝置上沒有 ffmpeg,結果與 iOS 相同，所以同樣一開始就說明(使用者,2026-10-09)。
        return
            "Playback is unavailable on this device: no ffmpeg is installed on "
            + "Android, and P6 decodes by running ffmpeg. Everything else on this "
            + "screen still works."
        #else
        return "Ready. ffmpeg, ffprobe, and zstd are searched on PATH plus platform tool directories."
        #endif
    }()

    @SwiftCrossUI.Published
    var speedSelection: String? = "1x"

    @SwiftCrossUI.Published
    /// `-fps <30|45|60>` preselects the output frame rate for unattended runs.
    /// `-fps <30|45|60>` 可預先選定輸出影格率，供無人值守的測試使用。
    var fpsSelection: String? = {
        guard let index = CommandLine.arguments.firstIndex(of: "-fps"),
              index + 1 < CommandLine.arguments.count,
              ["30", "45", "60"].contains(CommandLine.arguments[index + 1])
        else {
            return "30"
        }
        return CommandLine.arguments[index + 1]
    }()

    @SwiftCrossUI.Published
    /// `-res <substring>` preselects an output resolution, so the 1080p and 4K
    /// paths can be exercised in an unattended run.
    /// `-res <關鍵字>` 可預先選定輸出解析度，讓 1080p 與 4K 路徑能在無人值守的
    /// 測試中被涵蓋。
    var resolutionSelection: String? = {
        guard let index = CommandLine.arguments.firstIndex(of: "-res"),
              index + 1 < CommandLine.arguments.count
        else {
            return P6OutputResolution.preview.label
        }
        let pattern = CommandLine.arguments[index + 1].lowercased()
        return P6OutputResolution.allCases
            .first { $0.label.lowercased().contains(pattern) }?
            .label ?? P6OutputResolution.preview.label
    }()

    @SwiftCrossUI.Published
    var soundEnabled = true

    @SwiftCrossUI.Published
    var detectedInputResolution: SIMD2<Int>?

    @SwiftCrossUI.Published
    var showsResolution = P6Diagnostics.isFrameDropEnabled

    @SwiftCrossUI.Published
    var frameDropEnabled = P6Diagnostics.isFrameDropEnabled

    @SwiftCrossUI.Published
    var droppedFramesPerSecond = 0

    private var generation = 0
    private var frameSerial = 0
    /// Whether playback stopped because the stream ended, so Play restarts
    /// from the beginning instead of resuming at the final frame.
    /// 是否因串流播畢而停止；若是，按下播放應從頭開始，而非停在最後一張影格。
    private var reachedEndOfStream = false

    #if os(Windows)
    /// Set once the D3D11 child-window surface exists. While it is nil the
    /// decoder falls back to the old image path, so the app still runs before
    /// the surface is created (or if creating it fails).
    /// 建立 D3D11 子視窗表面後才會設定；為 nil 時解碼器沿用舊的影像路徑，
    /// 因此在表面建立前（或建立失敗時）程式仍可運作。
    let surfaceBox = P6VideoSurfaceBox()
    #endif
    private var seekDebounceTask: Task<Void, Never>?
    private var playbackTask: Task<Void, Never>?
    private var decoderSession: P6DecoderSession?
    private var audioSession: P6AudioSession?

    var hasInput: Bool { selectedURL != nil }

    var selectedFileName: String {
        selectedURL?.lastPathComponent ?? "No file selected"
    }

    var speed: Double {
        switch speedSelection {
            case "2x": 2
            case "3x": 3
            default: 1
        }
    }

    var framesPerSecond: Int {
        switch fpsSelection {
            case "30": 30
            case "45": 45
            default: 60
        }
    }

    var outputResolution: P6OutputResolution {
        P6OutputResolution(label: resolutionSelection)
    }

    var resolutionDescription: String {
        let inputText = detectedInputResolution
            .map { "\($0.x)x\($0.y)" } ?? "unknown"
        let output = outputResolution
        var description = "Input: \(inputText). Output: \(output.width)x\(output.height). Viewport: 960x540."
        if frameDropEnabled {
            description += " Dropped frames/sec: \(droppedFramesPerSecond)."
        }
        return description
    }

    var statusDescription: String {
        "\(status) Frame drop \(frameDropEnabled ? "on" : "off")."
    }

    var progress: Double? {
        guard let duration, duration > 0 else { return nil }
        return min(1, max(0, currentTime / duration))
    }

    var seekUpperBound: Double {
        duration.map { max(0, $0) } ?? max(1, currentTime)
    }

    var timeDescription: String {
        let elapsed = Self.formatTime(currentTime)
        guard let duration else { return "\(elapsed) / --:--" }
        return "\(elapsed) / \(Self.formatTime(duration))"
    }

    var seekDescription: String {
        guard duration != nil else { return "--:--" }
        return Self.formatTime(seekPosition)
    }

    var progressDescription: String {
        guard let progress else { return "--%" }
        return "\(Int((progress * 100).rounded()))%"
    }

    func load(_ url: URL) {
        P6Diagnostics.write("load \(url.path)")
        selectedURL = url
        currentTime = 0
        seekPosition = 0
        duration = nil
        detectedInputResolution = showsResolution
            ? P6MediaProbe.resolution(for: url)
            : nil
        if frameDropEnabled {
            droppedFramesPerSecond = 0
        }
        frame = nil
        #if os(macOS)
        hasVideoFrame = false
        frameStore.clear()
        #endif
        startDecoder(at: 0, shouldPlay: false, singleFrame: true)
    }

    func play() {
        guard selectedURL != nil else { return }
        // At end of stream currentTime holds the last decoded frame's
        // timestamp, which is slightly *below* the probed duration, so a
        // `currentTime >= duration` test misses and playback would restart
        // at the very end -- decoding nothing and immediately ending again,
        // which looks like Play doing nothing. Track the end explicitly.
        // 播放結束時 currentTime 是最後一張影格的時間戳，會略小於探測到的總長，
        // 因此 `currentTime >= duration` 判斷不會成立，導致從結尾重新開始播放：
        // 解不到任何影格便立刻再次結束，看起來就像按下播放沒有反應。
        // 改為明確記錄是否已播放到結尾。
        if reachedEndOfStream {
            currentTime = 0
            seekPosition = 0
        }
        startDecoder(at: currentTime, shouldPlay: true, singleFrame: false)
    }

    func stop() {
        invalidateCurrentDecoder()
        isPlaying = false
        isLoading = false
        status = "Stopped at \(Self.formatTime(currentTime))."
    }

    func seek(by offset: Double) {
        guard selectedURL != nil else { return }
        let target = clampedSeekTime(currentTime + offset)
        seek(to: target, shouldPlay: isPlaying)
    }

    func seek(to target: Double, shouldPlay: Bool) {
        guard selectedURL != nil else { return }
        let clampedTarget = clampedSeekTime(target)
        seekPosition = clampedTarget
        startDecoder(at: clampedTarget, shouldPlay: shouldPlay, singleFrame: !shouldPlay)
    }

    // Debounce continuous slider updates so one drag creates one decoder session.
    // The last target is applied after the slider has been still for 200 ms.
    // 對連續滑桿更新進行 debounce，讓一次拖曳只建立一個解碼工作；滑桿停止
    // 200 毫秒後才套用最後的目標時間。
    func seekPositionChanged(to target: Double) {
        guard selectedURL != nil else { return }
        let clampedTarget = clampedSeekTime(target)
        seekPosition = clampedTarget
        let resumePlayback = isPlaying

        seekDebounceTask?.cancel()
        seekDebounceTask = Task { [weak self] in
            do {
                try await Task.sleep(nanoseconds: 200_000_000)
            } catch {
                return
            }
            guard !Task.isCancelled, let self else { return }
            self.seekDebounceTask = nil
            self.startDecoder(
                at: clampedTarget,
                shouldPlay: resumePlayback,
                singleFrame: !resumePlayback
            )
        }
    }

    // Playback settings belong to the next decoder session. Restarting at the
    // current timestamp applies the new speed, FPS, and resolution immediately.
    // 播放設定會套用到下一個解碼工作；從目前時間戳重啟即可立即套用新的速度、
    // FPS 與解析度。
    func playbackSettingsChanged() {
        guard selectedURL != nil else { return }
        let resolution = outputResolution
        let position = currentTime
        if isPlaying {
            startDecoder(at: position, shouldPlay: true, singleFrame: false)
        } else if !isLoading {
            startDecoder(at: position, shouldPlay: false, singleFrame: true)
        } else {
            status = "Selected \(speedSelection ?? "1x"), \(framesPerSecond) FPS, \(resolution.label). Press Play to apply."
        }
    }

    func soundSettingChanged(isEnabled: Bool) {
        if !isEnabled {
            audioSession?.terminate()
            audioSession = nil
            status = "Sound disabled."
        } else {
            status = "Sound enabled. Audio starts on Play for inputs with audio tracks."
            if isPlaying {
                // Restart both streams from one media timestamp so a newly
                // enabled audio process does not begin on an unrelated clock.
                // 從同一媒體時間戳重新啟動影音，避免新開啟的音訊程序使用
                // 與既有視訊無關的時鐘。
                startDecoder(at: currentTime, shouldPlay: true, singleFrame: false)
            }
        }
    }

    func resolutionDisplayChanged(isShowing: Bool) {
        if !isShowing, frameDropEnabled {
            showsResolution = true
            return
        }
        guard isShowing, let selectedURL else { return }
        detectedInputResolution = detectedInputResolution
            ?? P6MediaProbe.resolution(for: selectedURL)
    }

    // Apply frame dropping immediately during playback by restarting both media
    // processes from the current timestamp. When stopped, the next Play applies it.
    // 播放中從目前時間戳重新啟動兩個媒體程序，立即套用丟幀設定；停止時則由
    // 下一次 Play 套用。
    func frameDropSettingChanged(isEnabled: Bool) {
        droppedFramesPerSecond = 0
        let settingText = isEnabled ? "on" : "off"
        P6Diagnostics.write("runtime frame-drop \(settingText)")

        if isEnabled {
            showsResolution = true
            if let selectedURL {
                detectedInputResolution = detectedInputResolution
                    ?? P6MediaProbe.resolution(for: selectedURL)
            }
        }

        if isPlaying {
            startDecoder(at: currentTime, shouldPlay: true, singleFrame: false)
            status = "Restarting playback with the updated setting."
        } else {
            status = "Playback setting updated."
        }
    }

    func shutdown() {
        invalidateCurrentDecoder()
        isPlaying = false
        isLoading = false
    }

    #if os(macOS)
    // The synchronous handler asks first, then waits for the retained ffplay
    // Process to exit before AppKit is allowed to destroy the window.
    // 同步 handler 會先詢問使用者，接著等待所保留的 ffplay Process 結束，
    // 最後才允許 AppKit 銷毀視窗。
    func installCloseConfirmation(on enclosingWindow: Any?) {
        guard let window = enclosingWindow as? NSCustomWindow else {
            P6Diagnostics.write("close confirmation not installed: window unavailable")
            return
        }
        AppKitBackend().setShouldCloseHandler(ofWindow: window) { [weak self] in
            guard let self else { return true }

            let pidText = self.audioSession
                .map { String($0.processIdentifier) } ?? "none"
            P6Diagnostics.write("close requested ffplay pid \(pidText)")

            let alert = NSAlert()
            alert.messageText = "Close P6? / 關閉 P6？"
            if let ffplayPID = self.audioSession?.processIdentifier {
                alert.informativeText = "ffplay PID \(ffplayPID) is still active. Close and stop it? / ffplay PID \(ffplayPID) 仍在執行，是否關閉並停止它？"
            } else {
                alert.informativeText = "Close the P6 window? / 是否關閉 P6 視窗？"
            }
            alert.alertStyle = .warning
            alert.addButton(withTitle: "Close / 關閉")
            alert.addButton(withTitle: "Cancel / 取消")

            guard alert.runModal() == .alertFirstButtonReturn else { return false }
            self.shutdownAndWait()

            // AppKit keeps the process alive after the last window closes, which
            // leaves P6 running in the terminal. P6 is a single-window player, so
            // closing the window means quitting. Terminate on the next runloop
            // pass, once AppKit has finished destroying the window.
            // AppKit 在最後一個視窗關閉後仍會保留行程，導致 P6 留在終端機中執行。
            // P6 是單視窗播放器，關閉視窗即代表結束程式。待 AppKit 完成銷毀視窗後，
            // 於下一輪 runloop 終止。
            DispatchQueue.main.async {
                P6Diagnostics.write("window closed, terminating app")
                NSApplication.shared.terminate(nil)
            }
            return true
        }
        P6Diagnostics.write("close confirmation installed")
    }

    // Retain Dispatch signal sources so terminal SIGINT/SIGTERM can stop and
    // reap the retained ffplay Process before P6 exits.
    // 保留 Dispatch 訊號來源，讓終端機 SIGINT／SIGTERM 能在 P6 結束前停止並
    // 回收所保存的 ffplay Process。
    func installTerminationSignalHandlers() {
        guard terminationSignalSources.isEmpty else { return }

        for signalNumber in [SIGINT, SIGTERM] {
            Darwin.signal(signalNumber, SIG_IGN)
            let source = DispatchSource.makeSignalSource(
                signal: signalNumber,
                queue: .main
            )
            source.setEventHandler { [weak self] in
                guard let self else {
                    Darwin.exit(128 + signalNumber)
                }

                let pidText = self.audioSession
                    .map { String($0.processIdentifier) } ?? "none"
                P6Diagnostics.write(
                    "received signal \(signalNumber), terminating ffplay pid \(pidText)"
                )
                self.shutdownAndWait()
                P6Diagnostics.write("signal cleanup complete")
                Darwin.exit(128 + signalNumber)
            }
            source.resume()
            terminationSignalSources.append(source)
        }

        P6Diagnostics.write("SIGINT/SIGTERM cleanup installed")
    }

    private func shutdownAndWait() {
        // Window closing is the one lifecycle point where waiting is intentional:
        // it guarantees that the known ffplay PID is reaped before close returns.
        // 視窗關閉是刻意等待的生命週期節點：可保證已知的 ffplay PID 在關閉
        // callback 回傳前完成回收。
        invalidateCurrentDecoder(waitForAudioExit: true)
        isPlaying = false
        isLoading = false
    }
    #endif

    private func startDecoder(at startTime: Double, shouldPlay: Bool, singleFrame: Bool) {
        guard let selectedURL else { return }

        invalidateCurrentDecoder()
        // Any new decode session (play, seek, or single-frame scrub) means we
        // are no longer parked at the end of the stream.
        // 任何新的解碼工作（播放、seek、單張影格預覽）都代表已離開串流結尾。
        reachedEndOfStream = false
        currentTime = max(0, startTime)
        seekPosition = currentTime
        isPlaying = shouldPlay
        isLoading = true
        status = singleFrame ? "Seeking to \(Self.formatTime(currentTime))..." : "Starting playback..."

        let token = generation
        let requestedSpeed = speed
        let requestedFPS = framesPerSecond
        let requestedResolution = outputResolution
        let dropsLateFrames = frameDropEnabled
        if dropsLateFrames {
            droppedFramesPerSecond = 0
        }
        let knownDuration = duration
        // Format on the main actor; the detached decode task below cannot reach
        // main actor-isolated helpers.
        // 在主執行者上先格式化；下方的分離解碼任務無法存取主執行者隔離的輔助方法。
        let startTimeLabel = Self.formatTime(startTime)
        P6Diagnostics.write(
            "session token \(token) start seek \(String(format: "%.3f", startTime))s "
                + "speed \(requestedSpeed)x fps \(requestedFPS) "
                + "resolution \(requestedResolution.width)x\(requestedResolution.height) "
                + "mode \(shouldPlay ? "play" : "frame") "
                + "frame-drop \(dropsLateFrames ? "on" : "off")"
        )

        playbackTask = Task.detached(priority: .userInitiated) { [weak self] in
            guard let self else { return }

            do {
                if knownDuration == nil,
                   let probedDuration = P6MediaProbe.duration(for: selectedURL)
                {
                    await self.acceptDuration(probedDuration, token: token)
                }

                let session = try P6DecoderSession(
                    inputURL: selectedURL,
                    startTime: startTime,
                    speed: requestedSpeed,
                    framesPerSecond: requestedFPS,
                    outputResolution: requestedResolution
                )

                guard await self.install(session, token: token) else {
                    session.terminate()
                    return
                }

                var previousFrame: Data?
                var frameIndex = 0
                var playbackStartUptime: TimeInterval?
                var didLogFirstPresent = false
                var stageTimings = P6StageTimings()
                var lastPublish = 0.0
                var didPublish = false
                var didLogPresentError = false
                var droppedFrameCount = 0
                var droppedFramesInSample = 0
                var dropRateSampleStart = ProcessInfo.processInfo.systemUptime
                let displayInterval = 1 / Double(requestedFPS)
                let sourceAdvance = requestedSpeed / Double(requestedFPS)

                while !Task.isCancelled {
                    #if os(Windows)
                    // Zero-copy path: read the frame straight into mapped GPU
                    // memory. Nothing is allocated or copied per frame, and no
                    // pixel conversion is needed because ffmpeg's rgba output
                    // already matches DXGI_FORMAT_R8G8B8A8_UNORM.
                    // 零複製路徑：影格直接讀入已對映的 GPU 記憶體。每幀不配置也
                    // 不複製任何緩衝區，且因 ffmpeg 的 rgba 輸出已符合
                    // DXGI_FORMAT_R8G8B8A8_UNORM，無需像素格式轉換。
                    var zeroCopyFrameRead: Bool?
                    let readStart = ProcessInfo.processInfo.systemUptime
                    // Calibration owns the swap chain: decoded frames would
                    // overwrite the pattern on the first present, leaving a
                    // black window and nothing to measure.
                    // 校準模式獨佔 swap chain：解碼影格會在第一次呈現時覆蓋圖樣，
                    // 只留下一片黑、沒有東西可量。
                    try P6WindowFlags.isCalibration ? nil : surfaceBox.withSurface { surface in
                        // The swap chain is created on the UI thread, so this
                        // only checks; a mismatch means the view has not caught
                        // up with a resolution change yet.
                        // swap chain 由 UI 執行緒建立，此處僅檢查；尺寸不符代表
                        // view 尚未跟上解析度變更。
                        guard surface.isConfigured(
                            frameWidth: UInt32(requestedResolution.width),
                            frameHeight: UInt32(requestedResolution.height)
                        ) else {
                            return
                        }
                        var didRead = false
                        try surface.writeFrame { destination, rowPitch, mappedSize in
                            didRead = try session.readFrame(
                                into: destination,
                                rowPitch: rowPitch,
                                mappedSize: mappedSize,
                                width: requestedResolution.width,
                                height: requestedResolution.height
                            )
                        }
                        zeroCopyFrameRead = didRead
                    }
                    stageTimings.addRead(
                        ProcessInfo.processInfo.systemUptime - readStart
                    )

                    if let zeroCopyFrameRead {
                        guard zeroCopyFrameRead else {
                            await self.finish(token: token, reachedEnd: true, error: nil)
                            return
                        }
                    }
                    let frameData: Data?
                    if zeroCopyFrameRead == nil {
                        guard let data = try session.readFrame() else {
                            await self.finish(token: token, reachedEnd: true, error: nil)
                            return
                        }
                        frameData = data
                    } else {
                        frameData = nil
                    }
                    #else
                    guard let readData = try session.readFrame() else {
                        await self.finish(token: token, reachedEnd: true, error: nil)
                        return
                    }
                    let frameData: Data? = readData
                    #endif

                    let position = startTime + Double(frameIndex) * sourceAdvance

                    if shouldPlay {
                        if let playbackStartUptime {
                            // Use one absolute monotonic timeline. Relative
                            // per-frame sleeps accumulate decode and render time,
                            // which eventually leaves video behind audio.
                            // 使用單一絕對單調時間軸。逐幀相對休眠會累積解碼與
                            // 渲染時間，最終造成畫面落後音訊。
                            let deadline = playbackStartUptime
                                + Double(frameIndex) * displayInterval
                            let now = ProcessInfo.processInfo.systemUptime
                            let remaining = deadline - now
                            var shouldDropFrame = false
                            // Keep lateness checks, counters, sampling, and UI
                            // publication entirely out of the default path.
                            // 將逾期判斷、計數、取樣與 UI 發布完全排除於預設路徑。
                            if dropsLateFrames {
                                shouldDropFrame = remaining <= -displayInterval
                                if shouldDropFrame {
                                    // Audio is the practical master clock. Do not
                                    // enqueue an obsolete 4K frame when video falls
                                    // behind; consume it and continue toward the frame
                                    // that belongs at the current wall-clock time.
                                    // 音訊是實際主時鐘。視訊落後時不將過期的 4K 影格
                                    // 排入佇列；讀取消耗後繼續追趕目前牆鐘應顯示的影格。
                                    droppedFrameCount += 1
                                    droppedFramesInSample += 1
                                    if droppedFrameCount == 1
                                        || droppedFrameCount % requestedFPS == 0
                                    {
                                        P6Diagnostics.writeFrame(
                                            "session token \(token) dropped \(droppedFrameCount) "
                                                + "late frames at \(String(format: "%.3f", position))s"
                                        )
                                    }
                                }
                                if now - dropRateSampleStart >= 1 {
                                    let elapsed = now - dropRateSampleStart
                                    let droppedPerSecond = Int(
                                        (Double(droppedFramesInSample) / elapsed).rounded()
                                    )
                                    await self.acceptDroppedFramesPerSecond(
                                        droppedPerSecond,
                                        token: token
                                    )
                                    P6Diagnostics.write(
                                        "dropped frames/sec \(droppedPerSecond)"
                                    )
                                    droppedFramesInSample = 0
                                    dropRateSampleStart = now
                                }
                            }
                            if shouldDropFrame {
                                frameIndex += 1
                                continue
                            }
                            if remaining > 0 {
                                try await Task.sleep(
                                    nanoseconds: UInt64(remaining * 1_000_000_000)
                                )
                            }
                        } else {
                            // Decode the first frame before starting ffplay, then
                            // anchor both streams at the same media timestamp.
                            // 先解出第一幀才啟動 ffplay，再以相同媒體時間戳建立
                            // 影音共用起點。
                            await self.startAudioIfNeeded(
                                at: startTime,
                                speed: requestedSpeed,
                                token: token
                            )
                            let clockStart = ProcessInfo.processInfo.systemUptime
                            playbackStartUptime = clockStart
                            dropRateSampleStart = clockStart
                            P6Diagnostics.write(
                                "playback clock token \(token) started \(startTimeLabel) "
                                    + "speed \(requestedSpeed)x fps \(requestedFPS) "
                                    + "frame-drop \(dropsLateFrames ? "on" : "off")"
                            )
                        }
                    }

                    #if os(Windows)
                    if zeroCopyFrameRead != nil {
                        // The frame is already in GPU memory; presenting is a
                        // CopyResource plus Present, with nothing crossing the
                        // CPU again. acceptFrame is still called with no image
                        // so the timeline and status text keep updating.
                        // 影格已位於 GPU 記憶體，呈現只需 CopyResource 與 Present，
                        // 不再有資料回到 CPU。仍以無影像參數呼叫 acceptFrame，
                        // 讓時間軸與狀態文字持續更新。
                        let presentStart = ProcessInfo.processInfo.systemUptime
                        surfaceBox.withSurface { surface in
                            do {
                                try surface.present()
                                if !didLogFirstPresent {
                                    didLogFirstPresent = true
                                    P6Diagnostics.write(
                                        "d3d11 surface: first present ok"
                                    )
                                }
                            } catch {
                                if !didLogPresentError {
                                    didLogPresentError = true
                                    P6Diagnostics.write("d3d11 surface: present failed \(error)")
                                }
                            }
                        }
                        stageTimings.addPresent(
                            ProcessInfo.processInfo.systemUptime - presentStart
                        )
                        stageTimings.flushIfDue()
                        // Publishing is rate-limited because it is by far the
                        // most expensive stage: it sets three @Published
                        // properties, so every call rebuilds the view graph and
                        // runs a WinUI layout pass, measured at ~97 ms per
                        // frame against budgets of 16-33 ms. The video itself
                        // does not go through the view graph at all, so this
                        // only governs how often the timeline and status text
                        // refresh, and a human cannot read them faster.
                        // publish 有速率限制，因為它是目前最貴的階段：它會設定三個
                        // @Published 屬性，每次呼叫都重建 view graph 並執行一次
                        // WinUI 版面配置，實測每幀約 97 ms，而預算只有 16–33 ms。
                        // 影片本身完全不經過 view graph，因此這只決定時間軸與狀態
                        // 文字的更新頻率，而人眼也讀不了更快。每秒兩次即可，因為
                        // 每次呼叫的成本高到只要放行十次就會用光一整秒。
                        let now = ProcessInfo.processInfo.systemUptime
                        if singleFrame || !didPublish || now - lastPublish >= 0.5 {
                            lastPublish = now
                            didPublish = true
                            let publishStart = now
                            await self.acceptFrame(
                                nil,
                                rawFrame: nil,
                                at: position,
                                resolution: requestedResolution,
                                token: token
                            )
                            stageTimings.addPublish(
                                ProcessInfo.processInfo.systemUptime - publishStart
                            )
                        }
                        if singleFrame {
                            session.terminate()
                            await self.finish(token: token, reachedEnd: false, error: nil)
                            return
                        }
                        frameIndex += 1
                        continue
                    }
                    #endif

                    // Full Data equality scans every RGBA byte. Keep it out of
                    // normal playback and enable it only for explicit diagnostics.
                    // 完整 Data 相等比較會掃描每個 RGBA 位元組；一般播放不執行，
                    // 僅在明確要求診斷時啟用。
                    let isDuplicateFrame: Bool
                    if P6Diagnostics.isDebugEnabled {
                        isDuplicateFrame = previousFrame == frameData
                        previousFrame = frameData
                    } else {
                        isDuplicateFrame = false
                    }

                    var rawFrame: Data?
                    var image: ImageFormats.Image<RGBA>?
                    if isDuplicateFrame || frameData == nil {
                        rawFrame = nil
                        image = nil
                    } else {
                        #if os(macOS)
                        rawFrame = frameData
                        image = nil
                        #elseif os(Windows)
                        rawFrame = nil
                        // NV12 bytes are 12 bits per pixel; handing them to an
                        // RGBA image would be a size mismatch, and did trap.
                        // There is no image path for NV12 anyway -- those frames
                        // can only be shown through the surface -- so the read
                        // above just keeps the stream advancing.
                        // NV12 每像素 12 位元，交給 RGBA 影像會造成尺寸不符，實測
                        // 會直接中止。NV12 本來也沒有影像路徑（只能經由表面顯示），
                        // 因此上面那次讀取只是讓串流繼續前進。
                        image = P6WindowFlags.pixelFormat == .nv12
                            ? nil
                            : frameData.map {
                                ImageFormats.Image(
                                    width: requestedResolution.width,
                                    height: requestedResolution.height,
                                    bytes: Array($0)
                                )
                            }
                        #else
                        rawFrame = nil
                        image = frameData.map {
                            ImageFormats.Image(
                                width: requestedResolution.width,
                                height: requestedResolution.height,
                                bytes: Array($0)
                            )
                        }
                        #endif
                    }

                    await self.acceptFrame(
                        image,
                        rawFrame: rawFrame,
                        at: position,
                        resolution: requestedResolution,
                        token: token
                    )

                    if singleFrame {
                        session.terminate()
                        await self.finish(token: token, reachedEnd: false, error: nil)
                        return
                    }

                    frameIndex += 1
                }
            } catch is CancellationError {
                return
            } catch {
                await self.finish(
                    token: token,
                    reachedEnd: false,
                    error: error.localizedDescription
                )
            }
        }
    }

    private func invalidateCurrentDecoder(waitForAudioExit: Bool = false) {
        seekDebounceTask?.cancel()
        seekDebounceTask = nil
        generation &+= 1
        decoderSession?.terminate()
        decoderSession = nil
        if waitForAudioExit {
            audioSession?.terminateAndWait()
        } else {
            audioSession?.terminate()
        }
        audioSession = nil
        playbackTask?.cancel()
        playbackTask = nil
    }

    private func install(_ session: P6DecoderSession, token: Int) -> Bool {
        guard generation == token else { return false }
        decoderSession = session
        return true
    }

    private func acceptDuration(_ value: Double, token: Int) {
        guard generation == token else { return }
        duration = value
        seekPosition = min(seekPosition, value)
    }

    // Update the optional diagnostic at most once per sampling interval so the
    // UI is not rebuilt for every dropped frame.
    // 每個取樣區間最多更新一次選用診斷，避免每丟棄一幀就重建 UI。
    private func acceptDroppedFramesPerSecond(_ value: Int, token: Int) {
        guard generation == token else { return }
        droppedFramesPerSecond = value
    }

    private func acceptFrame(
        _ image: ImageFormats.Image<RGBA>?,
        rawFrame: Data?,
        at position: Double,
        resolution: P6OutputResolution,
        token: Int
    ) {
        guard generation == token else { return }
        #if os(macOS)
        if let rawFrame {
            frameSerial &+= 1
            let newFrame = P6VideoFrame(
                width: resolution.width,
                height: resolution.height,
                rgbaBytes: rawFrame,
                serial: frameSerial
            )
            frameStore.update(newFrame)
            if !hasVideoFrame {
                hasVideoFrame = true
            }
            P6Diagnostics.writeFrame(
                "video frame \(Self.formatTime(position)) \(resolution.width)x\(resolution.height)"
            )
        }
        #else
        if let image {
            frame = image
            P6Diagnostics.writeFrame(
                "frame \(Self.formatTime(position)) \(resolution.width)x\(resolution.height)"
            )
        }
        #endif
        currentTime = position
        // Preserve the user's final slider target while its debounce timer is
        // pending; playback progress must not overwrite that target first.
        // debounce 計時尚未完成時保留使用者最後的滑桿目標，避免播放進度先將
        // 該目標覆寫回舊時間。
        if seekDebounceTask == nil,
           isPlaying || abs(seekPosition - position) < 0.5
        {
            seekPosition = position
        }
        isLoading = false
        status = isPlaying
            ? "Playing \(speedSelection ?? "1x") at \(framesPerSecond) FPS, \(resolution.label). \(audioStatusText)"
            : "Frame ready at \(Self.formatTime(position))."
    }

    private func finish(token: Int, reachedEnd: Bool, error: String?) {
        guard generation == token else { return }
        decoderSession?.terminate()
        decoderSession = nil
        playbackTask = nil
        isPlaying = false
        isLoading = false

        if let error {
            status = "Playback failed: \(error)"
            P6Diagnostics.write(status)
        } else if reachedEnd {
            if duration == nil {
                duration = currentTime
            }
            reachedEndOfStream = true
            status = "End of stream."
            P6Diagnostics.write(status)
        } else {
            status = "Frame ready at \(Self.formatTime(currentTime))."
            P6Diagnostics.write(status)
        }
    }

    private var audioStatusText: String {
        guard soundEnabled else { return "Sound off." }
        guard audioSession != nil else { return "Video-only or ffplay unavailable." }
        return "Sound on."
    }

    private func clampedSeekTime(_ time: Double) -> Double {
        let lowerBound = max(0, time)
        if let duration {
            let upperBound = max(0, duration - 1 / Double(framesPerSecond))
            return min(upperBound, lowerBound)
        }
        return lowerBound
    }

    private func startAudioIfNeeded(
        at startTime: Double,
        speed requestedSpeed: Double,
        token: Int
    ) {
        guard generation == token else { return }
        restartAudio(at: startTime, speed: requestedSpeed, token: token)
    }

    private func restartAudio(at startTime: Double, speed requestedSpeed: Double, token: Int) {
        audioSession?.terminate()
        audioSession = nil

        guard soundEnabled, let selectedURL else { return }
        do {
            audioSession = try P6AudioSession(
                inputURL: selectedURL,
                startTime: startTime,
                speed: requestedSpeed
            )
            P6Diagnostics.write(
                "audio token \(token) started \(Self.formatTime(startTime)) "
                    + "speed \(requestedSpeed)x"
            )
        } catch P6PlayerError.unsupportedAudioInput {
            P6Diagnostics.write("audio skipped for \(selectedURL.lastPathComponent)")
        } catch {
            status = "Video playing; audio unavailable: \(error.localizedDescription)"
            P6Diagnostics.write(status)
        }
    }

    private static func formatTime(_ seconds: Double) -> String {
        let safeSeconds = max(0, seconds.isFinite ? seconds : 0)
        let totalSeconds = Int(safeSeconds.rounded(.down))
        return String(format: "%02d:%02d", totalSeconds / 60, totalSeconds % 60)
    }
}

#if os(macOS)
struct P6VideoFrame: Sendable, Equatable {
    let width: Int
    let height: Int
    let rgbaBytes: Data
    let serial: Int

    // Sample the frame for diagnostics without hashing every pixel.
    // 診斷時以間隔取樣影格，避免對每個像素進行雜湊。
    var diagnosticChecksum: UInt64 {
        rgbaBytes.withUnsafeBytes { bytes in
            guard let baseAddress = bytes.bindMemory(to: UInt8.self).baseAddress else {
                return 0
            }
            var hash: UInt64 = 14_695_981_039_346_656_037
            let step = max(1, bytes.count / 4_096)
            var index = 0
            while index < bytes.count {
                hash ^= UInt64(baseAddress[index])
                hash &*= 1_099_511_628_211
                index += step
            }
            return hash
        }
    }
}

@MainActor
protocol P6FrameDisplaying: AnyObject {
    func update(_ frame: P6VideoFrame)
    func clearFrame()
}

@MainActor
final class P6FrameStore {
    // SwiftCrossUI may not rebuild a representable view for every large frame.
    // This store keeps the selected native renderer alive and pushes later frames directly.
    // SwiftCrossUI 不一定會為每個大型影格重建 representable view；此儲存器讓
    // 選定的原生 renderer 持續存在，並直接推送後續影格。
    private weak var view: (any P6FrameDisplaying)?
    private var pendingFrame: P6VideoFrame?

    func attach(_ view: any P6FrameDisplaying) {
        self.view = view
        if let pendingFrame {
            view.update(pendingFrame)
        }
    }

    func update(_ frame: P6VideoFrame) {
        // Keep the newest frame when the view has not been attached yet.
        // 若 view 尚未附加，先保留最新影格，之後 attach 時立即補送。
        pendingFrame = frame
        view?.update(frame)
        if frame.serial == 1 || frame.serial % 60 == 0 {
            P6Diagnostics.writeFrame("frame store pushed serial \(frame.serial)")
        }
    }

    func clear() {
        pendingFrame = nil
        view?.clearFrame()
    }
}

struct P6CoreVideoView: NSViewRepresentable {
    let store: P6FrameStore

    @MainActor
    func makeNSView(context _: Context) -> P6CoreVideoNSView {
        let view = P6CoreVideoNSView(frame: .zero)
        store.attach(view)
        return view
    }

    @MainActor
    func updateNSView(_ nsView: P6CoreVideoNSView, context _: Context) {
        store.attach(nsView)
    }
}

@MainActor
final class P6CoreVideoNSView: NSImageView, P6FrameDisplaying {
    private var lastFrameSerial: Int?

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        configure()
    }

    required init?(coder: NSCoder) {
        super.init(coder: coder)
        configure()
    }

    func update(_ frame: P6VideoFrame) {
        guard lastFrameSerial != frame.serial else { return }
        guard let nextImage = makeImage(from: frame) else {
            P6Diagnostics.write("core graphics image failed serial \(frame.serial)")
            return
        }

        lastFrameSerial = frame.serial
        // NSImageView owns the immutable image and displayIfNeeded performs the
        // AppKit redraw immediately instead of waiting for a layer transaction.
        // NSImageView 會持有不可變影像，displayIfNeeded 則立即執行 AppKit
        // 重繪，不等待 layer transaction。
        image = nextImage
        needsDisplay = true
        displayIfNeeded()
        if P6Diagnostics.isDebugEnabled,
           frame.serial == 1 || frame.serial % 60 == 0
        {
            let checksum = String(frame.diagnosticChecksum, radix: 16)
            P6Diagnostics.writeFrame(
                "core graphics displayed serial \(frame.serial) checksum \(checksum)"
            )
        }
    }

    func clearFrame() {
        lastFrameSerial = nil
        image = nil
    }

    private func configure() {
        imageAlignment = .alignCenter
        imageScaling = .scaleProportionallyUpOrDown
        imageFrameStyle = .none
    }

    private func makeImage(from frame: P6VideoFrame) -> NSImage? {
        guard let provider = CGDataProvider(data: frame.rgbaBytes as CFData) else {
            return nil
        }
        guard let image = CGImage(
            width: frame.width,
            height: frame.height,
            bitsPerComponent: 8,
            bitsPerPixel: 32,
            bytesPerRow: frame.width * 4,
            space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.last.rawValue),
            provider: provider,
            decode: nil,
            shouldInterpolate: true,
            intent: .defaultIntent
        ) else {
            return nil
        }
        return NSImage(
            cgImage: image,
            size: NSSize(width: frame.width, height: frame.height)
        )
    }
}

struct P6MetalVideoView: NSViewRepresentable {
    let store: P6FrameStore

    @MainActor
    func makeNSView(context _: Context) -> P6MetalVideoNSView {
        let view = P6MetalVideoNSView(frame: .zero, device: nil)
        store.attach(view)
        return view
    }

    @MainActor
    func updateNSView(_ nsView: P6MetalVideoNSView, context _: Context) {
        store.attach(nsView)
    }
}

@MainActor
final class P6MetalVideoNSView: MTKView, MTKViewDelegate, P6FrameDisplaying {
    private static let texturePoolSize = 3

    private var commandQueue: MTLCommandQueue?
    private var pipelineState: MTLRenderPipelineState?
    private var samplerState: MTLSamplerState?
    private var videoTextures: [MTLTexture] = []
    private var nextTextureIndex = 0
    private var videoTexture: MTLTexture?
    private var lastFrameSerial: Int?

    override init(frame frameRect: NSRect, device: MTLDevice?) {
        super.init(frame: frameRect, device: device ?? MTLCreateSystemDefaultDevice())
        configure()
    }

    required init(coder: NSCoder) {
        super.init(coder: coder)
        device = MTLCreateSystemDefaultDevice()
        configure()
    }

    func update(_ frame: P6VideoFrame) {
        guard lastFrameSerial != frame.serial else { return }
        guard replaceTexture(with: frame) else { return }
        lastFrameSerial = frame.serial
        setNeedsDisplay(bounds)
        if P6Diagnostics.isDebugEnabled,
           frame.serial == 1 || frame.serial % 60 == 0
        {
            let checksum = String(frame.diagnosticChecksum, radix: 16)
            P6Diagnostics.writeFrame(
                "metal texture uploaded serial \(frame.serial) checksum \(checksum)"
            )
        }
    }

    func clearFrame() {
        lastFrameSerial = nil
        videoTextures.removeAll(keepingCapacity: false)
        nextTextureIndex = 0
        videoTexture = nil
        setNeedsDisplay(bounds)
    }

    func draw(in view: MTKView) {
        renderCurrentTexture()
    }

    func mtkView(_ view: MTKView, drawableSizeWillChange size: CGSize) {}

    private func configure() {
        guard let device else { return }
        colorPixelFormat = .bgra8Unorm
        framebufferOnly = true
        delegate = self
        isPaused = true
        enableSetNeedsDisplay = true
        clearColor = MTLClearColorMake(0, 0, 0, 1)
        commandQueue = device.makeCommandQueue()
        samplerState = makeSampler(device: device)
        pipelineState = makePipeline(device: device)
    }

    private func replaceTexture(with frame: P6VideoFrame) -> Bool {
        guard let device else { return false }

        if videoTextures.count != Self.texturePoolSize
            || videoTextures.first?.width != frame.width
            || videoTextures.first?.height != frame.height
        {
            let descriptor = MTLTextureDescriptor.texture2DDescriptor(
                pixelFormat: .rgba8Unorm,
                width: frame.width,
                height: frame.height,
                mipmapped: false
            )
            descriptor.usage = [.shaderRead]

            var replacementPool: [MTLTexture] = []
            replacementPool.reserveCapacity(Self.texturePoolSize)
            for _ in 0..<Self.texturePoolSize {
                guard let texture = device.makeTexture(descriptor: descriptor) else {
                    return false
                }
                replacementPool.append(texture)
            }
            videoTextures = replacementPool
            nextTextureIndex = 0
        }

        // Rotate through three reusable textures instead of allocating roughly
        // 31.6 MiB for every 4K RGBA frame.
        // 循環使用三個紋理，避免每個 4K RGBA 影格都重新配置約 31.6 MiB。
        let texture = videoTextures[nextTextureIndex]
        nextTextureIndex = (nextTextureIndex + 1) % videoTextures.count
        frame.rgbaBytes.withUnsafeBytes { bytes in
            guard let baseAddress = bytes.baseAddress else { return }
            texture.replace(
                region: MTLRegionMake2D(0, 0, frame.width, frame.height),
                mipmapLevel: 0,
                withBytes: baseAddress,
                bytesPerRow: frame.width * 4
            )
        }
        videoTexture = texture
        return true
    }

    private func renderCurrentTexture() {
        guard let commandQueue,
              let pipelineState,
              let samplerState,
              let videoTexture,
              let currentDrawable,
              let descriptor = currentRenderPassDescriptor,
              let commandBuffer = commandQueue.makeCommandBuffer(),
              let encoder = commandBuffer.makeRenderCommandEncoder(descriptor: descriptor)
        else {
            return
        }

        encoder.setRenderPipelineState(pipelineState)
        encoder.setFragmentTexture(videoTexture, index: 0)
        encoder.setFragmentSamplerState(samplerState, index: 0)
        encoder.drawPrimitives(type: .triangleStrip, vertexStart: 0, vertexCount: 4)
        encoder.endEncoding()
        commandBuffer.present(currentDrawable)
        commandBuffer.commit()
        if P6Diagnostics.isDebugEnabled,
           let serial = lastFrameSerial,
           serial == 1 || serial % 60 == 0
        {
            P6Diagnostics.writeFrame("metal presented serial \(serial)")
        }
    }

    private func makeSampler(device: MTLDevice) -> MTLSamplerState? {
        let descriptor = MTLSamplerDescriptor()
        descriptor.minFilter = .linear
        descriptor.magFilter = .linear
        descriptor.sAddressMode = .clampToEdge
        descriptor.tAddressMode = .clampToEdge
        return device.makeSamplerState(descriptor: descriptor)
    }

    private func makePipeline(device: MTLDevice) -> MTLRenderPipelineState? {
        let source = """
        #include <metal_stdlib>
        using namespace metal;

        struct VertexOut {
            float4 position [[position]];
            float2 texCoord;
        };

        vertex VertexOut vertex_main(uint vertexID [[vertex_id]]) {
            float2 positions[4] = {
                float2(-1.0, -1.0), float2(1.0, -1.0),
                float2(-1.0, 1.0), float2(1.0, 1.0)
            };
            float2 texCoords[4] = {
                float2(0.0, 1.0), float2(1.0, 1.0),
                float2(0.0, 0.0), float2(1.0, 0.0)
            };
            VertexOut out;
            out.position = float4(positions[vertexID], 0.0, 1.0);
            out.texCoord = texCoords[vertexID];
            return out;
        }

        fragment float4 fragment_main(
            VertexOut in [[stage_in]],
            texture2d<float> imageTexture [[texture(0)]],
            sampler imageSampler [[sampler(0)]])
        {
            return imageTexture.sample(imageSampler, in.texCoord);
        }
        """

        do {
            let library = try device.makeLibrary(source: source, options: nil)
            let descriptor = MTLRenderPipelineDescriptor()
            descriptor.vertexFunction = library.makeFunction(name: "vertex_main")
            descriptor.fragmentFunction = library.makeFunction(name: "fragment_main")
            descriptor.colorAttachments[0].pixelFormat = colorPixelFormat
            return try device.makeRenderPipelineState(descriptor: descriptor)
        } catch {
            P6Diagnostics.write("metal pipeline failed: \(error.localizedDescription)")
            return nil
        }
    }
}
#endif

struct P6OutputResolution: Sendable, Equatable {
    static let preview = P6OutputResolution(label: "Preview 960x540", width: 960, height: 540)
    static let fullHD = P6OutputResolution(label: "1080p 1920x1080", width: 1_920, height: 1_080)
    static let ultraHD = P6OutputResolution(label: "4K 3840x2160", width: 3_840, height: 2_160)

    static let allCases = [preview, fullHD, ultraHD]

    let label: String
    let width: Int
    let height: Int

    init(label: String, width: Int, height: Int) {
        self.label = label
        self.width = width
        self.height = height
    }

    init(label: String?) {
        self = Self.allCases.first { $0.label == label } ?? .preview
    }
}

/// Buffers a child process's stderr instead of letting it reach the terminal.
/// Stopping the decoder early makes ffmpeg fail its pending writes with EPIPE,
/// which is expected noise, so the text is only surfaced for real failures.
/// 將子程序的 stderr 緩衝起來而不直接輸出到終端機。提早停止解碼會讓 ffmpeg 的
/// 待寫入資料以 EPIPE 失敗，那是預期中的雜訊，因此只在真正失敗時才顯示內容。
final class P6ProcessErrorLog: @unchecked Sendable {
    private static let byteLimit = 8192

    private let lock = NSLock()
    private var buffer = Data()

    func append(_ data: Data) {
        lock.lock()
        defer { lock.unlock() }
        buffer.append(data)
        // A failing tool can emit output without bound; keep only the tail.
        // 失敗的工具可能無上限地輸出，因此只保留尾端。
        if buffer.count > Self.byteLimit {
            buffer.removeFirst(buffer.count - Self.byteLimit)
        }
    }

    var text: String {
        lock.lock()
        defer { lock.unlock() }
        return String(data: buffer, encoding: .utf8)?
            .trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
    }
}

#if os(Windows)
/// A Win32 pipe with a large buffer whose read end stays available as a raw
/// `HANDLE`.
///
/// Foundation's `Pipe` leaves the buffer at the system default of a few
/// kilobytes, so an 8 MB frame arrives in thousands of reads, and it will not
/// hand out a handle (`FileHandle.fileDescriptor` is unavailable on Windows),
/// which forces every frame through an accumulating `Data` and a second copy.
/// Measured at 1080p that cost 100-160 ms per frame against a 33 ms budget,
/// while presenting cost 0-4 ms. Owning the pipe fixes both: one big buffer,
/// and `ReadFile` straight into mapped GPU memory.
/// Foundation 的 `Pipe` 使用系統預設的數 KB 緩衝區，因此一張 8MB 影格會被拆成數
/// 千次讀取；它也不提供 handle（Windows 上 `FileHandle.fileDescriptor` 不可用），
/// 使得每張影格都得經過不斷增長的 `Data` 與第二次複製。實測 1080p 下這耗費每幀
/// 100–160 ms，而預算只有 33 ms，呈現則只花 0–4 ms。自行建立管線可同時解決兩者：
/// 大緩衝區，以及用 `ReadFile` 直接寫入已對映的 GPU 記憶體。
final class P6WideWin32Pipe {
    let readHandle: HANDLE
    /// Handed to the child as its stdout; the parent closes its copy once the
    /// child is running, otherwise end-of-stream never arrives.
    /// 交給子程序作為 stdout；子程序啟動後父程序必須關閉自己的副本，否則永遠不會
    /// 收到串流結束。
    private(set) var writeHandle: HANDLE?

    /// Closes the parent's copy of the write end. Safe to call more than once.
    /// 關閉父行程持有的寫入端副本；可安全重複呼叫。
    func closeWriteEnd() {
        guard let handle = writeHandle else { return }
        writeHandle = nil
        CloseHandle(handle)
    }

    /// `bufferBytes` should hold at least one whole frame. A buffer smaller
    /// than a frame forces the decoder and the reader to hand off several times
    /// per frame, and each handoff is a thread wake-up: at 4K a 33 MB frame
    /// against an 8 MB buffer measured 1 second per frame.
    /// `bufferBytes` 至少要能容納一整張影格。緩衝區小於影格時，解碼器與讀取端每張
    /// 影格都得交握數次，每次交握都是一次執行緒喚醒：4K 下 33 MB 的影格搭配 8 MB
    /// 緩衝區，實測每幀要花 1 秒。
    init?(bufferBytes: DWORD, inheritableRead: Bool = false) {
        var readRaw: HANDLE?
        var writeRaw: HANDLE?
        var attributes = SECURITY_ATTRIBUTES(
            nLength: DWORD(MemoryLayout<SECURITY_ATTRIBUTES>.size),
            lpSecurityDescriptor: nil,
            bInheritHandle: true
        )
        guard CreatePipe(&readRaw, &writeRaw, &attributes, bufferBytes),
              let readRaw, let writeRaw
        else {
            return nil
        }
        // Only the write end is meant to reach the child, unless the caller is
        // wiring this pipe's read end into another child's stdin.
        // 只有寫入端需要傳給子程序，除非呼叫端要把本管線的讀取端接到另一個子行程的
        // stdin。
        _ = SetHandleInformation(
            readRaw,
            DWORD(HANDLE_FLAG_INHERIT),
            inheritableRead ? DWORD(HANDLE_FLAG_INHERIT) : 0
        )

        readHandle = readRaw
        writeHandle = writeRaw
    }

    deinit {
        closeWriteEnd()
        CloseHandle(readHandle)
    }
}
#endif

#if os(Windows)
/// Spawns a child process without giving it a console window.
///
/// Foundation's `Process` passes only `CREATE_UNICODE_ENVIRONMENT` to
/// `CreateProcessW` and offers no way to add `CREATE_NO_WINDOW`. A console
/// child inherits its parent's console when there is one and opens a window of
/// its own when there is not, and P6 has no console to inherit when it is
/// launched from Explorer or from a pty-based terminal. Every resolution or
/// frame-rate change restarts the decoder, so ffmpeg and ffplay kept opening
/// console windows as the user worked.
/// Foundation 的 `Process` 只把 `CREATE_UNICODE_ENVIRONMENT` 傳給
/// `CreateProcessW`，且無從加上 `CREATE_NO_WINDOW`。主控台子行程在父行程有主控台
/// 時會繼承，沒有時則自行開一個視窗；而 P6 從檔案總管或以 pty 為基礎的終端機啟動
/// 時並沒有可繼承的主控台。每次變更解析度或影格率都會重啟解碼器，因此 ffmpeg 與
/// ffplay 會隨著使用者操作不斷開出主控台視窗。
final class P6WindowlessProcess: @unchecked Sendable {
    private let lock = NSLock()
    private var processHandle: HANDLE?
    /// Holds the child and everything it starts; nil when it could not be made. 裝著子行程與它啟動的一切；建立失敗時為 nil。
    private var job: HANDLE?
    let processID: DWORD

    /// `standardInput`, `standardOutput` and `standardError` are inherited by
    /// the child. Pass nil for a stream the child should not see; it is given
    /// the null device rather than an invalid handle, which some tools treat as
    /// a fatal error.
    /// `standardInput`、`standardOutput`、`standardError` 會被子行程繼承。不希望
    /// 子行程看到的串流傳 nil，該串流會接到 null 裝置而非無效的 handle：後者會被
    /// 某些工具視為致命錯誤。
    init(
        executable: URL,
        arguments: [String],
        standardInput: HANDLE? = nil,
        standardOutput: HANDLE? = nil,
        standardError: HANDLE? = nil
    ) throws {
        let nullDevice = try Self.openNullDevice()
        defer { CloseHandle(nullDevice) }

        var startupInfo = STARTUPINFOEXW()
        startupInfo.StartupInfo.cb = DWORD(MemoryLayout<STARTUPINFOEXW>.size)
        startupInfo.StartupInfo.dwFlags = DWORD(STARTF_USESTDHANDLES)
        startupInfo.StartupInfo.hStdInput = standardInput ?? nullDevice
        startupInfo.StartupInfo.hStdOutput = standardOutput ?? nullDevice
        startupInfo.StartupInfo.hStdError = standardError ?? nullDevice

        // The child inherits these three handles and nothing else. With a plain
        // STARTUPINFOW and bInheritHandles it got every inheritable handle in
        // P6, among them the write end of another child's pipe: ffmpeg spawned
        // while the zstd -> ffmpeg pipe was still open held a copy of its write
        // end, so its stdin never reached end-of-stream, ffmpeg never exited and
        // stopping playback waited on it. A handle list makes the inheritance
        // explicit. Duplicates are refused (ERROR_INVALID_PARAMETER), and two of
        // the three are often the same null device, hence the dedupe.
        // 子行程只繼承這三個 handle。以前用一般的 STARTUPINFOW 加 bInheritHandles,子行程會拿到 P6 裡
        // 每一個可繼承的 handle,包括另一個子行程管線的寫入端:在 zstd -> ffmpeg 管線還開著時生成的
        // ffmpeg 持有該寫入端的副本，於是它的 stdin 永遠等不到串流結束,ffmpeg 不會結束，停止播放
        // 就一直等它。handle 清單讓繼承變成明確指定。清單不接受重複(ERROR_INVALID_PARAMETER),而三個
        // 之中常有兩個是同一個 null 裝置，所以先去重。
        var inherited: [HANDLE] = []
        for handle in [
            startupInfo.StartupInfo.hStdInput,
            startupInfo.StartupInfo.hStdOutput,
            startupInfo.StartupInfo.hStdError,
        ] {
            guard let handle, !inherited.contains(handle) else { continue }
            _ = SetHandleInformation(
                handle, DWORD(HANDLE_FLAG_INHERIT), DWORD(HANDLE_FLAG_INHERIT)
            )
            inherited.append(handle)
        }

        var attributeBytes: SIZE_T = 0
        _ = InitializeProcThreadAttributeList(nil, 1, 0, &attributeBytes)
        let attributeStorage = UnsafeMutableRawPointer.allocate(
            byteCount: Int(attributeBytes), alignment: MemoryLayout<UInt64>.alignment
        )
        defer { attributeStorage.deallocate() }
        let attributeList = LPPROC_THREAD_ATTRIBUTE_LIST(attributeStorage)
        guard InitializeProcThreadAttributeList(attributeList, 1, 0, &attributeBytes) else {
            throw P6PlayerError.processFailed(
                executable.lastPathComponent, Int32(bitPattern: GetLastError())
            )
        }
        defer { DeleteProcThreadAttributeList(attributeList) }
        // PROC_THREAD_ATTRIBUTE_HANDLE_LIST is a function-like macro that does
        // not import into Swift; its value is ProcThreadAttributeHandleList (2)
        // with PROC_THREAD_ATTRIBUTE_INPUT (0x20000).
        // PROC_THREAD_ATTRIBUTE_HANDLE_LIST 是類函式巨集，匯入不到 Swift;它的值是
        // ProcThreadAttributeHandleList(2)加上 PROC_THREAD_ATTRIBUTE_INPUT(0x20000)。
        let handleListAttribute = DWORD_PTR(0x0002_0002)
        // The list keeps a pointer to this buffer until CreateProcessW reads it,
        // so it is allocated here rather than borrowed for one closure.
        // 清單會保留指向這塊緩衝區的指標，直到 CreateProcessW 讀取為止，所以在這裡配置，
        // 而不是只在一個閉包內借用。
        let handleBuffer = UnsafeMutablePointer<HANDLE>.allocate(capacity: inherited.count)
        handleBuffer.initialize(from: inherited, count: inherited.count)
        defer { handleBuffer.deallocate() }
        guard
            UpdateProcThreadAttribute(
                attributeList,
                0,
                handleListAttribute,
                handleBuffer,
                SIZE_T(inherited.count * MemoryLayout<HANDLE>.size),
                nil,
                nil
            )
        else {
            throw P6PlayerError.processFailed(
                executable.lastPathComponent, Int32(bitPattern: GetLastError())
            )
        }
        startupInfo.lpAttributeList = attributeList

        let commandLine = Self.commandLine(executable: executable, arguments: arguments)
        var information = PROCESS_INFORMATION()
        let created = commandLine.withCString(encodedAs: UTF16.self) { commandLinePtr in
            // The command line has to be mutable: CreateProcessW may write to
            // it. withCString hands out a temporary buffer, so copy it.
            // 命令列必須可寫入：CreateProcessW 可能會修改它。withCString 給的是暫時
            // 緩衝區，因此先複製一份。
            var mutableCommandLine = Array(
                UnsafeBufferPointer(
                    start: commandLinePtr, count: wcslen(commandLinePtr) + 1
                )
            )
            return mutableCommandLine.withUnsafeMutableBufferPointer { buffer in
                withUnsafeMutablePointer(to: &startupInfo) { extended in
                    extended.withMemoryRebound(to: STARTUPINFOW.self, capacity: 1) { plain in
                        CreateProcessW(
                            nil,
                            buffer.baseAddress,
                            nil,
                            nil,
                            true,
                            DWORD(CREATE_NO_WINDOW) | DWORD(CREATE_UNICODE_ENVIRONMENT)
                                | DWORD(EXTENDED_STARTUPINFO_PRESENT) | DWORD(CREATE_SUSPENDED),
                            nil,
                            nil,
                            plain,
                            &information
                        )
                    }
                }
            }
        }

        guard created else {
            throw P6PlayerError.processFailed(
                executable.lastPathComponent, Int32(bitPattern: GetLastError())
            )
        }
        // Suspended until it is in the job, so that nothing it starts is outside. 進入 job 之後才開始執行，它啟動的一切才都在其中。
        let ownJob = P6ChildProcessReaper.makeJob()
        if let ownJob, AssignProcessToJobObject(ownJob, information.hProcess) {
            job = ownJob
        } else {
            P6Diagnostics.write("child job unavailable for \(executable.lastPathComponent), error \(GetLastError())")
            if let ownJob { CloseHandle(ownJob) }
        }
        _ = ResumeThread(information.hThread)
        CloseHandle(information.hThread)
        processHandle = information.hProcess
        processID = information.dwProcessId
    }

    /// Windows takes a single command line rather than an argument vector, and
    /// the child splits it again with CommandLineToArgvW's rules: quotes group,
    /// backslashes only escape when they precede a quote.
    /// Windows 接受的是單一命令列字串而非引數陣列，子行程再依 CommandLineToArgvW
    /// 的規則拆解：引號用於分組，反斜線僅在其後緊接引號時才有跳脫作用。
    private static func commandLine(executable: URL, arguments: [String]) -> String {
        ([executable.path] + arguments).map(quoted).joined(separator: " ")
    }

    private static func quoted(_ argument: String) -> String {
        guard argument.isEmpty || argument.contains(where: { " \t\n\"".contains($0) }) else {
            return argument
        }
        var result = "\""
        var pendingBackslashes = 0
        for character in argument {
            switch character {
            case "\\":
                pendingBackslashes += 1
            case "\"":
                result += String(repeating: "\\", count: pendingBackslashes * 2 + 1)
                pendingBackslashes = 0
                result.append(character)
            default:
                result += String(repeating: "\\", count: pendingBackslashes)
                pendingBackslashes = 0
                result.append(character)
            }
        }
        result += String(repeating: "\\", count: pendingBackslashes * 2)
        return result + "\""
    }

    private static func openNullDevice() throws -> HANDLE {
        var attributes = SECURITY_ATTRIBUTES(
            nLength: DWORD(MemoryLayout<SECURITY_ATTRIBUTES>.size),
            lpSecurityDescriptor: nil,
            bInheritHandle: true
        )
        let handle = "NUL".withCString(encodedAs: UTF16.self) { path in
            CreateFileW(
                path,
                DWORD(GENERIC_READ) | DWORD(GENERIC_WRITE),
                DWORD(FILE_SHARE_READ) | DWORD(FILE_SHARE_WRITE),
                &attributes,
                DWORD(OPEN_EXISTING),
                0,
                nil
            )
        }
        guard let handle, handle != INVALID_HANDLE_VALUE else {
            throw P6PlayerError.processFailed("NUL", Int32(bitPattern: GetLastError()))
        }
        return handle
    }

    var isRunning: Bool {
        lock.lock()
        defer { lock.unlock() }
        guard let processHandle else { return false }
        var code: DWORD = 0
        guard GetExitCodeProcess(processHandle, &code) else { return false }
        return code == STILL_ACTIVE
    }

    func terminate() {
        lock.lock()
        defer { lock.unlock() }
        guard let processHandle else { return }
        // The job, not only the process: ffmpeg.exe can be a launcher whose child is the
        // real ffmpeg (Chocolatey's shim, as on the CI runner). Ending the launcher alone left
        // that child blocked on a full pipe, holding the write end of stderr; closing our read
        // end then waited for the ReadFile pending on it, for good, and each stopped session
        // took a thread of the Swift pool with it. With four cores, playback soon could not start.
        // 結束整個 job,而不只是那個行程:ffmpeg.exe 可能是啟動器，真正的 ffmpeg 是它的子行程(CI runner 上
        // Chocolatey 的 shim 即是)。只結束啟動器時，那個子行程會卡在寫滿的管線上，並握著 stderr 的寫入端；我方關閉
        // 讀取端時便永遠等著其上未完成的 ReadFile,每停一個工作就賠上 Swift 執行緒池的一條執行緒。四核心下很快就無法播放。
        if let job, TerminateJobObject(job, 1) { return }
        _ = TerminateProcess(processHandle, 1)
    }

    /// Waits for exit and returns the exit code, or -1 if it cannot be read.
    @discardableResult
    func waitUntilExit() -> Int32 {
        lock.lock()
        let handle = processHandle
        lock.unlock()
        guard let handle else { return -1 }
        _ = WaitForSingleObject(handle, INFINITE)
        var code: DWORD = 0
        guard GetExitCodeProcess(handle, &code) else { return -1 }
        return Int32(bitPattern: code)
    }

    deinit {
        if let processHandle {
            CloseHandle(processHandle)
        }
        // Closing the job ends whatever is still in it. 關閉 job 會結束仍在其中的一切。
        if let job { CloseHandle(job) }
    }
}
#endif

#if os(iOS) || os(tvOS) || os(watchOS) || os(visionOS)
/// Stands in for Foundation's `Process` where the platform has no way to start
/// another program, and says so at `run()` instead of doing nothing.
///
/// This is the third implementation of the surface P6 uses, after Foundation's
/// `Process` and ``P6WindowlessProcess``: the decoder, audio and probe paths
/// below are left exactly as they are and get an honest failure at run time
/// rather than a compile error.
///
/// Checked, not recalled. `Foundation.framework/Headers/NSTask.h` exists in
/// MacOSX27.0.sdk and is absent from iPhoneSimulator27.0.sdk altogether, and
/// the macOS copy declares the class `API_UNAVAILABLE(ios, watchos, tvos)`.
/// That is why the compiler says "cannot find type 'Process' in scope" rather
/// than "'Process' is unavailable": on iOS there is no declaration at all.
/// `fork` and `posix_spawn` are still declared in the iOS SDK's `unistd.h` and
/// `spawn.h`, but that changes nothing here -- P6 needs ffmpeg, ffplay and
/// zstd, and an app may only execute code inside its own signed bundle, so
/// there is no such binary to exec. Note the iOS *Simulator* shares the host's
/// file system, so ``P6ToolLocator`` can genuinely find `/opt/homebrew/bin/ffmpeg`
/// there; finding it and being able to run it are different things, and this
/// type is what keeps the second question answered honestly.
/// 在無法啟動其他程式的平台上代替 Foundation 的 `Process`，並於 `run()` 時明說，
/// 而不是默默什麼都不做。
/// 這是 P6 所用介面的第三種實作，前兩者為 Foundation 的 `Process` 與
/// ``P6WindowlessProcess``：下方的解碼、音訊與探測路徑原封不動，在執行期得到一個
/// 誠實的失敗，而不是編譯錯誤。
/// 這是查證而非憑印象：`Foundation.framework/Headers/NSTask.h` 存在於 MacOSX27.0.sdk，
/// 而在 iPhoneSimulator27.0.sdk 中完全不存在；macOS 版的標頭把該類別標註為
/// `API_UNAVAILABLE(ios, watchos, tvos)`。這正是編譯器說「cannot find type 'Process'
/// in scope」而非「'Process' is unavailable」的原因：iOS 上根本沒有宣告。iOS SDK 的
/// `unistd.h` 與 `spawn.h` 仍宣告了 `fork` 與 `posix_spawn`，但這對此處毫無幫助——
/// P6 需要的是 ffmpeg、ffplay 與 zstd，而 app 只能執行自身簽章 bundle 內的程式碼，
/// 因此沒有這樣的執行檔可供 exec。另須注意 iOS *模擬器* 與主機共用檔案系統，因此
/// ``P6ToolLocator`` 在模擬器上確實找得到 `/opt/homebrew/bin/ffmpeg`；「找得到」與
/// 「跑得動」是兩回事，本型別負責讓後者被誠實地回答。
final class P6UnavailableProcess: @unchecked Sendable {
    var executableURL: URL?
    var arguments: [String]?
    var standardInput: Any?
    var standardOutput: Any?
    var standardError: Any?

    var processIdentifier: Int32 { -1 }
    var isRunning: Bool { false }
    var terminationStatus: Int32 { -1 }

    func run() throws {
        throw P6PlayerError.subprocessUnavailable(
            executableURL?.lastPathComponent ?? "a helper program"
        )
    }

    func terminate() {}

    func waitUntilExit() {}
}

/// Deliberate shadowing, and only where Foundation leaves the name unclaimed.
/// `Process` does not exist on these platforms, so binding the name here lets
/// the call sites compile unchanged instead of growing a fourth copy of
/// themselves under another `#if`.
/// 這是刻意的名稱遮蔽，且僅發生在 Foundation 未占用該名稱之處。這些平台上並無
/// `Process`，於此繫結該名稱可讓使用處原封不動地編譯，而不必在另一個 `#if` 之下
/// 再長出第四份複本。
typealias Process = P6UnavailableProcess
#endif

final class P6DecoderSession: @unchecked Sendable {
    /// What ffmpeg is told to emit. On Windows it follows the session's chosen
    /// format; every other platform still consumes RGBA.
    ///
    /// Declared here rather than beside the Windows-only members: the decoder
    /// arguments are assembled unconditionally, so a definition inside
    /// `#if os(Windows)` left every other platform without it.
    /// 告知 ffmpeg 要輸出的格式。Windows 上跟隨本 session 選定的格式，其他平台
    /// 仍然使用 RGBA。
    /// 宣告於此而非與 Windows 專屬成員並列：解碼器參數是無條件組出來的，若定義在
    /// `#if os(Windows)` 內，其他平台就取用不到。
    static var outputPixelFormat: String {
        #if os(Windows)
        return P6WindowFlags.pixelFormat.ffmpegPixelFormat
        #else
        return "rgba"
        #endif
    }

    #if os(Windows)
    // Spawned without console windows; see P6WindowlessProcess. Both types
    // offer isRunning and terminate(), so the shutdown path is shared.
    // 以無主控台視窗的方式生成，見 P6WindowlessProcess。兩種型別都提供 isRunning
    // 與 terminate()，因此關閉流程可共用。
    private let ffmpeg: P6WindowlessProcess
    private let zstd: P6WindowlessProcess?
    private let errorPipe: P6WideWin32Pipe?
    #else
    private let ffmpeg: Process
    private let zstd: Process?
    #endif
    private let outputHandle: FileHandle
    #if os(Windows)
    /// Set when the wide pipe was created; nil falls back to Foundation's.
    /// 成功建立大緩衝管線時才會設定；為 nil 時回退到 Foundation 的實作。
    private let widePipe: P6WideWin32Pipe?
    #endif
    private let errorHandle: FileHandle
    private let errorLog: P6ProcessErrorLog
    private let frameByteCount: Int
    private let stateLock = NSLock()
    private var terminated = false

    init(
        inputURL: URL,
        startTime: Double,
        speed: Double,
        framesPerSecond: Int,
        outputResolution: P6OutputResolution
    ) throws {
        guard let ffmpegURL = P6ToolLocator.find("ffmpeg") else {
            throw P6PlayerError.missingTool("ffmpeg")
        }

        #if os(Windows)
        self.frameByteCount = P6WindowFlags.pixelFormat.frameByteCount(
            width: outputResolution.width, height: outputResolution.height
        )
        #else
        self.frameByteCount = outputResolution.width * outputResolution.height * 4
        #endif

        let compressed = inputURL.pathExtension.lowercased() == "zst"
        let outputPipe = Pipe()
        let errorPipe = Pipe()
        let errorLog = P6ProcessErrorLog()
        // Capture the local log, not self, so the handler cannot retain the
        // session and prevent deinit from terminating the child processes.
        // 捕捉區域變數而非 self，避免 handler 保留 session 而讓 deinit 無法終止子程序。
        errorPipe.fileHandleForReading.readabilityHandler = { handle in
            let data = handle.availableData
            if data.isEmpty {
                handle.readabilityHandler = nil
                return
            }
            errorLog.append(data)
        }

        #if os(Windows)
        // Two frames where that is reasonable, capped: a 4K frame is 33 MB and
        // asking the kernel for a buffer that large has its own cost.
        // 在合理範圍內容納兩張影格並設上限：4K 單張影格就有 33 MB，向核心索求過大
        // 的緩衝區本身也有代價。
        let requestedBuffer =
            P6WindowFlags.pipeBufferBytes ?? min(frameByteCount * 2, 32 << 20)
        guard let widePipe = P6WideWin32Pipe(bufferBytes: DWORD(clamping: requestedBuffer))
        else {
            throw P6PlayerError.processFailed("decoder pipe", Int32(bitPattern: GetLastError()))
        }
        P6Diagnostics.write("decoder pipe: own pipe, buffer \(requestedBuffer) bytes")
        self.widePipe = widePipe

        // The child's stderr needs a handle too, so Foundation's Pipe cannot be
        // used for it either. Drained on a thread rather than a readability
        // handler, which is a Foundation FileHandle feature.
        // 子行程的 stderr 同樣需要 handle，因此也不能用 Foundation 的 Pipe。改以
        // 執行緒排空，而非 Foundation FileHandle 專有的 readability handler。
        let windowsErrorPipe = P6WideWin32Pipe(bufferBytes: 64 << 10)
        self.errorPipe = windowsErrorPipe
        if let windowsErrorPipe {
            let handle = windowsErrorPipe.readHandle
            let thread = Thread {
                var buffer = [UInt8](repeating: 0, count: 4096)
                while true {
                    var read: DWORD = 0
                    let ok = buffer.withUnsafeMutableBytes { raw in
                        ReadFile(handle, raw.baseAddress, DWORD(raw.count), &read, nil)
                    }
                    guard ok, read > 0 else { return }
                    errorLog.append(Data(buffer[0..<Int(read)]))
                }
            }
            thread.stackSize = 1 << 19
            thread.start()
        }
        #endif

        let seekValue = String(format: "%.6f", max(0, startTime))
        let filter = [
            "setpts=(PTS-STARTPTS)/\(speed)",
            "fps=\(framesPerSecond)",
            "scale=\(outputResolution.width):\(outputResolution.height):force_original_aspect_ratio=decrease:flags=fast_bilinear",
            "pad=\(outputResolution.width):\(outputResolution.height):(ow-iw)/2:(oh-ih)/2:color=black",
        ].joined(separator: ",")

        var arguments = ["-nostdin", "-hide_banner", "-loglevel", "error"]
        // Requested before the input so it applies to the decoder. Without
        // -hwaccel_output_format the frames are downloaded back to system
        // memory, which they have to be anyway to leave through the pipe, so
        // the filter chain is unaffected.
        // 需放在輸入之前才會套用到解碼器。未指定 -hwaccel_output_format 時，影格
        // 會被下載回系統記憶體；反正它們要經由管線送出，本來就必須如此，因此濾鏡
        // 鏈不受影響。
        if let acceleration = P6DecoderFlags.decodeHardwareAcceleration {
            arguments += ["-hwaccel", acceleration]
        }

        // Paces the decoder to playback speed. Unpaced, ffmpeg produces 4K60
        // frames about twice as fast as realtime and saturates the machine
        // making frames nothing is waiting for, which starves the reader: the
        // same 33 MB frame that takes 58 ms to read at 4K30 took ten times
        // longer at 4K60. The initial burst keeps startup and seeking prompt.
        // 讓解碼器以播放速度前進。不加限制時 ffmpeg 產生 4K60 影格的速度約為即時
        // 的兩倍，會佔滿整台機器去做沒人等待的影格，反而餓死讀取端：同一張 33 MB
        // 影格在 4K30 只需 58 ms，在 4K60 卻要十倍時間。初始爆發量則讓啟動與跳轉
        // 依然即時。
        if P6DecoderFlags.isDecodePaced {
            arguments += [
                "-readrate", String(format: "%.2f", speed),
                "-readrate_initial_burst", "2",
            ]
        }
        #if os(Windows)
        var zstdArguments: [String]?
        var zstdURL: URL?
        var sourcePipe: P6WideWin32Pipe?
        #else
        var zstdProcess: Process?
        var sourcePipe: Pipe?
        #endif

        if compressed {
            guard let foundZstd = P6ToolLocator.find("zstd") else {
                throw P6PlayerError.missingTool("zstd")
            }

            #if os(Windows)
            // The read end has to reach ffmpeg as its stdin, so unlike the
            // decoder pipe this one is inheritable on both ends.
            // 讀取端必須作為 ffmpeg 的 stdin 傳給它，因此與解碼管線不同，這條管線
            // 兩端都必須可被繼承。
            guard let pipe = P6WideWin32Pipe(bufferBytes: 1 << 20, inheritableRead: true)
            else {
                throw P6PlayerError.processFailed(
                    "zstd pipe", Int32(bitPattern: GetLastError())
                )
            }
            sourcePipe = pipe
            zstdURL = foundZstd
            zstdArguments = ["-q", "-d", "-c", inputURL.path]
            #else
            let pipe = Pipe()
            sourcePipe = pipe
            // ffmpeg's stdin is wired up after the process exists, further
            // down. Assigning it here resolved to the not-yet-initialised
            // stored property rather than a local, which the Windows branch
            // avoids by passing sourcePipe along instead.
            // ffmpeg 的 stdin 於稍後、程序建立之後才接上。在此賦值會解析到尚未
            // 初始化的儲存屬性而非區域變數；Windows 分支則是改以傳遞 sourcePipe
            // 來迴避這個問題。
            let process = Process()
            process.executableURL = foundZstd
            process.arguments = ["-q", "-d", "-c", inputURL.path]
            process.standardOutput = pipe
            process.standardError = errorPipe
            zstdProcess = process
            #endif

            arguments += ["-f", "yuv4mpegpipe", "-i", "pipe:0"]
            if startTime > 0 {
                arguments += ["-ss", seekValue]
            }
        } else {
            if startTime > 0 {
                arguments += ["-ss", seekValue]
            }
            arguments += ["-i", inputURL.path]
        }

        arguments += [
            "-an", "-sn", "-dn",
            "-vf", filter,
            "-pix_fmt", Self.outputPixelFormat,
            "-f", "rawvideo",
            "pipe:1",
        ]
        // Logged in full so a recorded measurement can be reproduced exactly.
        // 完整記錄下來，讓已留存的量測結果能被完全重現。
        P6Diagnostics.write("ffmpeg args: \(arguments.joined(separator: " "))")

        #if os(Windows)
        do {
            let decoder = try P6WindowlessProcess(
                executable: ffmpegURL,
                arguments: arguments,
                standardInput: sourcePipe?.readHandle,
                standardOutput: widePipe.writeHandle,
                standardError: windowsErrorPipe?.writeHandle
            )
            self.ffmpeg = decoder

            if let zstdURL, let zstdArguments, let sourcePipe {
                let compressor = try P6WindowlessProcess(
                    executable: zstdURL,
                    arguments: zstdArguments,
                    standardOutput: sourcePipe.writeHandle,
                    standardError: windowsErrorPipe?.writeHandle
                )
                self.zstd = compressor
                sourcePipe.closeWriteEnd()
            } else {
                self.zstd = nil
            }

            // Closed only once every child that inherits them has spawned;
            // otherwise the read ends never see end of stream.
            // 待所有會繼承這些 handle 的子行程都啟動後才關閉，否則讀取端永遠收不到
            // 串流結束。
            widePipe.closeWriteEnd()
            windowsErrorPipe?.closeWriteEnd()
        } catch {
            widePipe.closeWriteEnd()
            windowsErrorPipe?.closeWriteEnd()
            throw error
        }
        outputPipe.fileHandleForWriting.closeFile()
        errorPipe.fileHandleForWriting.closeFile()
        #else
        let ffmpeg = Process()
        ffmpeg.executableURL = ffmpegURL
        ffmpeg.standardOutput = outputPipe
        ffmpeg.standardError = errorPipe
        ffmpeg.arguments = arguments
        // Set only for zstd input, where sourcePipe carries the decompressed
        // stream; nil for direct input, which ffmpeg opens by path.
        // 僅在 zstd 輸入時設定，此時 sourcePipe 承載解壓後的串流；直接輸入時為 nil，
        // ffmpeg 會自行依路徑開啟。
        if let sourcePipe {
            ffmpeg.standardInput = sourcePipe
        }
        do {
            try ffmpeg.run()
            P6ChildProcessReaper.adopt(ffmpeg)
            outputPipe.fileHandleForWriting.closeFile()
            sourcePipe?.fileHandleForReading.closeFile()

            if let zstdProcess {
                try zstdProcess.run()
                P6ChildProcessReaper.adopt(zstdProcess)
                sourcePipe?.fileHandleForWriting.closeFile()
            }
            errorPipe.fileHandleForWriting.closeFile()
        } catch {
            errorPipe.fileHandleForReading.readabilityHandler = nil
            errorPipe.fileHandleForWriting.closeFile()
            if ffmpeg.isRunning {
                ffmpeg.terminate()
            }
            if let zstdProcess, zstdProcess.isRunning {
                zstdProcess.terminate()
            }
            throw error
        }
        self.ffmpeg = ffmpeg
        self.zstd = zstdProcess
        #endif

        self.outputHandle = outputPipe.fileHandleForReading
        self.errorHandle = errorPipe.fileHandleForReading
        self.errorLog = errorLog
    }

    deinit {
        terminate()
    }

    #if os(Windows)
    /// Reads exactly one frame straight into caller-provided memory.
    ///
    /// This is the zero-copy path: `destination` is a mapped D3D11 staging
    /// texture, so bytes go from the pipe into GPU-visible memory with no
    /// intermediate Data, Array, or image object. `rowPitch` is the mapped
    /// texture's stride, which may exceed the frame's own row length, so rows
    /// are read one at a time.
    /// 這是零複製路徑：`destination` 是已對映的 D3D11 staging texture，位元組
    /// 直接從 pipe 進入 GPU 可見記憶體，中間不產生 Data、Array 或影像物件。
    /// `rowPitch` 為對映後的列間距，可能大於影格本身的列長度，因此逐列讀取。
    ///
    /// NOTE: this still performs one memcpy from Foundation's buffer into the
    /// mapped texture. Reading the pipe *directly* into GPU memory needs a
    /// Win32 HANDLE, but Foundation on Windows refuses to expose one
    /// (`FileHandle.fileDescriptor` is unavailable: "Cannot perform
    /// non-owning handle to fd conversion"), so eliminating this last copy
    /// requires replacing Foundation's Pipe with a named pipe read via
    /// ReadFile. Everything else on the old path -- the Array copy, the
    /// ImageFormats.Image, the per-frame WriteableBitmap allocation, the
    /// 8.3M-pixel conversion loop and the view-graph update -- is already gone.
    /// 註：此處仍有一次從 Foundation 緩衝區複製到已對映 texture 的 memcpy。
    /// 若要直接從 pipe 讀入 GPU 記憶體需要 Win32 HANDLE，但 Windows 上的
    /// Foundation 不提供（`FileHandle.fileDescriptor` 不可用），因此要消除最後
    /// 這次複製，必須改以具名管線搭配 ReadFile 取代 Foundation 的 Pipe。
    func readFrame(
        into destination: UnsafeMutableRawPointer,
        rowPitch: Int,
        mappedSize: Int,
        width: Int,
        height: Int
    ) throws -> Bool {
        if let widePipe {
            return try readFrame(
                from: widePipe.readHandle,
                into: destination,
                rowPitch: rowPitch,
                mappedSize: mappedSize,
                width: width,
                height: height
            )
        }

        guard let data = try readFrame() else { return false }
        let bytesPerRow = width * 4

        data.withUnsafeBytes { source in
            guard let base = source.baseAddress else { return }
            if rowPitch == bytesPerRow {
                memcpy(destination, base, bytesPerRow * height)
            } else {
                for row in 0..<height {
                    memcpy(
                        destination.advanced(by: row * rowPitch),
                        base.advanced(by: row * bytesPerRow),
                        bytesPerRow
                    )
                }
            }
        }
        return true
    }

    /// Logged once so the mapped layout is a measurement, not an assumption.
    /// 只記錄一次，讓對映後的配置是量測結果而非假設。
    nonisolated(unsafe) static var didLogMapping = false

    /// Where each plane's rows land inside the mapped texture.
    ///
    /// RGBA is one plane of `width * 4` bytes per row. NV12 is two: full
    /// resolution luma, then half-height interleaved chroma at the same row
    /// length. The chroma plane's offset is taken from the mapped size rather
    /// than assumed to be `rowPitch * height`, because the driver decides where
    /// the second plane starts and only the mapping knows.
    ///
    /// Rows that are contiguous are merged into one span, so a frame whose
    /// pitch matches its row length is read in as few calls as the pipe allows
    /// rather than one per row.
    /// 決定每個平面的列落在對映記憶體的哪裡。RGBA 是單一平面，每列 `width * 4`
    /// 位元組；NV12 是兩個平面：全解析度的亮度，接著是高度減半、列長相同的交錯
    /// 色度。色度平面的偏移量取自對映大小，而非假設為 `rowPitch * height`，因為
    /// 第二個平面從哪裡開始是由驅動決定，只有對映本身知道。連續的列會合併成一段，
    /// 讓列間距與列長相同的影格能以最少的呼叫次數讀入。
    static func planeSpans(
        format: VideoPixelFormat,
        rowPitch: Int,
        mappedSize: Int,
        width: Int,
        height: Int
    ) -> [(offset: Int, count: Int)] {
        func spans(rowBytes: Int, rows: Int, start: Int) -> [(offset: Int, count: Int)] {
            rowPitch == rowBytes
                ? [(offset: start, count: rowBytes * rows)]
                : (0..<rows).map { (offset: start + $0 * rowPitch, count: rowBytes) }
        }

        switch format {
        case .rgba:
            return spans(rowBytes: width * 4, rows: height, start: 0)
        case .nv12:
            // The luma plane always starts at zero. For chroma, prefer what the
            // mapping reports: a mapped NV12 texture is luma plus half-height
            // chroma, so the total minus the chroma half gives the offset.
            // 亮度平面一律從 0 開始。色度則以對映回報的數值為準：已對映的 NV12
            // texture 是亮度加上高度減半的色度，因此總大小減去色度的一半即為偏移。
            // The chroma plane starts immediately after the luma rows. This is
            // the documented layout for a mapped NV12 texture, and deriving it
            // from the mapped size instead was wrong: drivers here report
            // DepthPitch as rowPitch * height, not rowPitch * height * 3/2, so
            // the subtraction landed chroma in the middle of the luma plane.
            // The visible result was a green picture with a corrupted bottom
            // half.
            // 色度平面緊接在亮度列之後。這是已對映 NV12 texture 的文件化配置；改用
            // 對映大小回推是錯的：此處驅動回報的 DepthPitch 是 rowPitch * height，
            // 而非 rowPitch * height * 3/2，於是相減後色度被放進亮度平面中間，畫面
            // 呈現為整片綠色且下半部損壞。
            let chromaRows = height / 2
            let chromaStart = rowPitch * height
            return spans(rowBytes: width, rows: height, start: 0)
                + spans(rowBytes: width, rows: chromaRows, start: chromaStart)
        }
    }

    /// Reads one frame straight from the pipe into mapped GPU memory.
    ///
    /// Row by row, because the mapped row pitch is usually wider than the
    /// frame's own rows. Nothing is allocated and nothing is copied twice:
    /// `ReadFile` writes the decoder's bytes at their final address.
    /// 逐列讀取，因為對映後的列間距通常大於影格本身的列長度。過程中不配置任何
    /// 記憶體、也不會複製第二次：`ReadFile` 直接把解碼器的位元組寫到最終位址。
    private func readFrame(
        from handle: HANDLE,
        into destination: UnsafeMutableRawPointer,
        rowPitch: Int,
        mappedSize: Int,
        width: Int,
        height: Int,
        contiguousBytes: Int? = nil
    ) throws -> Bool {
        if !Self.didLogMapping {
            Self.didLogMapping = true
            P6Diagnostics.write(
                "mapped texture: rowPitch \(rowPitch), depthPitch \(mappedSize), "
                    + "height \(height), rowPitch*height \(rowPitch * height)"
            )
        }

        let spans: [(offset: Int, count: Int)]
        if let contiguousBytes {
            spans = [(offset: 0, count: contiguousBytes)]
        } else {
            spans = Self.planeSpans(
                format: P6WindowFlags.pixelFormat,
                rowPitch: rowPitch,
                mappedSize: mappedSize,
                width: width,
                height: height
            )
        }
        let expected = spans.reduce(0) { $0 + $1.count }
        var isFirstRead = true

        for span in spans {
            var filled = 0
            while filled < span.count {
                if isTerminated { return false }
                var read: DWORD = 0
                let ok = ReadFile(
                    handle,
                    destination.advanced(by: span.offset + filled),
                    DWORD(span.count - filled),
                    &read,
                    nil
                )
                guard ok, read > 0 else {
                    // End of stream is only clean before any byte of the frame
                    // has arrived; anything later is a truncated frame.
                    // 只有在整張影格尚未讀到任何位元組時，串流結束才算正常結束；
                    // 之後才結束就是影格被截斷。
                    if isFirstRead { return false }
                    throw P6PlayerError.incompleteFrame(
                        span.offset + filled,
                        expected,
                        errorLog.text
                    )
                }
                filled += Int(read)
                isFirstRead = false
            }
        }
        return true
    }
    #endif

    func readFrame() throws -> Data? {
        #if os(Windows)
        // ffmpeg writes to the wide pipe when there is one, so Foundation's
        // read end never sees a byte. Reading it would report end of stream on
        // the first frame -- which it did, silently, whenever the surface was
        // not configured yet.
        // 有自建的大緩衝管線時，ffmpeg 只寫入該管線，Foundation 的讀取端永遠收不到
        // 任何位元組；去讀它會在第一張影格就回報串流結束 —— 這正是先前只要表面尚未
        // 設定完成就會靜默發生的狀況。
        if let widePipe {
            var data = Data(count: frameByteCount)
            let complete = try data.withUnsafeMutableBytes { buffer -> Bool in
                guard let base = buffer.baseAddress else { return false }
                return try readFrame(
                    from: widePipe.readHandle,
                    into: base,
                    rowPitch: 0,
                    mappedSize: 0,
                    width: 0,
                    height: 0,
                    contiguousBytes: frameByteCount
                )
            }
            return complete ? data : nil
        }
        #endif

        var data = Data()
        data.reserveCapacity(frameByteCount)

        while data.count < frameByteCount {
            if isTerminated { return nil }
            let remaining = frameByteCount - data.count
            guard let chunk = try outputHandle.read(upToCount: remaining), !chunk.isEmpty else {
                if data.isEmpty { return nil }
                throw P6PlayerError.incompleteFrame(
                    data.count,
                    frameByteCount,
                    errorLog.text
                )
            }
            data.append(chunk)
        }

        return data
    }

    func terminate() {
        stateLock.lock()
        if terminated {
            stateLock.unlock()
            return
        }
        terminated = true
        stateLock.unlock()

        // Signal the children before closing the read end. Closing first makes
        // ffmpeg's in-flight writes fail with EPIPE, which it reports as
        // "Broken pipe" muxer/trailer errors even though the shutdown is ours.
        // 先向子程序送出訊號再關閉讀取端。若先關閉，ffmpeg 進行中的寫入會以 EPIPE
        // 失敗，即使關閉是我方主動發起，它仍會回報 "Broken pipe" 的 muxer/trailer 錯誤。
        if ffmpeg.isRunning {
            ffmpeg.terminate()
        }
        if let zstd, zstd.isRunning {
            zstd.terminate()
        }

        // Drain the read end in the background so a child blocked writing into a
        // full pipe can observe the signal and exit. Waiting here would stall the
        // UI, because invalidateCurrentDecoder() calls terminate() on the main
        // actor. The handler closes the descriptor once the child reaches EOF.
        // 於背景排空讀取端，讓因管線寫滿而阻塞的子程序能收到訊號並結束。在此等待會
        // 卡住 UI，因為 invalidateCurrentDecoder() 是在主執行者上呼叫 terminate()。
        // handler 會在子程序送出 EOF 後關閉該描述符。
        outputHandle.readabilityHandler = { handle in
            if handle.availableData.isEmpty {
                handle.readabilityHandler = nil
                // Closing synchronously here would call FileHandle.close(),
                // which dispatches a barrier sync onto this same handle's
                // internal source queue -- but we're currently running on
                // that queue, inside its own readability callback. That
                // self-sync is a deadlock; dispatch detects it and traps
                // (observed as an illegal instruction in dispatch.dll on
                // Windows) instead of actually hanging. Close from a
                // different queue so it isn't a same-queue sync.
                DispatchQueue.global().async {
                    try? handle.close()
                }
            }
        }

        errorHandle.readabilityHandler = nil
        try? errorHandle.close()
    }

    /// Buffered stderr from the child tools, used to explain real failures.
    /// 子工具緩衝後的 stderr，用於說明真正的失敗原因。
    var errorOutput: String {
        errorLog.text
    }

    private var isTerminated: Bool {
        stateLock.lock()
        defer { stateLock.unlock() }
        return terminated
    }
}

final class P6AudioSession: @unchecked Sendable {
    #if os(Windows)
    // Windowless, like the decoder: ffplay restarts on every playback start,
    // seek and speed change, and each restart would otherwise open a console
    // window.
    // 與解碼器一樣採無視窗方式：每次開始播放、跳轉、變速都會重啟 ffplay，否則每次
    // 重啟都會開出一個主控台視窗。
    private let ffplay: P6WindowlessProcess
    #else
    private let ffplay: Process
    #endif
    private let stateLock = NSLock()
    private var terminated = false

    var processIdentifier: Int32 {
        // Keep PID access tied to the retained process instead of searching the
        // global process table, which could match an unrelated ffplay instance.
        // PID 直接取自所保留的行程，不搜尋全域程序表，避免誤認其他 ffplay。
        #if os(Windows)
        return Int32(bitPattern: ffplay.processID)
        #else
        return ffplay.processIdentifier
        #endif
    }

    init(
        inputURL: URL,
        startTime: Double,
        speed: Double
    ) throws {
        let lowercasedName = inputURL.lastPathComponent.lowercased()
        if lowercasedName.hasSuffix(".zst") || lowercasedName.hasSuffix(".y4m") {
            throw P6PlayerError.unsupportedAudioInput
        }

        guard let ffplayURL = P6ToolLocator.find("ffplay") else {
            throw P6PlayerError.missingTool("ffplay")
        }

        let process = Process()
        process.executableURL = ffplayURL
        process.arguments = [
            "-nodisp",
            "-autoexit",
            "-hide_banner",
            "-loglevel",
            "error",
            // WebM's default demuxer seek can fall back several seconds to the
            // preceding indexed video keyframe even though ffplay outputs audio
            // only. Allow seeking to an audio packet near the requested time.
            // WebM 預設 demuxer seek 可能退回數秒前的視訊索引關鍵影格，即使
            // ffplay 只輸出音訊亦然；允許定位至接近要求時間的音訊封包。
            "-seek2any",
            "1",
            "-ss",
            String(format: "%.6f", max(0, startTime)),
            "-i",
            inputURL.path,
            "-vn",
            "-sn",
            "-af",
            "atempo=\(speed)",
        ]
        process.standardInput = FileHandle.nullDevice
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.standardError

        #if os(Windows)
        let audio = try P6WindowlessProcess(
            executable: ffplayURL, arguments: process.arguments ?? []
        )
        ffplay = audio
        #else
        do {
            try process.run()
        } catch {
            throw error
        }

        P6ChildProcessReaper.adopt(process)
        ffplay = process
        #endif
    }

    deinit {
        terminate()
    }

    func terminate() {
        terminate(waitForExit: false)
    }

    func terminateAndWait() {
        terminate(waitForExit: true)
    }

    private func terminate(waitForExit: Bool) {
        stateLock.lock()
        if terminated {
            stateLock.unlock()
            return
        }
        terminated = true
        stateLock.unlock()

        guard ffplay.isRunning else { return }
        // Signal first. Window closing waits synchronously so the app cannot
        // close before ffplay exits; normal restarts reap it in the background.
        // 先送出訊號。關閉視窗時會同步等待，避免程式在 ffplay 結束前關閉；一般重啟
        // 時則由背景工作回收行程。
        P6Diagnostics.write("ffplay terminating pid \(processIdentifier)")
        ffplay.terminate()
        let process = ffplay
        #if os(Windows)
        let report = { P6Diagnostics.write("ffplay exited status \(process.waitUntilExit())") }
        #else
        let report = {
            process.waitUntilExit()
            P6Diagnostics.write("ffplay exited status \(process.terminationStatus)")
        }
        #endif
        if waitForExit {
            report()
        } else {
            DispatchQueue.global(qos: .utility).async(execute: report)
        }
    }
}

enum P6MediaProbe {
    #if os(Windows)
    /// Runs a tool windowless and returns its trimmed standard output with the
    /// exit code. ffprobe runs whenever a file is loaded, so it would flash a
    /// console window like the decoder did.
    /// 以無視窗方式執行工具，回傳其標準輸出（已去除前後空白）與結束碼。載入檔案時
    /// 都會執行 ffprobe，否則它會像解碼器一樣閃出主控台視窗。
    static func capturedOutput(
        executable: URL, arguments: [String]
    ) -> (output: String, exitCode: Int32)? {
        guard let pipe = P6WideWin32Pipe(bufferBytes: 64 << 10) else { return nil }
        guard let process = try? P6WindowlessProcess(
            executable: executable,
            arguments: arguments,
            standardOutput: pipe.writeHandle
        ) else {
            return nil
        }
        pipe.closeWriteEnd()

        var output = Data()
        var buffer = [UInt8](repeating: 0, count: 4096)
        while true {
            var read: DWORD = 0
            let ok = buffer.withUnsafeMutableBytes { raw in
                ReadFile(pipe.readHandle, raw.baseAddress, DWORD(raw.count), &read, nil)
            }
            guard ok, read > 0 else { break }
            output.append(contentsOf: buffer[0..<Int(read)])
        }
        let code = process.waitUntilExit()
        let text = String(data: output, encoding: .utf8) ?? ""
        return (text.trimmingCharacters(in: .whitespacesAndNewlines), code)
    }
    #endif

    static func duration(for inputURL: URL) -> Double? {
        guard let probeInput = probeInput(for: inputURL),
              let ffprobeURL = P6ToolLocator.find("ffprobe")
        else {
            return nil
        }

        let probeArguments = [
            "-v", "error",
            "-show_entries", "format=duration",
            "-of", "default=noprint_wrappers=1:nokey=1",
            probeInput.path,
        ]

        #if os(Windows)
        guard let result = capturedOutput(executable: ffprobeURL, arguments: probeArguments),
              result.exitCode == 0,
              let value = Double(result.output),
              value.isFinite,
              value > 0
        else {
            return nil
        }
        return value
        #else
        let outputPipe = Pipe()
        let process = Process()
        process.executableURL = ffprobeURL
        process.arguments = probeArguments
        process.standardOutput = outputPipe
        process.standardError = FileHandle.standardError

        do {
            try process.run()
            outputPipe.fileHandleForWriting.closeFile()
            let data = outputPipe.fileHandleForReading.readDataToEndOfFile()
            process.waitUntilExit()
            guard process.terminationStatus == 0,
                  let value = String(data: data, encoding: .utf8)
                    .flatMap({ Double($0.trimmingCharacters(in: .whitespacesAndNewlines)) }),
                  value.isFinite,
                  value > 0
            else {
                return nil
            }
            return value
        } catch {
            return nil
        }
        #endif
    }

    static func resolution(for inputURL: URL) -> SIMD2<Int>? {
        guard let probeInput = probeInput(for: inputURL),
              let ffprobeURL = P6ToolLocator.find("ffprobe")
        else {
            return nil
        }

        let probeArguments = [
            "-v", "error",
            "-select_streams", "v:0",
            "-show_entries", "stream=width,height",
            "-of", "csv=s=x:p=0",
            probeInput.path,
        ]

        #if os(Windows)
        guard let result = capturedOutput(executable: ffprobeURL, arguments: probeArguments),
              result.exitCode == 0
        else {
            return nil
        }
        let parts = result.output.split(separator: "x")
        guard parts.count == 2,
              let width = Int(parts[0]),
              let height = Int(parts[1]),
              width > 0,
              height > 0
        else {
            return nil
        }
        return SIMD2(width, height)
        #else
        let outputPipe = Pipe()
        let process = Process()
        process.executableURL = ffprobeURL
        process.arguments = probeArguments
        process.standardOutput = outputPipe
        process.standardError = FileHandle.standardError

        do {
            try process.run()
            outputPipe.fileHandleForWriting.closeFile()
            let data = outputPipe.fileHandleForReading.readDataToEndOfFile()
            process.waitUntilExit()
            guard process.terminationStatus == 0,
                  let value = String(data: data, encoding: .utf8)?
                    .trimmingCharacters(in: .whitespacesAndNewlines)
            else {
                return nil
            }

            let parts = value.split(separator: "x")
            guard parts.count == 2,
                  let width = Int(parts[0]),
                  let height = Int(parts[1]),
                  width > 0,
                  height > 0
            else {
                return nil
            }

            return SIMD2(width, height)
        } catch {
            return nil
        }
        #endif
    }

    private static func probeInput(for inputURL: URL) -> URL? {
        let name = inputURL.lastPathComponent
        let lowercasedName = name.lowercased()

        if lowercasedName.hasSuffix(".y4m.zst") {
            let baseName = String(name.dropLast(".y4m.zst".count))
            let sibling = inputURL.deletingLastPathComponent()
                .appendingPathComponent("\(baseName).mp4")
            return FileManager.default.fileExists(atPath: sibling.path) ? sibling : nil
        }

        if lowercasedName.hasSuffix(".zst") {
            return nil
        }

        return inputURL
    }
}

enum P6ToolLocator {
    static func find(_ tool: String) -> URL? {
        #if os(Windows)
            let executableName = tool.lowercased().hasSuffix(".exe") ? tool : "\(tool).exe"
            let separator: Character = ";"
        #else
            let executableName = tool
            let separator: Character = ":"
        #endif

        var directories = ProcessInfo.processInfo.environment["PATH"]?
            .split(separator: separator)
            .map(String.init) ?? []

        let home = P6HomeDirectory.url.path
        #if os(Windows)
            directories.append("\(home)\\scoop\\shims")
            directories.append("\(home)\\AppData\\Local\\Microsoft\\WinGet\\Links")
        #elseif os(macOS)
            directories += [
                "/opt/homebrew/bin",
                "/usr/local/bin",
                "/opt/local/bin",
                "/usr/bin",
                "/bin",
            ]
        #else
            directories += ["/opt/homebrew/bin", "/usr/local/bin", "/usr/bin"]
        #endif

        var seen = Set<String>()
        for directory in directories {
            let cleanDirectory = directory.trimmingCharacters(in: CharacterSet(charactersIn: "\""))
            guard seen.insert(cleanDirectory).inserted else { continue }
            let candidate = URL(fileURLWithPath: cleanDirectory)
                .appendingPathComponent(executableName)
            if FileManager.default.fileExists(atPath: candidate.path) {
                return candidate
            }
        }

        return nil
    }
}

enum P6PlayerError: LocalizedError {
    case missingTool(String)
    case incompleteFrame(Int, Int, String)
    case unsupportedAudioInput
    case processFailed(String, Int32)
    /// The tool may well be on disk -- the simulator can see the host's copy --
    /// but this platform will not let the app start it. Thrown by
    /// ``P6UnavailableProcess/run()``.
    /// 該工具可能確實存在於磁碟上——模擬器看得到主機上的那一份——但此平台不允許 app
    /// 啟動它。由 ``P6UnavailableProcess/run()`` 拋出。
    case subprocessUnavailable(String)

    var errorDescription: String? {
        switch self {
            case .missingTool(let tool):
                #if os(iOS) || os(tvOS) || os(watchOS) || os(visionOS)
                // On these platforms it is not just missing: nothing the user
                // could install would help, because the app cannot start it.
                // 在這些平台上不只是「找不到」：使用者裝什麼都沒用，因為 app 根本
                // 無法啟動它。
                return
                    "'\(tool)' is unavailable on this platform: an app here cannot "
                    + "start another program, and P6 decodes by running ffmpeg."
                #else
                return "Required tool '\(tool)' was not found on PATH."
                #endif
            case .processFailed(let tool, let code):
                return "Could not start '\(tool)' (Windows error \(code))."
            case .incompleteFrame(let actual, let expected, let toolOutput):
                let summary =
                    "Decoder returned an incomplete RGBA frame (\(actual) of \(expected) bytes)."
                // Child stderr is buffered rather than printed, so a genuine
                // decode failure has to carry it here to stay diagnosable.
                // 子程序的 stderr 是緩衝而非直接輸出，因此真正的解碼失敗必須在此
                // 一併帶出，才不會失去可診斷性。
                guard !toolOutput.isEmpty else { return summary }
                return "\(summary) \(toolOutput)"
            case .unsupportedAudioInput:
                return "This input is treated as video-only."
            case .subprocessUnavailable(let tool):
                return
                    "Cannot start '\(tool)': this platform does not let an app run "
                    + "another program, so ffmpeg-based playback is unavailable here."
        }
    }
}

/// Guarantees child tools (ffmpeg/ffplay/zstd) die with P6.
///
/// On macOS the close-confirmation and signal handlers already reap them, but
/// those are AppKit-only, so on Windows a closed window could leave ffplay
/// still playing audio. There each child is in a Job Object of its own with
/// KILL_ON_JOB_CLOSE (P6WindowlessProcess), so Windows itself terminates it, and
/// whatever it started, as soon as the P6 process exits -- including on a crash
/// or force-kill, which no in-process handler can cover.
enum P6ChildProcessReaper {
    #if os(Windows)
    /// A job that kills everything in it when its last handle closes. 最後一個 handle 關閉時，結束其中所有行程的 job。
    static func makeJob() -> HANDLE? {
        guard let job = CreateJobObjectW(nil, nil) else { return nil }
        var limits = JOBOBJECT_EXTENDED_LIMIT_INFORMATION()
        limits.BasicLimitInformation.LimitFlags =
            DWORD(JOB_OBJECT_LIMIT_KILL_ON_JOB_CLOSE)
        let ok = withUnsafeMutablePointer(to: &limits) { pointer in
            SetInformationJobObject(
                job,
                JobObjectExtendedLimitInformation,
                pointer,
                DWORD(MemoryLayout<JOBOBJECT_EXTENDED_LIMIT_INFORMATION>.size)
            )
        }
        guard ok else {
            CloseHandle(job)
            return nil
        }
        return job
    }
    #endif

    static func adopt(_ process: Process) {
    }
}

/// Per-stage frame timings, summarised once a second.
///
/// Which stage costs what has been argued about from first principles more
/// than once in this app; this measures it instead. `read` covers the pipe
/// read into mapped GPU memory, `present` the copy into the back buffer plus
/// `Present`, which blocks on vblank.
/// 逐階段的影格計時，每秒彙總一次。此 app 曾多次以推論爭論哪個階段最貴，這裡改為
/// 直接量測：`read` 涵蓋「自管線讀入已對映的 GPU 記憶體」，`present` 涵蓋「複製到
/// back buffer 與 Present」，後者會等待垂直同步。
struct P6StageTimings {
    private var readTotal = 0.0
    private var readMax = 0.0
    private var presentTotal = 0.0
    private var presentMax = 0.0
    private var publishTotal = 0.0
    private var publishMax = 0.0
    private var frames = 0
    private var windowStart = ProcessInfo.processInfo.systemUptime

    mutating func addRead(_ seconds: Double) {
        readTotal += seconds
        readMax = max(readMax, seconds)
    }

    mutating func addPresent(_ seconds: Double) {
        presentTotal += seconds
        presentMax = max(presentMax, seconds)
        frames += 1
    }

    /// The hop to the main actor that updates the timeline and status text.
    /// 更新時間軸與狀態文字時切換到主執行者的往返時間。
    mutating func addPublish(_ seconds: Double) {
        publishTotal += seconds
        publishMax = max(publishMax, seconds)
    }

    mutating func flushIfDue() {
        let now = ProcessInfo.processInfo.systemUptime
        let elapsed = now - windowStart
        guard elapsed >= 1, frames > 0 else { return }

        let count = Double(frames)
        P6Diagnostics.write(
            String(
                format:
                    "stage timings: %d frames in %.2fs, "
                    + "read avg %.1fms max %.1fms, present avg %.1fms max %.1fms, "
                    + "publish avg %.1fms max %.1fms",
                frames, elapsed,
                readTotal / count * 1000, readMax * 1000,
                presentTotal / count * 1000, presentMax * 1000,
                publishTotal / count * 1000, publishMax * 1000
            )
        )
        readTotal = 0
        readMax = 0
        presentTotal = 0
        presentMax = 0
        publishTotal = 0
        publishMax = 0
        frames = 0
        windowStart = now
    }
}

enum P6Diagnostics {
    static let isDebugEnabled = CommandLine.arguments.contains("--debug")
    /// `-enable-dropframe` is the short spelling used alongside `-f` for
    /// unattended test runs.
    static let isFrameDropEnabled =
        CommandLine.arguments.contains("--frame-drop")
        || CommandLine.arguments.contains("-enable-dropframe")
    /// Starts playback immediately after `-f` auto-loads a file, so a test
    /// run needs no clicks at all.
    static let isAutoplayEnabled = CommandLine.arguments.contains("-autoplay")

    static func writeFrame(_ message: @autoclosure () -> String) {
        guard isDebugEnabled else { return }
        write(message())
    }

    static func write(_ message: String) {
        guard let data = "P6 \(Date()) \(message)\n".data(using: .utf8) else { return }

        // SCUI_DEBUG_EVENTS_DIR when a launcher sets it, so every app's log lands
        // in one place; unset, the launch directory exactly as before. The
        // contract is documented in testapp/test_support/test_common.zsh.
        // 有 SCUI_DEBUG_EVENTS_DIR 時取自該變數，讓每支 app 的 log 集中一處；未設定時仍為啟動
        // 目錄，行為與過去完全相同。該約定記載於 testapp/test_support/test_common.zsh。
        let logURL = URL(fileURLWithPath: ProcessInfo.processInfo.environment["SCUI_DEBUG_EVENTS_DIR"]
            ?? FileManager.default.currentDirectoryPath)
            .appendingPathComponent("p6-debug-events.log")
        if FileManager.default.fileExists(atPath: logURL.path),
           let handle = try? FileHandle(forWritingTo: logURL)
        {
            _ = try? handle.seekToEnd()
            try? handle.write(contentsOf: data)
            try? handle.close()
        } else {
            try? data.write(to: logURL)
        }
    }
}
