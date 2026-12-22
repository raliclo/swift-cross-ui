/// Decides whose a press on a list row is: the row's, when it moves further
/// sideways than up or down, else the list's. Shared by the backends that
/// implement ``BackendFeatures/RowSwipeGestures``, which feed it their pointer
/// events and act on what it answers.
///
/// 決定清單列上的一次按壓歸誰：橫向移動得比縱向遠時歸該列，否則歸清單。由實作 ``BackendFeatures/RowSwipeGestures`` 的
/// backend 共用，它們把指標事件交給它，並依它的回答行動。
@_spi(Backends)
@MainActor
public final class RowSwipeTracker {
    public enum Decision {
        /// Not far enough to tell. / 還不夠遠，無法判斷。
        case undecided
        /// This movement made the drag the row's: take it from the list now.
        /// 這次移動讓拖動歸該列所有：現在就從清單手上拿走它。
        case claimed
        /// The row is following the pointer. / 該列正跟隨指標。
        case following
        /// The list's, until the next press. / 歸清單，直到下一次按壓。
        case refused
    }

    /// How far the pointer moves before the drag is anyone's, in points.
    /// 指標移動多遠(點)之後才決定拖動歸誰。
    public var threshold: Double
    public var shouldBegin: (@MainActor (Double) -> Bool)?
    public var onChange: (@MainActor (Double) -> Void)?
    public var onEnd: (@MainActor (Double, Bool) -> Void)?
    public var onTap: (@MainActor () -> Bool)?

    private var decision = Decision.refused
    private var distance = 0.0

    public init(threshold: Double = 8) {
        self.threshold = threshold
    }

    /// Whether the row is following the pointer. / 該列是否正跟隨指標。
    public var isFollowing: Bool {
        decision == .claimed || decision == .following
    }

    public func press() {
        decision = .undecided
        distance = 0
    }

    /// - Parameters: The distance from the press, in points. / 與按下處的距離，單位為點。
    @discardableResult
    public func move(dx: Double, dy: Double) -> Decision {
        switch decision {
            case .refused:
                break
            case .claimed, .following:
                decision = .following
                distance = dx
                onChange?(dx)
            case .undecided:
                guard max(abs(dx), abs(dy)) > threshold else { return .undecided }
                decision = abs(dx) > abs(dy) && shouldBegin?(dx) == true ? .claimed : .refused
                if decision == .claimed {
                    distance = dx
                    onChange?(dx)
                }
        }
        return decision
    }

    /// The press ended. Returns whether it was used -- as a drag, or as a tap that
    /// put a moved row back -- so that the list must not act on it as well.
    /// 按壓結束。回傳它是否已被使用——作為拖動，或作為把某列移回原位的點擊——此時清單不可再對它行動。
    @discardableResult
    public func release() -> Bool {
        defer { decision = .refused }
        switch decision {
            case .refused:
                return false
            case .undecided:
                return onTap?() ?? false
            case .claimed, .following:
                onEnd?(distance, false)
                return true
        }
    }

    /// The platform took the press away. / 平台收走了這次按壓。
    public func cancel() {
        if isFollowing { onEnd?(distance, true) }
        decision = .refused
    }
}
