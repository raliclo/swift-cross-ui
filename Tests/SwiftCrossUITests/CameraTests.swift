@_spi(Backends) import DummyBackend
import Foundation
import ImageFormats
@testable @_spi(Backends) import SwiftCrossUI
@testable import SwiftCrossUICamera
import Testing

#if canImport(CoreVideo)
    import CoreVideo
#endif

// The camera above the backend: started and stopped with its view, one event stream for each start, and a photo
// that is not mirrored.
// Serialized: CameraServices is one per app.
// backend 之上的相機：隨 view 啟動與停止、每次啟動各有自己的事件，以及不鏡像的照片。依序執行:CameraServices 每個 app 只有一份。
@MainActor
@Suite("Camera", .serialized)
struct CameraTests {
    func backend() -> DummyBackend {
        let backend = DummyBackend()
        CameraServices.install(backend)
        CameraServices.activity = CameraServices.Activity()
        return backend
    }

    func wait(_ condition: @MainActor () -> Bool) async {
        for _ in 0..<200 where !condition() {
            try? await Task.sleep(nanoseconds: 10_000_000)
        }
    }

    /// 2x1: red, then blue. 2x1:先紅後藍。
    func frame(isMirrored: Bool = false, name: String = "test") -> CameraFrame {
        CameraFrame(
            info: CameraInfo(name: name, position: .front, width: 2, height: 1, isMirrored: isMirrored),
            pixels: [0, 0, 255, 255, 255, 0, 0, 255])
    }

    func environment(_ backend: DummyBackend) -> EnvironmentValues {
        EnvironmentValues(backend: backend)
            .with(\.window, backend.createWindow(withDefaultSize: nil, id: "window"))
    }

    @Test("A preview starts its camera, shows its pictures, and stops it when the view goes away")
    func preview() async throws {
        let backend = backend()
        var phases: [CameraPhase] = []
        let session = CameraSession(position: .front, isMirrored: false)
        var node: ViewGraphNode<CameraPreview, DummyBackend>? = ViewGraphNode(
            for: CameraPreview(session: session, contentMode: .fill) { phases.append($0) },
            backend: backend, environment: environment(backend))
        _ = node?.computeLayout(
            proposedSize: ProposedViewSize(320, 180), environment: environment(backend))
        _ = node?.commit()
        await wait { !backend.runningCameras.isEmpty }
        let camera = try #require(backend.runningCameras[0])
        #expect(camera.request == CameraRequest(position: .front, isMirrored: false))
        camera.send(.frame(frame()))
        camera.send(.frame(frame()))
        #expect(phases == [.starting, .running(frame().info)])
        node = nil
        await wait { backend.runningCameras.isEmpty }
        #expect(CameraServices.activity == .init(started: 1, stopped: 1, eventsAfterStop: 0))
        camera.send(.frame(frame()))
        #expect(CameraServices.activity.eventsAfterStop == 1)
        #expect(phases.count == 2)
    }

    /// Keeps the phase in its own state, which updates the preview's parent each time.
    /// 把階段放在自己的 state 裡，每次都會更新預覽的上層。
    struct PhaseView: View {
        @State var phase = CameraPhase.starting

        var body: some View {
            VStack {
                Text("\(phase)")
                CameraPreview { phase = $0 }.frame(width: 160, height: 90)
            }
        }
    }

    @Test("Showing the phase does not start the camera again")
    func phaseInState() async throws {
        let backend = backend()
        let environment = environment(backend)
        let graph = ViewGraph(for: PhaseView(), backend: backend, environment: environment)
        _ = graph.computeLayout(proposedSize: ProposedViewSize(400, 300), environment: environment)
        graph.commit()
        await wait { !backend.runningCameras.isEmpty }
        backend.runningCameras.first?.value.send(.frame(frame()))
        try await Task.sleep(nanoseconds: 300_000_000)
        #expect(backend.startedCameras == 1)
        #expect(backend.runningCameras.count == 1)
    }

    @Test("Pictures reach the backend's view, and those of an earlier camera do not")
    func pictures() throws {
        let backend = backend()
        let camera = RunningCamera()
        let widget = try #require(camera.makeWidget(backend) as? DummyBackend.CameraFrameWidget)
        camera.update(widget, .fill)
        #expect(widget.contentMode == .fill)
        camera.start(CameraSession(), on: backend) { _ in }
        let first = try #require(backend.runningCameras[0])
        camera.start(CameraSession(position: .front), on: backend) { _ in }
        #expect(backend.runningCameras.keys.sorted() == [1])
        first.send(.frame(frame(name: "old")))
        backend.runningCameras[1]?.send(.frame(frame(name: "new")))
        #expect(widget.frames.map(\.info.name) == ["new"])
        camera.stop()
        #expect(CameraServices.activity == .init(started: 2, stopped: 2, eventsAfterStop: 1))
    }

