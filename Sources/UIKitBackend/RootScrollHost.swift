import DebugFeatures
import UIKit

@_spi(Backends) import SwiftCrossUI

/// Two answers to "the content is wider than the phone", and a way to see both.
///
/// The test apps in this tree are drawn at desktop widths. P10's three columns
/// with 24pt spacing and a 200pt block come to over 600 points; an iPhone's
/// safe area is 393. Measured on the simulator 2026-09-02, fourteen of the
/// forty-six apps overflowed horizontally and were clipped at both edges.
///
/// That is not a wrong answer from the layout system — SwiftUI overflows too
/// when a fixed-width child cannot fit — but on a phone, content you cannot
/// reach is content you cannot test. So the root child is hosted in a scroll
/// view, and the mode decides what the scroll view is asked to do:
///
/// - **actualView** (the default): the content keeps its natural size and the
///   scroll view scrolls to reach it. Nothing is resized, so anything measured
///   from a screenshot is measured at the size the app asked for.
/// - **rwdView**: the content is scaled down until it fits the width, and there
///   is nothing to scroll. Everything is visible at once and everything is
///   smaller, text included.
///
/// **rwdView scales; it does not reflow.** A true responsive layout would
/// re-propose a narrower width and let each container lay out again, which is
/// shared layout-system work affecting all five backends. This is a transform
/// on the finished layout — honest about what it is, and the reason the button
/// says `rwdView` rather than `responsive`.
///
/// The button is a debug affordance and is gated on ``DebugFeatures/isEnabled``
/// so that a release build has no floating control over its content. It is
/// draggable because a fixed one would sit over whatever it was placed over,
/// and the whole point is to see the content underneath.
///
/// 對「內容比手機寬」的兩個答案，以及一個能同時看見兩者的方式。
///
/// 本樹中的測試 app 是以桌面寬度繪製的。P10 的三欄加 24pt 間距、內含 200pt 方塊，合計超過 600 點；
/// 而 iPhone 的安全區域是 393。2026-09-02 於模擬器上實測，四十六支 app 中有十四支水平溢出並在左右
/// 兩側被裁切。
///
/// 那並不是版面系統給出的錯誤答案——當固定寬度的子元件放不下時，SwiftUI 同樣會溢出——但在手機上，
/// 「碰不到的內容」就是「測不到的內容」。因此根子元件被放進一個捲動視圖中，而模式決定該捲動視圖
/// 被要求做什麼：
///
/// - **actualView**（預設）：內容保持其自然尺寸，由捲動視圖捲動以觸及。沒有任何東西被縮放，因此
///   從螢幕截圖上量到的一切，都是在 app 所要求的尺寸下量到的。
/// - **rwdView**：內容被縮小直到塞進寬度，因而沒有東西可捲。所有內容一次可見，而所有內容都變小了，
///   文字亦然。
///
/// **rwdView 是縮放，不是重新排版。** 真正的響應式版面會重新提出一個較窄的寬度、讓每個容器重新排版，
/// 那屬於共用版面系統的工作，會同時影響五個 backend。此處是對「已完成的版面」施加變換——對自己是
/// 什麼保持誠實，這也是該按鈕標示為 `rwdView` 而非 `responsive` 的理由。
///
/// 該按鈕是 debug 用的輔助功能，以 ``DebugFeatures/isEnabled`` 為條件，使 release 建置的內容之上
/// 不會浮著一個控制項。它可拖曳，因為固定位置的按鈕必然會遮住它所在之處的東西，而這件事的全部意義
/// 正是要看見它下方的內容。
final class RootScrollHost: UIScrollView {
    enum Mode {
        case actualView
        case rwdView

        var next: Mode { self == .actualView ? .rwdView : .actualView }

        var title: String {
            switch self {
                case .actualView: "actualView"
                case .rwdView: "rwdView"
            }
        }
    }

