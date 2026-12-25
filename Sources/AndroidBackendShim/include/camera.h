#pragma once
#include <stdint.h>

// The camera through the NDK: ACameraManager, drawing into an ANativeWindow. libcamera2ndk.so is loaded when a
// camera is asked for, so an app without one does not link it. Call these on the main thread.
// 經由 NDK 使用相機:ACameraManager,畫進一個 ANativeWindow。要求相機時才載入 libcamera2ndk.so,所以沒有用到的 app 不會連結它。請在主執行緒上呼叫。

enum {
    ANDROID_CAMERA_RUNNING = 1,
    ANDROID_CAMERA_UNAVAILABLE = -1, // no camera on this device / 裝置沒有相機
    ANDROID_CAMERA_DENIED = -2,
    ANDROID_CAMERA_FAILED = -3,
};

enum { ANDROID_CAMERA_ANYWHERE = 0, ANDROID_CAMERA_FRONT = 1, ANDROID_CAMERA_BACK = 2 };

typedef struct {
    char id[64];
    int32_t position;
    int32_t orientation;   // degrees the sensor's picture is turned / 感光元件畫面旋轉的度數
    int32_t width, height; // of the picture as the sensor sends it / 感光元件送出的畫面尺寸
} android_camera_facts;

// `call` and `answer` are valid during the call only. / `call` 與 `answer` 只在呼叫期間有效。
typedef void (*android_camera_event)(void *context, int status, const char *call, const char *answer);

// Finds the camera on the side wanted, else the first. 0, or a status after one `event`.
// 尋找所要那一面的相機，沒有時取第一個。成功為 0;否則先呼叫一次 `event` 再回傳 status。
int android_camera_find(int32_t position, android_camera_facts *facts, android_camera_event event,
                        void *context);

typedef struct android_camera android_camera;
// Shows camera `id` on `surface`, an android.view.Surface of `env` (JNIEnv *). `event` comes on the camera's own
// thread, never after android_camera_close returned; after a negative status nothing more is sent.
// 在 `surface`(`env` 的 android.view.Surface)上顯示相機 `id`。`event` 在相機自己的執行緒上呼叫，android_camera_close 返回後絕不再呼叫；負的 status 之後不再送出任何東西。
android_camera *android_camera_open(const char *id, void *env, void *surface, android_camera_event event,
                                    void *context);
void android_camera_close(android_camera *camera);
