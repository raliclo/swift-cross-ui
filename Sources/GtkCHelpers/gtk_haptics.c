// Haptics on Linux, by both services a Linux system can have.
//
// 1. feedbackd (org.sigxcpu.Feedback), the haptics daemon of Phosh and other phone sessions. Its
//    Haptic interface is exported only when it found a vibrator.
// 2. The kernel: an input device with force feedback, FF_RUMBLE (phone vibrators) or FF_HAPTIC
//    (haptic touchpads, Linux 6.18). Whether one exists is read from sysfs, which any user may;
//    playing opens /dev/input, which needs an ACL. A gamepad also rumbles, but it is not what the
//    user is touching when a button in a window answers, so it is left out.
//
// The XDG portals have no haptics: xdg-desktop-portal's "Feedback portal" request (#929) was
// closed without one (checked 2026-12-22).
//
// Linux 的觸覺，使用 Linux 系統可能具有的兩種服務。1. feedbackd,Phosh 等手機工作階段的觸覺 daemon,只有找到震動器時才
// 匯出 Haptic 介面。2. 核心：具有 force feedback 的輸入裝置,FF_RUMBLE(手機震動器)或 FF_HAPTIC(觸覺觸控板,Linux 6.18)。
// 是否存在由 sysfs 讀取，任何使用者都可以；播放要開啟 /dev/input,需要 ACL。遊戲手把也會震動，但視窗裡的按鈕回應時使用者
// 碰的不是它，所以排除。XDG portal 沒有觸覺:xdg-desktop-portal 的「Feedback portal」要求(#929)已關閉而未加入(2026-12-22 查證)。

#include "include/gtk_haptics.h"

#include <glib.h>

#if defined(__linux__)
#include <errno.h>
#include <fcntl.h>
#include <gio/gio.h>
#include <linux/input.h>
#include <string.h>
#include <sys/ioctl.h>
#include <unistd.h>

#define SCUI_FF_HAPTIC 0x4f // newer than most linux/input.h / 比多數 linux/input.h 新

// struct ff_haptic_effect of Linux 6.18. / Linux 6.18 的 struct ff_haptic_effect。
typedef struct {
    uint16_t hid_usage;
    uint16_t vendor_id;
    uint8_t vendor_waveform_page;
    uint16_t intensity; // percent / 百分比
    uint16_t repeat_count;
    uint16_t retrigger_period;
} HapticEffect;

typedef struct {
    char *app_id;
    double *strengths;
    uint32_t *milliseconds;
    int count;
    scui_haptics_done done;
    void *context;
    int status;
    const char *call;
    GString *answer;
} HapticsRequest;

static gboolean report(gpointer data) {
    HapticsRequest *request = data;
    request->done(request->context, request->status, request->call, request->answer->str);
    g_free(request->app_id);
    g_free(request->strengths);
    g_free(request->milliseconds);
    g_string_free(request->answer, TRUE);
    g_free(request);
    return G_SOURCE_REMOVE;
}

static gboolean play_with_feedbackd(HapticsRequest *request) {
    GError *error = NULL;
    GDBusConnection *bus = g_bus_get_sync(G_BUS_TYPE_SESSION, NULL, &error);
    if (bus == NULL) {
        g_string_append_printf(request->answer, "feedbackd: %s", error->message);
        g_error_free(error);
        return FALSE;
    }
    GVariantBuilder pattern;
    g_variant_builder_init(&pattern, G_VARIANT_TYPE("a(du)"));
    for (int i = 0; i < request->count; i++) {
        g_variant_builder_add(&pattern, "(du)", request->strengths[i], request->milliseconds[i]);
    }
    GVariant *reply = g_dbus_connection_call_sync(
        bus, "org.sigxcpu.Feedback", "/org/sigxcpu/Feedback", "org.sigxcpu.Feedback.Haptic",
        "Vibrate", g_variant_new("(sa(du))", request->app_id, &pattern), G_VARIANT_TYPE("(b)"),
        G_DBUS_CALL_FLAGS_NONE, 3000, NULL, &error);
    gboolean played = FALSE;
    if (reply != NULL) {
        g_variant_get(reply, "(b)", &played);
        g_variant_unref(reply);
        // FALSE from a daemon that has a vibrator: turned off in its profile, or busy.
        // 有震動器的 daemon 回答 FALSE:在其 profile 中關閉了，或正忙。
        g_string_append_printf(request->answer, "feedbackd: %s", played ? "true" : "false");
        if (!played) {
            request->status = -1;
        }
    } else {
        g_dbus_error_strip_remote_error(error);
        g_string_append_printf(request->answer, "feedbackd: %s", error->message);
        g_error_free(error);
    }
    g_object_unref(bus);
    return played;
}

// Bit `bit` of a sysfs capability file: 64-bit hex words, the lowest last.
// sysfs capability 檔的第 `bit` 個位元：以十六進位表示的 64 位元字組，最低的在最後。
static gboolean has_capability(const char *event, const char *kind, unsigned bit) {
    char *path = g_strdup_printf("/sys/class/input/%s/device/capabilities/%s", event, kind);
    char *text = NULL;
    gboolean result = FALSE;
    if (g_file_get_contents(path, &text, NULL, NULL)) {
        const unsigned width = 8 * sizeof(long);
        char **words = g_strsplit_set(g_strstrip(text), " ", -1);
        guint index = bit / width, count = g_strv_length(words);
        if (index < count) {
            result = (g_ascii_strtoull(words[count - 1 - index], NULL, 16) >> (bit % width)) & 1;
        }
        g_strfreev(words);
        g_free(text);
    }
    g_free(path);
    return result;
}

