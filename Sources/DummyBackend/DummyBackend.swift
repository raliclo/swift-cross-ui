import Foundation
@_spi(Backends) import SwiftCrossUI

public final class DummyBackend:
    BaseAppBackend,
    BackendFeatures.IncomingURLs,
    BackendFeatures.CornerRadius,
    BackendFeatures.Tables,
    BackendFeatures.Colors,
    BackendFeatures.Windowing,
    BackendFeatures.DragAndDrop
{
    public class Window {
        static let defaultSize = SIMD2<Int>(400, 200)

        public var size: SIMD2<Int>
        public var id: String
        public var minimumSize: SIMD2<Int> = .zero
        public var maximumSize: SIMD2<Int>?
        public var title = "Window"
        public var resizable = true
        public var closable = true
        public var minimizable = true
        public var content: Widget?
        public var resizeHandler: ((SIMD2<Int>) -> Void)?
        public var closeHandler: (() -> Void)?
        public var phase = ScenePhase.inactive
        public var colorScheme = ColorScheme.light

        public init(defaultSize: SIMD2<Int>?, id: String) {
            size = defaultSize ?? Self.defaultSize
            self.id = id
        }
    }

    public class BreadthFirstWidgetIterator: IteratorProtocol {
        var queue: [Widget]

        init(for widget: Widget) {
            queue = [widget]
        }

        public func next() -> Widget? {
            guard let next = queue.first else {
                return nil
            }
            queue.removeFirst()
            queue.append(contentsOf: next.getChildren())
            return next
        }
    }

    public class Widget {
        public var tag: String?
        public var cornerRadius = 0
        public var size = SIMD2<Int>.zero
        /// The region `setContentShape` last gave this widget; nil for its whole frame.
        /// `setContentShape` 最後給此 widget 的區域;nil 表示整個 frame。
        public var contentShape: HitRegion?
        /// The last geometric transform, including transforms applied directly to native controls.
        /// 最後一次幾何變換，包含直接套在原生控制項上的變換。
        public var appliedGeometricEffect = SwiftCrossUI.AffineTransform.identity
        /// What the accessibility modifiers set, by name. 無障礙 modifier 所設定的內容，以名稱為鍵。
        public var accessibilityStrings: [String: String] = [:]
        public var naturalSize: SIMD2<Int> {
            SIMD2<Int>.zero
        }

        public func getChildren() -> [Widget] {
            []
        }

        /// Finds the first widget of type `T` in the hierarchy defined by this
        /// widget (including the widget itself).
        public func firstWidget<T: Widget>(ofType type: T.Type) -> T? {
            let iterator = BreadthFirstWidgetIterator(for: self)
            while let child = iterator.next() {
                if let child = child as? T {
                    return child
                }
            }
            return nil
        }
    }

    public class SimpleButton: Widget {
        public var label = ""
        public var font: Font.Resolved?
        public var action: (() -> Void)?
        public var menu: Menu?

        /// Menu sizes its button widget through `naturalSize(of:)`, so leaving
        /// this at zero renders zero-sized menu buttons.
        override public var naturalSize: SIMD2<Int> {
            guard let font else { return .zero }
            let labelSize = DummyBackend.textSize(
                of: label,
                displayedWith: font,
                proposedWidth: nil,
                proposedHeight: nil
            )
            let horizontalPadding = 10
            let verticalPadding = 5
            return SIMD2(
                labelSize.x + horizontalPadding * 2,
                labelSize.y + verticalPadding * 2
            )
        }
    }

    public class Button: Widget {
        public var label: Widget?
        public var action: (() -> Void)?
        public var buttonStyle: PrimitiveButtonStyle = .bordered
    }

    public class ToggleButton: Widget {
        public var label = ""
        public var font: Font.Resolved?
        public var toggleHandler: ((Bool) -> Void)?
        public var state = false
    }

    public class ToggleSwitch: Widget {
        public var toggleHandler: ((Bool) -> Void)?
        public var state = false
        /// The `tint` its last update carried. / 上一次更新帶來的 `tint`。
        public var tint: SwiftCrossUI.Color?

        override public var naturalSize: SIMD2<Int> {
            SIMD2(20, 10)
        }
    }

    public class Checkbox: Widget {
        public var toggleHandler: ((Bool) -> Void)?
        public var state = false
        public var tint: SwiftCrossUI.Color?

        override public var naturalSize: SIMD2<Int> {
            SIMD2(10, 10)
        }
    }

    public class Slider: Widget {
        public var value: Double = 0
        public var minimumValue: Double = 0
        public var maximumValue: Double = 100
        public var decimalPlaces = 1
        public var changeHandler: ((Double) -> Void)?
        /// Held so a test can drive an edit, not only a value.
        /// 保留下來，好讓測試能驅動一次「編輯」，而不只是一個數值。
        public var editingChangedHandler: ((Bool) -> Void)?
        public var tint: SwiftCrossUI.Color?

        override public var naturalSize: SIMD2<Int> {
            SIMD2(20, 10)
        }
    }

    /// An indeterminate spinner; records the `tint` its last update carried.
    /// 不確定進度的轉圈；記下上一次更新帶來的 `tint`。
    public class ProgressSpinner: Widget {
        public var tint: SwiftCrossUI.Color?

        override public var naturalSize: SIMD2<Int> {
            SIMD2(16, 16)
        }
    }

    public class TextField: Widget {
        public var isSecure: Bool
        public var value = ""
        public var placeholder = ""
        public var font: Font.Resolved?
        public var changeHandler: ((String) -> Void)?
        public var submitHandler: (() -> Void)?

        init(isSecure: Bool) {
            self.isSecure = isSecure
        }
    }

    public class TextView: Widget {
        public var content: String = ""
        public var font: Font.Resolved?
        public var color = Color.Resolved(red: 0.0, green: 0.0, blue: 0.0)
    }

    public class ImageView: Widget {
        public var rgbaData: [UInt8] = []
        public var pixelWidth = 0
        public var pixelHeight = 0
    }

    public class Table: Widget {
        public var rowCount = 0
        public var columnLabels: [String] = []
        public var cells: [Widget] = []
        public var rowHeights: [Int] = []

        public override func getChildren() -> [Widget] {
            cells
        }
    }

    public class Container: Widget {
        public var children: [(widget: Widget, position: SIMD2<Int>)] = []

        public override func getChildren() -> [Widget] {
            children.map(\.widget)
        }
    }

    public class DropTarget: Widget {
        public var child: Widget
        public var acceptedTypes: [DropType] = []
        public var onHover: ((Bool) -> Void)?
        public var onDrop: (([DropItem]) -> Bool)?

        public init(child: Widget) {
            self.child = child
        }

        public override func getChildren() -> [Widget] {
            [child]
        }

        /// Simulates a drop, so a test can drive the target without a window.
        /// Returns the target's own accept/refuse result, or `false` if none of
        /// the dropped items' types are accepted (the refusal path).
        public func simulateDrop(_ items: [DropItem]) -> Bool {
            let accepts = items.contains { acceptedTypes.contains($0.type) }
            guard accepts, let onDrop else { return false }
            return onDrop(items)
        }
    }

    public class ScrollContainer: Widget {
        public var child: Widget
        public var hasVerticalScrollBar = false
        public var hasHorizontalScrollBar = false
        public var bouncesVertically = false
        public var bouncesHorizontally = false

        /// Recorded, not run. DummyBackend exists to be inspected by tests, so
        /// a handler it stores is a fact a test can assert on; a handler it
        /// dropped would make "refreshable was applied" untestable.
        /// 記錄下來,而不執行。DummyBackend 的存在就是為了讓測試檢視它,因此它所儲存的 handler
        /// 是一項測試可以斷言的事實;而一個被它丟掉的 handler,會讓「refreshable 有被套用」變得
        /// 無法測試。
        public var refreshHandler: (@MainActor @Sendable () -> Void)?

        /// The last `scrollContainer(_:to:anchor:)` this container received.
        /// 這個容器最後一次收到的 `scrollContainer(_:to:anchor:)`。
        public var lastScrollRequest: (child: Widget, anchor: UnitPoint?)?

        public init(child: Widget) {
            self.child = child
        }

        public override func getChildren() -> [Widget] {
            [child]
        }
    }

    public class SelectableListView: Widget {
        public var items: [Widget] = []
        public var rowHeights: [Int] = []
        public var selectionHandler: ((Int) -> Void)?
        public var selectedIndex: Int?

        public override func getChildren() -> [Widget] {
            items
        }
    }

    public class Rectangle: Widget {
        public var color = Color.Resolved(red: 0.0, green: 0.0, blue: 0.0, opacity: 0.0)
    }

    public class SplitView: Widget {
        public var leadingChild: Widget
        public var trailingChild: Widget

        public var sidebarResizeHandler: (() -> Void)?

        private var _sidebarWidth = 100

        public var sidebarWidth: Int {
            get {
                _sidebarWidth
            }
            set {
                var width = newValue
                if let minimumSidebarWidth {
                    width = max(minimumSidebarWidth, width)
                }
                if let maximumSidebarWidth {
                    width = min(maximumSidebarWidth, width)
                }
                width = max(0, min(size.x, width))
                _sidebarWidth = width
            }
        }

        public var minimumSidebarWidth: Int? {
            didSet {
                if let minimumSidebarWidth {
                    sidebarWidth = max(minimumSidebarWidth, sidebarWidth)
                }
            }
        }

        public var maximumSidebarWidth: Int? {
            didSet {
                if let maximumSidebarWidth {
                    sidebarWidth = min(maximumSidebarWidth, sidebarWidth)
                }
            }
        }

        override public var size: SIMD2<Int> {
            didSet {
                if sidebarWidth > size.x {
                    sidebarWidth = size.x
                }
            }
        }

        public init(leadingChild: Widget, trailingChild: Widget) {
            self.leadingChild = leadingChild
            self.trailingChild = trailingChild
        }

        public override func getChildren() -> [Widget] {
            [leadingChild, trailingChild]
        }
    }

    public var defaultTableRowContentHeight = 10
    public var defaultTableCellVerticalPadding = 10
    public var defaultPaddingAmount = 10
    public var scrollBarWidth = 8
    public var requiresToggleSwitchSpacer = false
    public var requiresImageUpdateOnScaleFactorChange = false
    public var deviceClass = DeviceClass.desktop
    public var supportsMultipleWindows = true
    public var supportedPickerStyles: [BackendPickerStyle] = []
    public let canOverrideWindowColorScheme = true
    public let restoresWindowFrames = false

    public var incomingURLHandler: ((URL) -> Void)?
    /// What ``playSensoryFeedback`` was asked for, in order. / 依序記錄要求播放的回饋。
    @_spi(Backends) public var playedSensoryFeedback: [SensoryFeedback] = []
    @_spi(Backends) public var userActivities: [String: UserActivityContent] = [:]
    public var userActivityLog: [String] = []

    /// Location and authentication, set and read by tests. 由測試設定與讀取的位置與驗證。
    @_spi(Backends) public var locationPermission = DevicePermissionStatus.notDetermined
    @_spi(Backends) public var locationPermissionAnswer = DevicePermissionStatus.authorized
    /// The running requests, by the order they started; a stopped one is gone.
    /// 執行中的要求，依啟動順序編號；停止的就不在了。
    @_spi(Backends) public var runningLocationUpdates:
        [Int: (request: LocationRequest, send: @MainActor (LocationEvent) -> Void)] = [:]
    @_spi(Backends) public var startedLocationUpdates = 0
    /// The running motion sensors, as above. 執行中的動作感測器，同上。
    @_spi(Backends) public var runningMotionUpdates:
        [Int: (request: MotionRequest, send: @MainActor (MotionSensorEvent) -> Void)] = [:]
    @_spi(Backends) public var startedMotionUpdates = 0
    /// Thrown instead of starting. 代替啟動而丟出。
    @_spi(Backends) public var motionError: MotionError?
    /// The cameras, as the motion sensors above. 相機，與上面的動作感測器相同。
    @_spi(Backends) public var cameraPermission = DevicePermissionStatus.notDetermined
    @_spi(Backends) public var cameraError: CameraError?
    @_spi(Backends) public var runningCameras:
        [Int: (request: CameraRequest, send: @MainActor (CameraEvent) -> Void)] = [:]
    @_spi(Backends) public var startedCameras = 0
    @_spi(Backends) public var authenticationAnswer:
        Result<Authentication, AuthenticationError>?
    @_spi(Backends) public var cancelledAuthentications = 0
    /// What the share sheet was opened with, in order. / 依序記錄分享表單開啟時帶的內容。
    @_spi(Backends) public var shareRequests: [(request: ShareRequest, hasAnchor: Bool)] = []
    @_spi(Backends) public var photoPickers: [(request: PhotoPickerRequest, finish: @MainActor (Result<[PhotosPickerItem], SystemPickerError>) -> Void)] = []
    @_spi(Backends) public var contactPickers: [(request: ContactPickerRequest, finish: @MainActor (Result<[Contact], SystemPickerError>) -> Void)] = []
    public var appPhase = AppPhase.active
    /// The user's text size, set by tests. / 使用者的文字大小，由測試設定。
    public var textSizeSetting = TextSizeSetting.standard
    /// What notification calls recorded; see DummyBackend+Notifications.swift.
    /// 通知呼叫的紀錄;見 DummyBackend+Notifications.swift。
    public let notificationState = DummyNotificationState()

    /// Where ``originInWindow(ofWidget:)`` starts to search. / ``originInWindow(ofWidget:)`` 開始尋找之處。
    public weak var geometryRoot: Widget?

    public init() {}
}

