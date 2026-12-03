extension View {
    /// Positions this view within an invisible frame having the specified
    /// minimum size constraints.
    ///
    /// - Parameters:
    ///   - width: The frame's exact width. `nil` lets the view choose its own
    ///     width instead.
    ///   - height: The frame's exact height. `nil` lets the view choose its own
    ///     height instead.
    ///   - alignment: How to align the view within its container.
    @available(*, deprecated, renamed: "frame(width:height:alignment:)")
    @_disfavoredOverload
    public func frame(
        width: Int? = nil,
        height: Int? = nil,
        alignment: Alignment = .center
    ) -> some View {
        return frame(
            width: width.map(Double.init),
            height: height.map(Double.init),
            alignment: alignment
        )
    }

    public func frame(
        width: Double? = nil,
        height: Double? = nil,
        alignment: Alignment = .center
    ) -> some View {
        return StrictFrameView(
            self,
            width: width,
            height: height,
            alignment: alignment
        )
    }

    /// Positions this view within an invisible frame having the specified
    /// minimum size constraints.
    ///
    /// - Parameters:
    ///   - minWidth: The frame's minimum width. `nil` means the frame inherits
    ///     the minimum width of its content
    ///   - idealWidth: The frame's ideal width. `nil` lets the frame choose its
    ///     own ideal width instead.
    ///   - maxWidth: The frame's maximum width. `nil` means the frame inherits
    ///     the maximum width of its content
    ///   - minHeight: The frame's minimum height. `nil` means the frame inherits
    ///     the minimum height of its content
    ///   - idealHeight: The frame's ideal height. `nil` lets the frame choose its
    ///     own ideal height instead.
    ///   - maxHeight: The frame's maximum height. `nil` means the frame inherits
    ///     the maximum height of its content
    ///   - alignment: How to align the view within its container.
    @available(
        *,
        deprecated,
        renamed: "frame(minWidth:idealWidth:maxWidth:minHeight:idealHeight:maxHeight:alignment:)"
    )
    @_disfavoredOverload
    public func frame(
        minWidth: Int? = nil,
        idealWidth: Int? = nil,
        maxWidth: Double? = nil,
        minHeight: Int? = nil,
        idealHeight: Int? = nil,
        maxHeight: Double? = nil,
        alignment: Alignment = .center
    ) -> some View {
        return frame(
            minWidth: minWidth.map(Double.init),
            idealWidth: idealWidth.map(Double.init),
            maxWidth: maxWidth,
            minHeight: minHeight.map(Double.init),
            idealHeight: idealHeight.map(Double.init),
            maxHeight: maxHeight,
            alignment: alignment
        )
    }

    public func frame(
        minWidth: Double? = nil,
        idealWidth: Double? = nil,
        maxWidth: Double? = nil,
        minHeight: Double? = nil,
        idealHeight: Double? = nil,
        maxHeight: Double? = nil,
        alignment: Alignment = .center
    ) -> some View {
        return FlexibleFrameView(
            self,
            minWidth: minWidth,
            idealWidth: idealWidth,
            maxWidth: maxWidth,
            minHeight: minHeight,
            idealHeight: idealHeight,
            maxHeight: maxHeight,
            alignment: alignment
        )
    }
}

/// The implementation for the ``View/frame(width:height:)`` view modifier.
struct StrictFrameView<Child: View>: TypeSafeView {
    var body: TupleView1<Child>

    /// The exact width to make the view.
    var width: Double?
    /// The exact height to make the view.
    var height: Double?
    /// The alignment of the child within the frame.
    var alignment: Alignment

    /// Wraps a child view with size constraints.
    init(_ child: Child, width: Double?, height: Double?, alignment: Alignment) {
        body = TupleView1(child)
        self.width = width
        self.height = height
        self.alignment = alignment
    }

    typealias Children = AnimatedLayoutChildren<Child>

    func children<Backend: BaseAppBackend>(
        backend: Backend,
        snapshots: [ViewGraphSnapshotter.NodeSnapshot]?,
        environment: EnvironmentValues
    ) -> Children {
        Children(body.view0, backend: backend, snapshots: snapshots, environment: environment)
    }

    /// This frame with its width and height as they are to be laid out now:
    /// tweening when they change under an animation (see LayoutAnimation.swift).
    /// 此 frame,寬高為現在要排版的值：在動畫中改變時會補間(見 LayoutAnimation.swift)。
    @MainActor
    private func animated(children: Children, environment: EnvironmentValues) -> Self {
        var frame = self
        frame.width = children.animated(width, slot: 0, environment: environment)
        frame.height = children.animated(height, slot: 1, environment: environment)
        return frame
    }

    func asWidget<Backend: BaseAppBackend>(
        _ children: Children,
        backend: Backend
    ) -> Backend.Widget {
        let container = backend.createContainer()
        backend.insert(children.child0.widget.into(), into: container, at: 0)
        return container
    }

