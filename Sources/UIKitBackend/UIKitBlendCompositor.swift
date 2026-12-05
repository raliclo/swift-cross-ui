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
                    ancestor.backgroundColor?.resolvedColor(with: view.traitCollection).setFill()
                    if ancestor.backgroundColor != nil { renderer.fill(view.bounds) }
                }
            }
            draw(view, in: renderer.cgContext, isRoot: true)
        }
    }

    private static func containsBlend(_ view: UIView) -> Bool {
        if let effect = view as? VisualEffectWidget, effect.blendMode != .normal { return true }
        return view.subviews.contains { containsBlend($0) }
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
