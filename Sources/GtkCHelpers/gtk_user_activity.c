// KDE Connect over D-Bus, for activities that go from one device to another.
//
// A Linux desktop has no service an application gives its current activity to: neither the freedesktop
// specifications nor xdg-desktop-portal's data/ has such an interface (checked 2026-12-25). What a user has who moves
// between devices is KDE Connect, on KDE and elsewhere, with an app for Android and iOS: its share plugin sends a URL to a
// paired device, and that device opens it. The Android app opens any URL (Intent.ACTION_VIEW), so an activity's link opens
// the app there. The desktop opens http, https and mailto only, and says what else it received in the signal shareReceived,
// which is what scui_kdeconnect_listen hears: a running app continues the activity.
//
// Never started from here (NO_AUTO_START): it opens the machine to the network, which is the user's decision.
//
// 經由 D-Bus 使用 KDE Connect,讓活動從一台裝置到另一台。Linux 桌面沒有讓 app 交出目前活動的服務:freedesktop 的規格與 xdg-desktop-portal 的 data/ 都沒有
// 這樣的介面(2026-12-25 查證)。會在裝置間移動的使用者所擁有的是 KDE Connect(KDE 與其他桌面都有，也有 Android 與 iOS 的 app):它的 share plugin 把 URL
// 送到已配對的裝置，由該裝置開啟。Android app 會開啟任何 URL(Intent.ACTION_VIEW),所以活動的連結會在那裡開啟 app。桌面版只開啟 http、https 與 mailto,
// 收到的其他 URL 則以 signal shareReceived 說出，scui_kdeconnect_listen 聽的就是它：執行中的 app 會繼續該活動。
// 絕不從這裡啟動它(NO_AUTO_START):它會讓機器對網路開放，那是使用者的決定。

#include "include/gtk_user_activity.h"

#include <gio/gio.h>

#define SERVICE "org.kde.kdeconnect"
#define SHARE_INTERFACE "org.kde.kdeconnect.device.share"

static void say(char *answer, int size, GError *error) {
    if (answer != NULL && size > 0) {
        g_strlcpy(answer, error != NULL ? error->message : "no session bus", (gsize)size);
    }
    g_clear_error(&error);
}

int scui_kdeconnect_devices(void (*found)(void *context, const char *id, const char *name),
                            void *context, char *answer, int size) {
    GError *error = NULL;
    GDBusConnection *bus = g_bus_get_sync(G_BUS_TYPE_SESSION, NULL, &error);
    if (bus == NULL) {
        say(answer, size, error);
        return -1;
    }
    // (only the ones in reach, only the paired ones) / (只要連得到的，只要已配對的)
    GVariant *reply = g_dbus_connection_call_sync(
        bus, SERVICE, "/modules/kdeconnect", "org.kde.kdeconnect.daemon", "deviceNames",
        g_variant_new("(bb)", TRUE, TRUE), G_VARIANT_TYPE("(a{ss})"),
        G_DBUS_CALL_FLAGS_NO_AUTO_START, 1500, NULL, &error);
    g_object_unref(bus);
    if (reply == NULL) {
        say(answer, size, error);
        return -1;
    }
    int count = 0;
    GVariantIter *devices = NULL;
    const char *id = NULL, *name = NULL;
    g_variant_get(reply, "(a{ss})", &devices);
    while (g_variant_iter_loop(devices, "{&s&s}", &id, &name)) {
        count++;
        found(context, id, name);
    }
    g_variant_iter_free(devices);
    g_variant_unref(reply);
    if (answer != NULL && size > 0) {
        g_snprintf(answer, (gulong)size, "%d paired and in reach", count);
    }
    return count;
}

int scui_kdeconnect_send(const char *id, const char *url, char *answer, int size) {
    GError *error = NULL;
    GDBusConnection *bus = g_bus_get_sync(G_BUS_TYPE_SESSION, NULL, &error);
    if (bus == NULL) {
        say(answer, size, error);
        return 0;
    }
    char *path = g_strdup_printf("/modules/kdeconnect/devices/%s/share", id);
    GVariant *reply = NULL;
    if (g_variant_is_object_path(path)) {
        reply = g_dbus_connection_call_sync(bus, SERVICE, path, SHARE_INTERFACE, "shareUrl",
                                            g_variant_new("(s)", url), NULL,
                                            G_DBUS_CALL_FLAGS_NO_AUTO_START, 3000, NULL, &error);
    } else {
        g_set_error(&error, G_IO_ERROR, G_IO_ERROR_INVALID_ARGUMENT, "not a device: %s", id);
    }
    g_free(path);
    g_object_unref(bus);
    if (reply == NULL) {
        say(answer, size, error);
        return 0;
    }
    g_variant_unref(reply);
    return 1;
}

static void share_received(GDBusConnection *bus, const char *sender, const char *path,
                           const char *interface, const char *signal, GVariant *parameters,
                           gpointer data) {
    (void)bus, (void)sender, (void)path, (void)interface, (void)signal;
    void (*received)(const char *) = (void (*)(const char *))data;
    if (g_variant_is_of_type(parameters, G_VARIANT_TYPE("(s)"))) {
        const char *url = NULL;
        g_variant_get(parameters, "(&s)", &url);
        received(url);
    }
}

void scui_kdeconnect_listen(void (*received)(const char *url)) {
    // Kept for as long as the app runs. / 在 app 執行期間一直保留。
    GDBusConnection *bus = g_bus_get_sync(G_BUS_TYPE_SESSION, NULL, NULL);
    if (bus != NULL) {
        g_dbus_connection_signal_subscribe(bus, SERVICE, SHARE_INTERFACE, "shareReceived", NULL,
                                           NULL, G_DBUS_SIGNAL_FLAGS_NONE, share_received,
                                           (gpointer)received, NULL);
    }
}