static gboolean send_play(int device, int effect, int value) {
    struct input_event event;
    memset(&event, 0, sizeof event);
    event.type = EV_FF;
    event.code = (uint16_t)effect;
    event.value = value;
    return write(device, &event, sizeof event) == (ssize_t)sizeof event;
}

static gboolean play_on_device(HapticsRequest *request, const char *event, gboolean haptic) {
    char *path = g_strdup_printf("/dev/input/%s", event);
    int device = open(path, O_RDWR | O_CLOEXEC);
    gboolean played = FALSE;
    if (device < 0) {
        g_string_append_printf(request->answer, "; %s: %s", path, g_strerror(errno));
        g_free(path);
        return FALSE;
    }
    for (int i = 0; i < request->count; i++) {
        double strength = CLAMP(request->strengths[i], 0, 1);
        uint32_t length = MIN(request->milliseconds[i], 1000);
        if (strength > 0) {
            struct ff_effect effect;
            memset(&effect, 0, sizeof effect);
            effect.id = -1;
            effect.replay.length = (uint16_t)length;
            if (haptic) {
                HapticEffect click = {.hid_usage = 0x1003, // HID haptics: click
                                      .intensity = (uint16_t)(strength * 100)};
                effect.type = SCUI_FF_HAPTIC;
                memcpy(&effect.u, &click, sizeof click);
            } else {
                effect.type = FF_RUMBLE;
                effect.u.rumble.strong_magnitude = (uint16_t)(strength * 0xFFFF);
                effect.u.rumble.weak_magnitude = (uint16_t)(strength * 0xFFFF);
            }
            if (ioctl(device, EVIOCSFF, &effect) < 0 || !send_play(device, effect.id, 1)) {
                g_string_append_printf(request->answer, "; %s: %s", path, g_strerror(errno));
                played = FALSE;
                break;
            }
            g_usleep(length * 1000);
            send_play(device, effect.id, 0);
            ioctl(device, EVIOCRMFF, effect.id);
            played = TRUE;
        } else {
            g_usleep(length * 1000);
        }
    }
    if (played) {
        g_string_append_printf(request->answer, "; %s took the %s effect", path,
                               haptic ? "FF_HAPTIC" : "FF_RUMBLE");
    }
    close(device);
    g_free(path);
    return played;
}

static gpointer play_thread(gpointer data) {
    HapticsRequest *request = data;
    request->call = "org.sigxcpu.Feedback.Haptic.Vibrate";
    if (play_with_feedbackd(request)) {
        request->status = 1;
        g_idle_add(report, request);
        return NULL;
    }
    // The daemon has a vibrator and said no, which is the user's setting: respect it.
    // daemon 有震動器而回答不要，那是使用者的設定：尊重它。
    if (request->status == -1) {
        g_idle_add(report, request);
        return NULL;
    }
    request->call = "EVIOCSFF";
    GDir *directory = g_dir_open("/sys/class/input", 0, NULL);
    const char *name;
    int devices = 0, candidates = 0;
    while (directory != NULL && request->status != 1 &&
           (name = g_dir_read_name(directory)) != NULL) {
        if (!g_str_has_prefix(name, "event")) {
            continue;
        }
        devices++;
        gboolean haptic = has_capability(name, "ff", SCUI_FF_HAPTIC);
        if ((!haptic && !has_capability(name, "ff", FF_RUMBLE)) ||
            has_capability(name, "key", BTN_JOYSTICK) || has_capability(name, "key", BTN_GAMEPAD)) {
            continue;
        }
        candidates++;
        request->status = play_on_device(request, name, haptic) ? 1 : -1;
    }
    if (directory != NULL) {
        g_dir_close(directory);
    }
    if (candidates == 0) {
        g_string_append_printf(request->answer,
                               "; none of the %d devices in /sys/class/input has FF_RUMBLE or "
                               "FF_HAPTIC",
                               devices);
    }
    g_idle_add(report, request);
    return NULL;
}

void scui_haptics_play(const char *app_id, const double *strengths, const uint32_t *milliseconds,
                       int count, scui_haptics_done done, void *context) {
    HapticsRequest *request = g_new0(HapticsRequest, 1);
    request->app_id = g_strdup(app_id);
    request->strengths = g_memdup2(strengths, (gsize)count * sizeof *strengths);
    request->milliseconds = g_memdup2(milliseconds, (gsize)count * sizeof *milliseconds);
    request->count = count;
    request->done = done;
    request->context = context;
    request->answer = g_string_new(NULL);
    // Off the main thread: a D-Bus reply can take seconds and the pulses are timed by sleeping.
    // 不在主執行緒上:D-Bus 的回覆可能要數秒，而脈衝以 sleep 計時。
    g_thread_unref(g_thread_new("scui-haptics", play_thread, request));
}

#else

void scui_haptics_play(const char *app_id, const double *strengths, const uint32_t *milliseconds,
                       int count, scui_haptics_done done, void *context) {
    (void)app_id;
    (void)strengths;
    (void)milliseconds;
    (void)count;
    done(context, 0, "scui_haptics_play", "only for Linux");
}

#endif
