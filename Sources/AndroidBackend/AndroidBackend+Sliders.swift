@_spi(Backends) import SwiftCrossUI
import AndroidKit
import SwiftJava

// implements BackendFeatures.Sliders
//
// The slider is Kotlin's CustomSlider, kept for its touch override and label formatter; its
// listeners, bounds and tint are set here (until 2026-12-17 they were CustomSlider's). The
// per-slider state -- the handlers and the theme's own colours -- is a `SliderState` in the
// slider's tag; one SwiftCallback, added at creation, is both listeners.
//
// slider 是 Kotlin 的 CustomSlider,保留它的觸控覆寫與標籤格式器；listener、範圍與 tint 在這裡設定(2026-12-17 之前
// 屬於 CustomSlider)。每個 slider 的狀態——handler 與主題自己的顏色——是 slider tag 中的 `SliderState`;建立時加入的
// 一個 SwiftCallback 同時是兩個 listener。
extension AndroidBackend {
    public func createSlider() -> Widget {
        let slider = CustomSlider(Self.activity, environment: Self.env)
        let state = SliderState(
            themeTrackActive: slider.getTrackActiveTintList(),
            themeThumb: slider.getThumbTintList(),
            themeHalo: slider.getHaloTintList()
        )
        // The value is read from the slider in the callback's arguments, not captured: the slider
        // holds the callback. 數值從 callback 引數中的 slider 讀取，而不是捕捉它:slider 持有這個 callback。
        let callback = SwiftCallback(environment: Self.env) { event, args in
            switch event {
                case .sliderValueChange:
                    // Only what the user did, as CustomSlider's listener: setValue from Swift
                    // does not report back. 只回報使用者的操作，與 CustomSlider 的 listener 相同。
                    let fromUser = args.count > 2 && args[2]?.as(JavaBoolean.self)?.booleanValue() == true
                    if fromUser, let slider = args.first??.as(CustomSlider.self) {
                        state.onChange?(Double(slider.getValue()))
                    }
                case .sliderStartTouch:
                    state.onEditingChanged?(true)
                case .sliderStopTouch:
                    state.onEditingChanged?(false)
                default:
                    break
            }
            return nil
        }
        slider.listen(callback)
        slider.as(AndroidKit.View.self)!.setTag(SwiftObject(state, environment: Self.env))
        return slider.as(AndroidKit.View.self)!
    }

    public func updateSlider(
        _ slider: Widget,
        minimum: Double,
        maximum: Double,
        decimalPlaces: Int,
        environment: EnvironmentValues,
        onChange: @escaping (Double) -> Void,
        onEditingChanged: @escaping (Bool) -> Void
    ) {
        let state = slider.getTag()?.as(SwiftObject.self)?.value() as? SliderState
        let slider = slider.as(CustomSlider.self)!

        slider.setEnabled(environment.isEnabled)
        state?.onChange = onChange
        state?.onEditingChanged = onEditingChanged
        slider.setPlaces(Int32(decimalPlaces))
        slider.setValueFrom(Float(minimum))
        slider.setValueTo(Float(maximum))
        if let state {
            applyTint(tintColorInt(environment), to: slider, state: state)
        }
    }

    public func setValue(ofSlider slider: Widget, to value: Double) {
        slider.as(CustomSlider.self)!.setValue(Float(value))
    }

    /// The active track, the thumb and its halo in the SwiftCrossUI tint, as Material draws them
    /// in colorPrimary; 0 restores the theme's.
    /// 已作用的軌道、滑塊與其光暈用 SwiftCrossUI 的 tint,如同 Material 以 colorPrimary 繪製它們;0 還原主題的顏色。
    private func applyTint(_ tint: Int32, to slider: CustomSlider, state: SliderState) {
        if tint == state.appliedTint { return }
        state.appliedTint = tint
        if tint == 0 {
            slider.setTrackActiveTintList(state.themeTrackActive)
            slider.setThumbTintList(state.themeThumb)
            slider.setHaloTintList(state.themeHalo)
        } else {
            // swiftlint:disable:next force_try
            let colorStateList = try! JavaClass<AndroidKit.ColorStateList>(environment: Self.env)
            slider.setTrackActiveTintList(colorStateList.valueOf(tint))
            slider.setThumbTintList(colorStateList.valueOf(tint))
            slider.setHaloTintList(colorStateList.valueOf((tint & 0x00FF_FFFF) | 0x3D00_0000))
        }
    }
}

/// A slider's handlers, the tint last applied and the theme's own colours, kept so a tint of 0
/// can give them back. It holds no reference to the slider.
/// slider 的 handler、上次套用的 tint,以及主題自己的顏色(保留下來讓 tint 為 0 時可以還原)。它不持有 slider 的參照。
final class SliderState {
    var onChange: ((Double) -> Void)?
    var onEditingChanged: ((Bool) -> Void)?
    var appliedTint: Int32 = 0
    let themeTrackActive: AndroidKit.ColorStateList?
    let themeThumb: AndroidKit.ColorStateList?
    let themeHalo: AndroidKit.ColorStateList?

    init(
        themeTrackActive: AndroidKit.ColorStateList?,
        themeThumb: AndroidKit.ColorStateList?,
        themeHalo: AndroidKit.ColorStateList?
    ) {
        self.themeTrackActive = themeTrackActive
        self.themeThumb = themeThumb
        self.themeHalo = themeHalo
    }
}

/// Kotlin/CustomSlider.kt, a Material `Slider`. The Material setters are declared here because
/// AndroidKit does not bind Material's slider.
/// Kotlin/CustomSlider.kt,一個 Material `Slider`。Material 的 setter 在這裡宣告，因為 AndroidKit 沒有綁定 Material 的 slider。
@JavaClass("dev.swiftcrossui.androidbackend.CustomSlider")
class CustomSlider: JavaObject {
    @JavaMethod
    @_nonoverride convenience init(
        _ activity: AndroidKit.Activity!,
        environment: JNIEnvironment? = nil
    )

    @JavaMethod
    func listen(_ callback: SwiftCallback?)

    @JavaMethod
    func setPlaces(_ places: Int32)

    // Inherited from Slider and BaseSlider. 繼承自 Slider 與 BaseSlider。
    @JavaMethod
    func getValue() -> Float

    @JavaMethod
    func setValue(_ value: Float)

    @JavaMethod
    func setValueFrom(_ valueFrom: Float)

    @JavaMethod
    func setValueTo(_ valueTo: Float)

    @JavaMethod
    func setEnabled(_ enabled: Bool)

    @JavaMethod
    func getTrackActiveTintList() -> AndroidKit.ColorStateList?

    @JavaMethod
    func setTrackActiveTintList(_ tint: AndroidKit.ColorStateList?)

    @JavaMethod
    func getThumbTintList() -> AndroidKit.ColorStateList?

    @JavaMethod
    func setThumbTintList(_ tint: AndroidKit.ColorStateList?)

    @JavaMethod
    func getHaloTintList() -> AndroidKit.ColorStateList?

    @JavaMethod
    func setHaloTintList(_ tint: AndroidKit.ColorStateList?)
}