    private(set) var mode: Mode = .actualView
    /// The size the app is laid out at when that is not the screen's (`.defaultSize`
    /// in actualView), or nil. 當 app 排版所用的尺寸不是螢幕的尺寸時(actualView 下的 `.defaultSize`),否則為 nil。
    var requestedSize: CGSize? {
        didSet { if requestedSize != oldValue { setNeedsLayout() } }
    }
    /// The mode button's resting frame in the superview's coordinates, or nil when
    /// there is no button. 模式按鈕的原位(superview 座標)，沒有按鈕時為 nil。
    var avoidedRect: CGRect? {
        didSet { if avoidedRect != oldValue { setNeedsLayout() } }
    }
    private weak var content: UIView?
    /// The height a root ScrollView with more content than room grows to, or nil
    /// when the root is not one -- see `layoutSubviews`. Cleared by a mode change
    /// and a rotation. 內容比空間多的根 ScrollView 所長到的高度;根不是這種情況時為 nil——見 `layoutSubviews`。
    /// 切換模式與旋轉時清除。
    private(set) var fillHeight: CGFloat?
    /// Called when `fillHeight` is found, to lay the app out again. 找到 `fillHeight` 時呼叫,用來重新排版 app。
    var onFillHeightChange: (() -> Void)?
    func clearFillHeight() { fillHeight = nil }
    /// Whether a person -- or an action file -- has dragged the content yet.
    ///
    /// Until then every layout puts the scroll position at the content's top-left;
    /// after it, the position is theirs and layout leaves it alone. "Once, on the
    /// first real box" was tried first and is wrong: the first box this host sees
    /// can be measured from a hierarchy that is still being built -- P17's was
    /// (-228, -61, 8, 39) -- and an offset taken from it stayed for the life of the
    /// window. Following the box until the first drag cannot pin a wrong one.
    ///
    /// 使用者(或動作檔)是否已經拖曳過內容。在那之前,每一次排版都把捲動位置放到內容的左上角;在那之後,
    /// 位置屬於他們,排版不再動它。「只在第一次拿到真正的 box 時做一次」先試過,是錯的:這個 host 看到的第一個
    /// box 可能是從一個還在建構中的階層量出來的——P17 的是 (-228, -61, 8, 39)——而依它設下的捲動位置會一直
    /// 留到視窗關閉。在第一次拖曳之前一路跟著 box 走,就不可能釘住一個錯的值。
    private var userHasScrolled = false
    /// Whether the content has been scrolled to a text input above the keyboard;
    /// it goes back when the keyboard closes.
    /// 內容是否已為了鍵盤上方的文字輸入而捲動；鍵盤關閉時會回到原位。
    var isRevealing = false {
        didSet { if isRevealing != oldValue { setNeedsLayout() } }
    }
    private var observesPan = false

    @objc private func panStateChanged(_ gesture: UIPanGestureRecognizer) {
        if gesture.state == .began {
            userHasScrolled = true
        }
    }

    /// The full bounding box, negative coordinates included.
    ///
    /// The first version returned only a size, taking the largest
    /// `minX + width`. That misses everything laid out to the *left* of the
    /// origin, and content wider than its container is centred, so half the
    /// overflow is at negative x. Measured on the simulator: P10 rendered
    /// identically before and after the scroll view was introduced, because the
    /// extent it reported was the container's own width and there was nothing
    /// to scroll to.
    ///
    /// A scroll view cannot reach negative coordinates, so the caller shifts
    /// the content by `-origin` and scrolls the positive box that leaves.
    ///
    /// 完整的外接矩形，包含負座標。
    ///
    /// 第一版只回傳尺寸，取的是最大的 `minX + width`。那會漏掉所有排在原點**左側**的東西；而比容器
    /// 寬的內容是置中的，因此有一半的溢出位於負 x。模擬器上實測：引入捲動視圖前後，P10 的算繪完全
    /// 相同，因為它回報的範圍就是容器自身的寬度，沒有任何東西可捲。
    ///
    /// 捲動視圖無法觸及負座標，因此呼叫端會把內容平移 `-origin`，再捲動所剩下的那個正座標矩形。
    private func contentBounds(of view: UIView) -> CGRect {
        // A container's own frame is not content, and counting it is what made
        // this shift things that were already in view.
        //
        // Measured on P17, 2026-09-08: the box came out at origin (-241, -45)
        // size 872x889 in a 390-wide host, and the leftmost extent was a
        // `BaseViewWidget` at x = -241 -- exactly (390 - 872) / 2, an 872-wide
        // container centred. Its left 241 points draw nothing; the text inside
        // it starts further in, at x = 0 on screen. Shifting by -box.minX then
        // moved that text from 0 to 241, and the window showed 241 points of
        // blank followed by clipped content.
        //
        // So a view that draws nothing contributes only its children. A view
        // that draws contributes its own bounds as well, which is what keeps a
        // label, an image or a filled shape reachable when it overflows.
        //
        // 容器自身的框不是內容,而把它算進去,正是使本位移推動「原本已經在畫面內」之物的原因。
        //
        // 2026-09-08 於 P17 上實測:在 390 寬的 host 中,box 算出來是 origin (-241, -45)、
        // size 872x889,而最左的延伸是一個位於 x = -241 的 `BaseViewWidget`——恰好是
        // (390 - 872) / 2,也就是一個 872 寬的容器被置中。它左側的 241 點什麼都不畫;其內部的文字
        // 從更右邊開始,在螢幕上正好是 x = 0。接著以 -box.minX 位移,就把那些文字從 0 推到了 241,
        // 於是視窗顯示出 241 點的空白,後面接著被裁切的內容。
        //
        // 因此,一個什麼都不畫的 view 只貢獻它的子節點。一個會畫東西的 view 則額外貢獻它自己的框,
        // 而那正是「當一個標籤、圖片或填色形狀溢出時仍然構得到」的保證。
        var box = draws(view) ? CGRect(origin: .zero, size: view.bounds.size) : .null
        // **Stop at a control, a scroll view, or anything that clips: their subviews
        // cannot widen what is visible, and a control's are private and move.**
        // Measured 2026-09-28 on P15: tapping its UISwitch animates the switch's own
        // internal views, and while they moved the box reached x -172. The scroll
        // position followed it, the column moved 172 points under the next tap, and
        // every button after a switch stopped responding -- the point landed outside
        // the content view's bounds, where hit testing does not look. A control is
        // counted by its own frame; an inner scroll view by its frame, not its
        // content, which it clips anyway.
        // **遇到控制項、捲動視圖、或任何會裁切的 view 就停:它們的子 view 不可能讓可見範圍變大,而控制項的
        // 子 view 是私有的、而且會移動。**2026-09-28 於 P15 實測:點它的 UISwitch 會讓開關內部的 view 做動畫,
        // 在它們移動的期間 box 延伸到 x -172。捲動位置跟著它走,整欄在下一次點擊底下移動了 172 點,於是每一次
        // 點過開關之後按鈕都不再回應——點落在內容 view 的 bounds 之外,而命中測試不會去那裡找。控制項以它自己的
        // frame 計算;內嵌的捲動視圖以它的 frame 計算,而不是它的內容——那些內容本來就被它裁切掉了。
        if view is UIControl || view is UIScrollView || view.clipsToBounds {
            return CGRect(origin: .zero, size: view.bounds.size)
        }
        // Zero-area subviews are skipped: they draw nothing, and one left at its
        // parent's origin (P6's empty `#if os(Windows)` slot in its top row,
        // 0 wide at the row's left edge) would make the layout start 40 pt left
        // of the text on iOS while Android starts at the text.
        // 寬或高為 0 的子 view 不算：它們什麼都不畫，而停在父 view 原點的那一個(P6 頂端那排裡 `#if os(Windows)`
        // 的空位，寬 0、位於該排左緣)會讓 iOS 的版面從文字左邊 40 pt 處開始,Android 則從文字開始。
        for subview in view.subviews
        where !subview.isHidden && subview.bounds.width > 0 && subview.bounds.height > 0 {
            let sub = contentBounds(of: subview).offsetBy(
                dx: subview.frame.minX,
                dy: subview.frame.minY
            )
            box = box.isNull ? sub : (sub.isNull ? box : box.union(sub))
        }
        // A view with no drawing and no children still occupies space in a
        // stack, and returning `.null` upward would make its parent forget it.
        // 一個既不繪製、也沒有子節點的 view,在 stack 中仍然佔據空間;若向上回傳 `.null`,
        // 它的父層就會忘記它的存在。
        return box.isNull ? CGRect(origin: .zero, size: view.bounds.size) : box
    }