// Split from the type body only to keep it within SwiftLint's type_body_length.
// 只為了讓型別本體不超過 SwiftLint 的 type_body_length 而拆出。
extension DummyBackend {
    public func runMainLoop(_ callback: @escaping @MainActor () -> Void) {
        callback()
    }

    public func createWindow(withDefaultSize defaultSize: SIMD2<Int>?, id: String) -> Window {
        Window(defaultSize: defaultSize, id: id)
    }

    public func updateWindow(_ window: Window, environment: EnvironmentValues) {
        window.colorScheme = environment.colorScheme
    }

    public func setTitle(ofWindow window: Window, to title: String) {
        window.title = title
    }

    public func setBehaviors(
        ofWindow window: Window,
        closable: Bool,
        minimizable: Bool,
        resizable: Bool
    ) {
        window.closable = closable
        window.minimizable = minimizable
        window.resizable = resizable
    }

    public func setChild(ofWindow window: Window, to child: Widget) {
        window.content = child
    }

    public func size(ofWindow window: Window) -> SIMD2<Int> {
        window.size
    }

    /// `nil`: a dummy window has no screen.
    /// `nil`:dummy 視窗沒有螢幕。
    public func maximumSizeOnScreen(ofWindow window: Window) -> SIMD2<Int>? {
        nil
    }

