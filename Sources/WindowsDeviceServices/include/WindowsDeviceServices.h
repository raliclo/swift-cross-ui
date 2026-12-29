#ifndef WINDOWS_DEVICE_SERVICES_H
#define WINDOWS_DEVICE_SERVICES_H

// Device services of Windows that WinUIBackend and GtkBackend share: a service follows the OS,
// not the UI toolkit (testapp/plan/plan-android-jni.md, section 6). WinRT called through its C
// ABI, so a GTK app on Windows needs no swift-winui. Empty on every other platform.
// The callbacks may arrive on any thread.
//
// WinUIBackend 與 GtkBackend 共用的 Windows 裝置服務：服務跟著作業系統，不跟 UI toolkit(plan-android-jni.md 第 6 節)。
// 經由 WinRT 的 C ABI 呼叫，所以 Windows 上的 GTK app 不需要 swift-winui。在其他平台上是空的。callback 可能在任何執行緒上到達。

#ifdef _WIN32

#include <stdint.h>

#ifdef __cplusplus
extern "C" {
#endif

// `status`: 1 played, 0 no haptic device, -1 a device is there but refused or failed. `call` is the
// WinRT call that decided it and `answer` what it said; both are valid during the callback only.
// `status`:1 已播放,0 沒有觸覺裝置,-1 有裝置但拒絕或失敗。`call` 是決定結果的 WinRT 呼叫,`answer` 是它的回答；
// 兩者只在 callback 期間有效。
typedef void (*scui_win_haptics_done)(void *context, int status, const char *call,
                                      const char *answer);

// Plays `waveform` (a HID haptics usage, 0x1003 = click), or `fallback` where the device lacks it.
// Call on the UI thread: InputHapticsManager is per thread. / 在 UI 執行緒上呼叫:InputHapticsManager 是每執行緒一份。
void scui_win_haptics_play(uint16_t waveform, uint16_t fallback, double intensity,
                           scui_win_haptics_done done, void *context);

typedef struct scui_win_share scui_win_share;

enum {
    SCUI_WIN_SHARE_COMPLETED = 1, // `text`: the target's name, may be empty / 目標名稱，可能為空
    SCUI_WIN_SHARE_CANCELED = 0,
    SCUI_WIN_SHARE_FAILED = -1,      // `text`: the call and its HRESULT / 呼叫與其 HRESULT
    SCUI_WIN_SHARE_UNSUPPORTED = -2, // DataTransferManager.IsSupported() is false, or the class is absent
};

// The share UI took the content: DataRequested was raised and the package filled.
// 分享 UI 取走了內容：引發了 DataRequested,且已填好 package。
typedef void (*scui_win_share_presented)(void *context, const char *evidence);
typedef void (*scui_win_share_finished)(void *context, int status, const char *text);

// Opens the Windows share UI for `window` (an HWND), on the UI thread. Strings are UTF-16 and
// copied. `finished` is called once; NULL is returned when it was called already.
// 在 UI 執行緒上為 `window`(HWND)開啟 Windows 分享 UI。字串為 UTF-16,會複製一份。`finished` 只呼叫一次；
// 已經呼叫過時回傳 NULL。
scui_win_share *scui_win_share_present(void *window, const uint16_t *title,
                                       const uint16_t *description, const uint16_t *text,
                                       const uint16_t *link, const uint16_t *const *files,
                                       int fileCount, scui_win_share_presented presented,
                                       scui_win_share_finished finished, void *context);
// Asks for the share UI again, for a request it swallowed. / 再次要求分享 UI,用於它吞掉的要求。
void scui_win_share_show_again(scui_win_share *share);
// 1 when a window of another process is in front, with "class (process.exe)" in `name`; else 0.
// 前景是其他行程的視窗時為 1,`name` 為「class (process.exe)」;否則為 0。
int scui_win_share_foreground(scui_win_share *share, char *name, int size);
// Windows has no call that closes the share UI. This presses Escape in the window in front, when that
// is another process's, and activates the window the UI was opened for.
// Windows 沒有關閉分享 UI 的呼叫。前景是其他行程的視窗時，這裡在其中按 Escape,並啟用當初開啟 UI 的那個視窗。
void scui_win_share_dismiss(scui_win_share *share);
// Drops the caller's reference. / 釋放呼叫者的參考。
void scui_win_share_release(scui_win_share *share);

// Location: Windows.Devices.Geolocation.Geolocator. See location.c.
// 位置:Windows.Devices.Geolocation.Geolocator。見 location.c。
enum {
    SCUI_WIN_ACCESS_ALLOWED = 1,
    SCUI_WIN_ACCESS_NOT_ASKED = 0,
    SCUI_WIN_ACCESS_DENIED = -1,
    SCUI_WIN_ACCESS_OFF = -2,         // location is off for the whole device / 整台裝置的定位已關閉
    SCUI_WIN_ACCESS_UNAVAILABLE = -3, // the class cannot be made / 類別無法建立
};
typedef void (*scui_win_location_access)(void *context, int status, const char *call,
                                         const char *answer);
// What the app may, without asking the user. `answer` gets what was said.
// app 目前可以做什麼，不詢問使用者。`answer` 收到系統的回答。
int scui_win_location_status(char *answer, int size);
// Asks; on the UI thread, with the app in front. `done` is called once, on any thread.
// 詢問；在 UI 執行緒上、app 在前景時呼叫。`done` 在任一執行緒上呼叫一次。
void scui_win_location_request_access(scui_win_location_access done, void *context);

enum {
    SCUI_WIN_LOCATION_FIX = 1,
    SCUI_WIN_LOCATION_WAITING = 0,
    SCUI_WIN_LOCATION_DISABLED = -1,    // no permission, or location is off / 沒有權限，或定位已關閉
    SCUI_WIN_LOCATION_UNAVAILABLE = -2, // PositionStatus.NotAvailable
    SCUI_WIN_LOCATION_FAILED = -3,
};
// NAN where Windows gave no value; `timestamp` in seconds since 1970.
// Windows 沒有給值的欄位是 NAN;`timestamp` 是自 1970 年起的秒數。
typedef struct {
    double latitude, longitude, accuracy, altitude, altitudeAccuracy, heading, speed, timestamp;
} scui_win_location_fix;
typedef void (*scui_win_location_event)(void *context, int status, const scui_win_location_fix *fix,
                                        const char *call, const char *answer);
typedef struct scui_win_location scui_win_location;
// `accuracy` in metres, 0 for the best; an update about every second. `event` is called on
// any thread; one already on its way may still arrive after scui_win_location_stop.
// `accuracy` 以公尺為單位,0 表示最佳；約每秒一筆更新。`event` 在任一執行緒上呼叫；已在途中的一個仍可能在
// scui_win_location_stop 之後抵達。
scui_win_location *scui_win_location_start(double accuracy, scui_win_location_event event,
                                           void *context);
void scui_win_location_stop(scui_win_location *location);

// Motion: Windows.Devices.Sensors. See motion.c. / 動作感測器:Windows.Devices.Sensors。見 motion.c。
enum {
    SCUI_WIN_MOTION_ACCELEROMETER = 0, // g, pointing down at rest / g,靜止時指向下方
    SCUI_WIN_MOTION_GYROMETER = 1,     // degrees per second / 度每秒
    SCUI_WIN_MOTION_MAGNETOMETER = 2,  // microtesla
    SCUI_WIN_MOTION_ORIENTATION = 3,   // a quaternion, x y z w / 四元數,x y z w
};
enum {
    SCUI_WIN_MOTION_READING = 1,
    SCUI_WIN_MOTION_UNAVAILABLE = -1,
    SCUI_WIN_MOTION_DENIED = -2,
    SCUI_WIN_MOTION_FAILED = -3,
};
// `values`: four numbers with SCUI_WIN_MOTION_READING, else NULL. `time` in seconds since 1601.
// SCUI_WIN_MOTION_READING 時 `values` 是四個數，否則為 NULL。`time` 是自 1601 年起的秒數。
typedef void (*scui_win_motion_event)(void *context, int status, const double *values, double time,
                                      const char *call, const char *answer);
typedef struct scui_win_motion scui_win_motion;
// `interval` in milliseconds. `event` is called on any thread; one already on its way may still arrive
// after scui_win_motion_stop. / `interval` 以毫秒為單位。`event` 在任一執行緒上呼叫；已在途中的一個仍可能在 scui_win_motion_stop 之後抵達。
scui_win_motion *scui_win_motion_start(int kind, uint32_t interval, scui_win_motion_event event,
                                       void *context);
void scui_win_motion_stop(scui_win_motion *motion);

// Authentication: Windows Hello, and the account's password. See authentication.c.
// 驗證:Windows Hello 與帳號密碼。見 authentication.c。
typedef struct {
    int hello;         // UserConsentVerifierAvailability, 0 available; -1 when it could not be asked
                       // UserConsentVerifierAvailability,0 可用；無法詢問時為 -1
    uint32_t sensors;  // WINBIO_TYPE_ bits: 2 face, 8 fingerprint, 16 iris / 2 臉部、8 指紋、16 虹膜
    uint32_t enrolled; // of the current user / 目前使用者已登錄的
    char helloAnswer[160];
    char sensorAnswer[256];
} scui_win_auth_facts;
// Called once, on any thread; `facts` is valid during the call only.
// 在任一執行緒上呼叫一次；`facts` 只在呼叫期間有效。
typedef void (*scui_win_auth_known)(void *context, const scui_win_auth_facts *facts);
void scui_win_auth_query(scui_win_auth_known known, void *context);

enum {
    SCUI_WIN_AUTH_HELLO = 1,    // Windows Hello verified: finger, face or PIN / 指紋、臉部或 PIN
    SCUI_WIN_AUTH_PASSWORD = 2, // the account's password / 帳號密碼
    SCUI_WIN_AUTH_CANCELLED = 0,
    SCUI_WIN_AUTH_REJECTED = -1,
    SCUI_WIN_AUTH_LOCKED_OUT = -2,
    SCUI_WIN_AUTH_FAILED = -3,
};
typedef void (*scui_win_auth_finished)(void *context, int status, const char *call,
                                       const char *answer);
typedef struct scui_win_auth scui_win_auth;
// On the UI thread. `hello` 1 asks Windows Hello, 0 the account's password. `finished` is called
// once, on any thread; release the result after it.
// 在 UI 執行緒上呼叫。`hello` 為 1 時詢問 Windows Hello,0 時詢問帳號密碼。`finished` 在任一執行緒上呼叫一次；之後釋放回傳值。
scui_win_auth *scui_win_auth_start(void *window, const uint16_t *reason, int hello,
                                   scui_win_auth_finished finished, void *context);
void scui_win_auth_cancel(scui_win_auth *auth);
void scui_win_auth_release(scui_win_auth *auth);

// The file dialog as a picker of photos and contact files. See file_picker.c.
// 以檔案對話框選擇照片與聯絡人檔案。見 file_picker.c。
enum {
    SCUI_WIN_FILES_PICTURES = 0,
    SCUI_WIN_FILES_CONTACTS = 1,
    // No file dialog: a list of the names in `filterPattern`, one a line. `text` is then the numbers
    // of the chosen lines, from 0. / 不是檔案對話框，而是 `filterPattern` 中各名稱的清單，一行一個。此時 `text` 是所選各行的編號，從 0 起。
    SCUI_WIN_FILES_LIST = 2,
};
typedef struct scui_win_files scui_win_files;
// `status`: 1 `text` is the paths, each ended by a newline; 0 cancelled; -1 `text` is an HRESULT.
// `status`:1 表示 `text` 是各路徑，每個以換行結尾；0 為取消；-1 表示 `text` 是 HRESULT。
typedef void (*scui_win_files_finished)(void *context, int status, const char *call,
                                        const char *text);
// Opens the dialog over `window` (an HWND, or NULL) on a thread of its own. Strings are UTF-16 and
// copied; `maximum` 0 is no limit, and `tooMany` is said above it. `finished` is called once, on that
// thread. NULL, and no call, when it could not start. Release the result after `finished`.
// 在自己的執行緒上，於 `window`(HWND 或 NULL)之上開啟對話框。字串為 UTF-16,會複製一份；`maximum` 為 0 表示沒有上限，超過時顯示
// `tooMany`。`finished` 在該執行緒上呼叫一次。無法啟動時回傳 NULL 且不呼叫。`finished` 之後釋放回傳值。
scui_win_files *scui_win_files_present(void *window, int folder, const uint16_t *title,
                                       const uint16_t *filterName, const uint16_t *filterPattern,
                                       int maximum, const uint16_t *tooMany,
                                       scui_win_files_finished finished, void *context);
// 1, with how that is known, once the dialog's window is visible; else 0.
// 對話框的視窗可見之後為 1,並附上如何得知；否則為 0。
int scui_win_files_shown(scui_win_files *files, char *evidence, int size);
void scui_win_files_dismiss(scui_win_files *files);
void scui_win_files_release(scui_win_files *files);

// The camera: Media Foundation's source reader. See camera.c.
// 相機:Media Foundation 的 source reader。見 camera.c。
enum {
    SCUI_WIN_CAMERA_FRAME = 1,        // `frame` is set / `frame` 有值
    SCUI_WIN_CAMERA_UNAVAILABLE = -1, // no camera on this machine / 這台機器沒有相機
    SCUI_WIN_CAMERA_DENIED = -2,
    SCUI_WIN_CAMERA_FAILED = -3,
};
enum {
    SCUI_WIN_CAMERA_ANYWHERE = 0, // a webcam on a cable, or not said / 接線的網路攝影機，或沒有說明
    SCUI_WIN_CAMERA_FRONT = 1,
    SCUI_WIN_CAMERA_BACK = 2,
};
typedef struct {
    const char *name;
    int position; // of the camera that was found / 找到的相機的位置
    int mirrored;
    int width, height;
    const uint8_t *pixels; // BGRA, the top row first, no padding / BGRA,第一列在最上，沒有填充
} scui_win_camera_frame;
// On the camera's own thread. After a negative status nothing more is sent. The pointers are valid during the call only.
// 在相機自己的執行緒上呼叫。負的 status 之後不再送出任何東西。指標只在呼叫期間有效。
typedef void (*scui_win_camera_event)(void *context, int status, const scui_win_camera_frame *frame,
                                      const char *call, const char *answer);
typedef struct scui_win_camera scui_win_camera;
// `mirror`: 1, 0, or -1 for a front camera only. / `mirror`:1、0,或 -1 表示只鏡像前相機。
scui_win_camera *scui_win_camera_start(int position, int mirror, scui_win_camera_event event,
                                       void *context);
// The last picture was shown: send another. Pictures that come before this are dropped.
// 上一張畫面已顯示：請送下一張。在此之前到達的畫面會被丟棄。
void scui_win_camera_next(scui_win_camera *camera);
// Frees `camera`; the device is closed after the frame that is on its way. / 釋放 `camera`;裝置在途中的那一幀之後關閉。
void scui_win_camera_stop(scui_win_camera *camera);
// One of SCUI_WIN_ACCESS_, from AppCapability("webcam"); shows nothing.
// SCUI_WIN_ACCESS_ 之一，取自 AppCapability("webcam");不顯示任何東西。
int scui_win_camera_access(char *answer, int size);

// What the user is doing: Windows.ApplicationModel.UserActivities. See user_activity.c.
// 使用者正在做什麼:Windows.ApplicationModel.UserActivities。見 user_activity.c。
//
// On a thread of its own, once. `activity` is NULL when `call` failed with `answer`; else the caller owns it.
// 在自己的執行緒上呼叫一次。`call` 以 `answer` 失敗時 `activity` 為 NULL;否則由呼叫者擁有。
typedef void (*scui_win_activity_saved)(void *context, void *activity, const char *call,
                                        const char *answer);
// Strings are UTF-16 and copied; `webpage` may be NULL. / 字串為 UTF-16,會複製一份;`webpage` 可為 NULL。
void scui_win_activity_save(const uint16_t *identifier, const uint16_t *title, const uint16_t *link,
                            const uint16_t *webpage, scui_win_activity_saved saved, void *context);
// The user is at it now, in `window` (an HWND); on the UI thread. NULL when it failed.
// 使用者現在正在 `window`(HWND)中做它；在 UI 執行緒上呼叫。失敗時為 NULL。
void *scui_win_activity_begin(void *activity, void *window, char *answer, int size);
// Ends the session, which may be NULL, and releases both. / 結束 session(可為 NULL)並釋放兩者。
void scui_win_activity_end(void *activity, void *session);

// Settings > Accessibility > Text size, in percent: 100 to 225. / 「設定 > 協助工具 > 文字大小」，以百分比表示：100 到 225。
int scui_text_scale_percent(void);
// Calls `changed` with `context` on a thread of its own whenever it changes, for the life of the process. 0 when the
// thread could not be made. / 在行程存續期間，每當它改變就在專用執行緒上以 `context` 呼叫 `changed`。無法建立執行緒時回傳 0。
int scui_watch_text_scale(void (*changed)(void *), void *context);

#ifdef __cplusplus
}
#endif

#endif // _WIN32

#endif
