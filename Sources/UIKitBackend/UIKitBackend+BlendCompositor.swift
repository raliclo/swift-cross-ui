import UIKit

/// blendMode(_:) on iOS, drawn by Core Graphics rather than composited by Core Animation.
///
/// `CALayer.compositingFilter` does not blend with what is behind on iOS. In the
/// simulator every mode blended against nothing: plusDarker and multiply drew the plain
/// square, sourceAtop and destinationOut drew nothing and made no hole, and
/// destinationOver drew the square on top. An opacity group holding one was composited
/// as if opaque (P132 on the iOS 27 simulator, locally and on CI 46549143072,
/// 2026-12-01).
///
/// Core Graphics carries every SwiftUI mode as a `CGBlendMode`, exact Porter-Duff and
/// separable alike, and a transparency layer composites with the context's blend mode
/// and alpha. So while a window holds a blending container, its content is drawn here
/// into one image. The window's layers are walked in order. A subtree with no blending
/// in it goes through `CALayer.render(in:)`. A blending container is a transparency
/// layer with its mode. A layer with opacity below 1 that holds one is a transparency
/// layer at that alpha, so whatever blends inside it blends against the group's own
/// content. The image replaces the live content: the root view is masked out with an
/// empty layer, which still lets touches through (as VisualEffectWidget hides a filtered
/// child), and the image sits on a layer just above it. A hole that erases to nothing
/// is transparent in the image, so it shows what is behind the root view.
///
/// **Cost, stated plainly.** Each refresh redraws the window's content on the CPU, about
/// as much work as one `render(in:)` of the whole root view (logged as `blend render:` with
/// SCUI_DEBUG_EVENTS). Refreshes come with layout (a blending container's or the root
/// view's) and once after every main run-loop pass that committed a change. A window
/// without blend modes pays nothing. Animations that Core Animation runs by itself are
/// not seen until the next refresh, as with the filter path.
///
/// blendMode(_:) 在 iOS 上由 Core Graphics 繪製，而不是由 Core Animation 合成。`CALayer.compositingFilter` 在 iOS 上
/// 不與後方內容混合：模擬器中每種模式都是對空無混合——plusDarker 與 multiply 畫出未混合的方塊,sourceAtop 與
/// destinationOut 什麼都不畫也不挖洞,destinationOver 把方塊畫在上面；含有它的 opacity 群組被當成不透明合成(P132,iOS 27
/// 模擬器，本機與 CI 46549143072,2026-12-01)。Core Graphics 以 `CGBlendMode` 涵蓋 SwiftUI 的每種模式，透明圖層以 context
/// 的混合模式與 alpha 合成。因此視窗中有混合容器時，其內容在此畫成一張影像：依序走訪視窗的 layer;沒有混合的子樹用
/// `render(in:)`,混合容器是帶其模式的透明圖層，含有混合的 opacity < 1 layer 是該 alpha 的透明圖層，裡面的混合便以群組
/// 自己的內容為背景。影像取代活的內容：root view 以空 layer 遮蔽(觸控照常),影像放在其上方的 layer。擦成空無的洞在影像中
/// 是透明的，露出 root view 後方。代價：每次更新在 CPU 上重畫整個視窗內容，約等於對整個 root view 做一次 `render(in:)`;
/// 更新時機為排版與每次有變更提交的 run loop 之後。沒有混合模式的視窗不付任何代價。
@MainActor
final class BlendCompositor {
    /// A layer's name that marks an empty mask: the layer it masks draws nothing.
    /// 標記空遮罩的 layer 名稱：被它遮蔽的 layer 不畫任何東西。
    static let hidingMaskName = "scui.hidingMask"

    private static var byWindow: [ObjectIdentifier: BlendCompositor] = [:]

    /// The compositor of `window`, made on first use.
    static func of(_ window: UIWindow) -> BlendCompositor {
        let key = ObjectIdentifier(window)
        if let existing = byWindow[key] { return existing }
        let made = BlendCompositor(window: window)
        byWindow[key] = made
        return made
    }