    public func isWindowProgrammaticallyResizable(_ window: Window) -> Bool {
        true
    }

    public func setSize(ofWindow window: Window, to newSize: SIMD2<Int>) {
        window.size = newSize
    }

    public func setSizeLimits(
        ofWindow window: Window,
        minimum minimumSize: SIMD2<Int>,
        maximum maximumSize: SIMD2<Int>?
    ) {
        window.minimumSize = minimumSize
        window.maximumSize = maximumSize
    }

    public func setResizeHandler(ofWindow window: Window, to action: @escaping (SIMD2<Int>) -> Void)
    {
        window.resizeHandler = action
    }

    public func show(window: Window) {
        window.phase = .active
    }

    public func activate(window: Window) {
        window.phase = .active
    }

    public func close(window: Window) {
        window.closeHandler?()
    }

    public func setCloseHandler(ofWindow window: Window, to action: @escaping () -> Void) {
        window.closeHandler = action
    }

    public nonisolated func runInMainThread(action: @escaping @MainActor () -> Void) {
        DispatchQueue.main.async {
            action()
        }
    }

    public func computeRootEnvironment(defaultEnvironment: EnvironmentValues) -> EnvironmentValues {
        defaultEnvironment
            .with(\.appPhase, appPhase)
            .followingTextSize(of: self)
    }

