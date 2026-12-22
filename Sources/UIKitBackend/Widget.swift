import UIKit

public protocol WidgetProtocol: UIResponder {
    var x: Int { get set }
    var y: Int { get set }
    var width: Int { get set }
    var height: Int { get set }

    var view: UIView! { get }
    /// The widget's enclosing controller. Could be the widget's own controller,
    /// or that of a parent view. `WidgetProtocolHelpers` implements this on
    /// your behalf by walking up the responder chain until it finds a controller.
    var controller: UIViewController? { get }

    var childWidgets: [any WidgetProtocol] { get set }
    var parentWidget: (any WidgetProtocol)? { get set }

    func removeFromParentWidget()
}

extension UIKitBackend {
    public typealias Widget = any WidgetProtocol
}

private protocol WidgetProtocolHelpers: WidgetProtocol {
    var leftConstraint: NSLayoutConstraint? { get set }
    var topConstraint: NSLayoutConstraint? { get set }
    var widthConstraint: NSLayoutConstraint? { get set }
    var heightConstraint: NSLayoutConstraint? { get set }
    /// Added to `height`; see ``ScrollWidget/bottomUnderlap``.
    /// 加到 `height` 上；見 ``ScrollWidget/bottomUnderlap``。
    var extraHeight: CGFloat { get }
}

extension WidgetProtocolHelpers {
    func updateLeftConstraint() {
        guard let superview = view.superview else {
            leftConstraint?.isActive = false
            return
        }

        if let leftConstraint,
           leftConstraint.secondAnchor === superview.safeAreaLayoutGuide.leftAnchor
        {
            leftConstraint.constant = CGFloat(x)
            leftConstraint.isActive = true
        } else {
            self.leftConstraint?.isActive = false
            let leftConstraint = view.leftAnchor.constraint(
                equalTo: superview.safeAreaLayoutGuide.leftAnchor,
                constant: CGFloat(x)
            )
            self.leftConstraint = leftConstraint
            // Set the constraint priority for leftConstraint (and topConstraint) to just
            // under "required" so that we don't get warnings about unsatisfiable constraints
            // from scroll views, which position relative to their contentLayoutGuide instead.
            // This *should* be high enough that it won't cause any problems unless there was
            // a constraint conflict anyways.
            leftConstraint.priority = .init(UILayoutPriority.required.rawValue - 1.0)
            leftConstraint.isActive = true
        }
    }

    func updateTopConstraint() {
        guard let superview = view.superview else {
            topConstraint?.isActive = false
            return
        }

        if let topConstraint,
           topConstraint.secondAnchor === superview.safeAreaLayoutGuide.topAnchor
        {
            topConstraint.constant = CGFloat(y)
            topConstraint.isActive = true
        } else {
            self.topConstraint?.isActive = false
            let topConstraint = view.topAnchor.constraint(
                equalTo: superview.safeAreaLayoutGuide.topAnchor,
                constant: CGFloat(y)
            )
            self.topConstraint = topConstraint
            topConstraint.priority = .init(UILayoutPriority.required.rawValue - 1.0)
            topConstraint.isActive = true
        }
    }

    func updateWidthConstraint() {
        if let widthConstraint {
            widthConstraint.constant = CGFloat(width)
        } else {
            let widthConstraint = view.widthAnchor.constraint(equalToConstant: CGFloat(width))
            self.widthConstraint = widthConstraint
            widthConstraint.isActive = true
        }
    }

    func updateHeightConstraint() {
        if let heightConstraint {
            heightConstraint.constant = CGFloat(height) + extraHeight
        } else {
            let heightConstraint = view.heightAnchor.constraint(
                equalToConstant: CGFloat(height) + extraHeight
            )
            self.heightConstraint = heightConstraint
            heightConstraint.isActive = true
        }
    }
}

