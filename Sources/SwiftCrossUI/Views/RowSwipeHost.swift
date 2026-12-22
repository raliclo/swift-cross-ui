/// Moves one ``List`` row sideways and shows its swipe actions beside it, on a
/// backend whose list has no row actions; see
/// ``BackendFeatures/RowSwipeGestures``.
///
/// The widgets nest as target > clip > [row, strip of buttons]. The strip is in
/// the tree only while the row is moved, so a row at rest is exactly the row it
/// would be without swipe actions -- on Android, a focusable button anywhere in
/// a row stops `ListView` from clicking that row.
///
/// 在清單沒有列動作的 backend 上，把一個 ``List`` 列往旁邊移動，並在它旁邊顯示滑動動作;見
/// ``BackendFeatures/RowSwipeGestures``。widget 的巢狀為 target > clip > [列、按鈕條]。按鈕條只在列被移動時才在樹中，
/// 所以靜止的列與沒有滑動動作時完全相同——在 Android 上，列中任何一個可取得焦點的按鈕都會讓 `ListView` 不再點擊該列。
@MainActor
protocol AnyRowSwipeHost: AnyObject {
    var widget: AnyWidget { get }
    /// Whether the row is moved aside. / 該列是否被移開。
    var isOpen: Bool { get }
    /// Called when a drag starts moving the row. / 拖動開始移動該列時呼叫。
    var willOpen: (@MainActor () -> Void)? { get set }
    /// Called when the row is tapped; returns whether that put a row back.
    /// 該列被點擊時呼叫；回傳那是否把某列移回原位。
    var onTap: (@MainActor () -> Bool)? { get set }
    func update(
        groups: [SwipeActionGroup],
        size: SIMD2<Int>,
        rowSize: SIMD2<Int>,
        environment: EnvironmentValues
    )
    /// Moves the row back, in a few steps. / 分幾步把列移回原位。
    func close()
}

@MainActor
final class RowSwipeHost<
    Backend: BaseAppBackend & BackendFeatures.RowSwipeGestures
