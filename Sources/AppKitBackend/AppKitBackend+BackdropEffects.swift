import AppKit
@_spi(Backends) import SwiftCrossUI

// Materials are NSVisualEffectView, blending within the window; glass is NSGlassEffectView,
// and a group of glass NSGlassEffectContainerView.
//
// 材質使用 NSVisualEffectView,在視窗內混合；玻璃使用 NSGlassEffectView,一組玻璃使用 NSGlassEffectContainerView。

/// The effect view of a backdrop container, and the child on it.
///
/// The child of round-cornered glass is the glass view's `contentView`: AppKit promises an
/// order between the glass and that view only, and a glass container draws its glass above
/// everything else. Any other outline has to be cut with a mask, which would cut the child
/// too, so there the child lies above the glass.
///
/// 背景效果容器中的效果 view,以及放在其上的子元件。圓角玻璃的子元件是玻璃 view 的 `contentView`:AppKit 只保證玻璃與該 view 之間
/// 的順序，而玻璃容器會把其中的玻璃畫在其他一切之上。其他外形必須以 mask 裁切，那會連子元件一起裁掉，因此此時子元件放在玻璃上方。
final class AppKitBackdropHost: NSView {
    let child: NSView?
    private var effectView: NSView?
    /// A colour over a material, where AppKit has none of that thickness.
    /// 覆在材質上的顏色，用於 AppKit 沒有該厚度的材質時。
    private var veil: AppKitBackend.NSBezierPathView?
    private var outline: NSBezierPath?
    private var isInteractive = false

    init(child: NSView?) {
        self.child = child
        super.init(frame: .zero)
        translatesAutoresizingMaskIntoConstraints = false
        if let child { place(child, in: nil) }
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) is not used for this view")
    }

    private func pin(_ view: NSView) {
        view.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            view.leadingAnchor.constraint(equalTo: leadingAnchor),
            view.topAnchor.constraint(equalTo: topAnchor),
            view.trailingAnchor.constraint(equalTo: trailingAnchor),
            view.bottomAnchor.constraint(equalTo: bottomAnchor),
        ])
    }

    /// Puts the child in the glass, or above everything here for nil.
    /// 把子元件放進玻璃；nil 則放在此處一切之上。
    private func place(_ child: NSView, in glass: NSGlassEffectView?) {
        if let glass {
            if glass.contentView === child { return }
            child.removeFromSuperview()
            glass.contentView = child
        } else {
            if child.superview === self, subviews.last === child { return }
            if let glass = effectView as? NSGlassEffectView { glass.contentView = nil }
            child.removeFromSuperview()
            addSubview(child)
        }
        pin(child)
    }

    private func use<View: NSView>(_ make: () -> View) -> View {
        if let current = effectView as? View { return current }
        if let child { place(child, in: nil) }
        effectView?.removeFromSuperview()
        let view = make()
        addSubview(view, positioned: .below, relativeTo: child)
        pin(view)
        effectView = view
        return view
    }

    private func setVeil(_ opacity: Double, isDark: Bool, outline: NSBezierPath) {
        guard opacity > 0, let effectView else {
            veil?.removeFromSuperview()
            veil = nil
            return
        }
        let veil = self.veil ?? AppKitBackend.NSBezierPathView()
        if self.veil == nil {
            addSubview(veil, positioned: .above, relativeTo: effectView)
            pin(veil)
            self.veil = veil
        }
        veil.path = outline
        veil.fillColor = NSColor(white: isDark ? 0.12 : 0.98, alpha: opacity)
        veil.needsDisplay = true
    }

    func set(_ effect: BackdropEffect, shape: BackdropShape, outline: NSBezierPath) {
        self.outline = outline
        var veilOpacity = 0.0
        defer { setVeil(veilOpacity, isDark: effect.isDark, outline: outline) }
        isInteractive = effect.isInteractive && effect.isGlass
        appearance = (effect.isDark ? ColorScheme.dark : .light).nsAppearance
        switch effect.style {
            case .identity:
                if let child { place(child, in: nil) }
                effectView?.removeFromSuperview()
                effectView = nil
            case .material(let kind):
                let view = use { NSVisualEffectView() }
                view.blendingMode = .withinWindow
                // A background window's materials go flat otherwise; the other backends' and
                // UIKit's do not. / 否則背景視窗的材質會變成平面色；其他 backend 與 UIKit 不會。
                view.state = .active
                view.material = kind.nsMaterial
                veilOpacity = kind.veilOpacity
                view.maskImage = NSImage(size: outline.maskSize(shape.size), flipped: false) { _ in
                    NSColor.black.setFill()
                    outline.fill()
                    return true
                }
            case .regularGlass, .clearGlass:
                let view = use { NSGlassEffectView() }
                view.style = effect.style == .clearGlass ? .clear : .regular
                view.effectIsInteractive = effect.isInteractive
                let tint = effect.tint?.nsColor
                view.tintColor =
                    effect.isPressed
                    ? tint.map { $0.blended(withFraction: 0.35, of: .white) ?? $0 }
                        ?? NSColor.white.withAlphaComponent(0.4)
                    : tint
                if let radius = shape.cornerRadius {
                    view.cornerRadius = radius
                    view.layer?.mask = nil
                } else {
                    view.cornerRadius = 0
                    view.wantsLayer = true
                    let mask = CAShapeLayer()
                    mask.path = outline.cgPath
                    mask.fillRule = outline.windingRule == .evenOdd ? .evenOdd : .nonZero
                    view.layer?.mask = mask
                }
                if let child { place(child, in: shape.cornerRadius == nil ? nil : view) }
        }
    }

    /// The child answers for itself; the effect only when it reacts to presses. A view that is
    /// only a background lets a click through, as the containers here do.
    /// 子元件自行回應；效果只在會對按壓反應時才回應。只作為背景的 view 讓點擊穿過，與此處的容器相同。
    override func hitTest(_ point: NSPoint) -> NSView? {
        if let child, let parent = child.superview, let superview,
            let hit = child.hitTest(parent.convert(point, from: superview))
        {
            return hit
        }
        let local = superview.map { convert(point, from: $0) } ?? point
        guard isInteractive, let effectView, outline?.contains(local) == true else { return nil }
        return effectView
    }
}

