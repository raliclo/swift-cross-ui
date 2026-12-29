@_spi(Backends) import SwiftCrossUI
import UIKit

// Materials and glass are UIVisualEffectView: UIBlurEffect's system materials, UIGlassEffect,
// and UIGlassContainerEffect for a group. visionOS has no UIGlassEffect, so glass there is a
// system material with its tint over it.
//
// 材質與玻璃都是 UIVisualEffectView:UIBlurEffect 的系統材質、UIGlassEffect,以及群組所用的 UIGlassContainerEffect。
// visionOS 沒有 UIGlassEffect,因此該處的玻璃是上面疊有染色的系統材質。

/// The effect view of a backdrop container, and the child on it.
///
/// The child of round-cornered glass is in the effect view's `contentView`, where UIKit wants
/// it: a glass container draws its glass together, below its own content only. Any other
/// outline is cut with a mask, which would cut the child too, so there the child lies above.
///
/// 背景效果容器中的效果 view,以及放在其上的子元件。圓角玻璃的子元件放在效果 view 的 `contentView` 中，這是 UIKit 所要求的位置：
/// 玻璃容器會把其中的玻璃一起繪製，只位於自身內容之下。其他外形以 mask 裁切，那會連子元件一起裁掉，因此此時子元件放在上方。
final class BackdropWidget: BaseViewWidget {
    private let effectView = UIVisualEffectView(effect: nil)
    private var child: (any WidgetProtocol)?
    private var lastEffect: BackdropEffect?
    private var outline: UIBezierPath?

    init(child: (any WidgetProtocol)?) {
        super.init()
        addSubview(effectView)
        pin(effectView)
        if let child {
            add(childWidget: child)
            self.child = child
            pin(child.view)
        }
    }

    private func pin(_ view: UIView) {
        view.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            view.leadingAnchor.constraint(equalTo: leadingAnchor),
            view.topAnchor.constraint(equalTo: topAnchor),
            view.trailingAnchor.constraint(equalTo: trailingAnchor),
            view.bottomAnchor.constraint(equalTo: bottomAnchor),
        ])
    }

    func set(_ effect: BackdropEffect, shape: BackdropShape, outline: UIBezierPath) {
        self.outline = outline
        effectView.overrideUserInterfaceStyle = effect.isDark ? .dark : .light
        // Assigning an effect rebuilds the view's layers, so only a new one is assigned.
        // 指定 effect 會重建該 view 的圖層，因此只在改變時指定。
        if effect != lastEffect {
            lastEffect = effect
            effectView.effect = effect.uiEffect
            effectView.contentView.backgroundColor = effect.veil
        }

        var childIsOnGlass = false
        if let radius = shape.cornerRadius {
            effectView.mask = nil
            if effect.isGlass {
                effectView.clipsToBounds = false
                effectView.cornerConfiguration = .uniformCorners(radius: .fixed(radius))
                childIsOnGlass = true
            } else {
                effectView.layer.cornerRadius = radius
                effectView.clipsToBounds = true
            }
        } else {
            // UIVisualEffectView takes a mask view, not a layer mask.
            // UIVisualEffectView 接受的是 mask view,而不是 layer 的 mask。
            let mask = BackdropMaskView(outline: outline)
            mask.frame = CGRect(x: 0, y: 0, width: shape.size.width, height: shape.size.height)
            effectView.mask = mask
        }

        if let view = child?.view {
            let parent: UIView = childIsOnGlass ? effectView.contentView : self
            if view.superview !== parent {
                parent.addSubview(view)
                pin(view)
            }
        }
    }

    /// The child answers for itself; the glass only when it reacts to presses, or when a
    /// gesture was added to this view. / 子元件自行回應；玻璃只在會對按壓反應、或此 view 被加上手勢時才回應。
    override func hitTest(_ point: CGPoint, with event: UIEvent?) -> UIView? {
        guard !isHidden, alpha > 0.01, isUserInteractionEnabled,
            !UIKitContentShapes.excludes(point, of: self)
        else { return nil }
        if let view = child?.view {
            let childPoint = convert(point, to: view)
            if !UIKitContentShapes.excludes(childPoint, of: view),
                let hit = view.hitTest(childPoint, with: event)
            {
                return hit
            }
        }
        if let lastEffect, lastEffect.isGlass, lastEffect.isInteractive,
            outline?.contains(point) == true
        {
            return effectView
        }
        if bounds.contains(point), let gestureRecognizers, !gestureRecognizers.isEmpty {
            return self
        }
        return nil
    }
}

private final class BackdropMaskView: UIView {
    override class var layerClass: AnyClass { CAShapeLayer.self }

    init(outline: UIBezierPath) {
        super.init(frame: .zero)
        let layer = self.layer as! CAShapeLayer
        layer.path = outline.cgPath
        layer.fillRule = outline.usesEvenOddFillRule ? .evenOdd : .nonZero
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) is not used for this view")
    }
}

