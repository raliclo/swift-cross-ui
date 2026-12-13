import UIKit

@_spi(Backends) import SwiftCrossUI

/// Composite a widget tree in drawing order: iOS ignores CALayer.compositingFilter.
/// 依繪製順序合成 widget 樹；iOS 會忽略 CALayer.compositingFilter。
@MainActor
final class UIKitBlendCompositor {
    private weak var root: BaseViewWidget?
    private let output = CALayer()
    private let hidingMask = CALayer()
    private var originalMask: CALayer?
    private var scheduled = false
    private var rendering = false
    private weak var backdropWindow: UIWindow?

    init(root: BaseViewWidget) {
        self.root = root
        originalMask = root.layer.mask
    }

    static func register(_ effect: VisualEffectWidget) {
        guard effect.superview != nil else { return }
        var view: UIView = effect
        while let parent = view.superview, parent is any WidgetProtocol {
            view = parent
        }
        guard let root = view as? BaseViewWidget else { return }
        if root.blendCompositor == nil, effect.blendMode != .normal {
            root.blendCompositor = UIKitBlendCompositor(root: root)
        }
        root.blendCompositor?.schedule()
    }

    static func invalidate(containing view: UIView) {
        var current: UIView? = view
        while let candidate = current {
            if let compositor = (candidate as? BaseViewWidget)?.blendCompositor {
                compositor.schedule()
                return
            }
            current = candidate.superview
        }
    }

