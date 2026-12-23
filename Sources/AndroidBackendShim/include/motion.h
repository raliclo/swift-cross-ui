#pragma once
#include <stdint.h>

// Motion sensors through the NDK: ASensorManager, and an ASensorEventQueue on the main thread's
// ALooper. Call all of these on the main thread; `handler` is called there too.
// 經由 NDK 的動作感測器:ASensorManager,以及主執行緒 ALooper 上的 ASensorEventQueue。全部在主執行緒上呼叫；`handler` 也在那裡被呼叫。

typedef struct android_motion android_motion;

// `type` is an ASENSOR_TYPE_ constant, `values` the first four numbers of the event, `timestamp`
// nanoseconds since boot. / `type` 是 ASENSOR_TYPE_ 常數，`values` 是事件的前四個數，`timestamp` 是開機以來的奈秒數。
typedef void (*android_motion_handler)(void *context, int32_t type, const float *values,
                                       int64_t timestamp);

// The name of the default sensor of a type, or NULL when the device has none.
// 某種類型的預設感測器名稱；裝置沒有時為 NULL。
const char *android_motion_sensor_name(const char *package, int32_t type);

// Starts `count` sensors with `period` microseconds between readings. NULL when one is refused:
// `error` then has the NDK's (negative) answer.
// 啟動 `count` 個感測器，讀數間隔為 `period` 微秒。有一個被拒絕時回傳 NULL,此時 `error` 是 NDK 的(負數)回答。
android_motion *android_motion_start(const char *package, const int32_t *types, int count,
                                     int32_t period, android_motion_handler handler, void *context,
                                     int *error);
// Switches the sensors off and on again, for an app in the background.
// 關閉再重新開啟感測器，用於 app 進入背景時。
void android_motion_pause(android_motion *motion, int pause);
void android_motion_stop(android_motion *motion);