class BaseViewWidget: UIView, WidgetProtocolHelpers {
    /// A container is never the target of a touch; only its contents are.
    ///
    /// `UIView.hitTest` returns any view whose bounds contain the point, so a
    /// backend container with nothing interactive in it still swallows every
    /// touch that lands on it. #454 is exactly that case: "the ZStack's upper
    /// layer is a transparent colour. It covers the button but should not take
    /// its clicks."
    ///
    /// Measured on the simulator 2026-09-02, replaying P10: the tap on "Click
    /// me too" left `Covered clicks` at 0 while the overlay was present, and
    /// the overlay is a container, not the colour itself. AppKit reaches the
    /// same behaviour through `AppKitHitTestingContainer`, which returns nil
    /// when no child claims the point; measured the same day it reports
    /// Direct 2, Covered 2, Hidden 2 -- all three land.
    ///
    /// Views with a gesture recogniser keep the default. A container that has
    /// been given something to do with a touch is not a pass-through, and
    /// `onTapGesture` on a `Color` is the case that would otherwise break.
    ///
    /// 容器永遠不是觸控的目標，只有它的內容才是。
    ///
    /// `UIView.hitTest` 會回傳任何 bounds 包含該點的 view，因此一個內部沒有任何可互動元件的 backend
    /// 容器，仍會吞掉每一次落在它身上的觸控。#454 正是這個情況：「ZStack 的上層是透明顏色。它覆蓋著
    /// 按鈕，但不應取走它的點擊。」
    ///
    /// 2026-09-02 於模擬器上重放 P10 實測：overlay 存在期間，對「Click me too」的點擊使
    /// `Covered clicks` 維持在 0，而該 overlay 是一個容器，不是顏色本身。AppKit 透過
    /// `AppKitHitTestingContainer` 達成相同行為——它在沒有任何 child 宣稱該點時回傳 nil；同日量測
    /// 其結果為 Direct 2、Covered 2、Hidden 2，三者皆命中。
    ///
    /// 帶有 gesture recogniser 的 view 維持預設行為。一個已被賦予「對觸控做某件事」的容器並非
    /// pass-through，而 `Color` 上的 `onTapGesture` 正是否則會被弄壞的那個情況。
    override func hitTest(_ point: CGPoint, with event: UIEvent?) -> UIView? {
        guard !isHidden, alpha > 0.01, isUserInteractionEnabled else { return nil }

        // Outside this view's content shape nothing in it can be hit, and the
        // touch goes on to whatever is underneath.
        // 在本 view 的 content shape 之外，其中任何東西都無法被觸及，觸控會繼續前往下方的東西。
        if UIKitContentShapes.excludes(point, of: self) { return nil }

        // Clipping is honoured, and only clipping. A container that masks its
        // bounds does not draw what is outside them, so nothing out there can
        // be touched either -- `setCornerRadius` sets `masksToBounds`, and a
        // scroll view clips through its own `hitTest` rather than this one.
        // 會遵守裁切，且只遵守裁切。一個會遮蔽自身 bounds 的容器不會畫出界外的東西，因此界外
        // 也沒有任何東西可被觸控——`setCornerRadius` 會設定 `masksToBounds`，而捲動視圖是透過
        // 它自己的 `hitTest` 裁切，不是透過這一個。
        if clipsToBounds || layer.masksToBounds, !bounds.contains(point) { return nil }

        // Children are asked even when the point is outside this view's bounds.
        //
        // `UIView.hitTest` returns nil for such a point *before* it looks at any
        // subview. That is correct for a view that clips, and wrong for a
        // SwiftCrossUI container, whose children routinely sit outside it:
        // content wider than its container is centred, so half of it is at
        // negative x, and it draws there because nothing clips it. Drawn and
        // untouchable is the worst of both.
        //
        // Measured 2026-09-02 on the simulator. P7's plain List is inside an
        // HStack wider than the phone; two coordinates inside the row did
        // nothing, while the button that sets the same selection from code
        // highlighted it. P30's "Use wide frame" behaved the same way -- the
        // label stayed at 120 after a tap on its measured centre. Both apps
        // overflow horizontally; P16, P21, P23 and P26 fit, and every button in
        // those responded.
        //
        // Topmost first, so a sibling drawn over another is still asked first
        // and the ordering a person can see is the ordering that decides.
        //
        // 即使該點落在本 view 的 bounds 之外，仍會詢問子元件。
        //
        // 對於這樣的點，`UIView.hitTest` 會在查看任何 subview **之前**就回傳 nil。那對於會裁切的
        // view 是正確的，對於 SwiftCrossUI 的容器則是錯的——它的子元件經常位於它之外：比容器寬的
        // 內容會置中，因此有一半位於負 x，而它會畫在那裡，因為沒有東西裁切它。「畫得出來卻碰不到」
        // 是兩者中最糟的組合。
        //
        // 2026-09-02 於模擬器上實測。P7 的純 List 位於一個比手機還寬的 HStack 內；在該列內部的兩個
        // 座標都毫無反應，而「由程式碼設定相同選取」的按鈕卻能把它標示起來。P30 的「Use wide frame」
        // 表現相同——在其量到的中心點按之後，標籤仍停在 120。這兩支 app 都水平溢出；而 P16、P21、
        // P23、P26 塞得下，它們裡面的每一個按鈕都有反應。
        //
        // 由最上層先問，使「被畫在另一個之上的兄弟元件」仍然先被詢問，讓人看得見的層序就是決定的層序。
        for child in subviewsFrontToBack {
            let childPoint = convert(point, to: child)
            // A child outside its content shape is not there at this point.
            // 在 content shape 之外的 child,在這一點上並不存在。
            if UIKitContentShapes.excludes(childPoint, of: child) { continue }
            if let hit = child.hitTest(childPoint, with: event) { return hit }
        }

        // A container is never the target of a touch; only its contents are.
        // Views with a gesture recogniser keep the default, because a container
        // that has been given something to do with a touch is not a
        // pass-through, and `onTapGesture` on a `Color` is the case that would
        // otherwise break.
        // 容器永遠不是觸控的目標，只有它的內容才是。帶有 gesture recogniser 的 view 維持預設行為，
        // 因為一個已被賦予「對觸控做某件事」的容器並非 pass-through，而 `Color` 上的
        // `onTapGesture` 正是否則會被弄壞的那個情況。
        if bounds.contains(point), let recognizers = gestureRecognizers, !recognizers.isEmpty {
            return self
        }
        return nil
    }

