import Foundation
import Logging
@_spi(Backends) import SwiftCrossUI

let motionLogger = Logger(label: "SwiftCrossUIMotion")

/// A motion sensor, and what one reading of it is.
/// 一種動作感測器，以及它的一筆讀數是什麼。
public struct MotionSensor<Reading: Sendable>: Sendable {
    let kind: MotionSensorKind
    let reading: @Sendable (MotionSensorEvent) -> Reading?
}

extension MotionSensor where Reading == MotionReading {
    /// m/s², with gravity: (0, 0, 9.81) flat on a table, screen up.
    /// m/s²,含重力：平放桌上、螢幕朝上時為 (0, 0, 9.81)。
    public static var accelerometer: MotionSensor { vector(.accelerometer) }
    /// rad/s; positive is counter-clockwise seen from the end of the axis.
    /// rad/s;從軸的末端看去，逆時針為正。
    public static var gyroscope: MotionSensor { vector(.gyroscope) }
    /// µT. Of the Earth and of everything near the sensor, the device included.
    /// µT。包括地球以及感測器附近的一切，也包括裝置本身。
    public static var magnetometer: MotionSensor { vector(.magnetometer) }

    private static func vector(_ kind: MotionSensorKind) -> MotionSensor {
        MotionSensor(kind: kind) { event in
            if case .reading(let reading) = event { reading } else { nil }
        }
    }
}

extension MotionSensor where Reading == DeviceMotion {
    /// The attitude, and the acceleration split into gravity and the rest. Needs
    /// an accelerometer and a gyroscope.
    /// 姿態，以及分成重力與其餘部分的加速度。需要加速度計與陀螺儀。
    public static var deviceMotion: MotionSensor {
        MotionSensor(kind: .deviceMotion) { event in
            if case .deviceMotion(let motion) = event { motion } else { nil }
        }
    }
}

/// How the device moves, as it moves: an `AsyncSequence`.
///
/// ```swift
/// import SwiftCrossUIMotion
///
/// for try await motion in MotionUpdates(.deviceMotion, interval: 0.02) {
///     tilt = motion.gravity
/// }
/// ```
///
/// Units are m/s², rad/s and µT, along the device's axes, on every operating
/// system: x to the right, y up, z out of the screen with the device in its
/// natural orientation, whichever way the picture is turned.
///
/// The sensor runs while the sequence is being iterated, and stops when the loop
/// ends or its task is cancelled, as a `.task` is when its view goes away. On
/// Android and iOS nothing is read in the background, and the sequence goes on
/// when the app comes back. It throws ``MotionError``: `.unavailable` where the
/// device has no such sensor, `.notAuthorized` where the app may not read it.
///
/// | OS | Sensors |
/// | --- | --- |
/// | iOS | `CMMotionManager` |
/// | Android | `ASensorManager` (NDK) |
/// | Windows (WinUI and GTK) | `Windows.Devices.Sensors` |
/// | Linux (GTK) | the kernel's IIO devices |
/// | macOS (AppKit and GTK) | a MacBook's sensor processor; a desktop Mac has none |
///
/// 裝置的動作，以 `AsyncSequence` 呈現。單位在每個作業系統上都是 m/s²、rad/s 與 µT,沿裝置的軸：裝置處於自然方向時 x 向右、y 向上、z 由螢幕向外，
/// 不論畫面如何旋轉。迭代期間感測器才會執行，迴圈結束或其 task 被取消時就停止(view 消失時 `.task` 會被取消)。在 Android 與 iOS 上，背景中不讀取任何
/// 東西,app 回來後序列會繼續。它會丟出 ``MotionError``:裝置沒有該感測器時是 `.unavailable`,app 不可讀取時是 `.notAuthorized`。各系統的感測器見上表。
public struct MotionUpdates<Element: Sendable>: AsyncSequence, Sendable {
    public let sensor: MotionSensor<Element>
    /// Seconds between readings, 0.005 or more. A wish: a slower sensor sends as
    /// often as it can, and a faster one is held to it.
    /// 兩筆讀數之間的秒數，至少 0.005。這是期望值：較慢的感測器會盡快送出，較快的則會被限制在此間隔。
    public let interval: TimeInterval

