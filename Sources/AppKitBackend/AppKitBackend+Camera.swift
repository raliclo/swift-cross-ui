import AppKit
@_spi(Backends) import SwiftCrossUI

// The camera follows the OS: SwiftCrossUICamera runs AVFoundation and hands its preview layer over. Only the layer
// is known here, so an app without the camera does not link AVFoundation's camera classes.
// 相機跟著作業系統:SwiftCrossUICamera 執行 AVFoundation 並交出它的 preview layer。這裡只認得 layer,所以沒有用到相機的 app 不會連結 AVFoundation 的相機類別。
extension AppKitBackend: BackendFeatures.CameraLayerViews {
    public func createCameraLayerView() -> Widget { NSCameraLayerView() }

    public func setCameraLayer(_ layer: AnyObject?, of view: Widget) {
        (view as? NSCameraLayerView)?.show(layer as? CALayer)
    }
}

final class NSCameraLayerView: NSView {
    private var shown: CALayer?

    init() {
        super.init(frame: .zero)
        wantsLayer = true
        layer?.masksToBounds = true
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        nil
    }

    func show(_ new: CALayer?) {
        guard new !== shown else { return }
        shown?.removeFromSuperlayer()
        shown = new
        if let new { layer?.addSublayer(new) }
        needsLayout = true
    }

    override func layout() {
        super.layout()
        CATransaction.begin()
        CATransaction.setDisableActions(true)  // with the view, not after it / 與 view 同步，而不是隨後動畫
        shown?.frame = bounds
        CATransaction.commit()
    }
}
