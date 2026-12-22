#ifndef GTK_HAPTICS_H
#define GTK_HAPTICS_H

#include <stdint.h>

// Haptics on Linux: feedbackd, then the kernel's force feedback. See gtk_haptics.c.
// Linux 的觸覺：先 feedbackd,再核心的 force feedback。見 gtk_haptics.c。

// `status`: 1 played, 0 no haptic device, -1 a device is there but refused or failed. Called once,
// on the main thread; `call` and `answer` are valid during the callback only.
// `status`:1 已播放,0 沒有觸覺裝置,-1 有裝置但拒絕或失敗。在主執行緒上呼叫一次;`call` 與 `answer` 只在 callback 期間有效。
typedef void (*scui_haptics_done)(void *context, int status, const char *call, const char *answer);

// Plays `count` pulses, each a strength 0...1 and a length in milliseconds; strength 0 is a pause.
// 播放 `count` 個脈衝，各為強度 0...1 與毫秒長度；強度 0 是停頓。
void scui_haptics_play(const char *app_id, const double *strengths, const uint32_t *milliseconds,
                       int count, scui_haptics_done done, void *context);

#endif
