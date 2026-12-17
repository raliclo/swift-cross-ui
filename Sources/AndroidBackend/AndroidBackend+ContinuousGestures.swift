import AndroidKit
import SwiftCrossUI

extension AndroidBackend: BackendFeatures.DragGestures,
    BackendFeatures.MagnifyGestures,
    BackendFeatures.RotateGestures
{
    public func createDragGestureTarget(wrapping child: Widget) -> Widget {
        container(wrapping: child, kind: .drag)
    }

    public func updateDragGestureTarget(
        _ target: Widget,
        environment: EnvironmentValues,
        onChange: @escaping (DragGestureValue) -> Void,
        onEnd: @escaping (DragGestureValue) -> Void
    ) {
        let value = { (hooks: ContinuousGestureHooks) in
            DragGestureValue(
                startLocation: SIMD2(Double(hooks.startX), Double(hooks.startY)),
                location: SIMD2(Double(hooks.currentX), Double(hooks.currentY))
            )
        }
        update(target, environment: environment, onChange: onChange, onEnd: onEnd, value: value)
    }

    public func createMagnifyGestureTarget(wrapping child: Widget) -> Widget {
        container(wrapping: child, kind: .magnify)
    }

    public func updateMagnifyGestureTarget(
        _ target: Widget,
        environment: EnvironmentValues,
        onChange: @escaping (MagnifyGestureValue) -> Void,
        onEnd: @escaping (MagnifyGestureValue) -> Void
    ) {
        let value = { (hooks: ContinuousGestureHooks) in
            MagnifyGestureValue(magnification: Double(hooks.magnification))
        }
        update(target, environment: environment, onChange: onChange, onEnd: onEnd, value: value)
    }

    public func createRotateGestureTarget(wrapping child: Widget) -> Widget {
        container(wrapping: child, kind: .rotate)
    }

    public func updateRotateGestureTarget(
        _ target: Widget,
        environment: EnvironmentValues,
        onChange: @escaping (RotateGestureValue) -> Void,
        onEnd: @escaping (RotateGestureValue) -> Void
    ) {
        let value = { (hooks: ContinuousGestureHooks) in
            RotateGestureValue(radians: Double(hooks.radians))
        }
        update(target, environment: environment, onChange: onChange, onEnd: onEnd, value: value)
    }

    /// The values are read from the hooks object the callbacks are handed, so nothing here holds
    /// the view; touch events arrive on the main thread, where SwiftCrossUI runs.
    /// 數值從交給回呼的 hooks 物件讀取，因此這裡沒有任何東西持有 view;觸控事件在主執行緒送達,SwiftCrossUI 也在那裡執行。
    private func update<Value>(
        _ target: Widget,
        environment: EnvironmentValues,
        onChange: @escaping (Value) -> Void,
        onEnd: @escaping (Value) -> Void,
        value: @escaping (ContinuousGestureHooks) -> Value
    ) {
        let hooks = target.as(SwiftViewGroup.self)!.hooksObject(as: ContinuousGestureHooks.self)!
        hooks.onChange =
            environment.isEnabled
            ? { hooks in MainActor.assumeIsolated { onChange(value(hooks)) } } : nil
        hooks.onEnd =
            environment.isEnabled
            ? { hooks in MainActor.assumeIsolated { onEnd(value(hooks)) } } : nil
    }

    private func container(wrapping child: Widget, kind: ContinuousGestureHooks.Kind) -> Widget {
        let container = SwiftViewGroup(
            Self.activity,
            hooks: ContinuousGestureHooks(kind: kind),
            environment: Self.env
        )
        container.addView(child)
        return container.as(AndroidKit.View.self)!
    }
}
