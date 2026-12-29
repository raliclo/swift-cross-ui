/// The widgets around a reorder container's content: a gesture target holding the
/// content and, during a drag, the lifted item's picture on top of it.
///
/// The picture is what the item last drew, so the item itself stays in the view graph
/// with its state and nothing in it runs twice.
///
/// 重新排序容器內容外圍的 widget:一個手勢目標，內含該內容，並在拖動期間於其上方放置被拿起項目的圖像。圖像就是項目上次畫出的樣子，所以項目
/// 本身連同狀態仍留在 view graph 中，其中沒有任何東西會執行兩次。
@MainActor
final class ReorderHost<
    Backend: BaseAppBackend & BackendFeatures.ReorderGestures
>: AnyReorderHost {
    private let backend: Backend
    private let stack: Backend.Widget
    let target: Backend.Widget
    private var picture: Backend.Widget?
    private var pictureSize = SIMD2<Double>.zero
    private var size = SIMD2<Double>.zero
    private var environment: EnvironmentValues?

    init(content: Backend.Widget, backend: Backend) {
        self.backend = backend
        stack = backend.createContainer()
        backend.insert(content, into: stack, at: 0)
        backend.setPosition(ofChildAt: 0, in: stack, to: .zero)
        target = backend.createReorderTarget(wrapping: stack)
    }

    func update(size: SIMD2<Int>, environment: EnvironmentValues, controller: ReorderController) {
        self.size = SIMD2(Double(size.x), Double(size.y))
        self.environment = environment
        controller.host = self
        backend.setSize(of: stack, to: size)
        backend.setSize(of: target, to: size)
        backend.updateReorderTarget(
            target,
            environment: environment,
            shouldBegin: { [weak controller] location, translation in
                controller?.begin(at: location, translation: translation) ?? false
            },
            onMove: { [weak controller] location in controller?.move(to: location) },
            onEnd: { [weak controller] cancelled in controller?.end(cancelled: cancelled) }
        )
    }

    var originInWindow: SIMD2<Double>? {
        ReorderBackend.origin(of: target, backend: backend)
    }

    func showPicture(_ snapshot: WidgetSnapshot?, size: SIMD2<Int>, at position: SIMD2<Double>) {
        hidePicture()
        guard let snapshot, let environment else {
            logger.warnOnce("\(type(of: backend)) could not read the pixels of a dragged item; only the gap shows it")
            return
        }
        let picture = backend.createImageView()
        backend.insert(picture, into: stack, at: 1)
        backend.show(widget: picture)
        backend.setSize(of: picture, to: size)
        backend.updateImageView(
            picture,
            rgbaData: ImagePixels.straight(snapshot.rgbaData),
            width: snapshot.width,
            height: snapshot.height,
            targetWidth: size.x,
            targetHeight: size.y,
            dataHasChanged: true,
            environment: environment
        )
        func letPressesThrough<B: BackendFeatures.HitTesting>(_ backend: B) {
            backend.setHitTesting(of: picture as! B.Widget, to: false)
        }
        if let backend = backend as? any BackendFeatures.HitTesting { letPressesThrough(backend) }
        self.picture = picture
        pictureSize = SIMD2(Double(size.x), Double(size.y))
        movePicture(to: position)
    }

    /// Kept inside the container: outside it, GTK would grow the container around the picture,
    /// and a scroll view with it, and other toolkits would clip it.
    /// 圖像留在容器之內：在容器之外,GTK 會讓容器(連同捲動視圖)為了圖像而變大，其他工具組則會裁切它。
    func movePicture(to position: SIMD2<Double>) {
        guard picture != nil else { return }
        let furthest = SIMD2(max(0, size.x - pictureSize.x), max(0, size.y - pictureSize.y))
        backend.setPosition(
            ofChildAt: 1,
            in: stack,
            to: SIMD2(
                Int(min(max(0, position.x), furthest.x).rounded()),
                Int(min(max(0, position.y), furthest.y).rounded())
            )
        )
    }

    func hidePicture() {
        guard picture != nil else { return }
        backend.remove(childAt: 1, from: stack)
        picture = nil
    }

    func scroll(at location: SIMD2<Double>) -> SIMD2<Double>? {
        backend.scrollForReordering(in: target, at: location)
    }
}

/// What reordering asks of a backend beyond ``BackendFeatures/ReorderGestures``.
/// 除了 ``BackendFeatures/ReorderGestures`` 之外，重新排序向 backend 要求的東西。
@MainActor
enum ReorderBackend {
    static func origin<Backend: BaseAppBackend>(
        of widget: Backend.Widget, backend: Backend
    ) -> SIMD2<Double>? {
        func ask<B: BackendFeatures.WidgetGeometry>(_ backend: B) -> SIMD2<Int>? {
            backend.originInWindow(ofWidget: widget as! B.Widget)
        }
        guard let backend = backend as? any BackendFeatures.WidgetGeometry else { return nil }
        return ask(backend).map { SIMD2(Double($0.x), Double($0.y)) }
    }

    static func snapshot<Backend: BaseAppBackend>(
        of widget: Backend.Widget, backend: Backend
    ) -> WidgetSnapshot? {
        func ask<B: BackendFeatures.WidgetSnapshots>(_ backend: B) -> WidgetSnapshot? {
            backend.snapshotWidget(widget as! B.Widget)
        }
        guard let backend = backend as? any BackendFeatures.WidgetSnapshots else { return nil }
        return ask(backend)
    }
}

extension ImagePixels {
    /// The reverse of ``premultiplied(_:)``: a widget's pixels are read back
    /// premultiplied, and an image view takes them straight.
    /// ``premultiplied(_:)`` 的反向:widget 的像素讀回時是預乘的，而影像 view 接受未預乘的。
    static func straight(_ rgba: [UInt8]) -> [UInt8] {
        var result = rgba
        result.withUnsafeMutableBufferPointer { pixels in
            for alphaIndex in stride(from: 3, to: pixels.count, by: 4) {
                let alpha = UInt32(pixels[alphaIndex])
                guard alpha != 0, alpha != 255 else { continue }
                for channel in (alphaIndex - 3)..<alphaIndex {
                    pixels[channel] = UInt8(min(255, (UInt32(pixels[channel]) * 255 + alpha / 2) / alpha))
                }
            }
        }
        return result
    }
}