    private func schedule() {
        guard !scheduled, !rendering else { return }
        scheduled = true
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            scheduled = false
            refresh()
        }
    }

    func detach() {
        output.removeFromSuperlayer()
        if let root, root.layer.mask === hidingMask {
            root.layer.mask = originalMask
        }
        releaseBackdrop()
    }

    private func refresh() {
        guard let root, let parent = root.superview, root.window != nil,
            root.bounds.width > 0, root.bounds.height > 0
        else { return }
        guard Self.containsBlend(root) else {
            detach()
            root.blendCompositor = nil
            return
        }
        rendering = true
        defer { rendering = false }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        if root.layer.mask !== hidingMask { originalMask = root.layer.mask }
        root.layer.mask = originalMask
        let image = Self.image(of: root, includeBackdrop: true)
        output.bounds = root.layer.bounds
        output.position = root.layer.position
        output.anchorPoint = root.layer.anchorPoint
        output.transform = root.layer.transform
        output.contentsScale = image.scale
        output.contents = image.cgImage
        parent.layer.insertSublayer(output, above: root.layer)
        // A layer mask hides pixels without disabling the live controls' hit testing.
        // layer 遮罩只隱藏像素，不停用活控制項的命中測試。
        root.layer.mask = hidingMask
        if let window = root.window { claimBackdrop(of: window) }
        CATransaction.commit()
    }

    static func image(of view: UIView, includeBackdrop: Bool = false) -> UIImage {
        let format = UIGraphicsImageRendererFormat()
        format.scale = view.window?.screen.scale ?? UIScreen.main.scale
        format.opaque = false
        return UIGraphicsImageRenderer(bounds: view.bounds, format: format).image { renderer in
            if includeBackdrop {
                // Blend against the visible window background, including outside siblings.
                // 混合背景須包含可見的視窗底色，也涵蓋同層元件之外的區域。
                UIColor.systemBackground.resolvedColor(with: view.traitCollection).setFill()
                renderer.fill(view.bounds)
                var ancestors: [UIView] = []
                var current = view.superview
                while let parent = current {
                    ancestors.append(parent)
                    current = parent.superview
                }
                for ancestor in ancestors.reversed() {
                    let colour = if let window = ancestor as? UIWindow { background(of: window) } else { ancestor.backgroundColor }
                    colour?.resolvedColor(with: view.traitCollection).setFill()
                    if colour != nil { renderer.fill(view.bounds) }
                }
            }
            draw(view, in: renderer.cgContext, isRoot: true)
        }
    }

    private static func containsBlend(_ view: UIView) -> Bool {
        if let effect = view as? VisualEffectWidget, effect.blendMode != .normal { return true }
        return view.subviews.contains { containsBlend($0) }
    }

    // MARK: The window background under a see-through hole / 透明洞下方的視窗背景

    /// A window's background colour, moved off the window while a compositor shows its
    /// root. The composited image already holds that colour under the root, and a
    /// destinationOut hole with no group must show through the window (the user's rule,
    /// 2026-12-01), so the window itself is clear there. The colour stays on a layer under
    /// everything, cut away over each composited root. Before this the hole showed the
    /// window's white (CI 48234459022, P132 at 807,1716).
    /// 合成器顯示其 root 期間，從視窗移出的視窗背景色。合成影像在 root 範圍內已含這個顏色，而沒有群組的
    /// destinationOut 洞必須看穿視窗(使用者的規則,2026-12-01),所以視窗本身在那裡是透明的。顏色留在最底下的
    /// 一個 layer 上，在每個被合成的 root 上方挖空。之前洞顯示的是視窗的白色(CI 48234459022,P132 的 807,1716)。
    @MainActor private final class WindowBackdrop {
        struct Holder { weak var compositor: UIKitBlendCompositor? }
        var colour: UIColor?
        let layer = CALayer()
        let mask = CAShapeLayer()
        var holders: [ObjectIdentifier: Holder] = [:]

        /// Rebuilt from the roots' live frames, so a scroll moves the cut-out with them.
        /// 依各 root 當下的 frame 重建，捲動時挖空處跟著移動。
        func update(in window: UIWindow) {
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            layer.frame = window.layer.bounds
            layer.backgroundColor = colour?.resolvedColor(with: window.traitCollection).cgColor
            // Subtract all cut-outs with nonzero winding so overlaps stay transparent.
            // 以非零環繞規則扣除所有挖空區域，讓交疊處維持透明。
            let cutouts = CGMutablePath()
            for holder in holders.values {
                guard let root = holder.compositor?.root, root.window === window else { continue }
                cutouts.addRect(root.convert(root.bounds, to: window))
            }
            mask.frame = layer.bounds
            let bounds = CGPath(rect: layer.bounds, transform: nil)
            mask.fillRule = .nonZero
            mask.path = cutouts.isEmpty ? bounds : bounds.subtracting(cutouts, using: .winding)
            CATransaction.commit()
        }
    }

    private static var windowBackdrops: [ObjectIdentifier: WindowBackdrop] = [:]

    /// Sets a window's background colour, onto its backdrop layer while one is in place.
    /// 設定視窗背景色；有 backdrop layer 時設在該 layer 上。
    static func setBackground(_ colour: UIColor?, of window: UIWindow) {
        guard let backdrop = windowBackdrops[ObjectIdentifier(window)] else {
            window.backgroundColor = colour
            return
        }
        backdrop.colour = colour
        backdrop.update(in: window)
    }

    /// The colour a window shows as its background. / 視窗顯示的背景色。
    static func background(of window: UIWindow) -> UIColor? {
        windowBackdrops[ObjectIdentifier(window)]?.colour ?? window.backgroundColor
    }

    /// Moves the cut-outs after a layout pass or a scroll. / 排版或捲動之後移動挖空處。
    static func layoutBackdrop(of window: UIWindow) {
        windowBackdrops[ObjectIdentifier(window)]?.update(in: window)
    }

    private func claimBackdrop(of window: UIWindow) {
        if let previous = backdropWindow, previous !== window { releaseBackdrop() }
        let key = ObjectIdentifier(window)
        let backdrop: WindowBackdrop
        if let existing = Self.windowBackdrops[key] {
            backdrop = existing
        } else {
            backdrop = WindowBackdrop()
            backdrop.colour = window.backgroundColor
            backdrop.layer.mask = backdrop.mask
            window.layer.insertSublayer(backdrop.layer, at: 0)
            window.backgroundColor = .clear
            Self.windowBackdrops[key] = backdrop
        }
        backdropWindow = window
        backdrop.holders[ObjectIdentifier(self)] = WindowBackdrop.Holder(compositor: self)
        backdrop.update(in: window)
    }

    private func releaseBackdrop() {
        guard let window = backdropWindow else { return }
        backdropWindow = nil
        let key = ObjectIdentifier(window)
        guard let backdrop = Self.windowBackdrops[key] else { return }
        backdrop.holders[ObjectIdentifier(self)] = nil
        guard backdrop.holders.isEmpty else {
            backdrop.update(in: window)
            return
        }
        backdrop.layer.removeFromSuperlayer()
        window.backgroundColor = backdrop.colour
        Self.windowBackdrops[key] = nil
    }

    private static func draw(_ view: UIView, in context: CGContext, isRoot: Bool = false) {
        guard !view.isHidden, view.alpha > 0 else { return }
        context.saveGState()
        defer { context.restoreGState() }
        if !isRoot {
            context.translateBy(x: view.layer.position.x, y: view.layer.position.y)
            context.concatenate(view.transform)
            context.translateBy(
                x: -view.layer.anchorPoint.x * view.bounds.width - view.bounds.origin.x,
                y: -view.layer.anchorPoint.y * view.bounds.height - view.bounds.origin.y
            )
        }
        let effect = view as? VisualEffectWidget
        context.setBlendMode(effect?.blendMode.cgBlendMode ?? .normal)
        context.setAlpha(view.alpha)
        let grouped = view.alpha < 1 || (effect?.blendMode ?? .normal) != .normal
        if grouped { context.beginTransparencyLayer(auxiliaryInfo: nil) }
        if view.clipsToBounds || view.layer.masksToBounds {
            context.addPath(UIBezierPath(roundedRect: view.bounds, cornerRadius: view.layer.cornerRadius).cgPath)
            context.clip()
        }
        let opacity = view.layer.opacity
        view.layer.opacity = 1
        if !(effect?.hasImageEffects ?? false), view.subviews.contains(where: containsBlend) {
            // Render the parent's decoration once, then its children with their blend modes.
            // 父容器的裝飾只繪製一次，再依各子元件的混合模式繪製。
            let hidden = view.subviews.map { $0.layer.isHidden }
            for child in view.subviews { child.layer.isHidden = true }
            view.layer.render(in: context)
            for (child, wasHidden) in zip(view.subviews, hidden) { child.layer.isHidden = wasHidden }
            for child in view.subviews { draw(child, in: context) }
        } else {
            view.layer.render(in: context)
        }
        view.layer.opacity = opacity
        if grouped { context.endTransparencyLayer() }
    }
}

extension BlendMode {
    var cgBlendMode: CGBlendMode {
        switch self {
            case .normal: .normal
            case .multiply: .multiply
            case .screen: .screen
            case .overlay: .overlay
            case .darken: .darken
            case .lighten: .lighten
            case .colorDodge: .colorDodge
            case .colorBurn: .colorBurn
            case .softLight: .softLight
            case .hardLight: .hardLight
            case .difference: .difference
            case .exclusion: .exclusion
            case .hue: .hue
            case .saturation: .saturation
            case .color: .color
            case .luminosity: .luminosity
            case .sourceAtop: .sourceAtop
            case .destinationOver: .destinationOver
            case .destinationOut: .destinationOut
            case .plusDarker: .plusDarker
            case .plusLighter: .plusLighter
        }
    }
}
