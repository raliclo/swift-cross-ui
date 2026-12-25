#ifndef GTK_USER_ACTIVITY_H
#define GTK_USER_ACTIVITY_H

// KDE Connect, the way from one of the user's devices to another on a Linux desktop. See gtk_user_activity.c.
// KDE Connect:Linux 桌面上從使用者的一台裝置到另一台的途徑。見 gtk_user_activity.c。

// Calls `found` for every device that is paired and in reach. Returns how many, or -1 when KDE Connect
// is not running; `answer` is then what the session bus said.
// 對每一台已配對且連得到的裝置呼叫 `found`。回傳數量；KDE Connect 沒有執行時回傳 -1,此時 `answer` 是 session bus 的回答。
int scui_kdeconnect_devices(void (*found)(void *context, const char *id, const char *name),
                            void *context, char *answer, int size);

// Sends `url` to a device, which opens it. Returns 1, or 0 with the error in `answer`.
// 把 `url` 送到裝置，由裝置開啟它。回傳 1;失敗時回傳 0,錯誤放在 `answer`。
int scui_kdeconnect_send(const char *id, const char *url, char *answer, int size);

// Calls `received`, on the main thread, for every URL another device sends to this one from now on.
// 從現在起，其他裝置每送一個 URL 到這一台，就在主執行緒上呼叫 `received`。
void scui_kdeconnect_listen(void (*received)(const char *url));

#endif