    public init(_ sensor: MotionSensor<Element>, interval: TimeInterval = 0.1) {
        self.sensor = sensor
        self.interval = interval
    }

    public struct AsyncIterator: AsyncIteratorProtocol {
        var iterator: AsyncThrowingStream<Element, any Error>.AsyncIterator

        public mutating func next() async throws -> Element? {
            try await iterator.next()
        }
    }

    public func makeAsyncIterator() -> AsyncIterator {
        let request = MotionRequest(sensor.kind, interval: interval)
        let reading = sensor.reading
        // A slow reader keeps the newest 64 and never holds the sensor up.
        // 讀取較慢時保留最新的 64 筆，絕不卡住感測器。
        let stream = AsyncThrowingStream<Element, any Error>(
            bufferingPolicy: .bufferingNewest(64)
        ) { continuation in
            Task { @MainActor in
                let session = MotionSession(continuation, reading: reading)
                continuation.onTermination = { _ in
                    Task { @MainActor in session.stop() }
                }
                session.start(request)
            }
        }
        return AsyncIterator(iterator: stream.makeAsyncIterator())
    }
}

/// One iteration of a ``MotionUpdates``: what is running in the backend for it.
/// 一次 ``MotionUpdates`` 的迭代：為它在 backend 中執行的東西。
@MainActor
private final class MotionSession<Element: Sendable> {
    private let continuation: AsyncThrowingStream<Element, any Error>.Continuation
    private let reading: @Sendable (MotionSensorEvent) -> Element?
    private var stopUpdates: (@MainActor () -> Void)?
    private var isStopped = false

    init(
        _ continuation: AsyncThrowingStream<Element, any Error>.Continuation,
        reading: @escaping @Sendable (MotionSensorEvent) -> Element?
    ) {
        self.continuation = continuation
        self.reading = reading
    }

    func start(_ request: MotionRequest) {
        // Cancelled before it started. / 在開始之前就已取消。
        guard !isStopped else { return }
        guard let backend = MotionServices.current else {
            continuation.finish(
                throwing: MotionError.unsupported(backend: MotionServices.backendName))
            return
        }
        var pacer = MotionPacer(interval: request.interval)
        MotionServices.activity.started += 1
        stopUpdates = backend.startMotionUpdates(request) { [weak self] event in
            // Still arriving after stop: the sensor was not stopped.
            // 停止之後仍然抵達：感測器沒有停下來。
            guard let self, !self.isStopped else {
                MotionServices.activity.eventsAfterStop += 1
                return
            }
            switch event {
                case .reading, .deviceMotion:
                    guard let element = self.reading(event), let time = event.timestamp,
                        pacer.passes(time)
                    else { break }
                    self.continuation.yield(element)
                case .waiting(let answer):
                    motionLogger.debug("\(request.sensor)", metadata: ["waiting": "\(answer)"])
                case .failed(let error):
                    self.continuation.finish(throwing: error)
                    self.stop()
            }
        }
        // The backend may have failed before it returned. / backend 可能在回傳之前就已失敗。
        if isStopped { endUpdates() }
    }

    func stop() {
        guard !isStopped else { return }
        isStopped = true
        endUpdates()
    }

    private func endUpdates() {
        guard let stopUpdates else { return }
        self.stopUpdates = nil
        stopUpdates()
        MotionServices.activity.stopped += 1
    }
}

extension MotionServices {
    /// The backend's own sensors, else the Apple device's, where no backend has
    /// them (see `BackendFeatures.DeviceMotionSensors`).
    /// backend 自己的感測器，否則是 Apple 裝置的；那裡沒有 backend 提供(見 `BackendFeatures.DeviceMotionSensors`)。
    static var current: (any BackendFeatures.DeviceMotionSensors)? {
        #if os(macOS)
            backend ?? MacMotionProvider()
        #elseif canImport(CoreMotion)
            backend ?? AppleMotionProvider()
        #else
            backend
        #endif
    }
}