>: AnyRowSwipeHost {
    /// How much of the row's width a full swipe has to cover.
    /// 「滑到底」必須涵蓋列寬的比例。
    static var fullSwipeFraction: Double { 0.55 }

    private let backend: Backend
    private let target: Backend.Widget
    private let clip: Backend.Widget
    private let row: Backend.Widget

    private var groups: [SwipeActionGroup] = []
    private var size: SIMD2<Int> = .zero
    private var environment: EnvironmentValues

    private var strip: AnyViewGraphNode<SwipeActionStrip>?
    private var stripEdge: HorizontalEdge?
    private var stripNaturalWidth: Double = 0
    /// How far the row is moved: positive reveals the leading actions.
    /// 列被移動的距離:正值露出 leading 側的動作。
    private var offset: Double = 0
    private var offsetAtDragStart: Double = 0
    private(set) var animation: Task<Void, Never>?

    var willOpen: (@MainActor () -> Void)?
    var onTap: (@MainActor () -> Bool)?
    var widget: AnyWidget { AnyWidget(target) }
    var isOpen: Bool { offset != 0 }

    init(row: Backend.Widget, backend: Backend, environment: EnvironmentValues) {
        self.row = row
        self.backend = backend
        self.environment = environment
        clip = backend.createClippedContainer()
        backend.insert(row, into: clip, at: 0)
        backend.setPosition(ofChildAt: 0, in: clip, to: .zero)
        target = backend.createRowSwipeTarget(wrapping: clip)
    }

    func update(
        groups: [SwipeActionGroup],
        size: SIMD2<Int>,
        rowSize: SIMD2<Int>,
        environment: EnvironmentValues
    ) {
        self.groups = groups
        self.size = size
        self.environment = environment
        // The row was sized before it was put in the clip. A widget takes its size from its
        // parent on Android, where that first size was lost and the row stayed 0 by 0:
        // clicks and swipes worked on rows that were blank (CI run 51091498798).
        // 列在放進 clip 之前就已設定尺寸。Android 上的 widget 由 parent 取得尺寸，那第一次設定遺失了，列一直是 0 x 0:
        // 點擊與滑動都有作用，但列是空白的(CI run 51091498798)。
        backend.setSize(of: row, to: rowSize)
        backend.setSize(of: clip, to: size)
        backend.setSize(of: target, to: size)
        backend.updateRowSwipeTarget(
            target,
            environment: environment,
            shouldBegin: { [weak self] distance in self?.begin(distance) ?? false },
            onChange: { [weak self] distance in self?.drag(distance) },
            onEnd: { [weak self] distance, cancelled in
                self?.end(distance, cancelled: cancelled)
            },
            onTap: { [weak self] in self?.onTap?() ?? false }
        )
        guard let stripEdge else { return }
        if configuration(stripEdge) == nil {
            move(to: 0)
        } else {
            stripNaturalWidth = 0
            move(to: offset)
        }
    }

    func close() {
        settle(at: 0)
    }

    private func configuration(_ edge: HorizontalEdge) -> SwipeActionsConfiguration? {
        SwipeActionsConfiguration(groups, edge: edge)
    }

    // MARK: Dragging

    private func begin(_ distance: Double) -> Bool {
        guard environment.isEnabled else { return false }
        // A row already moved aside follows any drag; one at rest only a drag
        // towards actions it has, so the list keeps the others.
        // 已被移開的列跟隨任何拖動；靜止的列只跟隨朝向「它有動作的那一側」的拖動，其餘留給清單。
        guard isOpen || configuration(distance > 0 ? .leading : .trailing) != nil else {
            return false
        }
        animation?.cancel()
        animation = nil
        willOpen?()
        offsetAtDragStart = offset
        return true
    }

    private func drag(_ distance: Double) {
        move(to: clamped(offsetAtDragStart + distance))
    }

    private func end(_ distance: Double, cancelled: Bool) {
        let reached = clamped(offsetAtDragStart + distance)
        guard reached != 0, !cancelled,
            let configuration = configuration(reached > 0 ? .leading : .trailing)
        else {
            settle(at: 0)
            return
        }
        move(to: reached)
        if configuration.allowsFullSwipe,
            abs(reached) > max(Double(size.x) * Self.fullSwipeFraction, stripNaturalWidth)
        {
            perform(configuration.actions[0])
        } else if abs(reached) > stripNaturalWidth / 2 {
            settle(at: reached > 0 ? stripNaturalWidth : -stripNaturalWidth)
        } else {
            settle(at: 0)
        }
    }

    /// Where the row may be: nowhere towards an edge without actions, no further
    /// than its buttons when a full swipe is not allowed, and never past its width.
    /// 列可以在的位置：沒有動作的那一側完全不能去；不允許滑到底時不超過按鈕寬度；任何時候都不超過列寬。
    private func clamped(_ value: Double) -> Double {
        guard value != 0 else { return 0 }
        let edge: HorizontalEdge = value > 0 ? .leading : .trailing
        guard let configuration = configuration(edge) else { return 0 }
        prepareStrip(for: edge, configuration)
        let limit = configuration.allowsFullSwipe ? Double(size.x) : stripNaturalWidth
        return min(max(value, -limit), limit)
    }

    private func perform(_ action: ResolvedSwipeAction) {
        move(to: 0)
        action.perform()
    }

    // MARK: Placing the row and its buttons

    /// Moves to `destination` over about a tenth of a second.
    /// 以約十分之一秒移動到 `destination`。
    private func settle(at destination: Double) {
        animation?.cancel()
        let start = offset
        guard start != destination else {
            move(to: destination)
            return
        }
        let steps = 6
        animation = Task { [weak self] in
            for step in 1...steps {
                try? await Task.sleep(nanoseconds: 16_000_000)
                guard !Task.isCancelled, let self else { return }
                let progress = Double(step) / Double(steps)
                let eased = 1 - (1 - progress) * (1 - progress)
                self.move(
                    to: step == steps ? destination : start + (destination - start) * eased
                )
            }
        }
    }

    private func move(to newOffset: Double) {
        offset = newOffset
        let shift = LayoutSystem.roundSize(abs(newOffset)) * (newOffset < 0 ? -1 : 1)
        backend.setPosition(ofChildAt: 0, in: clip, to: SIMD2(shift, 0))
        guard newOffset != 0 else {
            removeStrip()
            return
        }

        let edge: HorizontalEdge = newOffset > 0 ? .leading : .trailing
        guard let configuration = configuration(edge) else { return }
        prepareStrip(for: edge, configuration)
        guard let strip else { return }
        // At least its natural width, wider when the row is pulled past it.
        // 至少是自然寬度；列被拉得更遠時變寬。
        let width = max(LayoutSystem.roundSize(stripNaturalWidth), abs(shift))
        var view = view(for: edge, configuration)
        view.extraWidth = Double(width) - stripNaturalWidth
        _ = strip.computeLayout(
            with: view,
            proposedSize: ProposedViewSize(Double(width), Double(size.y)),
            environment: environment
        )
        _ = strip.commit()
        backend.setPosition(
            ofChildAt: 1,
            in: clip,
            to: SIMD2(edge == .leading ? shift - width : size.x + shift, 0)
        )
    }

    private func view(
        for edge: HorizontalEdge,
        _ configuration: SwipeActionsConfiguration
    ) -> SwipeActionStrip {
        SwipeActionStrip(
            edge: edge,
            actions: configuration.actions,
            height: Double(size.y),
            choose: { [weak self] action in self?.perform(action) }
        )
    }

    /// Puts the buttons of `edge` in the tree and measures them.
    /// 把 `edge` 的按鈕放進樹中並量測。
    private func prepareStrip(for edge: HorizontalEdge, _ configuration: SwipeActionsConfiguration) {
        if stripEdge != edge {
            removeStrip()
        }
        let view = view(for: edge, configuration)
        if strip == nil {
            let node = AnyViewGraphNode(for: view, backend: backend, environment: environment)
            strip = node
            stripEdge = edge
            stripNaturalWidth = 0
            backend.insert(node.widget.into(), into: clip, at: 1)
        }
        if stripNaturalWidth == 0 {
            stripNaturalWidth =
                strip?.computeLayout(
                    with: view,
                    proposedSize: ProposedViewSize(nil, Double(size.y)),
                    environment: environment
                ).size.width ?? 0
        }
    }

    private func removeStrip() {
        guard strip != nil else { return }
        backend.remove(childAt: 1, from: clip)
        strip = nil
        stripEdge = nil
        stripNaturalWidth = 0
    }
}

