import DummyBackend
import Testing

@testable @_spi(Backends) import SwiftCrossUI

/// A toggle style written outside the module.
///
/// As with `CountingDatePickerStyle`, this declaration compiling is the test.
/// `ToggleStyle` was a struct with static members until 2026-08-27 -- closer to
/// SwiftUI than the date picker's enum, since it already separated the backend
/// vocabulary into a nested `@_spi(Backends) enum Style` -- but a struct cannot
/// be conformed to, so this could not be written.
///
/// 與 `CountingDatePickerStyle` 相同，這段宣告編得過本身就是測試。`ToggleStyle` 直到 2026-08-27
/// 都還是一個帶有 static 成員的 struct——它比日期選擇器的 enum 更接近 SwiftUI，因為它已經把 backend
/// 詞彙分離到巢狀的 `@_spi(Backends) enum Style` 之中——但 struct 無法被 conform，因此這是寫不出來的。
private struct ShoutingToggleStyle: ToggleStyle {
    func makeView(
        label: String,
        isOn: Binding<Bool>,
        environment: EnvironmentValues
    ) -> Text {
        Text(label.uppercased())
    }
}

@Suite("Toggle styles")
@MainActor
struct ToggleStyleTests {
    @Test("A custom style is supported without asking the backend")
    func customStyleIsSupportedByDefault() {
        #expect(ShoutingToggleStyle().isSupported(backend: DummyBackend()))
    }

    @Test("A built-in style resolves to the backend vocabulary")
    func builtinStylesResolve() {
        let backend = DummyBackend()
        #expect(SwitchToggleStyle()._asBackendToggleStyle(backend: backend) == .switch)
        #expect(ButtonToggleStyle()._asBackendToggleStyle(backend: backend) == .button)
        #expect(CheckboxToggleStyle()._asBackendToggleStyle(backend: backend) == .checkbox)
    }

    @Test("Built-in styles are supported by the required backend controls")
    func builtinSupportFollowsTheFeature() {
        // BaseAppBackend's Controls require all three toggle features.
        // BaseAppBackend 的 Controls 要求支援三種 toggle 功能。
        let backend = DummyBackend()
        #expect(SwitchToggleStyle().isSupported(backend: backend))
        #expect(ButtonToggleStyle().isSupported(backend: backend))
        #expect(CheckboxToggleStyle().isSupported(backend: backend))
    }
}
