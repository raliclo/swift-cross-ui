import Foundation

#if os(Windows)
    import WindowsDeviceServices
#endif

extension TextSizeSetting {
    /// What ``EnvironmentValues/followingTextSize(of:)`` uses. / ``EnvironmentValues/followingTextSize(of:)`` 所用的值。
    @MainActor
    @_spi(Backends) public static func inEffect(
        for backend: some BackendFeatures.TextSizeSettings
    ) -> TextSizeSetting {
        override ?? backend.textSizeSetting
    }

    /// `SCUI_TEXT_SIZE`. See ``EnvironmentValues/followingTextSize(of:)``.
    static let override: TextSizeSetting? = {
        guard let name = ProcessInfo.processInfo.environment["SCUI_TEXT_SIZE"], !name.isEmpty else { return nil }
        guard let size = DynamicTypeSize.allCases.first(where: { "\($0)" == name }) else {
            logger.warning("SCUI_TEXT_SIZE is not a DynamicTypeSize: \(name)")
            return nil
        }
        return TextSizeSetting(size)
    }()

    // Read once: a run keeps the size it was started with. / 只讀一次：一次執行自始至終使用啟動時的大小。
}

#if os(macOS)
    /// The text size of System Settings > Accessibility > Display > Text size, for AppKitBackend and GtkBackend.
    ///
    /// macOS has no API for it. Tried on macOS 27.4 with the setting at AX1, in an app with and without
    /// `UISupportsDynamicType` in its Info.plist and in a bare executable: `NSFont.preferredFont(forTextStyle: .body)`
    /// is 13 points, SwiftUI's `dynamicTypeSize` is `.large`, and `Text` keeps its size even under
    /// `.dynamicTypeSize(.accessibility5)`. What Apple's own apps follow is `FontSizeCategory` in the
    /// `com.apple.universalaccess` preferences, which a sandboxed app may read as well
    /// (/System/Library/Sandbox/Profiles/application.sb): one entry for `global`, and one for each app in the list of
    /// the settings page, `UseGlobal` until the user gives the app a size of its own.
    ///
    /// Only an app that says it is ready for larger text follows the global entry, with `UISupportsDynamicType` set to
    /// `true` in its Info.plist, as Reminders and Weather have it: others would find their windows too small. A size the
    /// user gave this very app is always followed.
    ///
    /// 「系統設定 > 輔助使用 > 顯示器 > 文字大小」的設定，供 AppKitBackend 與 GtkBackend 使用。macOS 沒有對應的 API:在 macOS 27.4 上把設定調到 AX1 後，以 Info.plist 有、無
    /// `UISupportsDynamicType` 的 app 以及單一執行檔實測:`NSFont.preferredFont(forTextStyle: .body)` 是 13 點,SwiftUI 的 `dynamicTypeSize` 是 `.large`,`Text` 即使在
    /// `.dynamicTypeSize(.accessibility5)` 之下也不變。Apple 自己的 app 跟隨的是偏好設定 `com.apple.universalaccess` 的 `FontSizeCategory`,sandbox 中的 app 也可讀取：
    /// `global` 一項，以及設定頁清單中每個 app 各一項；使用者未個別指定時為 `UseGlobal`。
    /// 只有在 Info.plist 中以 `UISupportsDynamicType` 為 `true` 表明已準備好顯示大字的 app(「提醒事項」與「天氣」即是如此)才跟隨 `global`:其他 app 的視窗會不夠大。使用者特別為這個 app 指定的大小則一律跟隨。
    @_spi(Backends) public final class MacTextSize: NSObject {
        private static let suite = "com.apple.universalaccess"
        private static let key = "FontSizeCategory"

        private let defaults = UserDefaults(suiteName: MacTextSize.suite)
        private var onChange: (@MainActor @Sendable () -> Void)?

        override public init() {}

        public var setting: TextSizeSetting {
            Self.setting(
                from: defaults?.dictionary(forKey: Self.key),
                app: Bundle.main.bundleIdentifier,
                followsGlobal: Bundle.main.object(forInfoDictionaryKey: "UISupportsDynamicType") as? Bool == true
            )
        }

        /// Calls `action` on the main thread whenever the setting changes. / 設定改變時在主執行緒呼叫 `action`。
        public func observe(_ action: @escaping @MainActor @Sendable () -> Void) {
            if onChange == nil {
                defaults?.addObserver(self, forKeyPath: Self.key, options: [], context: nil)
            }
            onChange = action
        }

        // swiftlint:disable:next block_based_kvo
        override public func observeValue(
            forKeyPath keyPath: String?,
            of object: Any?,
            change: [NSKeyValueChangeKey: Any]?,
            context: UnsafeMutableRawPointer?
        ) {
            guard let onChange else { return }
            DispatchQueue.main.async { onChange() }
        }

        nonisolated static func setting(from categories: [String: Any]?, app: String?, followsGlobal: Bool) -> TextSizeSetting {
            var name = app.flatMap { categories?[$0] as? String } ?? "UseGlobal"
            if name == "UseGlobal" {
                name = followsGlobal ? categories?["global"] as? String ?? "DEFAULT" : "DEFAULT"
            }
            let size: DynamicTypeSize? =
                switch name {
                    // The slider goes two steps below what iOS has. / 滑桿比 iOS 多兩級更小的。
                    case "XXXS", "XXS", "XS": .xSmall
                    case "S": .small
                    case "M": .medium
                    case "L", "DEFAULT": .large
                    case "XL": .xLarge
                    case "XXL": .xxLarge
                    case "XXXL": .xxxLarge
                    case "AX1": .accessibility1
                    case "AX2": .accessibility2
                    case "AX3": .accessibility3
                    case "AX4": .accessibility4
                    case "AX5": .accessibility5
                    default: nil
                }
            guard let size else {
                logger.warning("unknown macOS text size \(name); the default is used")
                return .standard
            }
            return TextSizeSetting(size)
        }
    }
#endif

#if os(Windows)
    /// The text size of Settings > Accessibility > Text size, for GtkBackend and WinUIBackend.
    /// 「設定 > 協助工具 > 文字大小」的設定，供 GtkBackend 與 WinUIBackend 使用。
    @_spi(Backends) public enum WindowsTextSize {
        public static var setting: TextSizeSetting {
            .windows(factor: Double(scui_text_scale_percent()) / 100)
        }

        /// Calls `action` with `context` on a thread of its own whenever the setting changes.
        /// 設定改變時，在專用的執行緒上以 `context` 呼叫 `action`。
        public static func observe(
            context: UnsafeMutableRawPointer,
            _ action: @escaping @convention(c) @Sendable (UnsafeMutableRawPointer?) -> Void
        ) {
            if scui_watch_text_scale(action, context) == 0 {
                logger.warning("the Windows text size will not be followed while the app runs")
            }
        }
    }
#endif