/// The buttons beside a moved row: equally tall as the row, the first one at the
/// row's outer edge, where it also takes any extra width.
/// 被移開的列旁邊的按鈕：與列等高，第一個位於列的最外側，多出來的寬度也給它。
struct SwipeActionStrip: View {
    var edge: HorizontalEdge
    var actions: [ResolvedSwipeAction]
    var height: Double
    /// Width beyond what the buttons need, when the row is pulled past them. It goes
    /// to the outermost one, on its outer side, so its label stays by the row.
    /// 列被拉得比按鈕更遠時，超出按鈕所需的寬度。它給最外側的按鈕、加在外側，所以標籤留在列旁邊。
    var extraWidth: Double = 0
    var choose: @MainActor @Sendable (ResolvedSwipeAction) -> Void

    private var indices: [Int] {
        let order = Array(actions.indices)
        return edge == .leading ? order : order.reversed()
    }

    var body: some View {
        HStack(spacing: 0) {
            ForEach(indices, id: \.self) { index in
                button(actions[index], isOutermost: index == 0)
            }
        }
    }

    private func button(_ action: ResolvedSwipeAction, isOutermost: Bool) -> some View {
        Button(action: { choose(action) }) {
            HStack(spacing: 6) {
                if let symbol = action.symbol {
                    Image(.symbol(symbol), resizable: false)
                }
                if !action.title.isEmpty {
                    Text(action.title).lineLimit(1).fixedSize()
                }
            }
            .foregroundColor(.white)
            .padding(.horizontal, 14)
            .frame(minWidth: 64.0, minHeight: height, maxHeight: height)
            .padding(edge == .leading ? .leading : .trailing, isOutermost ? extraWidth : 0)
            .background(Color(action.fill))
        }
        .buttonStyle(.plain)
    }
}
