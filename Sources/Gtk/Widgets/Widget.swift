//
//  Copyright © 2015 Tomas Linhart. All rights reserved.
//

import CGtk
import Foundation
import GtkCHelpers

open class Widget: GObject {
    public var widgetPointer: UnsafeMutablePointer<GtkWidget> {
        gobjectPointer.cast()
    }

    public private(set) var eventControllers: [EventController] = []

    /// The size GTK actually gave this widget, in logical pixels.
    ///
    /// Zero until the widget has been allocated, which is why callers need a
    /// signal to tell them when to read it rather than reading it after
    /// `present()`. Distinct from anything the widget asked for: this is the
    /// answer, not the request.
    ///
    /// GTK 實際配置給此 widget 的尺寸，單位為 logical pixel。
    ///
    /// 在 widget 被配置之前為零，這正是呼叫端需要以 signal 得知「何時可讀」、而非在 `present()`
    /// 之後直接讀取的原因。它與 widget 所要求的任何尺寸不同：這是結果，不是請求。
    public var allocatedSize: Size {
        Size(
            width: Int(gtk_widget_get_width(widgetPointer)),
            height: Int(gtk_widget_get_height(widgetPointer))
        )
    }

    public weak var parentWidget: Widget? {
        willSet {}
        didSet {
            if parentWidget != nil {
                didMoveToParent()
            } else {
                didMoveFromParent()
                removeSignals()
            }
        }
    }

    func didMoveToParent() {
        removeSignals()
        registerSignals()
    }

    func didMoveFromParent() {}

    /// The CSS rules applied directly to this widget.
    public lazy var css: CSSBlock = CSSBlock(forClass: customCSSClass) {
        didSet {
            guard oldValue != css else { return }
            reloadCSS()
            let oldFont = oldValue.fontProperties
            if !oldFont.isEmpty, oldFont != css.fontProperties {
                scui_widget_refresh_fonts(widgetPointer)
            }
        }
    }

    /// Loads `css` into this widget's provider. Open so a widget that writes
    /// rules of its own into the same provider can keep both -- a second
    /// `loadCss` replaces the provider's contents, it does not add to them.
    /// 把 `css` 載入本 widget 的 provider。設為 open,讓會在同一個 provider 寫入自己規則的 widget 能兩者並存——
    /// 第二次 `loadCss` 會取代 provider 的內容，而不是附加。
    open func reloadCSS() {
        loadCSSText(from: css.stringRepresentation)
    }

    /// The text last loaded into `cssProvider`.
    /// 上一次載入 `cssProvider` 的文字。
    private var loadedCSSText: String?

    /// Loads `text` into this widget's provider unless it is what the provider
    /// already holds. A provider installed for the whole display, on every load,
    /// restyles every widget (see `cssProviderScope`): P96 on Windows GTK spent about 27 ms of each
    /// frame in GTK's layout phase reloading styles that had not changed
    /// (2026-10-23). Every load of a widget's provider goes through here, so
    /// the remembered text is always what the provider holds.
    /// 除非 provider 已經持有 `text`,否則將其載入本 widget 的 provider。display 範圍的 provider 每次
    /// 載入都會重新替每個 widget 套樣式(見 `cssProviderScope`):Windows GTK 上的 P96 每幀約有 27 毫秒花在 GTK 的 layout 階段，重新載入
    /// 根本沒變的樣式(2026-10-23)。widget provider 的每次載入都經過這裡，因此記住的文字永遠是 provider 實際持有的。
    public func loadCSSText(from text: String) {
        guard text != loadedCSSText else { return }
        loadedCSSText = text
        cssProvider.loadCss(from: text)
    }

    /// The font of the block ``loadCSS(of:)`` loaded last. / ``loadCSS(of:)`` 最近一次載入之區塊的字型。
    private var loadedFont: [String: CSSProperty] = [:]

    /// Loads `block`, which styles something inside this widget, in place of ``css``; a new font is in effect at once.
    /// 載入 `block` 取代 ``css``,它替本 widget 內部的某部分套樣式；新的字型立即生效。
    public func loadCSS(of block: CSSBlock) {
        loadCSSText(from: block.stringRepresentation)
        if !loadedFont.isEmpty, loadedFont != block.fontProperties {
            scui_widget_refresh_fonts(widgetPointer)
        }
        loadedFont = block.fontProperties
    }

    /// A unique CSS class for this widget. The class is lazily added to the
    /// widget when this property is first accessed.
    public private(set) lazy var customCSSClass: String = {
        let className = ObjectIdentifier(self).debugDescription
            .replacingOccurrences(of: "ObjectIdentifier(0x", with: "class_")
            .replacingOccurrences(of: ")", with: "")
        gtk_widget_add_css_class(widgetPointer, className)
        return className
    }()

