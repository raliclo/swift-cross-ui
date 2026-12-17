import AndroidKit
@_spi(Backends) import SwiftCrossUI

extension AndroidBackend: BackendFeatures.TapGestures {
    public func createTapGestureTarget(wrapping child: Widget, gesture: TapGesture) -> Widget {
        child
    }

    public func updateTapGestureTarget(
        _ tapGestureTarget: Widget,
        gesture: TapGesture,
        environment: EnvironmentValues,
        action: @escaping () -> Void
    ) {
        switch gesture.kind {
            case .primary:
                if environment.isEnabled {
                    tapGestureTarget.setOnClickListener(
                        SwiftCallback.clickListener(environment: Self.env) {
                            action()
                        }
                    )
                } else {
                    tapGestureTarget.setOnClickListener(nil)
                }
            case .secondary:
                if environment.isEnabled {
                    tapGestureTarget.setOnTouchListener(
                        SwiftCallback.secondaryClickListener(environment: Self.env, action: action)
                    )
                } else {
                    tapGestureTarget.setOnTouchListener(nil)
                }
            case .longPress:
                if environment.isEnabled {
                    tapGestureTarget.setOnLongClickListener(
                        SwiftCallback.longClickListener(environment: Self.env, action: action)
                    )
                } else {
                    tapGestureTarget.setOnLongClickListener(nil)
                }
        }
    }
}