    public func setRootEnvironmentChangeHandler(
        to action: @escaping @Sendable @MainActor () -> Void
    ) {}

    public func computeWindowEnvironment(window: Window, rootEnvironment: EnvironmentValues)
        -> EnvironmentValues
    {
        rootEnvironment
            .with(\.scenePhase, window.phase)
    }

    public func setWindowEnvironmentChangeHandler(
        of window: Window,
        to action: @escaping @Sendable @MainActor () -> Void
    ) {}

    public func setIncomingURLHandler(to action: @escaping (URL) -> Void) {
        incomingURLHandler = action
    }

    public func show(widget: Widget) {}

    public func tag(widget: Widget, as tag: String) {
        widget.tag = tag
    }

    public func createContainer() -> Widget {
        Container()
    }

    public func removeAllChildren(of container: Widget) {
        (container as! Container).children = []
    }

    public func insert(_ child: Widget, into container: Widget, at index: Int) {
        (container as! Container).children.insert((child, .zero), at: index)
    }

    public func swap(childAt firstIndex: Int, withChildAt secondIndex: Int, in container: Widget) {
        (container as! Container).children.swapAt(firstIndex, secondIndex)
    }

    public func setPosition(ofChildAt index: Int, in container: Widget, to position: SIMD2<Int>) {
        (container as! Container).children[index].position = position
    }

