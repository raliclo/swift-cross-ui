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
/// and alpha. So each blending container gets a region, and only the regions are drawn:
///
/// - The region is the container's frame, or the frame of its nearest ancestor with
///   opacity below 1 -- a group, inside which it must blend against the group's own
///   content. Overlapping regions are merged.
/// - A region is drawn into an image by walking the window's layers clipped to it.
///   Layers that miss it are skipped, and a subtree with no blending goes through
///   `CALayer.render(in:)`. A blending container is a transparency layer with its mode,
///   and a group is a transparency layer at its alpha. The image sits on a layer above the
///   root view, and the root view is masked out only inside the regions (an even-odd
///   shape), so the rest of the window stays live layers and the masked view still takes
///   touches.
/// - destinationOut with no group needs no image: the window is see-through where the
///   content is opaque. When nothing is drawn above it, the root's mask carries the
///   content's alpha inverted there, and the live layers show through.
///
/// A region is redrawn when its container lays out or its effect changes, and after a
/// run-loop pass in which a layer meeting a region changed. A change elsewhere in the
/// window costs a walk of the layer frames, not a drawing. A window without blend modes
/// pays nothing. Animations that Core Animation runs by itself inside a region are not
/// seen until the next redraw, as with the filter path. With SCUI_DEBUG_EVENTS set, each
/// redraw logs `blend render:` with its time and area.
///
/// blendMode(_:) 在 iOS 上由 Core Graphics 繪製，而不是由 Core Animation 合成。`CALayer.compositingFilter` 在 iOS 上
/// 不與後方內容混合(P132,iOS 27 模擬器，本機與 CI 46549143072,2026-12-01)。Core Graphics 以 `CGBlendMode` 涵蓋 SwiftUI
/// 的每種模式。每個混合容器有一個區域，只畫這些區域：區域是容器的 frame,或其最近的 opacity < 1 祖先(群組)的 frame;重疊的
/// 區域合併。區域內依序走訪視窗的 layer 並裁切，沒碰到區域的 layer 略過；結果影像放在 root view 上方，root view 只在區域內被
/// 遮蔽(even-odd 形狀),其餘仍是活的 layer。沒有群組的 destinationOut 不需要影像：上方沒有其他東西時,root 的遮罩在該處帶著
/// 內容反轉後的 alpha。區域在容器排版或效果改變時，以及有碰到區域的 layer 變更的 run loop 之後重畫；其他地方的變更只花一次
/// 走訪 frame 的代價。沒有混合模式的視窗不付任何代價。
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
    private var members: [ObjectIdentifier: Weak] = [:]
    private var outputs: [CALayer] = []
    private let mask = CALayer()
    private let cut = CAShapeLayer()
    private var scheduled = false
    private var observer: CFRunLoopObserver?
    private var lastSeed = 0
    private var regions: [Region] = []

    private struct Weak { weak var widget: VisualEffectWidget? }

    /// A part of the root view drawn here. `hole` is a no-group destinationOut drawn by the
    /// mask alone. / root view 中在此繪製的一塊。`hole` 是只靠遮罩完成的無群組 destinationOut。
    private struct Region {
        var rect: CGRect
        var hole: VisualEffectWidget?
    }

    private init(window: UIWindow) {
        self.window = window
        cut.fillRule = .evenOdd
        cut.fillColor = UIColor.black.cgColor
        mask.addSublayer(cut)
    }

    /// Joins (a mode other than normal) or leaves (normal), then redraws.
    func update(_ widget: VisualEffectWidget, blending: Bool) {
        let key = ObjectIdentifier(widget)
        if blending { members[key] = Weak(widget: widget) } else { members[key] = nil }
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

    private var liveMembers: [VisualEffectWidget] {
        members = members.filter { $0.value.widget?.window != nil && $0.value.widget?.window === window }
        return members.values.compactMap(\.widget)
    }

    // MARK: Regions / 區域

    private func findRegions(in root: UIView) -> [Region] {
        var rects: [CGRect] = []
        var holes: [Region] = []
        for member in liveMembers where member.isDescendant(of: root) {
            let group = Self.nearestGroup(of: member.layer, below: root.layer)
            let frame = member.layer.convert(member.layer.bounds, to: root.layer)
            if group == nil, member.cgBlendMode == .destinationOut,
                !Self.anythingDrawn(above: member.layer, within: frame, in: root.layer)
            {
                holes.append(Region(rect: frame, hole: member))
            } else {
                let scope = group ?? member.layer
                rects.append(scope.convert(scope.bounds, to: root.layer).integral)
            }
        }
        // Merged until no two overlap, so the even-odd cut never cancels itself.
        var merged = true
        while merged {
            merged = false
            outer: for i in rects.indices {
                for j in rects.indices where j > i && rects[i].intersects(rects[j]) {
                    rects[i] = rects[i].union(rects[j])
                    rects.remove(at: j)
                    merged = true
                    break outer
                }
            }
        }
        // A hole meeting a drawn region is drawn in it instead.
        var kept: [Region] = []
        for hole in holes {
            if let i = rects.firstIndex(where: { $0.intersects(hole.rect) }) {
                rects[i] = rects[i].union(hole.rect.integral)
            } else {
                kept.append(hole)
            }
        }
        return rects.map { Region(rect: $0, hole: nil) } + kept
    }

    /// The nearest ancestor of `layer`, below `root`, with opacity below 1.
    private static func nearestGroup(of layer: CALayer, below root: CALayer) -> CALayer? {
        var current = layer.superlayer
        while let candidate = current, candidate !== root {
            if candidate.opacity < 1 { return candidate }
            current = candidate.superlayer
        }
        return nil
    }

    /// Whether any visible layer after `layer` in drawing order meets `rect` (root coordinates).
    private static func anythingDrawn(above layer: CALayer, within rect: CGRect, in root: CALayer) -> Bool {
        var current = layer
        while let parent = current.superlayer, current !== root {
            let siblings = parent.sublayers ?? []
            if let index = siblings.firstIndex(where: { $0 === current }) {
                for later in siblings[(index + 1)...] where !later.isHidden && later.opacity > 0 {
                    if extent(of: later, in: root).intersects(rect) { return true }
                }
            }
            current = parent
        }
        return false
    }

    /// Where a layer and its sublayers can draw, in `root`'s coordinates.
    private static func extent(of layer: CALayer, in root: CALayer) -> CGRect {
        var box = layer.convert(layer.bounds, to: root)
        if !layer.masksToBounds {
            for sub in layer.sublayers ?? [] where !sub.isHidden {
                box = box.union(extent(of: sub, in: root))
            }
        }
        return box
    }

    // MARK: Drawing the regions / 繪製區域

    private func render() {
        guard let window, let root else { return }
        let found = findRegions(in: root)
        if found.isEmpty {
            root.layer.mask = nil
            outputs.forEach { $0.removeFromSuperlayer() }
            outputs = []
            regions = []
            stopObserving()
            return
        }
        startObserving()
        root.layoutIfNeeded()
        regions = found
        lastSeed = fingerprint(root.layer)

        let started = Date()
        let scale = window.screen.scale
        var images: [(CGRect, CGImage?)] = []
        var holeLayers: [CALayer] = []
        let under = window.layer.backgroundColor ?? window.backgroundColor?.cgColor
        Self.plan(root.layer)
        for region in regions {
            if let hole = region.hole {
                holeLayers.append(Self.holeMask(for: hole, at: region.rect, scale: scale))
            } else {
                images.append((region.rect, Self.image(of: root.layer, in: region.rect, scale: scale, under: under)))
            }
        }
        Self.unplan()
        if ProcessInfo.processInfo.environment["SCUI_DEBUG_EVENTS"] != nil {
            let area = regions.reduce(0) { $0 + $1.rect.width * $1.rect.height }
            print(String(
                format: "blend render: %.2f ms, %d regions (%d by mask), %.0f pt2 of %.0f",
                Date().timeIntervalSince(started) * 1000, regions.count, holeLayers.count, area,
                root.layer.bounds.width * root.layer.bounds.height
            ))
        }

        CATransaction.begin()
        CATransaction.setDisableActions(true)
        // The mask: opaque everywhere but the regions; a hole region's content alpha inverted.
        let path = CGMutablePath()
        path.addRect(root.layer.bounds)
        for region in regions { path.addRect(region.rect) }
        mask.frame = root.layer.bounds
        cut.frame = mask.bounds
        cut.path = path
        mask.sublayers?.filter { $0 !== cut }.forEach { $0.removeFromSuperlayer() }
        holeLayers.forEach { mask.addSublayer($0) }
        root.layer.mask = mask
        // The drawn regions, above the root view.
        while outputs.count < images.count {
            let layer = CALayer()
            layer.contentsGravity = .resize
            outputs.append(layer)
        }
        while outputs.count > images.count { outputs.removeLast().removeFromSuperlayer() }
        for (layer, (rect, image)) in zip(outputs, images) {
            layer.contentsScale = scale
            layer.frame = root.layer.convert(rect, to: window.layer)
            layer.zPosition = root.layer.zPosition
            if layer.superlayer !== window.layer { window.layer.insertSublayer(layer, above: root.layer) }
            layer.contents = image
        }
        CATransaction.commit()
    }

    /// The window's content inside `rect` (root coordinates), blend modes applied.
    private static func image(of root: CALayer, in rect: CGRect, scale: CGFloat, under: CGColor?) -> CGImage? {
        let format = UIGraphicsImageRendererFormat()
        format.scale = scale
        format.opaque = false
        return UIGraphicsImageRenderer(bounds: rect, format: format).image { context in
            context.cgContext.clip(to: rect)
            // The window's own background first: on iOS it is the UIWindow's, behind the root
            // view, and it is part of every blend's destination, as AppKit's window background
            // is (P132 DIFFERENCE OVER WINDOW read the plain square without it, 2026-12-01).
            // 先畫視窗自己的背景:iOS 上它屬於 root view 後方的 UIWindow,是每種混合的目的地的一部分，與 AppKit 的視窗背景相同。
            if let under {
                context.cgContext.setFillColor(under)
                context.cgContext.fill(rect)
            }
            drawingRegion = rect
            drawContent(of: root, in: context.cgContext)
        }.cgImage
    }

    /// A mask piece for a no-group destinationOut: opaque where the content is clear, clear
    /// where it is opaque. / 無群組 destinationOut 的遮罩片：內容透明處不透明，內容不透明處透明。
    private static func holeMask(for widget: VisualEffectWidget, at rect: CGRect, scale: CGFloat) -> CALayer {
        let format = UIGraphicsImageRendererFormat()
        format.scale = scale
        format.opaque = false
        let bounds = CGRect(origin: .zero, size: rect.size)
        let image = UIGraphicsImageRenderer(bounds: bounds, format: format).image { context in
            let cg = context.cgContext
            cg.setFillColor(UIColor.black.cgColor)
            cg.fill(bounds)
            cg.setBlendMode(.destinationOut)
            cg.beginTransparencyLayer(auxiliaryInfo: nil)
            cg.setBlendMode(.normal)
            withOwnOpacity(widget.layer, 1) { widget.layer.render(in: cg) }
            cg.endTransparencyLayer()
        }
        let layer = CALayer()
        layer.contentsScale = scale
        layer.frame = rect
        layer.contents = image.cgImage
        return layer
    }

    // MARK: Change detection / 變更偵測

    /// Redraws after a run-loop pass in which a layer meeting a region changed.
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

    private func passEnded() {
        guard let root, !scheduled else { return }
        if findRegions(in: root).map(\.rect) != regions.map(\.rect) || fingerprint(root.layer) != lastSeed {
            setNeedsRender()
        }
    }

    /// A hash of what the layers meeting a region look like: frames, opacity, visibility,
    /// contents and background. Layers that miss every region do not count.
    private func fingerprint(_ root: CALayer) -> Int {
        var hasher = Hasher()
        let rects = regions.map(\.rect)
        func visit(_ layer: CALayer) {
            let box = layer.convert(layer.bounds, to: root)
            let meets = rects.contains { $0.intersects(box) }
            if meets {
                hasher.combine(ObjectIdentifier(layer))
                hasher.combine(box.origin.x)
                hasher.combine(box.origin.y)
                hasher.combine(box.size.width)
                hasher.combine(box.size.height)
                hasher.combine(layer.opacity)
                hasher.combine(layer.isHidden)
                if let contents = layer.contents { hasher.combine(ObjectIdentifier(contents as AnyObject)) }
                hasher.combine(layer.backgroundColor.map { $0.hashValue } ?? 0)
                hasher.combine((layer.delegate as? VisualEffectWidget)?.cgBlendMode?.rawValue ?? -1)
            }
            if meets || !layer.masksToBounds {
                for sub in layer.sublayers ?? [] { visit(sub) }
            }
        }
        visit(root)
        return hasher.finalize()
    }

    // MARK: Drawing / 繪製

    // The plan of one redraw: each layer's extent in root coordinates and whether its subtree
    // blends, computed once rather than per region and per layer (25 regions of P132 walked the
    // whole tree each, about 7 ms apiece, 2026-12-01). / 一次重畫的規畫：每個 layer 在 root 座標中的範圍，
    // 以及其子樹是否混合；只算一次，而不是每個區域、每個 layer 各算一次(P132 的 25 個區域各走整棵樹，各約 7 ms)。
    private static var planned = false
    private static var plannedExtent: [ObjectIdentifier: CGRect] = [:]
    private static var plannedBlending: Set<ObjectIdentifier> = []
    private static var drawingRegion = CGRect.null

    private static func plan(_ root: CALayer) {
        plannedExtent = [:]
        plannedBlending = []
        @discardableResult
        func visit(_ layer: CALayer, origin: CGPoint) -> (CGRect, Bool) {
            // The layer's frame in root coordinates, from its superlayer's origin; transforms
            // other than translation fall back to CA's own conversion.
            let frame: CGRect
            if CATransform3DIsIdentity(layer.transform), let superlayer = layer.superlayer, layer !== root {
                frame = CGRect(
                    x: origin.x + layer.frame.minX - superlayer.bounds.minX,
                    y: origin.y + layer.frame.minY - superlayer.bounds.minY,
                    width: layer.frame.width, height: layer.frame.height
                )
            } else {
                frame = layer.convert(layer.bounds, to: root)
            }
            var box = frame
            var blends = false
            for sub in layer.sublayers ?? [] {
                let (subBox, subBlends) = visit(sub, origin: frame.origin)
                if !sub.isHidden, !layer.masksToBounds { box = box.union(subBox) }
                if subBlends || blendMode(of: sub) != nil || sub.mask?.name == hidingMaskName { blends = true }
            }
            plannedExtent[ObjectIdentifier(layer)] = box
            if blends { plannedBlending.insert(ObjectIdentifier(layer)) }
            return (box, blends)
        }
        visit(root, origin: .zero)
        planned = true
    }

    private static func unplan() {
        planned = false
        plannedExtent = [:]
        plannedBlending = []
        drawingRegion = .null
    }

    /// The blend mode a layer composites with, when it belongs to a blending container.
    private static func blendMode(of layer: CALayer) -> CGBlendMode? {
        (layer.delegate as? VisualEffectWidget)?.cgBlendMode
    }

    private static func containsBlending(_ layer: CALayer) -> Bool {
        if planned { return plannedBlending.contains(ObjectIdentifier(layer)) }
        for sub in layer.sublayers ?? [] {
            if blendMode(of: sub) != nil || sub.mask?.name == hidingMaskName || containsBlending(sub) {
                return true
            }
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
        if layer.backgroundColor != nil || layer.contents != nil {
            let subs = layer.sublayers ?? []
            let hidden = subs.map(\.isHidden)
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            subs.forEach { $0.isHidden = true }
            withOwnOpacity(layer, 1) { layer.render(in: context) }
            for (sub, was) in zip(subs, hidden) { sub.isHidden = was }
            CATransaction.commit()
        }
        for sub in (layer.sublayers ?? []).sorted(by: { $0.zPosition < $1.zPosition }) {
            draw(sub, in: context)
        }
    }

    /// Draws a sublayer in its superlayer's coordinates, if it meets the clip.
    private static func draw(_ layer: CALayer, in context: CGContext) {
        guard !layer.isHidden, layer.opacity > 0 else { return }
        if layer.mask?.name == hidingMaskName { return }
        // Skipped when nothing it can draw meets the region being drawn (extents planned in
        // root coordinates once per redraw). / 能畫的範圍碰不到正在畫的區域時略過(範圍每次重畫規畫一次)。
        if let box = plannedExtent[ObjectIdentifier(layer)], !box.intersects(drawingRegion) { return }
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
