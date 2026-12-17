import AndroidKit
import Foundation
@_spi(Backends) import SwiftCrossUI
import SwiftJava

/// Rotation, light/dark, density and font-scale changes, handled in place.
///
/// **Without `configChanges` in the manifest, each of these restarts the app.**
/// Android destroys and recreates the activity, and `setup()` runs the Swift
/// app again inside the same process -- measured with P78 on the emulator: two
/// URLs received, rotate, "received 0", same PID.
///
/// The manifest (testapp/package_android.zsh) declares the changes, so the
/// activity stays and `onConfigurationChanged` arrives through an
/// activity listener (`SwiftCallback.installActivityListener`). The text-size cache is cleared first, because the font
/// scale is one of the things that changed.
///
/// 旋轉、深淺色、密度與字體縮放的變更，原地處理。**manifest 若沒有宣告 `configChanges`,這些每一項都會讓 app 重新啟動:**
/// Android 會銷毀並重建 activity,而 `setup()` 在同一個行程內再跑一次 Swift app——以 P78 在 emulator 上實測：收到兩個 URL、
/// 旋轉，變成「received 0」,PID 相同。manifest(testapp/package_android.zsh)宣告了這些變更，因此 activity 會留下,
/// `onConfigurationChanged` 經由 activity listener(`SwiftCallback.installActivityListener`)抵達。先清掉文字大小快取，因為字體縮放也是變更的項目之一。
extension AndroidBackend {
    /// Every window that asked to hear about size or environment changes.
    /// Per window: a single static handler would be the last window's, so
    /// opening a second window would take the first one's away.
    /// 每個要求得知尺寸或 environment 變更的視窗。每個視窗一份：單一的 static 處理器會屬於最後一個
    /// 視窗，開第二個視窗就會把第一個的搶走。
    nonisolated(unsafe) static var windows: [WeakWindow] = []

    final class WeakWindow {
        weak var window: Window?
        init(_ window: Window) { self.window = window }
    }

    func register(_ window: Window) {
        Self.windows.removeAll { $0.window == nil }
        if !Self.windows.contains(where: { $0.window === window }) {
            Self.windows.append(WeakWindow(window))
        }
        installConfigurationListener()
    }
    nonisolated(unsafe) static var rootEnvironmentChangeHandler: (@MainActor () -> Void)?
    nonisolated(unsafe) static var didInstallConfigurationListener = false

    func installConfigurationListener() {
        guard !Self.didInstallConfigurationListener else { return }
        Self.didInstallConfigurationListener = true
        SwiftCallback.installActivityListener(
            on: Self.activity.as(FragmentActivity.self)!,
            delegate: ConfigurationListener(backend: self),
            environment: Self.env
        )
    }

    func configurationDidChange() {
        Self.cachedDensity = nil
        helpers.clearTextSizeCache()
        // Every Swift cache whose answer depends on the density or the font
        // scale, cleared with the Kotlin one: text sizes and styles are keyed on
        // the window scale but not on the font scale, and the last positions and
        // sizes set were converted to pixels at the old density -- kept, a
        // layout with the same points would be skipped as "unchanged" and stay
        // at the old pixel values.
        // 所有答案取決於 density 或字體縮放的 Swift 快取，與 Kotlin 那份一起清掉：文字尺寸與樣式以視窗縮放為鍵、卻不含字體
        // 縮放，而上次設定的位置與尺寸是以舊 density 換算成像素的——留著的話，點數相同的排版會被當成「沒有改變」而跳過，
        // 停在舊的像素值。
        Self.textSizes.removeAll()
        Self.textStyles.removeAll()
        Self.childPositions.forgetAll()
        Self.widgetSizes.forgetAll()
        Self.rootEnvironmentChangeHandler?()
        for window in Self.windows.compactMap(\.window) {
            window.environmentChangeHandler?()
        }
        // The first window only: a later window reports its own size from its
        // activity's layout (show(window:)), and this listener is the first
        // activity's.
        // 只處理第一個視窗：之後的視窗由自己 activity 的排版回報尺寸(show(window:)),而這個監聽器屬於第一個 activity。
        for window in Self.windows.compactMap(\.window) where window.token == nil {
            updateInsets(ofWindow: window)
            window.resizeHandler?(size(ofWindow: window))
        }
    }
}

/// Hands `onConfigurationChanged` to the backend.
/// 把 `onConfigurationChanged` 交給 backend。
///
/// `@unchecked Sendable` as the activity listener is: it is only ever called on
/// the main thread, from the activity's callbacks.
/// `@unchecked Sendable`,與 activity listener 相同：它只會在主執行緒上、從 activity 的回呼被呼叫。
final class ConfigurationListener: ActivityDelegate, @unchecked Sendable {
    let backend: AndroidBackend

    init(backend: AndroidBackend) {
        self.backend = backend
    }

    func onConfigurationChanged(
        for activity: FragmentActivity,
        to configuration: AndroidKit.Configuration,
        env: JNIEnvironment?
    ) {
        MainActor.assumeIsolated {
            backend.configurationDidChange()
        }
    }
}