    private weak var window: UIWindow?
    private let output = CALayer()
    private let hidingMask = CALayer()
    private var members: [ObjectIdentifier: Weak] = [:]
    private var scheduled = false
    private var observer: CFRunLoopObserver?

    private struct Weak { weak var widget: VisualEffectWidget? }

    private init(window: UIWindow) {
        self.window = window
        output.contentsGravity = .resize
        hidingMask.name = Self.hidingMaskName
    }

    /// Joins (a mode other than normal) or leaves (normal), then redraws.
    func update(_ widget: VisualEffectWidget, blending: Bool) {
        let key = ObjectIdentifier(widget)
        if blending { members[key] = Weak(widget: widget) } else { members[key] = nil }
        members = members.filter { $0.value.widget?.window === window }
        setNeedsRender()
    }

    /// Asks for a redraw at the end of this run-loop pass, once however often it is asked.
    func setNeedsRender() {
        guard !scheduled else { return }
        scheduled = true
        DispatchQueue.main.async { [weak self] in
            self?.scheduled = false
            self?.render()
        }
    }

    private var root: UIView? { window?.rootViewController?.view ?? window?.subviews.first }

    private func render() {
        guard let window, let root else { return }
        if members.isEmpty {
            root.layer.mask = nil
            output.removeFromSuperlayer()
            output.contents = nil
            stopObserving()
            return
        }
        startObserving()
        root.layoutIfNeeded()
        let started = Date()
        let format = UIGraphicsImageRendererFormat()
        format.scale = window.screen.scale
        format.opaque = false
        let bounds = root.layer.bounds
        let image = UIGraphicsImageRenderer(bounds: bounds, format: format).image { context in
            Self.drawContent(of: root.layer, in: context.cgContext)
        }
        let elapsed = Date().timeIntervalSince(started) * 1000
        if ProcessInfo.processInfo.environment["SCUI_DEBUG_EVENTS"] != nil {
            print(String(format: "blend render: %.1f ms for %.0fx%.0f pt", elapsed, bounds.width, bounds.height))
        }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        hidingMask.frame = .zero
        root.layer.mask = hidingMask
        output.contentsScale = format.scale
        output.frame = root.layer.frame
        if output.superlayer !== window.layer || output.zPosition != root.layer.zPosition {
            output.zPosition = root.layer.zPosition
            window.layer.insertSublayer(output, above: root.layer)
        }
        output.contents = image.cgImage
        CATransaction.commit()
    }

    /// Redraws after every run-loop pass that may have changed something: content can change
    /// without any blending container laying out (a label elsewhere in the window).
    private func startObserving() {
        guard observer == nil else { return }
        let observer = CFRunLoopObserverCreateWithHandler(
            nil, CFRunLoopActivity.beforeWaiting.rawValue, true, 0
        ) { [weak self] _, _ in
            MainActor.assumeIsolated { self?.passEnded() }
        }
        CFRunLoopAddObserver(CFRunLoopGetMain(), observer, .commonModes)
        self.observer = observer
    }

    private func stopObserving() {
        guard let observer else { return }
        CFRunLoopRemoveObserver(CFRunLoopGetMain(), observer, .commonModes)
        self.observer = nil
    }

    private var lastSeed: Int = 0

    private func passEnded() {
        // Only when the root's layer tree changed since the last drawing: a cheap
        // fingerprint of frames, opacities and content identities, so an idle app does
        // not redraw at all.
        guard let root else { return }
        let seed = Self.fingerprint(root.layer)
        if seed != lastSeed {
            lastSeed = seed
            setNeedsRender()
        }
    }