extension NSBezierPath {
    /// The size of a mask image for a view of `size`; never empty.
    /// 大小為 `size` 的 view 所用遮罩影像的尺寸；不為空。
    fileprivate func maskSize(_ size: ViewSize) -> NSSize {
        NSSize(width: max(size.width, 1), height: max(size.height, 1))
    }
}

extension Material.Kind {
    /// AppKit names its materials after the surfaces they are for, not by thickness; these are
    /// in the order of how much of the backdrop they let through (P156, macOS 27: 115, 115, 83,
    /// 49 and 49 of the sheet's 191). `.sheet` lets nothing through within a window.
    /// AppKit 依用途而非厚度為材質命名；此處依透出背景的多寡排列(P156、macOS 27:底圖的 191 中透出 115、115、83、49、49)。
    /// `.sheet` 在視窗內完全不透。
    fileprivate var nsMaterial: NSVisualEffectView.Material {
        switch self {
            case .ultraThin: .fullScreenUI
            case .thin: .hudWindow
            case .regular: .popover
            case .thick, .ultraThick: .menu
            case .bar: .titlebar
        }
    }

    /// What sets apart the two pairs above that let the same through.
    /// 用以區分上述兩對透出程度相同的材質。
    fileprivate var veilOpacity: Double {
        switch self {
            case .thin: 0.15
            case .ultraThick: 0.4
            default: 0
        }
    }
}

extension AppKitBackend: BackendFeatures.BackdropEffects {
    private func fill(_ container: NSView, with view: NSView) {
        view.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            view.leadingAnchor.constraint(equalTo: container.leadingAnchor),
            view.topAnchor.constraint(equalTo: container.topAnchor),
            view.trailingAnchor.constraint(equalTo: container.trailingAnchor),
            view.bottomAnchor.constraint(equalTo: container.bottomAnchor),
        ])
    }

    public func createBackdropContainer(wrapping child: Widget?) -> Widget {
        let container = createContainer()
        let host = AppKitBackdropHost(child: child)
        insert(host, into: container, at: 0)
        fill(container, with: host)
        return container
    }

    public func setBackdropEffect(
        _ effect: BackdropEffect,
        shape: BackdropShape,
        ofContainer container: Widget,
        environment: EnvironmentValues
    ) {
        let host = container.subviews[0] as! AppKitBackdropHost
        let outline = createPath()
        updatePath(
            outline,
            shape.path,
            bounds: .init(x: 0, y: 0, width: shape.size.width, height: shape.size.height),
            pointsChanged: true,
            environment: environment
        )
        outline.windingRule = shape.path.fillRule == .evenOdd ? .evenOdd : .nonZero
        host.set(effect, shape: shape, outline: outline)
    }

    public func createGlassGroup(wrapping child: Widget) -> Widget {
        let container = createContainer()
        let group = AppKitGlassGroupView()
        insert(group, into: container, at: 0)
        fill(container, with: group)
        group.contentView = child
        fill(group, with: child)
        return container
    }

    public func setGlassGroupSpacing(_ spacing: Double, ofGroup group: Widget) {
        (group.subviews[0] as! AppKitGlassGroupView).spacing = spacing
    }
}

/// A glass container that leaves hit testing to what is in it.
/// 把點擊測試交給其內容的玻璃容器。
final class AppKitGlassGroupView: NSGlassEffectContainerView {
    override func hitTest(_ point: NSPoint) -> NSView? {
        guard let superview, let contentView, let parent = contentView.superview else { return nil }
        return contentView.hitTest(parent.convert(point, from: superview))
    }
}
