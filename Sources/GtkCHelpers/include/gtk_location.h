#ifndef GTK_LOCATION_H
#define GTK_LOCATION_H

// Location on Linux: GeoClue, or in a sandbox the desktop portal. See gtk_location.c.
// Linux 上的位置:GeoClue,在 sandbox 中則是桌面 portal。見 gtk_location.c。

typedef struct scui_location scui_location;

enum {
    SCUI_LOCATION_FIX = 2,      // `fix` is set / `fix` 有值
    SCUI_LOCATION_STARTED = 1,  // the service let this app in and is running / 服務允許此 app 並已執行
    SCUI_LOCATION_WAITING = 0,  // running, with no source to answer from / 執行中，但沒有可回答的來源
    SCUI_LOCATION_DENIED = -1,
    SCUI_LOCATION_UNAVAILABLE = -2, // no such service on this system / 此系統沒有這個服務
    SCUI_LOCATION_FAILED = -3,
};

// NAN where the service gave no value. / 服務沒有給值的欄位是 NAN。
typedef struct {
    double latitude, longitude, accuracy, altitude, speed, heading;
    double timestamp; // seconds since 1970 / 自 1970 年起的秒數
} scui_location_fix;

// Called on the main thread, never before scui_location_start returns and never after
// scui_location_stop. `fix`, `call` and `answer` are valid during the call only.
// 在主執行緒上呼叫，絕不早於 scui_location_start 回傳，也絕不晚於 scui_location_stop。`fix`、`call` 與 `answer` 只在呼叫期間有效。
typedef void (*scui_location_event)(void *context, int status, const scui_location_fix *fix,
                                    const char *call, const char *answer);

// "GeoClue" or "xdg-desktop-portal". / 「GeoClue」或「xdg-desktop-portal」。
const char *scui_location_service(void);

// `accuracy` in metres, 0 for the best; `distance` in metres, 0 for every update.
// `accuracy` 為公尺,0 表示最佳；`distance` 為公尺,0 表示每一筆更新。
scui_location *scui_location_start(const char *app_id, double accuracy, double distance,
                                   scui_location_event event, void *context);
// Stops the service for this request, and frees it. / 為這個要求停止服務，並釋放它。
void scui_location_stop(scui_location *location);

#endif