    private static func fingerprint(_ layer: CALayer) -> Int {
        var hasher = Hasher()
        func visit(_ layer: CALayer) {
            hasher.combine(ObjectIdentifier(layer))
            hasher.combine(layer.frame.origin.x)
            hasher.combine(layer.frame.origin.y)
            hasher.combine(layer.bounds.size.width)
            hasher.combine(layer.bounds.size.height)
            hasher.combine(layer.bounds.origin.y)
            hasher.combine(layer.opacity)
            hasher.combine(layer.isHidden)
            if let contents = layer.contents { hasher.combine(ObjectIdentifier(contents as AnyObject)) }
            hasher.combine(layer.backgroundColor.map { $0.hashValue } ?? 0)
            for sub in layer.sublayers ?? [] {
                visit(sub)
            }
        }
        visit(layer)
        return hasher.finalize()
    }

    // MARK: Drawing / 繪製

    /// The blend mode a layer composites with, when it belongs to a blending container.
    private static func blendMode(of layer: CALayer) -> CGBlendMode? {
        (layer.delegate as? VisualEffectWidget)?.cgBlendMode
    }

    private static func containsBlending(_ layer: CALayer) -> Bool {
        for sub in layer.sublayers ?? [] {
            if blendMode(of: sub) != nil || sub.mask?.name == hidingMaskName || containsBlending(sub) { return true }
        }
        return false
    }

    /// Draws `layer`'s own content and its sublayers, in its own coordinates.
    private static func drawContent(of layer: CALayer, in context: CGContext) {
        if !containsBlending(layer) {
            withOwnOpacity(layer, 1) { layer.render(in: context) }
            return
        }
        if layer.masksToBounds {
            context.addPath(
                UIBezierPath(roundedRect: layer.bounds, cornerRadius: layer.cornerRadius).cgPath
            )
            context.clip()
        }
        // The layer itself without its sublayers: its background and contents.
        let subs = layer.sublayers ?? []
        let hidden = subs.map(\.isHidden)
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        subs.forEach { $0.isHidden = true }
        withOwnOpacity(layer, 1) { layer.render(in: context) }
        for (sub, was) in zip(subs, hidden) { sub.isHidden = was }
        CATransaction.commit()
        for sub in subs.sorted(by: { $0.zPosition < $1.zPosition }) {
            draw(sub, in: context)
        }
    }

    /// Draws a sublayer in its superlayer's coordinates.
    private static func draw(_ layer: CALayer, in context: CGContext) {
        guard !layer.isHidden, layer.opacity > 0 else { return }
        if layer.mask?.name == hidingMaskName { return }
        context.saveGState()
        defer { context.restoreGState() }
        if let superlayer = layer.superlayer {
            context.translateBy(x: -superlayer.bounds.origin.x, y: -superlayer.bounds.origin.y)
        }
        context.translateBy(x: layer.position.x, y: layer.position.y)
        context.concatenate(layer.affineTransform())
        context.translateBy(
            x: -layer.bounds.width * layer.anchorPoint.x,
            y: -layer.bounds.height * layer.anchorPoint.y
        )

        let mode = blendMode(of: layer)
        if mode != nil || (layer.opacity < 1 && containsBlending(layer)) {
            // A group: drawn as one image, then composited with the mode at the opacity.
            context.setBlendMode(mode ?? .normal)
            context.setAlpha(CGFloat(layer.opacity))
            context.beginTransparencyLayer(auxiliaryInfo: nil)
            context.setBlendMode(.normal)
            context.setAlpha(1)
            drawContent(of: layer, in: context)
            context.endTransparencyLayer()
        } else if containsBlending(layer) {
            drawContent(of: layer, in: context)
        } else {
            // Its opacity applied here, whatever render(in:) does with the receiver's own.
            context.setAlpha(CGFloat(layer.opacity))
            withOwnOpacity(layer, 1) { layer.render(in: context) }
        }
    }

    /// Runs `body` with the layer's opacity at `opacity`, restored afterwards.
    private static func withOwnOpacity(_ layer: CALayer, _ opacity: Float, _ body: () -> Void) {
        let was = layer.opacity
        if was == opacity { body(); return }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        layer.opacity = opacity
        body()
        layer.opacity = was
        CATransaction.commit()
    }
}
