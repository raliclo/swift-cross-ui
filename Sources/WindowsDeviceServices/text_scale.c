#ifdef _WIN32

#define WIN32_LEAN_AND_MEAN
#include <windows.h>
#include <stdlib.h>
#include "include/WindowsDeviceServices.h"

// Settings > Accessibility > Text size writes 100 to 225 here; the value is missing until it is first used.
// UISettings.TextScaleFactor reports the same number, but its event needs a WinRT delegate and a dispatcher queue,
// which a GTK app does not have.
// 「設定 > 協助工具 > 文字大小」把 100 到 225 寫在這裡；第一次使用之前這個值不存在。UISettings.TextScaleFactor 回報同一個數字，但它的事件需要 WinRT delegate 與 dispatcher queue,GTK app 兩者皆無。
static const wchar_t *const parentKey = L"Software\\Microsoft";
static const wchar_t *const textKey = L"Software\\Microsoft\\Accessibility";

int scui_text_scale_percent(void) {
    DWORD value = 0;
    DWORD size = sizeof(value);
    LSTATUS status = RegGetValueW(
        HKEY_CURRENT_USER, textKey, L"TextScaleFactor", RRF_RT_REG_DWORD, NULL, &value, &size);
    return status == ERROR_SUCCESS && value >= 100 && value <= 225 ? (int)value : 100;
}

typedef struct {
    void (*changed)(void *);
    void *context;
} TextScaleWatch;

static DWORD WINAPI watch_text_scale(LPVOID parameter) {
    TextScaleWatch *watch = parameter;
    int last = scui_text_scale_percent();
    for (;;) {
        HKEY key = NULL;
        DWORD filter = REG_NOTIFY_CHANGE_LAST_SET;
        if (RegOpenKeyExW(HKEY_CURRENT_USER, textKey, 0, KEY_NOTIFY, &key) != ERROR_SUCCESS) {
            // Not there yet: wait for its parent to get a new key. / 尚不存在：等待上層出現新的 key。
            filter = REG_NOTIFY_CHANGE_NAME;
            if (RegOpenKeyExW(HKEY_CURRENT_USER, parentKey, 0, KEY_NOTIFY, &key) != ERROR_SUCCESS) {
                break;
            }
        }
        HANDLE event = CreateEventW(NULL, FALSE, FALSE, NULL);
        BOOL armed = event != NULL &&
                     RegNotifyChangeKeyValue(key, FALSE, filter, event, TRUE) == ERROR_SUCCESS;
        // Read after arming, so a change in between is not lost. / 先掛上通知再讀取，其間的變更才不會遺失。
        int now = scui_text_scale_percent();
        if (now != last) {
            last = now;
            watch->changed(watch->context);
        } else if (armed) {
            WaitForSingleObject(event, INFINITE);
        }
        if (event != NULL) {
            CloseHandle(event);
        }
        RegCloseKey(key);
        if (!armed) {
            break;
        }
    }
    free(watch);
    return 0;
}

int scui_watch_text_scale(void (*changed)(void *), void *context) {
    TextScaleWatch *watch = malloc(sizeof(*watch));
    if (watch == NULL) {
        return 0;
    }
    watch->changed = changed;
    watch->context = context;
    HANDLE thread = CreateThread(NULL, 0, watch_text_scale, watch, 0, NULL);
    if (thread == NULL) {
        free(watch);
        return 0;
    }
    CloseHandle(thread);
    return 1;
}

#else
typedef int scui_text_scale_is_windows_only;
#endif