    func computeLayout<Backend: BaseAppBackend>(
        _ widget: Backend.Widget,
        children: Children,
        proposedSize: ProposedViewSize,
        environment: EnvironmentValues,
        backend: Backend
    ) -> ViewLayoutResult {
        let frame = animated(children: children, environment: environment)
        let width = frame.width
        let height = frame.height

        let childResult = children.child0.computeLayout(
            with: body.view0,
            proposedSize: ProposedViewSize(
                width ?? proposedSize.width,
                height ?? proposedSize.height
            ),
            environment: environment
        )
        let childSize = childResult.size

        let frameSize = ViewSize(
            width ?? childSize.width,
            height ?? childSize.height
        )

        var result = ViewLayoutResult(size: frameSize, childResults: [childResult])
        let position = alignment.position(ofChild: childSize.vector, in: frameSize.vector)
        result.preferences.contentShape = childResult.preferences.contentShape?.positioned(at: position)
        return result
    }

    func commit<Backend: BaseAppBackend>(
        _ widget: Backend.Widget,
        children: Children,
        layout: ViewLayoutResult,
        environment: EnvironmentValues,
        backend: Backend
    ) {
        let frameSize = layout.size
        let childSize = children.child0.commit().size

        let childPosition = alignment.position(
            ofChild: childSize.vector,
            in: frameSize.vector
        )
        backend.setSize(of: widget, to: frameSize.vector)
        backend.setPosition(ofChildAt: 0, in: widget, to: childPosition)
        LayoutAnimationDiagnostics.record(environment, "frame", size: frameSize)
    }
}

/// The implementation for the ``View/frame(width:height:)`` view modifier.
struct FlexibleFrameView<Child: View>: TypeSafeView {
    var body: TupleView1<Child>

    var minWidth: Double?
    var idealWidth: Double?
    var maxWidth: Double?
    var minHeight: Double?
    var idealHeight: Double?
    var maxHeight: Double?
    /// The alignment of the child within the frame.
    var alignment: Alignment

    /// Wraps a child view with size constraints.
    init(
        _ child: Child,
        minWidth: Double?,
        idealWidth: Double?,
        maxWidth: Double?,
        minHeight: Double?,
        idealHeight: Double?,
        maxHeight: Double?,
        alignment: Alignment
    ) {
        self.body = TupleView1(child)
        self.minWidth = minWidth
        self.minHeight = minHeight
        self.idealWidth = idealWidth
        self.idealHeight = idealHeight
        self.maxWidth = maxWidth
        self.maxHeight = maxHeight
        self.alignment = alignment
    }

    typealias Children = AnimatedLayoutChildren<Child>

    func children<Backend: BaseAppBackend>(
        backend: Backend,
        snapshots: [ViewGraphSnapshotter.NodeSnapshot]?,
        environment: EnvironmentValues
    ) -> Children {
        Children(body.view0, backend: backend, snapshots: snapshots, environment: environment)
    }

    /// This frame with its bounds as they are to be laid out now: tweening when
    /// they change under an animation (see LayoutAnimation.swift).
    /// 此 frame,邊界為現在要排版的值：在動畫中改變時會補間(見 LayoutAnimation.swift)。
    @MainActor
    private func animated(children: Children, environment: EnvironmentValues) -> Self {
        var frame = self
        frame.minWidth = children.animated(minWidth, slot: 0, environment: environment)
        frame.idealWidth = children.animated(idealWidth, slot: 1, environment: environment)
        frame.maxWidth = children.animated(maxWidth, slot: 2, environment: environment)
        frame.minHeight = children.animated(minHeight, slot: 3, environment: environment)
        frame.idealHeight = children.animated(idealHeight, slot: 4, environment: environment)
        frame.maxHeight = children.animated(maxHeight, slot: 5, environment: environment)
        return frame
    }

    func asWidget<Backend: BaseAppBackend>(
        _ children: Children,
        backend: Backend
    ) -> Backend.Widget {
        let container = backend.createContainer()
        backend.insert(children.child0.widget.into(), into: container, at: 0)
        return container
    }

    func clampHeight(_ height: Double) -> Double {
        LayoutSystem.clamp(
            height,
            minimum: minHeight,
            maximum: maxHeight
        )
    }

    func clampWidth(_ width: Double) -> Double {
        LayoutSystem.clamp(
            width,
            minimum: minWidth,
            maximum: maxWidth
        )
    }

    /// One axis of a flexible frame: `child`, capped at `proposed`, lifted to
    /// at least `minimum`; then grown toward `proposed` but not past
    /// `maximum`. A `nil` proposal counts as `child`. See `layoutFrame`.
    /// 彈性 frame 的一軸:`child` 以 `proposed` 為上限、抬升到至少 `minimum`;再往 `proposed` 擴展，但不超過
    /// `maximum`。`nil` 提議視為 `child`。見 `layoutFrame`。
    static func boundedLength(
        _ child: Double, proposed: Double?, minimum: Double?, maximum: Double?
    ) -> Double {
        let proposed = proposed ?? child
        var length = child
        if let minimum {
            length = max(minimum, min(length, proposed))
        }
        if let maximum {
            length = min(maximum, max(length, proposed))
        }
        return length
    }