    @Test("A camera that fails is stopped, once, and says why")
    func failure() throws {
        let backend = backend()
        let report = DeviceServiceReport(service: "test", call: "devices", answer: "0")
        let camera = RunningCamera()
        var phases: [CameraPhase] = []
        backend.cameraError = .unavailable(report)
        camera.start(CameraSession(), on: backend) { phases.append($0) }
        #expect(phases == [.failed(.unavailable(report))])
        backend.cameraError = nil
        camera.start(CameraSession(), on: backend) { phases.append($0) }
        backend.runningCameras[0]?.send(.failed(.failed(report)))
        #expect(phases.last == .failed(.failed(report)))
        #expect(backend.runningCameras.isEmpty)
        #expect(CameraServices.activity == .init(started: 2, stopped: 2, eventsAfterStop: 0))
    }

    @Test("A photo is the picture that was shown, in RGB, without the mirroring")
    func photo() async throws {
        let backend = backend()
        let camera = RunningCamera()
        camera.start(CameraSession(), on: backend) { _ in }
        await #expect(throws: CameraError.self) { try await camera.takePhoto() }
        for isMirrored in [false, true] {
            backend.runningCameras[0]?.send(.frame(frame(isMirrored: isMirrored)))
            let photo = try await camera.takePhoto()
            #expect(photo.mimeType == "image/png")
            let image = try ImageFormats.Image<RGBA>.load(from: Array(Data(contentsOf: photo.url)))
            #expect((image.width, image.height) == (2, 1))
            let (red, blue): ([UInt8], [UInt8]) = ([255, 0, 0, 255], [0, 0, 255, 255])
            #expect(image.bytes == (isMirrored ? blue + red : red + blue))
            try FileManager.default.removeItem(at: photo.url)
        }
        camera.stop()
    }

    #if !os(iOS)
        @Test("captureMedia on a machine without a camera throws what the camera said")
        func captureWithoutCamera() async {
            let backend = backend()
            let error = CameraError.unavailable(
                DeviceServiceReport(service: "test", call: "devices", answer: "0"))
            backend.cameraError = error
            await #expect(throws: error) { _ = try await environment(backend).captureMedia() }
            #expect(CameraServices.activity == .init(started: 1, stopped: 1, eventsAfterStop: 0))
        }

        @Test("captureMedia closes when its task is cancelled, and returns nothing")
        func cancelCapture() async throws {
            let backend = backend()
            let task = Task { @MainActor in try await environment(backend).captureMedia() }
            await wait { !backend.runningCameras.isEmpty }
            #expect(backend.runningCameras.count == 1)
            task.cancel()
            #expect(try await task.value == nil)
            #expect(backend.runningCameras.isEmpty)
        }
    #endif

    #if os(macOS)
        @Test("A picture of AVFoundation loses the padding at the end of its rows")
        func padding() throws {
            var buffer: CVPixelBuffer?
            CVPixelBufferCreate(
                nil, 3, 2, kCVPixelFormatType_32BGRA,
                [kCVPixelBufferBytesPerRowAlignmentKey: 64] as CFDictionary, &buffer)
            let picture = try #require(buffer)
            CVPixelBufferLockBaseAddress(picture, [])
            let stride = CVPixelBufferGetBytesPerRow(picture)
            #expect(stride > 12)
            let bytes = CVPixelBufferGetBaseAddress(picture)!.assumingMemoryBound(to: UInt8.self)
            for index in 0..<stride * 2 { bytes[index] = 99 }
            for index in 0..<24 { bytes[index / 12 * stride + index % 12] = UInt8(index) }
            CVPixelBufferUnlockBaseAddress(picture, [])
            let frame = FrameReceiver.frame(picture, name: "test", position: .back, isMirrored: false)
            #expect(frame?.pixels == (0..<24).map { UInt8($0) })
        }

        // CI's virtual Macs have none; a Mac with a camera is not opened by a test.
        // CI 的虛擬 Mac 沒有相機；測試不會開啟有相機的 Mac 的相機。
        @Test("A Mac without a camera says so before anything is asked", .enabled(if: AppleCamera.device(.back) == nil))
        func macWithoutCamera() {
            var events: [CameraEvent] = []
            let camera = AppleCamera(CameraRequest(position: .back, isMirrored: nil), sendsFrames: true) {
                events.append($0)
            }
            #expect(camera == nil)
            guard case .failed(.unavailable(let report)) = events.first else {
                Issue.record("\(events)")
                return
            }
            #expect(report.answer == "0 devices")
        }
    #endif
}
