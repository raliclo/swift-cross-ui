#if os(macOS)
    import AppKit
    @testable import AppKitBackend
    import DummyBackend
    @_spi(Backends) import SwiftCrossUI
    import Testing

    /// Every radio of an AppKit radio group gets a full line of height. A title
    /// wrapped to two lines inside a group measured for one squeezed the last
    /// radio to 2 points, unclickable (lzfse-ui on a scale-2 Mac, reported by
    /// LZFSE2-M4, 2026-12-16): the group reported its natural size truncated to
    /// whole points, half a point narrower than "BVX3 (Custom Format)".
    /// AppKit radio 群組的每個 radio 都有一整行的高度。在只量了一行高的群組裡，標題換成兩行會把最後一個 radio
    /// 擠成 2 點高而點不到(scale 2 的 Mac 上的 lzfse-ui,LZFSE2-M4 回報,2026-12-16):群組回報的自然大小被截成整數
    /// 點，比「BVX3 (Custom Format)」窄了半點。
    @MainActor
    @Suite("AppKit radio group sizing")
    struct AppKitRadioGroupTests {
        static let options = ["Other3 (Enhanced)", "BVX3 (Custom Format)", "Zstandard (.tar.zst)"]

        /// The titles' environment, on DummyBackend. `EnvironmentValues(backend:)` sets
        /// `AnimationDriver.shared.backend`; with an AppKitBackend there, the animation tests
        /// running in parallel found a frame clock and failed (4 of 5 local runs, and CI run
        /// 49890132903). `attributedString(for:in:)` reads only the environment's values.
        /// 標題用的環境，建在 DummyBackend 上。`EnvironmentValues(backend:)` 會設定 `AnimationDriver.shared.backend`;
        /// 那裡若是 AppKitBackend,平行執行的動畫測試會找到 frame clock 而失敗(本機 5 次有 4 次，以及 CI run 49890132903)。
        /// `attributedString(for:in:)` 只讀環境裡的值。
        static func environment() -> EnvironmentValues {
            EnvironmentValues(backend: DummyBackend())
        }

        func makeGroup() -> (AppKitBackend, RadioGroup) {
            let backend = AppKitBackend()
            let group = RadioGroup()
            group.update(options: Self.options, environment: Self.environment())
            return (backend, group)
        }

        /// Lays the group out as AppKitBackend does: in a container, sized by
        /// `setSize`'s width and height constraints.
        /// 依 AppKitBackend 的方式排版：放在容器裡，以 `setSize` 的寬高約束定大小。
        func layOut(
            _ group: RadioGroup, backend: AppKitBackend, width: Double, height: Double
        ) -> [NSButton] {
            let container = NSView(frame: NSRect(x: 0, y: 0, width: 600, height: 400))
            group.translatesAutoresizingMaskIntoConstraints = false
            container.addSubview(group)
            group.leadingAnchor.constraint(equalTo: container.leadingAnchor).isActive = true
            group.topAnchor.constraint(equalTo: container.topAnchor).isActive = true
            backend.setSize(of: group, to: ProposedViewSize(ViewSize(width, height)))
            container.layoutSubtreeIfNeeded()
            return group.arrangedSubviews.compactMap { $0 as? NSButton }
        }

        /// The radios shorter than one line of their title.
        /// 比標題一行還矮的 radio。
        func squeezed(_ buttons: [NSButton]) -> [String] {
            buttons.filter { $0.frame.height < $0.intrinsicContentSize.height.rounded(.down) }.map(\.title)
        }

        @Test("At its natural size every radio gets a full line")
        func naturalSize() {
            let (backend, group) = makeGroup()
            let size = backend.naturalSize(of: group)
            let buttons = layOut(group, backend: backend, width: Double(size.x), height: Double(size.y))
            #expect(buttons.count == Self.options.count)
            #expect(squeezed(buttons).isEmpty)
        }

        @Test("Half a point and 20 points narrower than a title, the title is cut and no radio is squeezed")
        func narrowerThanTitle() {
            let (backend, group) = makeGroup()
            let size = backend.naturalSize(of: group)
            let widest = group.arrangedSubviews.map(\.intrinsicContentSize.width).max() ?? 0
            for width in [widest - 0.5, widest - 20] {
                let buttons = layOut(group, backend: backend, width: width, height: Double(size.y))
                #expect(squeezed(buttons).isEmpty, "width \(width)")
            }
        }

        /// Shows the check above can fail: titles allowed to wrap, as before the fix,
        /// squeeze a radio 20 points narrower than the widest title. Half a point wraps only
        /// on some Macs: CI's did not wrap there (run 49871863388), so the control
        /// uses a width that wraps everywhere.
        /// 證明上面的檢查會失敗：像修正前那樣允許標題換行，比最寬標題窄 20 點時就有 radio 被擠扁。窄半點只在部分 Mac 上
        /// 換行;CI 的 Mac 在那裡不換行(run 49871863388),所以對照組用到處都會換行的寬度。
        @Test("Control: titles that wrap 20 points narrower squeeze a radio")
        func wrappingControl() {
            let (backend, group) = makeGroup()
            let size = backend.naturalSize(of: group)
            let widest = group.arrangedSubviews.map(\.intrinsicContentSize.width).max() ?? 0
            let environment = Self.environment()
            for case let button as NSButton in group.arrangedSubviews {
                button.attributedTitle = AppKitBackend.attributedString(for: button.title, in: environment)
            }
            let buttons = layOut(group, backend: backend, width: widest - 20, height: Double(size.y))
            #expect(!squeezed(buttons).isEmpty)
        }
    }
#endif