    fileprivate var leftConstraint: NSLayoutConstraint?
    fileprivate var topConstraint: NSLayoutConstraint?
    fileprivate var widthConstraint: NSLayoutConstraint?
    fileprivate var heightConstraint: NSLayoutConstraint?

    var x = 0 {
        didSet {
            if x != oldValue {
                updateLeftConstraint()
            }
        }
    }

    var y = 0 {
        didSet {
            if y != oldValue {
                updateTopConstraint()
            }
        }
    }

    var width = 0 {
        didSet {
            if width != oldValue {
                updateWidthConstraint()
            }
        }
    }

    var height = 0 {
        didSet {
            if height != oldValue {
                updateHeightConstraint()
            }
        }
    }

    fileprivate var extraHeight: CGFloat { 0 }

    var blendCompositor: UIKitBlendCompositor?
    var childWidgets: [any WidgetProtocol] = []
    weak var parentWidget: (any WidgetProtocol)?

    var view: UIView! { self }

    /// The widget's enclosing controller. Found by walking up the responder
    /// chain until a controller is found.
    var controller: UIViewController? {
        var responder: UIResponder = self
        while let next = responder.next {
            if let controller = next as? UIViewController {
                return controller
            }
            responder = next
        }
        return nil
    }

    init() {
        super.init(frame: .zero)

        self.translatesAutoresizingMaskIntoConstraints = false
    }

    @available(*, unavailable)
    public required init?(coder: NSCoder) {
        fatalError("init(coder:) is not used for this view")
    }

    public override func didMoveToSuperview() {
        super.didMoveToSuperview()

        if superview == nil { blendCompositor?.detach() }
        updateLeftConstraint()
        updateTopConstraint()
    }

    /// Tells the root scroll host that a widget's frame has actually been applied.
    ///
    /// **This is the moment the host needs, and `setSize`/`setPosition` are not.**
    /// Those only change constraint constants; the frames follow in a later layout
    /// pass. A static app (P39, 2026-09-28) sets every size and position before its
    /// content is even inside the host, so those calls find no host to tell, and the
    /// host's single pass saw a box of (-116, 63, 0, 0), switched scrolling off, and
    /// never ran again -- P39's third column could not be reached at all. Here the
    /// frames are real. `setNeedsLayout` coalesces, and the host's own pass lays the
    /// content out first, so this costs at most one more pass, not a loop.
    ///
    /// 告訴根捲動視圖:某個 widget 的 frame 已經真正套用了。**host 需要的是這個時刻,不是 `setSize`/
    /// `setPosition`。**那些只改變約束的常數;frame 要到之後的一輪排版才跟上。一支靜態的 app(P39,
    /// 2026-09-28)在內容放進 host 之前就設好了所有尺寸與位置,因此那些呼叫找不到 host 可通知,而 host 唯一的
    /// 一輪看到的 box 是 (-116, 63, 0, 0),關掉了捲動,之後再也沒跑過——P39 的第三欄完全構不到。這裡的 frame
    /// 是真的。`setNeedsLayout` 會合併,而 host 自己那一輪會先讓內容排版,所以成本最多是多一輪,不是迴圈。
    public override func layoutSubviews() {
        super.layoutSubviews()
        RootScrollHost.invalidate(containing: self)
        UIKitBlendCompositor.invalidate(containing: self)
    }

    func add(childWidget: some WidgetProtocol) {
        if childWidget.parentWidget === self { return }
        childWidget.removeFromParentWidget()

        let childController = childWidget.controller

        addSubview(childWidget.view)

        if let controller,
           let childController
        {
            controller.addChild(childController)
            childController.didMove(toParent: controller)
        }

        childWidgets.append(childWidget)
        childWidget.parentWidget = self
    }