    public func remove(childAt index: Int, from container: Widget) {
        let container = container as! Container
        container.children.remove(at: index)
    }

    public func createColorableRectangle() -> Widget {
        Rectangle()
    }

    public func setColor(ofColorableRectangle widget: Widget, to color: Color.Resolved) {
        (widget as! Rectangle).color = color
    }

    public func createCornerRadiusContainer(wrapping child: Widget) -> Widget {
        child
    }

    public func setCornerRadius(of widget: Widget, to radius: Int) {
        widget.cornerRadius = radius
    }

    public func naturalSize(of widget: Widget) -> SIMD2<Int> {
        widget.naturalSize
    }

    public func setSize(of widget: Widget, to size: SIMD2<Int>) {
        widget.size = size
    }

    public func createDropTarget(wrapping child: Widget) -> Widget {
        DropTarget(child: child)
    }

    public func updateDropTarget(
        _ dropTarget: Widget,
        acceptedTypes: [DropType],
        environment: EnvironmentValues,
        onHover: @escaping (Bool) -> Void,
        onDrop: @escaping ([DropItem]) -> Bool
    ) {
        let dropTarget = dropTarget as! DropTarget
        dropTarget.acceptedTypes = acceptedTypes
        dropTarget.onHover = onHover
        dropTarget.onDrop = onDrop
    }

    public func createScrollContainer(for child: Widget) -> Widget {
        ScrollContainer(child: child)
    }

    public func updateScrollContainer(
        _ scrollView: Widget,
        environment: EnvironmentValues,
        bounceHorizontally: Bool,
        bounceVertically: Bool,
        hasHorizontalScrollBar: Bool,
        hasVerticalScrollBar: Bool
    ) {
        let scrollContainer = scrollView as! ScrollContainer
        scrollContainer.hasVerticalScrollBar = hasVerticalScrollBar
        scrollContainer.hasHorizontalScrollBar = hasHorizontalScrollBar
        scrollContainer.bouncesHorizontally = bounceHorizontally
        scrollContainer.bouncesVertically = bounceVertically
    }

    /// Recorded, not performed. A test can assert that a scroll was asked for
    /// and what it was asked to reach.
    /// 記錄下來,而不執行。測試可以斷言「有人要求過一次捲動」以及「它被要求捲到什麼」。
    public func scrollContainer(
        _ scrollView: Widget,
        to child: Widget,
        anchor: UnitPoint?
    ) {
        (scrollView as! ScrollContainer).lastScrollRequest = (child, anchor)
    }