    func computeLayout<Backend: BaseAppBackend>(
        _ widget: Backend.Widget,
        children: Children,
        proposedSize: ProposedViewSize,
        environment: EnvironmentValues,
        backend: Backend
    ) -> ViewLayoutResult {
        animated(children: children, environment: environment)
            .layoutFrame(children: children, proposedSize: proposedSize, environment: environment)
    }

    @MainActor
    private func layoutFrame(
        children: Children,
        proposedSize: ProposedViewSize,
        environment: EnvironmentValues
    ) -> ViewLayoutResult {
        var proposedFrameSize = proposedSize

        if let proposedWidth = proposedSize.width {
            proposedFrameSize.width = clampWidth(proposedWidth)
        }

        if let proposedHeight = proposedSize.height {
            proposedFrameSize.height = clampHeight(proposedHeight)
        }

        if let idealWidth, proposedSize.width == nil {
            proposedFrameSize.width = idealWidth
        }

        if let idealHeight, proposedSize.height == nil {
            proposedFrameSize.height = idealHeight
        }

        let childResult = children.child0.computeLayout(
            with: body.view0,
            proposedSize: proposedFrameSize,
            environment: environment
        )
        let childSize = childResult.size

        // Each axis that has a bound is sized as SwiftUI sizes it: the
        // minimum takes the child's length, capped at the proposal, and lifts
        // it to at least itself; the maximum then grows that length toward the
        // proposal, but no further than itself. So `maxWidth: 200` proposed
        // 300 is 200 wide whatever the child takes, `maxWidth: .infinity`
        // fills the proposal, and `minWidth: 100` around a 40-point child is
        // 100. An unspecified proposal stands in as the child's own length,
        // so the frame then just clamps the child. An axis with no bound is
        // the child's length.
        //
        // 有界限的每一軸都以 SwiftUI 的方式決定尺寸:minimum 取子元件的長度、以提議為上限，再抬升到至少它自己;
        // maximum 再把那個長度往提議擴展，但不超過它自己。因此 `maxWidth: 200` 被提議 300 時寬 200,不論
        // 子元件取多少;`maxWidth: .infinity` 填滿提議;包住 40 點子元件的 `minWidth: 100` 是 100。未指定的
        // 提議以子元件自己的長度代替，此時 frame 只是夾制子元件。沒有界限的軸就是子元件的長度。
        let frameSize = ViewSize(
            Self.boundedLength(
                childSize.width, proposed: proposedSize.width,
                minimum: minWidth, maximum: maxWidth
            ),
            Self.boundedLength(
                childSize.height, proposed: proposedSize.height,
                minimum: minHeight, maximum: maxHeight
            )
        )

        var result = ViewLayoutResult(size: frameSize, childResults: [childResult])
        let position = alignment.position(ofChild: childSize.vector, in: frameSize.vector)
        result.preferences.contentShape = childResult.preferences.contentShape?.positioned(at: position)
        return result
    }

    func commit<Backend: BaseAppBackend>(
        _ widget: Backend.Widget,
        children: Children,
        layout: ViewLayoutResult,
        environment: EnvironmentValues,
        backend: Backend
    ) {
        animated(children: children, environment: environment).commitFrame(
            widget, children: children, layout: layout, environment: environment, backend: backend
        )
    }

    @MainActor
    private func commitFrame<Backend: BaseAppBackend>(
        _ widget: Backend.Widget,
        children: Children,
        layout: ViewLayoutResult,
        environment: EnvironmentValues,
        backend: Backend
    ) {
        let frameSize = layout.size

        // If the child view has at least one unspecified axis which this frame
        // is constraining with a minimum or maximum, then compute its
        // layout again with the clamped frame size. This allows the view to
        // fill the space that the frame is going to take up anyway. E.g. consider,
        //
        // ScrollView {
        //     Color.blue
        //         .frame(minHeight: 100)
        // }
        //
        // Without this second layout computation, the blue rectangle would
        // take on its ideal size of 10 within a frame of height 100, instead
        // of using up the min height of the frame as developers may expect.
        //
        // This doesn't apply to unconstrained axes which we have a corresponding
        // ideal length for.
        let widthConstrained = minWidth != nil || maxWidth != nil
        let heightConstrained = minHeight != nil || maxHeight != nil
        let proposedFrameSize = children.child0.lastProposedSize
        if (proposedFrameSize.width == nil && widthConstrained)
            || (proposedFrameSize.height == nil && heightConstrained)
        {
            _ = children.child0.computeLayout(
                with: nil,
                proposedSize: ProposedViewSize(frameSize),
                environment: environment
            )
        }

        let childSize = children.child0.commit().size

        let childPosition = alignment.position(
            ofChild: childSize.vector,
            in: frameSize.vector
        )
        backend.setSize(of: widget, to: frameSize.vector)
        backend.setPosition(ofChildAt: 0, in: widget, to: childPosition)
        LayoutAnimationDiagnostics.record(environment, "frame", size: frameSize)
    }
}
