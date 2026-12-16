import AndroidBackendShim
import Foundation
@_spi(Backends) import SwiftCrossUI

extension AndroidBackend: BackendFeatures.FrameClocks {
    /// `AChoreographer`, through `android_frame_clock_start` in
    /// AndroidBackendShim.
    ///
    /// Until 2026-12-17 this went through `FrameClockCallback.kt`, a Kotlin
    /// `Choreographer.FrameCallback` holding a `SwiftAction`, because Swift
    /// cannot implement a Java interface; each frame cost a JNI call into Swift
    /// and a second one back to read the timestamp. The NDK's
    /// `AChoreographer_postFrameCallback64` takes a C function pointer, so the
    /// frame now arrives here directly, on the main thread, with the same
    /// number: CLOCK_MONOTONIC nanoseconds, divided to seconds here as before.
    ///
    /// 使用 `AChoreographer`，經由 AndroidBackendShim 的 `android_frame_clock_start`。
    ///
    /// 2026-12-17 之前這裡經由 `FrameClockCallback.kt`——一個持有 `SwiftAction` 的 Kotlin
    /// `Choreographer.FrameCallback`,因為 Swift 實作不了 Java 介面;每一幀要一次 JNI 呼叫進 Swift,
    /// 再一次呼叫回去讀時間戳記。NDK 的 `AChoreographer_postFrameCallback64` 接受 C 函式指標，所以現在
    /// 每一幀直接在主執行緒到達這裡，數值相同:CLOCK_MONOTONIC 奈秒，與以前一樣在此處換算成秒。
    public func startFrameClock(handler: @escaping @MainActor (Double) -> Void) {
        stopFrameClock()
        Self.currentFrameClockHandler = handler

        let status = android_frame_clock_start { frameTimeNanos in
            MainActor.assumeIsolated {
                AndroidBackend.currentFrameClockHandler?(Double(frameTimeNanos) / 1_000_000_000)
            }
        }
        if status != 0 {
            // AChoreographer_getInstance returned NULL: this thread has no
            // ALooper. startFrameClock is main-actor and Android's main thread
            // has one, so this is a bug in the caller, not a device limit.
            // AChoreographer_getInstance 回傳 NULL:此執行緒沒有 ALooper。startFrameClock 屬於
            // main actor,而 Android 主執行緒有 ALooper,所以這是呼叫端的錯誤，不是裝置限制。
            logger.error(
                "frame clock not started: no AChoreographer on this thread",
                metadata: ["status": "\(status)"]
            )
        }
    }

    public func stopFrameClock() {
        android_frame_clock_stop()
        Self.currentFrameClockHandler = nil
    }
}