    /// Whether this view puts anything on screen itself, as opposed to only
    /// positioning children.
    ///
    /// Deliberately conservative: anything that is not a plain, transparent
    /// container counts as drawing. Being wrong in that direction leaves the
    /// old behaviour -- content shifted further than necessary, which is
    /// visible -- while being wrong the other way would make real content
    /// unreachable, which is not.
    ///
    /// 這個 view 自己是否會在畫面上放置任何東西,而不只是為子節點定位。
    ///
    /// 刻意保守:凡不是「單純且透明的容器」者,一律視為會繪製。往這個方向判斷錯了,結果是維持舊行為
    /// ——內容被推得比必要更遠,而那是看得見的;往另一個方向錯了,則會讓真實內容變得構不到,而那不是。
    private func draws(_ view: UIView) -> Bool {
        if view.layer.contents != nil { return true }
        if let colour = view.backgroundColor, colour.cgColor.alpha > 0 { return true }
        // `BaseViewWidget` is this backend's plain container; everything else
        // -- labels, images, controls, and any UIKit view a backend wraps --
        // is assumed to draw.
        // `BaseViewWidget` 是本 backend 的單純容器;其餘一切——標籤、圖片、控制項,以及任何被 backend
        // 包裝的 UIKit view——都假定會繪製。
        return !(view is BaseViewWidget)
    }

    func host(_ view: UIView) {
        content = view
        addSubview(view)
        // **A press reaches a control at once.** A scroll view holds a touch back for
        // about 150 ms to see whether it becomes a drag, and delivers a quick tap's
        // down and up together -- so the button's action ran and its pressed state was
        // never drawn (P55: clicks 2, pressed draws 0, once actualView made this host
        // scrollable). A drag that starts on a control still scrolls: see
        // `touchesShouldCancel(in:)`.
        // **按壓立刻送到控制項。**捲動視圖會把觸控扣住約 150 ms,看它會不會變成拖曳,並把一次快速點擊的按下與放開
        // 一起送出——於是按鈕的 action 有執行,按下狀態卻從未被畫出來(P55:clicks 2、pressed draws 0,出現在
        // actualView 讓這個 host 可以捲動之後)。從控制項上開始的拖曳仍然會捲動:見 `touchesShouldCancel(in:)`。
        delaysContentTouches = false
        canCancelContentTouches = true
    }

    /// A drag that starts on a button still scrolls the content. 從按鈕上開始的拖曳仍然會捲動內容。
    override func touchesShouldCancel(in view: UIView) -> Bool {
        if view is UISlider || view is UISwitch || view is UITextInput { return super.touchesShouldCancel(in: view) }
        return true
    }

