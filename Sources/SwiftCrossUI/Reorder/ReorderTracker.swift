/// Decides when a press starts to reorder: a mouse once it has moved, a finger once
/// it has been held still, so that a finger that moves at once still scrolls. Shared
/// by the backends that implement ``BackendFeatures/ReorderGestures``, which feed it
/// their pointer events, in the target's own points.
///
/// 決定一次按壓何時開始重新排序：滑鼠在移動之後，手指在按住不動之後，因此立刻移動的手指仍會捲動。由實作
/// ``BackendFeatures/ReorderGestures`` 的 backend 共用，它們以目標自己的點座標把指標事件交給它。
@_spi(Backends)
public final class ReorderTracker {
    public enum Decision {
        /// Not far enough to tell, or a finger that is not held long enough yet.
        /// 還不夠遠而無法判斷，或手指尚未按住夠久。
        case undecided
        /// This event started the drag: take the press from everything else now.
        /// 這個事件開始了拖動：現在就把這次按壓從其他一切手上拿走。
        case claimed
        /// The item is following the pointer. / 項目正跟隨指標。
        case following
        /// Not a reordering drag, until the next press. / 直到下一次按壓之前都不是重新排序的拖動。
        case refused
    }

    /// How far a mouse moves before the item is lifted, and how far a finger may move
    /// and still count as held still, in points.
    /// 滑鼠移動多遠才拿起項目，以及手指最多移動多遠仍算按住不動，單位為點。
    public var threshold: Double
    public var shouldBegin: ((_ location: SIMD2<Double>, _ translation: SIMD2<Double>) -> Bool)?
    public var onMove: ((SIMD2<Double>) -> Void)?
    public var onEnd: ((_ cancelled: Bool) -> Void)?

    private var decision = Decision.refused
    private var start = SIMD2<Double>.zero
    private var last = SIMD2<Double>.zero
    private var needsHold = false

    public init(threshold: Double = 6) {
        self.threshold = threshold
    }

    /// Whether an item is following the pointer. / 是否有項目正跟隨指標。
    public var isFollowing: Bool { decision == .claimed || decision == .following }
    /// Whether a press is down that may still become a drag. / 是否有一次仍可能變成拖動的按壓。
    public var isUndecided: Bool { decision == .undecided }
    /// Where the pointer was last. / 指標最後的位置。
    public var location: SIMD2<Double> { last }

    /// - Parameter needsHold: Whether only ``hold()`` starts the drag, as for a finger.
    ///   是否只有 ``hold()`` 能開始拖動，手指即是如此。
    public func press(at location: SIMD2<Double>, needsHold: Bool) {
        if isFollowing { cancel() }
        decision = .undecided
        start = location
        last = location
        self.needsHold = needsHold
    }

    @discardableResult
    public func move(to location: SIMD2<Double>) -> Decision {
        last = location
        switch decision {
            case .refused:
                break
            case .claimed, .following:
                decision = .following
                onMove?(location)
            case .undecided:
                let translation = location - start
                guard max(abs(translation.x), abs(translation.y)) > threshold else {
                    return .undecided
                }
                guard !needsHold, shouldBegin?(start, translation) == true else {
                    decision = .refused
                    return .refused
                }
                decision = .claimed
                onMove?(location)
        }
        return decision
    }

    /// The finger has been held still long enough. Returns whether an item was lifted.
    /// 手指已按住不動夠久。回傳是否拿起了項目。
    @discardableResult
    public func hold() -> Bool {
        guard decision == .undecided else { return false }
        guard shouldBegin?(start, .zero) == true else {
            decision = .refused
            return false
        }
        decision = .claimed
        onMove?(last)
        return true
    }

    /// The press ended. Returns whether it was a drag, so that nothing else acts on it.
    /// 按壓結束。回傳它是否為拖動，讓其他東西不再對它行動。
    @discardableResult
    public func release() -> Bool {
        let wasFollowing = isFollowing
        decision = .refused
        if wasFollowing { onEnd?(false) }
        return wasFollowing
    }

    /// Escape was pressed, or the platform took the press away.
    /// 按下了 Escape,或平台收走了這次按壓。
    public func cancel() {
        let wasFollowing = isFollowing
        decision = .refused
        if wasFollowing { onEnd?(true) }
    }
}