    public func setRefreshHandler(
        ofScrollContainer scrollView: Widget,
        to handler: (@MainActor @Sendable () -> Void)?
    ) {
        (scrollView as! ScrollContainer).refreshHandler = handler
    }

    public func createSelectableListView() -> Widget {
        SelectableListView()
    }

    public func updateSelectableListView(
        _ selectableListView: Widget,
        environment: EnvironmentValues
    ) {}

    public func baseItemPadding(ofSelectableListView listView: Widget) -> EdgeInsets {
        EdgeInsets(top: 0, bottom: 0, leading: 0, trailing: 0)
    }

    public func minimumRowSize(ofSelectableListView listView: Widget) -> SIMD2<Int> {
        .zero
    }

    public func setItems(
        ofSelectableListView listView: Widget,
        to items: [Widget],
        withRowHeights rowHeights: [Int]
    ) {
        let selectableListView = listView as! SelectableListView
        selectableListView.items = items
        selectableListView.rowHeights = rowHeights
    }

    public func setSelectionHandler(
        forSelectableListView listView: Widget,
        to action: @escaping (Int) -> Void
    ) {
        (listView as! SelectableListView).selectionHandler = action
    }

    public func setSelectedItem(ofSelectableListView listView: Widget, toItemAt index: Int?) {
        (listView as! SelectableListView).selectedIndex = index
    }

    public func createSplitView(leadingChild: Widget, trailingChild: Widget) -> Widget {
        SplitView(
            leadingChild: leadingChild,
            trailingChild: trailingChild
        )
    }

    public func setResizeHandler(ofSplitView splitView: Widget, to action: @escaping () -> Void) {
        (splitView as! SplitView).sidebarResizeHandler = action
    }

    public func sidebarWidth(ofSplitView splitView: Widget) -> Int {
        (splitView as! SplitView).sidebarWidth
    }

    public func setSidebarWidthBounds(
        ofSplitView splitView: Widget,
        minimum minimumWidth: Int,
        maximum maximumWidth: Int
    ) {
        let splitView = splitView as! SplitView
        splitView.minimumSidebarWidth = minimumWidth
        splitView.maximumSidebarWidth = maximumWidth
    }

    public func size(
        of text: String,
        whenDisplayedIn widget: Widget,
        proposedWidth: Int?,
        proposedHeight: Int?,
        environment: EnvironmentValues
    ) -> SIMD2<Int> {
        Self.textSize(
            of: text,
            displayedWith: environment.resolvedFont,
            proposedWidth: proposedWidth,
            proposedHeight: proposedHeight,
            lineLimit: environment.lineLimitSettings
        )
    }

    /// Single source of truth for DummyBackend's character-metric text sizing.
    private nonisolated static func textSize(
        of text: String,
        displayedWith font: Font.Resolved,
        proposedWidth: Int?,
        proposedHeight: Int?,
        lineLimit: LineLimit? = nil,
    ) -> SIMD2<Int> {
        let lineHeight = Int(font.lineHeight)
        let characterHeight = Int(font.pointSize)
        let characterWidth = characterHeight * 2 / 3

        guard let proposedWidth else {
            return SIMD2(
                characterWidth * text.count,
                lineHeight
            )
        }

        let charactersPerLine = max(1, proposedWidth / characterWidth)
        var lineCount = (text.count + charactersPerLine - 1) / charactersPerLine
        if let proposedHeight {
            lineCount = min(max(1, proposedHeight / lineHeight), lineCount)
        }

        if let lineLimit {
            lineCount = min(lineCount, lineLimit.limit)
            if lineLimit.reservesSpace {
                lineCount = max(lineCount, lineLimit.limit)
            }
        }

        return SIMD2(
            characterWidth * min(charactersPerLine, text.count),
            lineHeight * lineCount
        )
    }

    public func createTextView() -> Widget {
        TextView()
    }

    public func updateTextView(
        _ textView: Widget,
        content: String,
        environment: EnvironmentValues
    ) {
        let textView = textView as! TextView
        textView.content = content
        textView.color = environment.suggestedForegroundColor.resolve(in: environment)
        textView.font = environment.resolvedFont
    }