extension BackdropEffect {
    /// A colour over the effect, for what UIKit has no effect of its own for.
    /// 覆在效果上的顏色，用於 UIKit 沒有對應效果的情況。
    @MainActor
    fileprivate var veil: UIColor? {
        #if os(visionOS)
            if isGlass { return tint?.uiColor.withAlphaComponent(0.5) }
        #endif
        // UIKit's scale ends at thick, and the chrome material shows more than that one does.
        // UIKit 的等級到 thick 為止，而 chrome 材質透出的比 thick 還多。
        guard case .material(.ultraThick) = style else { return nil }
        return UIColor(white: isDark ? 0.12 : 0.98, alpha: 0.4)
    }

    @MainActor
    fileprivate var uiEffect: UIVisualEffect? {
        switch style {
            case .identity:
                return nil
            case .material(let kind):
                return UIBlurEffect(style: kind.uiStyle)
            case .regularGlass, .clearGlass:
                #if os(visionOS)
                    return UIBlurEffect(
                        style: style == .clearGlass ? .systemUltraThinMaterial : .systemThinMaterial
                    )
                #else
                    let glass = UIGlassEffect(style: style == .clearGlass ? .clear : .regular)
                    glass.isInteractive = isInteractive
                    // A glass button's press is taken by the button before the glass sees it.
                    // 玻璃按鈕的按壓由按鈕先取走，玻璃看不到。
                    let white: Float = isPressed ? 0.35 : 0
                    glass.tintColor =
                        tint.map {
                            UIColor(
                                red: CGFloat($0.red + (1 - $0.red) * white),
                                green: CGFloat($0.green + (1 - $0.green) * white),
                                blue: CGFloat($0.blue + (1 - $0.blue) * white),
                                alpha: CGFloat($0.opacity)
                            )
                        } ?? (isPressed ? UIColor(white: 1, alpha: 0.4) : nil)
                    return glass
                #endif
        }
    }
}

extension Material.Kind {
    fileprivate var uiStyle: UIBlurEffect.Style {
        #if os(tvOS)
            // The system materials are not on tvOS. / tvOS 沒有這些系統材質。
            switch self {
                case .ultraThin, .thin, .regular: return .regular
                case .thick, .ultraThick, .bar: return .prominent
            }
        #else
            switch self {
                case .ultraThin: return .systemUltraThinMaterial
                case .thin: return .systemThinMaterial
                case .regular: return .systemMaterial
                case .thick, .ultraThick: return .systemThickMaterial
                case .bar: return .systemChromeMaterial
            }
        #endif
    }
}

/// A group of glass: everything in it is in the content view of a glass container effect.
/// 一組玻璃：其中的一切都在玻璃容器效果的 content view 內。
final class GlassGroupWidget: BaseViewWidget {
    private let effectView = UIVisualEffectView(effect: nil)
    private let child: any WidgetProtocol
    private var spacing: Double?

    init(child: any WidgetProtocol) {
        self.child = child
        super.init()
        addSubview(effectView)
        add(childWidget: child)
        effectView.contentView.addSubview(child.view)
        for view in [effectView, child.view!] {
            view.translatesAutoresizingMaskIntoConstraints = false
            NSLayoutConstraint.activate([
                view.leadingAnchor.constraint(equalTo: leadingAnchor),
                view.topAnchor.constraint(equalTo: topAnchor),
                view.trailingAnchor.constraint(equalTo: trailingAnchor),
                view.bottomAnchor.constraint(equalTo: bottomAnchor),
            ])
        }
    }

    func setSpacing(_ spacing: Double) {
        guard spacing != self.spacing else { return }
        self.spacing = spacing
        #if !os(visionOS)
            let effect = UIGlassContainerEffect()
            effect.spacing = spacing
            effectView.effect = effect
        #endif
    }

    override func hitTest(_ point: CGPoint, with event: UIEvent?) -> UIView? {
        guard !isHidden, alpha > 0.01, isUserInteractionEnabled else { return nil }
        return child.view.hitTest(convert(point, to: child.view), with: event)
    }
}

extension UIKitBackend: BackendFeatures.BackdropEffects {
    public func createBackdropContainer(wrapping child: Widget?) -> Widget {
        BackdropWidget(child: child)
    }

    public func setBackdropEffect(
        _ effect: BackdropEffect,
        shape: BackdropShape,
        ofContainer container: Widget,
        environment: EnvironmentValues
    ) {
        let outline = createPath()
        updatePath(
            outline,
            shape.path,
            bounds: .init(x: 0, y: 0, width: shape.size.width, height: shape.size.height),
            pointsChanged: true,
            environment: environment
        )
        (container as! BackdropWidget).set(effect, shape: shape, outline: outline)
    }

    public func createGlassGroup(wrapping child: Widget) -> Widget {
        GlassGroupWidget(child: child)
    }

    public func setGlassGroupSpacing(_ spacing: Double, ofGroup group: Widget) {
        (group as! GlassGroupWidget).setSpacing(spacing)
    }
}