    /// Where this widget's `cssProvider` is installed. `.widget` (the default
    /// since 2026-11-13) styles this widget's own node alone; a widget whose
    /// rules name a descendant -- a picker's `label`, a popover's `contents`, a
    /// menu's `modelbutton` -- sets `.display`. Changing it moves what is loaded.
    /// 本 widget 的 `cssProvider` 安裝在哪裡。`.widget`(自 2026-11-13 起的預設)只替本 widget 自己的節點套樣式；規則會指名
    /// 後代的 widget——picker 的 `label`、popover 的 `contents`、選單的 `modelbutton`——要設為 `.display`。改變它會把已載入的
    /// 內容一併搬過去。
    public var cssProviderScope: CSSProvider.Scope = .widget {
        didSet {
            guard cssProviderScope != oldValue, ownCSSProvider != nil else { return }
            ownCSSProvider = nil
            if let text = loadedCSSText {
                loadedCSSText = nil
                loadCSSText(from: text)
            }
        }
    }

    private var ownCSSProvider: CSSProvider?

    /// A CSS provider specifically for this widget, installed as
    /// `cssProviderScope` says. Will get removed when it deinits.
    public var cssProvider: CSSProvider {
        if let ownCSSProvider {
            return ownCSSProvider
        }
        let provider = cssProviderScope == .widget ? CSSProvider(forWidget: widgetPointer) : CSSProvider()
        ownCSSProvider = provider
        return provider
    }

    public func show() {
        gtk_widget_set_visible(widgetPointer, true.toGBoolean())
    }

    public func hide() {
        gtk_widget_set_visible(widgetPointer, false.toGBoolean())
    }

    open func setSizeRequest(width: Int, height: Int) {
        gtk_widget_set_size_request(widgetPointer, gint(width), gint(height))
    }

    public func getSizeRequest() -> Size {
        var width: gint = 0
        var height: gint = 0
        gtk_widget_get_size_request(widgetPointer, &width, &height)
        return Size(width: Int(width), height: Int(height))
    }

    /// The foreground colour the current theme gives this widget.
    ///
    /// 目前主題賦予此 widget 的前景色。
    public func getColor() -> Color {
        var color = GdkRGBA()
        gtk_widget_get_color(widgetPointer, &color)
        return Color(color.red, color.green, color.blue, color.alpha)
    }

    public func getNaturalSize() -> (width: Int, height: Int) {
        var minimumSize = GtkRequisition()
        var naturalSize = GtkRequisition()
        gtk_widget_get_preferred_size(widgetPointer, &minimumSize, &naturalSize)
        return (
            width: Int(naturalSize.width),
            height: Int(naturalSize.height)
        )
    }

    public struct MeasureResult {
        public var minimum: Int
        public var natural: Int
        public var minimumBaseline: Int
        public var naturalBaseline: Int
    }

    public func measure(
        orientation: Orientation,
        forPerpendicularSize perpendicularSize: Int
    ) -> MeasureResult {
        var minimum: gint = 0
        var natural: gint = 0
        var minimumBaseline: gint = 0
        var naturalBaseline: gint = 0
        gtk_widget_measure(
            widgetPointer,
            orientation.toGtk(),
            gint(perpendicularSize),
            &minimum,
            &natural,
            &minimumBaseline,
            &naturalBaseline
        )
        return MeasureResult(
            minimum: Int(minimum),
            natural: Int(natural),
            minimumBaseline: Int(minimumBaseline),
            naturalBaseline: Int(naturalBaseline)
        )
    }

    public func insertActionGroup(_ name: String, _ actionGroup: any GActionGroup) {
        gtk_widget_insert_action_group(
            widgetPointer,
            name,
            actionGroup.actionGroupPointer
        )
    }

    public func addEventController(_ controller: EventController) {
        gtk_widget_add_controller(widgetPointer, controller.opaquePointer)
        eventControllers.append(controller)
        controller.registerSignals()
    }

    @GObjectProperty(named: "name") public var name: String?

    @GObjectProperty(named: "overflow") public var overflow: Overflow

    @GObjectProperty(named: "sensitive") public var sensitive: Bool

    @GObjectProperty(named: "opacity") public var opacity: Double

    @GObjectProperty(named: "margin-top") public var marginTop: Int

    @GObjectProperty(named: "margin-bottom") public var marginBottom: Int

    @GObjectProperty(named: "margin-start") public var marginStart: Int

    @GObjectProperty(named: "margin-end") public var marginEnd: Int

    @GObjectProperty(named: "halign") public var horizontalAlignment: Align

    @GObjectProperty(named: "valign") public var verticalAlignment: Align

    /// Whether to expand horizontally.
    @GObjectProperty(named: "hexpand") public var expandHorizontally: Bool

    /// Whether to use the expandHorizontally property.
    @GObjectProperty(named: "hexpand-set") public var useExpandHorizontally: Bool

    /// Whether to expand vertically.
    @GObjectProperty(named: "vexpand") public var expandVertically: Bool

    /// Whether to use the expandVertically property.
    @GObjectProperty(named: "vexpand-set") public var useExpandVertically: Bool

    /// Set to -1 for no min width request
    @GObjectProperty(named: "width-request") public var minWidth: Int

    /// Set to -1 for no min height request
    @GObjectProperty(named: "height-request") public var minHeight: Int

    /// Sets the name of the Gtk view for useful debugging in inspector (Ctrl+Shift+D)
    public func tag(as tag: String) {
        name = tag
    }
}