    public func createImageView() -> Widget {
        ImageView()
    }

    public func updateImageView(
        _ imageView: Widget,
        rgbaData: [UInt8],
        width: Int,
        height: Int,
        targetWidth: Int,
        targetHeight: Int,
        dataHasChanged: Bool,
        environment: EnvironmentValues
    ) {
        let imageView = imageView as! ImageView
        imageView.rgbaData = rgbaData
        imageView.pixelWidth = width
        imageView.pixelHeight = height
    }

    public func headerHeight(ofTable table: Widget) -> Int {
        defaultTableRowContentHeight + 2 * defaultTableCellVerticalPadding
    }

    public func createTable() -> Widget {
        Table()
    }

    public func setRowCount(ofTable table: Widget, to rows: Int) {
        (table as! Table).rowCount = rows
    }

    public func setColumnLabels(
        ofTable table: Widget,
        to labels: [String],
        environment: EnvironmentValues
    ) {
        (table as! Table).columnLabels = labels
    }

    public func setCells(
        ofTable table: Widget,
        to cells: [Widget],
        withRowHeights rowHeights: [Int]
    ) {
        let table = table as! Table
        table.cells = cells
        table.rowHeights = rowHeights
    }

    public func createSimpleButton() -> Widget {
        SimpleButton()
    }

    public func updateSimpleButton(
        _ button: Widget,
        label: String,
        environment: EnvironmentValues,
        action: @escaping () -> Void
    ) {
        let button = button as! SimpleButton
        button.label = label
        button.action = action
        button.font = environment.resolvedFont
    }

    public func createButton(wrapping widget: Widget) -> Widget {
        let button = Button()
        button.label = widget

        return button
    }

    public func updateButton(
        _ button: Widget,
        environment: EnvironmentValues,
        action: @escaping () -> Void
    ) {
        let button = button as! Button
        button.buttonStyle = environment.resolvedButtonStyle
        button.action = action
    }

    public func buttonPadding(in environment: EnvironmentValues) -> SIMD2<Int> {
        SIMD2<Int>(0, 0)
    }

    public func defaultButtonStyle() -> PrimitiveButtonStyle {
        .bordered
    }

    public func createToggle() -> Widget {
        ToggleButton()
    }

    public func updateToggle(
        _ toggle: Widget,
        label: String,
        environment: EnvironmentValues,
        onChange: @escaping (Bool) -> Void
    ) {
        let toggle = toggle as! ToggleButton
        toggle.label = label
        toggle.toggleHandler = onChange
        toggle.font = environment.resolvedFont
    }

    public func setState(ofToggle toggle: Widget, to state: Bool) {
        (toggle as! ToggleButton).state = state
    }

    public func createSwitch() -> Widget {
        ToggleSwitch()
    }

    public func updateSwitch(
        _ switchWidget: Widget,
        environment: SwiftCrossUI.EnvironmentValues,
        onChange: @escaping (Bool) -> Void
    ) {
        (switchWidget as! ToggleSwitch).toggleHandler = onChange
        (switchWidget as! ToggleSwitch).tint = environment.tint
    }

    public func setState(ofSwitch switchWidget: Widget, to state: Bool) {
        (switchWidget as! ToggleSwitch).state = state
    }

    public func createCheckbox() -> Widget {
        Checkbox()
    }

    public func updateCheckbox(
        _ checkboxWidget: Widget,
        environment: SwiftCrossUI.EnvironmentValues,
        onChange: @escaping (Bool) -> Void
    ) {
        (checkboxWidget as! Checkbox).toggleHandler = onChange
        (checkboxWidget as! Checkbox).tint = environment.tint
    }

    public func setState(ofCheckbox checkboxWidget: Widget, to state: Bool) {
        (checkboxWidget as! Checkbox).state = state
    }

    public func createSlider() -> Widget {
        Slider()
    }

