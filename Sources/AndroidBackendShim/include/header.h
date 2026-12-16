#include <android/log.h>
#include <stdint.h>
#include "perf.h"

// We use this forward declaration to call the app's main function without ever
// being given a handle to it.
int main(int argc, char **argv);

void android_log(int priority, const char *tag, const char *message);

// See impl.c for why this is in C rather than Swift.
// 為何這件事寫在 C 而不是 Swift 裡,見 impl.c。
void android_configure_stdio(void);

/// Wakes the main thread's Looper whenever libdispatch enqueues work on the main
/// queue. Call once, on the main thread. Returns 0 on success.
int android_attach_main_queue_to_looper(void);

/// The frame clock, on the NDK's AChoreographer (API 29+; this package's
/// minSdk is 36). `handler` is called on the main thread once per frame with
/// the frame time in nanoseconds on CLOCK_MONOTONIC -- the same number
/// `Choreographer.FrameCallback.doFrame` received. Starting while running
/// replaces nothing and returns 0. Call both on the main thread, which has the
/// ALooper AChoreographer needs. Returns 0 on success, -1 when this thread has
/// no AChoreographer.
///
/// 以 NDK 的 AChoreographer 實作的 frame clock(API 29 起;本套件 minSdk 為 36)。`handler` 每幀在主
/// 執行緒被呼叫一次，參數是 CLOCK_MONOTONIC 上的幀時間(奈秒)——與 `Choreographer.FrameCallback.doFrame`
/// 收到的是同一個數。執行中再 start 不做任何事並回傳 0。兩者都要在主執行緒呼叫，那裡有 AChoreographer
/// 所需的 ALooper。成功回傳 0,此執行緒沒有 AChoreographer 時回傳 -1。
typedef void (*android_frame_clock_handler)(int64_t frame_time_nanos);
int android_frame_clock_start(android_frame_clock_handler handler);
void android_frame_clock_stop(void);