    /// Asks the `RootScrollHost` above `view`, if there is one, to lay out again.
    ///
    /// **Called whenever the backend moves or resizes a widget.** SwiftCrossUI
    /// places widgets after the window is
    /// up, through `setPosition` and `setSize`, and those change constraints deep
    /// inside the content -- which marks the containers that own them, never this
    /// host. Without this call the host measures its content once, early, from a
    /// hierarchy that is not built yet, and keeps that answer: probed on P17, the
    /// only pass saw a box of (-228, -61, 8, 39), set the offset from it, disabled
    /// scrolling, and never ran again -- the content sat 228 points to the right
    /// and nothing below y 919 could be reached, until a touch happened to
    /// request another pass and the layout jumped. `setNeedsLayout` coalesces
    /// within a run-loop turn, so calling it per widget costs one layout, not one
    /// per call.
    ///
    /// 請 `view` 上方的 `RootScrollHost`(若有的話)重新排版。
    ///
    /// **backend 每次移動或改變 widget 尺寸時都會呼叫。**SwiftCrossUI 在
    /// 視窗出現之後才透過 `setPosition` 與 `setSize` 放置 widget,而那會改變內容深處的約束——被標記的是擁有
    /// 那些約束的容器,從來不是這個 host。少了這個呼叫,host 只在很早的時候、從一個還沒建好的階層量一次內容,然後
    /// 就一直用那個答案:在 P17 上探測,唯一的一輪看到的 box 是 (-228, -61, 8, 39),依它設了捲動位置、停用了
    /// 捲動,之後再也沒跑過——內容被擺在右邊 228 點處,y 919 以下的東西都構不到,直到某次觸控碰巧要求
    /// 再排一次版、版面跳動。`setNeedsLayout` 會在同一輪 run loop 內合併,
    /// 因此每個 widget 呼叫一次,成本是一次排版,不是每次呼叫一次。
    static func invalidate(containing view: UIView) {
        var candidate: UIView? = view.superview
        while let current = candidate {
            if let host = current as? RootScrollHost {
                // Not while the host is laying out: the content's layout during that
                // pass is the host's own doing, and answering it with another pass
                // hangs rwdView (P2, P53) -- each pass sets the content's transform,
                // which lays the content out, which asks for another pass, and
                // XCUITest waits 600 s for an idle app.
                // host 排版期間不理會:那一輪裡內容的排版是 host 自己造成的,再回應一輪會讓 rwdView 卡住
                // (P2、P53)——每一輪都設定內容的 transform,那讓內容重新排版,
                // 內容又要求再一輪,而 XCUITest 等了 600 秒都等不到 app 閒下來。
                if !host.isLayingOut {
                    host.setNeedsLayout()
                }
                return
            }
            candidate = current.superview
        }
    }

    fileprivate(set) var isLayingOut = false