    public func updateSlider(
        _ slider: Widget,
        minimum: Double,
        maximum: Double,
        decimalPlaces: Int,
        environment: SwiftCrossUI.EnvironmentValues,
        onChange: @escaping (Double) -> Void,
        onEditingChanged: @escaping (Bool) -> Void
    ) {
        let slider = slider as! Slider
        slider.minimumValue = minimum
        slider.maximumValue = maximum
        slider.decimalPlaces = decimalPlaces
        slider.changeHandler = onChange
        // Stored rather than dropped, so a test can drive an edit through this
        // backend the way it drives a value.
        // 選擇存下而非丟棄，好讓測試能以「驅動數值」的同一種方式，透過這個 backend 驅動一次編輯。
        slider.editingChangedHandler = onEditingChanged
        slider.tint = environment.tint
    }

    public func setValue(ofSlider slider: Widget, to value: Double) {
        (slider as! Slider).value = value
    }

    public func createTextField() -> Widget {
        TextField(isSecure: false)
    }

    public func updateTextField(
        _ textField: Widget,
        placeholder: String,
        environment: SwiftCrossUI.EnvironmentValues,
        onChange: @escaping (String) -> Void,
        onSubmit: @escaping () -> Void
    ) {
        let textField = textField as! TextField
        textField.placeholder = placeholder
        textField.font = environment.resolvedFont
        textField.changeHandler = onChange
        textField.submitHandler = onSubmit
    }

    public func setContent(ofTextField textField: Widget, to content: String) {
        (textField as! TextField).value = content
    }

    public func getContent(ofTextField textField: Widget) -> String {
        (textField as! TextField).value
    }

    public func createSecureField() -> Widget {
        TextField(isSecure: true)
    }

    public func updateSecureField(
        _ secureField: Widget,
        placeholder: String,
        environment: SwiftCrossUI.EnvironmentValues,
        onChange: @escaping (String) -> Void,
        onSubmit: @escaping () -> Void
    ) {
        updateTextField(
            secureField,
            placeholder: placeholder,
            environment: environment,
            onChange: onChange,
            onSubmit: onSubmit
        )
    }

    public func setContent(ofSecureField secureField: Widget, to content: String) {
        setContent(ofTextField: secureField, to: content)
    }

    public func getContent(ofSecureField secureField: Widget) -> String {
        getContent(ofTextField: secureField)
    }

    // MARK: - Unimplemented Features
    // FIXME: Implement them so we can test them

    public func createPicker(style: SwiftCrossUI.BackendPickerStyle) -> Widget {
        fatalError("\(Self.self): \(#function) not implemented")
    }

    public func updatePicker(
        _ picker: Widget,
        options: [String],
        environment: SwiftCrossUI.EnvironmentValues,
        onChange: @escaping (Int?) -> Void
    ) {
        fatalError("\(Self.self): \(#function) not implemented")
    }

    public func setSelectedOption(
        ofPicker picker: Widget,
        to selectedOption: Int?
    ) {
        fatalError("\(Self.self): \(#function) not implemented")
    }

    public func createProgressBar() -> Widget {
        fatalError("\(Self.self): \(#function) not implemented")
    }

    public func updateProgressBar(
        _ widget: Widget,
        progressFraction: Double?,
        environment: SwiftCrossUI.EnvironmentValues
    ) {
        fatalError("\(Self.self): \(#function) not implemented")
    }

    public func createProgressSpinner() -> Widget {
        ProgressSpinner()
    }

    public func updateProgressSpinner(
        _ widget: Widget,
        environment: SwiftCrossUI.EnvironmentValues
    ) {
        (widget as! ProgressSpinner).tint = environment.tint
    }

    public func createTextEditor() -> Widget {
        fatalError("\(Self.self): \(#function) not implemented")
    }

    public func updateTextEditor(
        _ textEditor: Widget,
        environment: SwiftCrossUI.EnvironmentValues,
        onChange: @escaping (String) -> Void
    ) {
        fatalError("\(Self.self): \(#function) not implemented")
    }

    public func setContent(ofTextEditor textEditor: Widget, to content: String) {
        fatalError("\(Self.self): \(#function) not implemented")
    }

    public func getContent(ofTextEditor textEditor: Widget) -> String {
        fatalError("\(Self.self): \(#function) not implemented")
    }
}