    func insert(_ childWidget: some WidgetProtocol, at index: Int) {
        if childWidget.parentWidget === self { return }
        childWidget.removeFromParentWidget()

        let childController = childWidget.controller

        insertSubview(childWidget.view, at: index)

        if let controller, let childController {
            controller.addChild(childController)
            childController.didMove(toParent: controller)
        }

        childWidgets.insert(childWidget, at: index)
        childWidget.parentWidget = self
    }

    func removeFromParentWidget() {
        if let parentWidget {
            parentWidget.childWidgets.remove(
                at: parentWidget.childWidgets.firstIndex { $0 === self }!
            )
            self.parentWidget = nil
        }
        removeFromSuperview()
    }
}

class BaseControllerWidget: UIViewController, WidgetProtocolHelpers {
    fileprivate var leftConstraint: NSLayoutConstraint?
    fileprivate var topConstraint: NSLayoutConstraint?
    fileprivate var widthConstraint: NSLayoutConstraint?
    fileprivate var heightConstraint: NSLayoutConstraint?

    var x = 0 {
        didSet {
            if x != oldValue {
                updateLeftConstraint()
            }
        }
    }

    var y = 0 {
        didSet {
            if y != oldValue {
                updateTopConstraint()
            }
        }
    }

    var width = 0 {
        didSet {
            if width != oldValue {
                updateWidthConstraint()
            }
        }
    }

    var height = 0 {
        didSet {
            if height != oldValue {
                updateHeightConstraint()
            }
        }
    }

    var extraHeight: CGFloat = 0 {
        didSet {
            if extraHeight != oldValue, heightConstraint != nil {
                updateHeightConstraint()
            }
        }
    }

    var childWidgets: [any WidgetProtocol]
    weak var parentWidget: (any WidgetProtocol)?

    var controller: UIViewController? { self }

    init() {
        childWidgets = []
        super.init(nibName: nil, bundle: nil)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) is not used for this view")
    }

    func add(childWidget: some WidgetProtocol) {
        if childWidget.parentWidget === self { return }
        childWidget.removeFromParentWidget()

        let childController = childWidget.controller

        view.addSubview(childWidget.view)

        if let childController {
            addChild(childController)
            childController.didMove(toParent: self)
        }

        childWidgets.append(childWidget)
        childWidget.parentWidget = self
    }

    func removeFromParentWidget() {
        if let parentWidget {
            parentWidget.childWidgets.remove(
                at: parentWidget.childWidgets.firstIndex { $0 === self }!
            )
            self.parentWidget = nil
        }
        if parent != nil {
            willMove(toParent: nil)
            removeFromParent()
        }
        view.removeFromSuperview()
    }

    override func viewDidLoad() {
        view.translatesAutoresizingMaskIntoConstraints = false
        super.viewDidLoad()
    }
}

class WrapperWidget<View: UIView>: BaseViewWidget {
    init(child: View) {
        super.init()

        self.addSubview(child)
        child.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            child.topAnchor.constraint(equalTo: self.topAnchor),
            child.leadingAnchor.constraint(equalTo: self.leadingAnchor),
            child.bottomAnchor.constraint(equalTo: self.bottomAnchor),
            child.trailingAnchor.constraint(equalTo: self.trailingAnchor),
        ])
    }

    override convenience init() {
        self.init(child: View(frame: .zero))
    }

    var child: View {
        subviews[0] as! View
    }

    override var intrinsicContentSize: CGSize {
        child.intrinsicContentSize
    }
}

/// The root class for widgets who are passed their children on initialization.
///
/// If a widget is passed an arbitrary child widget on initialization (as opposed to e.g. ``WrapperWidget``,
/// which has a specific non-widget subview), it must be a view controller. If the widget is
/// a view but the child is a controller, that child will not be connected to the parent view
/// controller (as a view can't know what its controller will be during initialization). This
/// widget handles setting up the responder chain during initialization.
class ContainerWidget: BaseControllerWidget {
    let child: any WidgetProtocol

    init(child: some WidgetProtocol) {
        self.child = child
        super.init()
        add(childWidget: child)
        child.view.translatesAutoresizingMaskIntoConstraints = false
    }
}

class WrapperControllerWidget<Controller: UIViewController>: BaseControllerWidget {
    let child: Controller

    init(child: Controller) {
        self.child = child
        super.init()
    }

    override func loadView() {
        super.loadView()

        view.addSubview(child.view)
        addChild(child)

        child.view.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            child.view.topAnchor.constraint(equalTo: view.topAnchor),
            child.view.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            child.view.bottomAnchor.constraint(equalTo: view.bottomAnchor),
            child.view.trailingAnchor.constraint(equalTo: view.trailingAnchor),
        ])

        child.didMove(toParent: self)
    }
}