    func setMode(_ newMode: Mode) {
        mode = newMode
        userHasScrolled = false; fillHeight = nil
        setNeedsLayout()
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        // The blend compositor's cut-out in the window background follows the content. / 混合合成器在視窗背景上的挖空處跟著內容移動。
        defer { if let window { UIKitBlendCompositor.layoutBackdrop(of: window) } }
        guard let content else { return }
        isLayingOut = true
        defer { isLayingOut = false }

        // **The content's transform and origin are not reset on every pass.**
        // `contentBounds` reads the content's own `bounds` and its subviews' frames in
        // the content's coordinates, and neither is affected by a transform on the
        // content itself, so the measurement does not need them cleared. Clearing and
        // re-applying them each pass would make every pass lay the content out again,
        // which -- because the content's layout asks the host for a pass -- never
        // stops. Each mode below assigns them only when they differ.
        // **不在每一輪重設內容的 transform 與 origin。**`contentBounds` 讀的是內容自己的 `bounds` 以及
        // 子 view 在內容座標系中的 frame,兩者都不受內容本身 transform 的影響,所以量測不需要把它們清掉。每一輪
        // 清掉再套回去,會讓每一輪都重新排版內容——而內容的排版會要求 host 再排一輪,於是永遠停不下來。
        // 下面各模式只在值不同時才指派。
        // **Lay the content out FIRST, or the box is measured from frames that are not
        // there yet.** A layout pass runs top-down, so this method runs before the
        // content resolves the constraints SwiftCrossUI set on its children; without
        // this line the first pass measured an empty box -- (0, 0, 0, 0) for P0,
        // (0, 0, 428, 926) for P72 -- and the real one was only seen when something
        // else happened to request another pass, usually the first touch. That was the
        // jump under the first tap, and it is also why P30's left overflow stayed out
        // of reach: the shift that brings it into view was computed from a box that
        // did not contain it.
        // **先讓內容排版,否則 box 量的是還不存在的 frame。**一輪排版由上往下,因此本方法在內容解出
        // SwiftCrossUI 對其子 view 設下的約束**之前**就執行;少了這一行,第一輪量到的是空的 box——P0 是
        // (0, 0, 0, 0)、P72 是 (0, 0, 428, 926)——真正的 box 要等別的東西碰巧再要求一輪排版才看得到,
        // 通常是第一次觸控。那就是第一次點擊底下的跳動,也是 P30 左側溢出一直構不到的原因:把它帶進畫面的
        // 平移,是從一個不包含它的 box 算出來的。
        content.layoutIfNeeded()
        let box = contentBounds(of: content)
        // The app's root view frame -- the first descendant down the single-
        // child chain that is not the window's size. Its edge includes any
        // `.padding` the app wrote on its root, so an overflowing layout starts
        // at the padding rather than at the first drawn pixel; without a padding
        // it hugs the content and changes nothing. iOS and Android alike.
        // App 根 view 的外框——沿著單一子 view 的鏈往下，第一個尺寸不等於視窗的那一層。它的邊緣包含 app 在根上寫的任何
        // `.padding`,所以溢出的版面從 padding 開始，而不是從第一個繪製的像素;沒寫 padding 時它緊貼內容，什麼都不改變。
        // iOS 與 Android 相同。
        let rootFrame: CGRect? = {
            var view: UIView = content
            var origin = CGPoint.zero
            while view.subviews.count == 1 {
                let child = view.subviews[0]
                origin.x += child.frame.minX
                origin.y += child.frame.minY
                if child.bounds.size != content.bounds.size {
                    return CGRect(origin: origin, size: child.bounds.size)
                }
                view = child
            }
            return nil
        }()

        switch mode {
            case .actualView:
                // Shifted so content overflowing to the LEFT or TOP lands at the
                // scroll view's origin. Without this the overflow to the left
                // is unreachable however large contentSize is.
                //
                // **Only a negative extent is shifted.** Shifting a positive one
                // makes only the first interaction land: the first layout pass
                // runs before the content's children are placed, so the box
                // starts at (0, 0) and nothing moves. `UIScrollView` lays out
                // again on the first touch; by then P72's box starts at (26, 30),
                // and shifting by that moves the whole column 26 points left and
                // 30 up, under the first tap, so every later row aimed at the
                // launch-time layout misses. Content already on screen needs no
                // shift to be reachable, so it gets none, and the two passes agree.
                //
                // 平移，使溢出到**左側或上方**的內容落在捲動視圖的原點。少了這一步，無論 contentSize
                // 多大，左側的溢出都無法觸及。
                //
                // **只平移負的延伸。** 連正的也平移，就只有第一次互動會生效：
                // 第一次版面計算發生在內容的子 view 排好之前,因此 box 從 (0, 0) 開始,什麼都不動。
                // `UIScrollView` 會在第一次觸控時再算一次版面;那時 P72 的 box 從 (26, 30) 開始,
                // 按它平移就把整欄往左推 26 點、往上推 30 點——就在第一次點擊的底下,其後每一列瞄準的都是
                // 啟動時的版面,全部落空。已經在畫面內的內容不需要平移也構得到,所以不平移它,
                // 兩次版面計算的結果也就一致了。
                //
                // **The overflow goes into `contentInset`, and the content itself never
                // moves.** A wide app's content is centred in a container wider than the
                // phone, so it overflows on both sides; when a readout gets longer the
                // container widens and the LEFT overflow grows with it. Shifting the
                // content by that overflow moves the whole column sideways every time
                // a label changes length -- measured on P10: "Click me" at x 20.6 at
                // launch and about 145 after three taps, with the readouts pushed off
                // the right edge. An inset makes the overflow reachable without
                // moving anything: the content stays where it is on screen, and only
                // the range the scroll view can reach changes.
                //
                // The scroll position is put at the top-left of the content until the
                // first drag (see `userHasScrolled`).
                //
                // **溢出放進 `contentInset`,內容本身永遠不動。**
                // 寬版 app 的內容置中在一個比手機寬的容器裡,因此兩側都溢出;某個讀數變長時,容器跟著變寬,
                // **左側**的溢出也跟著變多。依溢出量平移內容,就會在每一次某個標籤長度改變時把整欄往旁邊推
                // ——於 P10 實測:「Click me」啟動時在 x 20.6,點三下之後約在 145,讀數被推出右邊界。用 inset
                // 就能構到溢出的部分而不移動任何東西:內容在畫面上留在原地,只有捲動視圖構得到的範圍改變。
                //
                // 在第一次拖曳之前,捲動位置都放在內容的左上角(見 `userHasScrolled`)。
                //
                // **A layout larger than the screen starts at its content, not at the
                // blank the centring left.** P50 asks for 780 x 900
                // and its content is narrower than that, so it sat centred in the
                // layout with a blank beside and above it -- 101 pt on iOS and 107 dp
                // on Android, the difference being the two fonts' widths. On an axis
                // where the layout is larger than the screen the content is moved over
                // and hides that blank; the root's own padding is kept. An axis that
                // fits is left alone, so content centred on the screen stays centred.
                // **比螢幕大的版面從內容開始，而不是從置中留下的空白開始。**P50 要求 780 x 900,
                // 內容比它窄，所以置中在版面裡，旁邊與上方留有空白——iOS 101 pt、Android 107 dp,差別來自兩種字型的寬度。
                // 版面比螢幕大的那個軸上，把內容移過去藏起空白；根自己的 padding 保留。塞得下的軸不動，
                // 所以置中在螢幕上的內容仍然置中。
                // The layout is not a view here -- the content view is the window's size and
                // the root sits where the centring put it -- so the size comes from the
                // controller. Android reads it off its safe-area container.
                // 這裡版面不是一個 view——內容 view 是視窗的尺寸，根就放在置中算出的位置——所以尺寸由 controller 傳入。
                // Android 則是從它的 safe-area 容器讀到。
                let widens = (requestedSize?.width ?? 0) > bounds.width
                // **Vertically the content always starts at the top**, whether or not the
                // layout fits the screen: a layout shorter than the screen does not keep
                // the blank its own centring left above the content. Only a layout
                // narrower than the screen is still centred, and that is the horizontal axis.
                // **垂直方向內容一律從頂端開始**,不論版面塞不塞得進螢幕：比螢幕矮的版面不保留它自己置中時留在
                // 內容上方的空白。只有比螢幕窄的版面仍然置中，而那是水平軸。
                let heightens = true
                // **A root that fits the screen is centred on it** (P89): a 440-wide
                // layout does not fit a 411 dp phone, its 392-wide root
                // does, and starting at the root would leave the whole surplus on the right.
                // Half of it goes on each side. A root wider than the screen has no
                // surplus and still starts at its own edge.
                // **塞得進螢幕的根置中在螢幕上**(P89):440 寬的版面塞不進 411 dp 的手機，
                // 392 寬的根卻塞得下，而從根開始會把多出來的全留在右邊。所以左右各一半。比螢幕寬的根沒有多餘，仍從自己的邊緣開始。
                let slack = widens ? max((bounds.width - (rootFrame?.width ?? bounds.width)) / 2, 0) : 0
                let leadX = -min(box.minX, (rootFrame?.minX ?? box.minX) - slack)
                let leadY = -min(box.minY, rootFrame?.minY ?? box.minY)
                // **The blank is hidden by moving the content, not by a negative inset.**
                // A negative inset held for P50, whose content still overflows once the
                // blank is gone. Content that then fits the screen leaves a scroll view
                // nothing to scroll, and it will not keep an offset for that; moving the
                // content does not depend on it. The amount is fixed by the layout, so
                // this is not a per-pass shift by the overflow (see above); overflow
                // past the origin is still an inset.
                // **空白是靠移動內容藏起來的，不是負的 inset。**負的 inset 對 P50 有效，因為它去掉空白後仍然溢出。去掉空白後塞得進螢幕的
                // 內容，會讓捲動視圖沒有東西可捲，它就不會為此保留位移；移動內容則不依賴這一點。這個量由版面決定，
                // 所以不是「每一輪依溢出量平移」(見上方);超出原點的溢出仍然放在 inset。
                var shift = CGPoint(
                    x: widens ? min(leadX, 0) : 0,
                    y: heightens ? min(leadY, 0) : 0
                )
                let overflow = UIEdgeInsets(
                    top: max(leadY, 0),
                    left: max(leadX, 0),
                    bottom: 0,
                    right: 0
                )
                // **Content that would start under the mode button starts below it.**
                // An oversized layout starts at its root, which is the corner the
                // button rests in. Only
                // the resting place counts -- a dragged button is the user's to place --
                // and content that already clears it is not moved.
                // **會從模式按鈕底下開始的內容，改從按鈕下方開始。**比螢幕大的版面從根開始，而那正是按鈕停放的角落。
                // 只看按鈕的原位——拖走的按鈕由使用者自己擺——已經讓開的內容不動。
                // Measured where the content is SHOWN, which is `overflow` further in than
                // its frame says: what spills above or to the left of the frame is brought
                // into view by the inset, not by moving the frame. Left out, the spill is
                // counted twice (P2 began 93 pt below the button and
                // P6 54 pt, which pushed P6's "Current" row off the screen; Android, which
                // measures on screen, began both just below the button).
                // 以內容**顯示**的位置來量——它比 frame 所說的再往內 `overflow`:溢出到 frame 上方或左方的部分是靠 inset 帶進
                // 畫面，而不是靠移動 frame。漏掉它，溢出量就被算了兩次(P2 從按鈕下方 93 pt 處開始、
                // P6 從 54 pt 處開始，把 P6 的「Current」那一列擠出螢幕;Android 是在螢幕上量的，兩者都從按鈕正下方開始)。
                let lead = (rootFrame ?? box).offsetBy(
                    dx: shift.x + overflow.left, dy: shift.y + overflow.top)
                if let avoided = avoidedRect?.offsetBy(dx: -frame.minX, dy: -frame.minY),
                    lead.intersects(avoided)
                {
                    shift.y += avoided.maxY - lead.minY
                }
                // **A root ScrollView cut short by the layout grows to the screen**
                // (P21: 720 high on a phone with room below, its last row
                // cut through the text on Android). Only when the app's single-child chain
                // ends in a scroll view that has more content than room -- any other root
                // keeps the height it asked for, so nothing that is centred moves. Found
                // once per mode and rotation; the controller lays the app out again.
                // **被版面截短的根 ScrollView 會長到螢幕的高度**(P21:在下方還有空間的手機上只有
                // 720 高,Android 的最後一列從文字中間被切掉)。只在 app 的單一子 view 鏈以「內容比空間多的捲動視圖」結尾時
                // 才這麼做——其他的根維持它要求的高度,所以置中的東西都不會動。每個模式、每次旋轉只找一次;由 controller 重新排版。
                if fillHeight == nil, let requestedSize, requestedSize.height < bounds.height {
                    var view: UIView = content
                    var scroller: UIScrollView?
                    while view.subviews.count == 1, scroller == nil {
                        view = view.subviews[0]
                        scroller = view as? UIScrollView
                    }
                    let top = (rootFrame ?? box).minY + shift.y + overflow.top
                    let room = (bounds.height - max(top, 0)).rounded(.down)
                    if let scroller, room > requestedSize.height,
                        scroller.contentSize.height > scroller.bounds.height + 0.5
                    {
                        fillHeight = room
                        logger.warning(
                            """
                            the root ScrollView is \(requestedSize.height) pt high from .defaultSize and has \
                            more content than that; grown to \(room) pt to fill the screen (actualView)
                            """
                        )
                        DispatchQueue.main.async { [weak self] in self?.onFillHeightChange?() }
                    }
                }
                if content.transform != .identity {
                    content.transform = .identity
                }
                if content.frame.origin != shift {
                    content.frame.origin = shift
                }
                if contentInset != overflow {
                    contentInset = overflow
                }
                // The trailing edge keeps the root padding too, as the leading one does.
                // 尾端也保留根的 padding，與前端相同。
                let size = CGSize(
                    width: max(box.maxX, widens ? (rootFrame?.maxX ?? 0) + slack : 0, 0) + shift.x,
                    height: max(box.maxY, heightens ? rootFrame?.maxY ?? 0 : 0, 0) + shift.y
                )
                if contentSize != size {
                    contentSize = size
                }
                if !observesPan {
                    panGestureRecognizer.addTarget(self, action: #selector(panStateChanged(_:)))
                    observesPan = true
                }
                let topLeft = CGPoint(x: -overflow.left, y: -overflow.top)
                if !userHasScrolled, !isRevealing, contentOffset != topLeft {
                    contentOffset = topLeft
                }
                // A refresh control needs the pull even when nothing overflows:
                // `.refreshable` puts it on this host, and a host that fits its
                // content would otherwise switch the gesture off underneath it
                // (P54, `refreshes: 0`).
                // refresh 控制項即使沒有溢出也需要下拉：`.refreshable` 把它裝在這個 host 上，
                // 而內容塞得下的 host 否則會把手勢從它底下關掉（P54，`refreshes: 0`）。
                isScrollEnabled = refreshControl != nil
                    || overflow.left + contentSize.width > bounds.width
                    || overflow.top + contentSize.height > bounds.height
            case .rwdView:
                let scale = box.width > bounds.width && bounds.width > 0
                    ? bounds.width / box.width
                    : 1
                let transform = CGAffineTransform(scaleX: scale, y: scale)
                if content.transform != transform {
                    content.transform = transform
                }
                // After the transform, not before: scaling is about the centre,
                // so the frame moves and the origin has to be set again.
                // 在 transform 之後而非之前：縮放是繞中心進行的，frame 會移動，因此原點必須重新設定。
                var origin = CGPoint(x: -box.minX * scale, y: -box.minY * scale)
                // **Content that would start under the mode button starts below it**,
                // as in actualView. Scaled to fit the width, the root starts in the
                // corner the button rests in, so P14's title sat under "rwdView"
                // (2026-11-15: title at y 62, button at y 70 to 98). The point p of
                // the content is shown at origin + p * scale.
                // **會從模式按鈕底下開始的內容，改從按鈕下方開始**,與 actualView 相同。縮放到塞進寬度之後，
                // 根從按鈕停放的角落開始，所以 P14 的標題被「rwdView」蓋住(2026-11-15:標題 y 62,按鈕 y 70 到 98)。
                var drop: CGFloat = 0
                let root = rootFrame ?? box
                let lead = CGRect(
                    x: origin.x + root.minX * scale, y: origin.y + root.minY * scale,
                    width: root.width * scale, height: root.height * scale)
                if let avoided = avoidedRect?.offsetBy(dx: -frame.minX, dy: -frame.minY),
                    lead.intersects(avoided)
                {
                    drop = avoided.maxY - lead.minY
                }
                origin.y += drop
                if content.frame.origin != origin {
                    content.frame.origin = origin
                }
                if contentInset != .zero {
                    contentInset = .zero
                }
                let size = CGSize(width: bounds.width, height: box.height * scale + drop)
                if contentSize != size {
                    contentSize = size
                }
                isScrollEnabled = refreshControl != nil || box.height * scale + drop > bounds.height
        }
    }
}

/// A button with a 1 pt `.separator` border that follows light and dark mode.
/// `layer.borderColor` is a CGColor, a snapshot of the dynamic colour at the
/// moment it was read, so it is resolved again for the button's own traits
/// whenever the interface style changes; read once, the border kept the light
/// mode grey after the device went dark.
/// 帶有 1 pt `.separator` 邊框、會跟著淺色與深色模式改變的按鈕。`layer.borderColor` 是 CGColor,
/// 是動態顏色在讀取那一刻的快照，所以每次介面樣式改變時都依按鈕自己的 trait 重新解析；只讀一次的話，
/// 裝置轉為深色後邊框仍是淺色模式的灰。
class SeparatorBorderedButton: UIButton {
    private var registeredForTraitChanges = false

