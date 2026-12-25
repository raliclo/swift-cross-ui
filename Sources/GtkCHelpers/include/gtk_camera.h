#ifndef GTK_CAMERA_H
#define GTK_CAMERA_H

#include <stdint.h>

// The camera on Linux: GStreamer over PipeWire or V4L2, and in a sandbox the desktop portal. See gtk_camera.c.
// Linux 上的相機:PipeWire 或 V4L2 之上的 GStreamer,在 sandbox 中則經由桌面 portal。見 gtk_camera.c。

typedef struct scui_camera scui_camera;

enum {
    SCUI_CAMERA_FRAME = 1,        // `frame` is set / `frame` 有值
    SCUI_CAMERA_ALLOWED = 0,      // the portal let this app in / portal 允許此 app
    SCUI_CAMERA_UNAVAILABLE = -1, // no camera on this machine / 這台機器沒有相機
    SCUI_CAMERA_DENIED = -2,
    SCUI_CAMERA_FAILED = -3,
};

enum {
    SCUI_CAMERA_ANYWHERE = 0, // a webcam on a cable, or not said / 接線的網路攝影機，或沒有說明
    SCUI_CAMERA_FRONT = 1,
    SCUI_CAMERA_BACK = 2,
};

typedef struct {
    const char *name;
    int position; // of the camera that was found / 找到的相機的位置
    int mirrored;
    int width, height;
    const uint8_t *pixels; // BGRA, the top row first, no padding / BGRA,第一列在最上，沒有填充
} scui_camera_frame;

// On the camera's own thread. After a negative status nothing more is sent. The pointers are valid
// during the call only.
// 在相機自己的執行緒上呼叫。負的 status 之後不再送出任何東西。指標只在呼叫期間有效。
typedef void (*scui_camera_event)(void *context, int status, const scui_camera_frame *frame,
                                  const char *call, const char *answer);

// 1 when cameras are reached through the portal, which asks the user. / 經由 portal(會詢問使用者)使用相機時為 1。
int scui_camera_uses_portal(void);

// `mirror`: 1, 0, or -1 for a front camera only. / `mirror`:1、0,或 -1 表示只鏡像前相機。
scui_camera *scui_camera_start(int position, int mirror, scui_camera_event event, void *context);
// Only asks the portal: one event, then nothing. / 只詢問 portal:一個事件，之後沒有其他。
scui_camera *scui_camera_ask(scui_camera_event event, void *context);
// The last picture was shown: send another. Pictures that come before this are dropped.
// 上一張畫面已顯示：請送下一張。在此之前到達的畫面會被丟棄。
void scui_camera_next(scui_camera *camera);
// Frees `camera`; the device is closed soon after. / 釋放 `camera`;裝置隨後關閉。
void scui_camera_stop(scui_camera *camera);

#endif
