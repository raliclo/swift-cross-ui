@_spi(Backends) import SwiftCrossUI
import UIKit

// As in AppKitBackend+Camera.swift: SwiftCrossUICamera runs AVFoundation, and only its layer is known here.
// 與 AppKitBackend+Camera.swift 相同：由 SwiftCrossUICamera 執行 AVFoundation,這裡只認得它的 layer。
extension UIKitBackend: BackendFeatures.CameraLayerViews {
    public func createCameraLayerView() -> Widget {
        WrapperWidget<UICameraLayerView>(child: UICameraLayerView())
    }

    public func setCameraLayer(_ layer: AnyObject?, of view: Widget) {
        (view as? WrapperWidget<UICameraLayerView>)?.child.show(layer as? CALayer)
    }
}

final class UICameraLayerView: UIView {
    private var shown: CALayer?

    override init(frame: CGRect) {
        super.init(frame: frame)
        clipsToBounds = true
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        nil
    }

    func show(_ new: CALayer?) {
        guard new !== shown else { return }
        shown?.removeFromSuperlayer()
        shown = new
        if let new { layer.addSublayer(new) }
        setNeedsLayout()
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        CATransaction.begin()
        CATransaction.setDisableActions(true)  // with the view, not after it / 與 view 同步，而不是隨後動畫
        shown?.frame = bounds
        CATransaction.commit()
    }
}