    func updateSeparatorBorder() {
        layer.borderColor = UIColor.separator.resolvedColor(with: traitCollection).cgColor
    }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        updateSeparatorBorder()
        if #available(iOS 17, tvOS 17, *), !registeredForTraitChanges {
            registeredForTraitChanges = true
            registerForTraitChanges([UITraitUserInterfaceStyle.self]) {
                (self: SeparatorBorderedButton, _: UITraitCollection) in
                self.updateSeparatorBorder()
            }
        }
    }

    #if !os(visionOS)
        override func traitCollectionDidChange(_ previousTraitCollection: UITraitCollection?) {
            super.traitCollectionDidChange(previousTraitCollection)
            if #unavailable(iOS 17, tvOS 17) {
                updateSeparatorBorder()
            }
        }
    #endif
}

/// The floating control that switches between the two, draggable so it can be
/// moved off whatever it is covering.
///
/// 在兩者之間切換的浮動控制項，可拖曳，以便從它所遮蓋的東西上移開。
final class ViewModeButton: SeparatorBorderedButton {
    private var onToggle: ((RootScrollHost.Mode) -> Void)?
    private var mode: RootScrollHost.Mode = .actualView

    static func make(
        initial: RootScrollHost.Mode,
        onToggle: @escaping (RootScrollHost.Mode) -> Void
    ) -> ViewModeButton {
        // An explicit size, and `.custom` rather than `.system`.
        //
        // On iOS 15 and later a `.system` button is configuration-backed:
        // `contentEdgeInsets` is deprecated and ignored, and `sizeToFit()`
        // measured through the configuration rather than the title. Measured on
        // the simulator: the button was in the view hierarchy -- its symbols are
        // in the binary and the install path runs -- and nothing was visible,
        // which is what a zero-sized button looks like.
        //
        // A fixed size is honest for a debug control whose two titles are known
        // and short.
        //
        // 明確的尺寸，並使用 `.custom` 而非 `.system`。
        //
        // 在 iOS 15 之後，`.system` 按鈕是以 configuration 為基礎的：`contentEdgeInsets` 已棄用且
        // 被忽略，而 `sizeToFit()` 量的是 configuration 而非標題。模擬器上實測：按鈕確實在 view
        // 階層中——其符號存在於執行檔中、安裝路徑也有執行——卻什麼都看不到，而那正是一個尺寸為零的
        // 按鈕的樣子。
        //
        // 對一個「兩個標題都已知且簡短」的 debug 控制項而言，固定尺寸是誠實的做法。
        let button = ViewModeButton(type: .custom)
        button.mode = initial
        button.onToggle = onToggle
        button.setTitle(initial.title, for: .normal)
        button.setTitleColor(.label, for: .normal)
        button.titleLabel?.font = .systemFont(ofSize: 12, weight: .medium)
        button.backgroundColor = UIColor.systemBackground.withAlphaComponent(0.9)
        button.updateSeparatorBorder()
        button.layer.borderWidth = 1
        button.layer.cornerRadius = 6
        button.bounds = CGRect(x: 0, y: 0, width: 92, height: 28)
        button.addTarget(button, action: #selector(tapped), for: .touchUpInside)
        button.addGestureRecognizer(
            UIPanGestureRecognizer(target: button, action: #selector(dragged))
        )
        return button
    }

    @objc private func tapped() {
        mode = mode.next
        setTitle(mode.title, for: .normal)
        onToggle?(mode)
    }

    /// Set by the first drag. A button that was never dragged follows the safe area.
    /// 第一次拖曳時設定。沒被拖過的按鈕會跟著安全區域走。
    private(set) var wasDragged = false

    @objc private func dragged(_ gesture: UIPanGestureRecognizer) {
        guard let superview else { return }
        wasDragged = true
        let translation = gesture.translation(in: superview)
        center = CGPoint(x: center.x + translation.x, y: center.y + translation.y)
        gesture.setTranslation(.zero, in: superview)

        // Kept on screen. A button dragged past the edge cannot be dragged
        // back, and it is the only way to change the mode.
        // 保持在畫面內。被拖出邊界的按鈕就拖不回來了，而它是改變模式的唯一途徑。
        let half = bounds.size
        center.x = min(max(center.x, half.width / 2), superview.bounds.width - half.width / 2)
        center.y = min(max(center.y, half.height / 2), superview.bounds.height - half.height / 2)
    }
}
