/// Whether a part of the view graph is on screen, for a container that keeps the
/// nodes of what it is not showing: ``TabView`` keeps every tab that was opened.
///
/// `onAppear` and `onDisappear` used to follow a node's life alone, which is the
/// same thing as long as leaving the screen ends the node. A kept page leaves
/// and comes back with its node, so those modifiers also listen here. Outside
/// such a container the environment holds none and nothing changes.
///
/// view graph 的某一部分是否在畫面上，供會保留「目前沒有顯示的內容」之節點的容器使用:``TabView`` 會保留每個開啟過的分頁。
/// `onAppear` 與 `onDisappear` 原本只跟著節點的生命；只要離開畫面就等於節點結束，兩者便是同一件事。被保留的頁面離開又回來時節點不變，
/// 所以這些 modifier 也要聽這裡。不在這類容器裡時，環境中沒有它，行為不變。
@MainActor
final class ViewAppearance {
    /// Something that wants to know, held weakly: it lives as long as its node.
    /// 想知道變化的對象，以弱參照持有：它與其節點同壽命。
    @MainActor
    protocol Observer: AnyObject {
        func appearanceChanged(isVisible: Bool)
    }

    private struct WeakObserver {
        weak var value: (any Observer)?
    }

    /// Whether the container shows this part, whatever its own container does.
    /// 容器是否顯示這一部分，不論容器自己是否在畫面上。
    private(set) var isShown = true
    private let parent: ViewAppearance?
    private var observers: [WeakObserver] = []
    /// On screen: shown here and in every container around it.
    /// 在畫面上：在此處以及外圍每一層容器中都有顯示。
    private(set) var isVisible: Bool

    init(inside parent: ViewAppearance?) {
        self.parent = parent
        isVisible = parent?.isVisible ?? true
        parent?.add(self)
    }

    func add(_ observer: any Observer) {
        observers.removeAll { $0.value == nil }
        observers.append(WeakObserver(value: observer))
    }

    func setShown(_ isShown: Bool) {
        self.isShown = isShown
        update()
    }

    private func update() {
        let isVisible = isShown && (parent?.isVisible ?? true)
        guard isVisible != self.isVisible else { return }
        self.isVisible = isVisible
        for observer in observers {
            observer.value?.appearanceChanged(isVisible: isVisible)
        }
    }
}

extension ViewAppearance: ViewAppearance.Observer {
    func appearanceChanged(isVisible: Bool) {
        update()
    }
}

extension EnvironmentValues {
    /// The kept page this view is in, if any. 此 view 所在的「被保留的頁面」(若有)。
    @Entry var viewAppearance: ViewAppearance? = nil
}
