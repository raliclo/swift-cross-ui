#include "include/gtk_motion.h"

#include <glib.h>

#if defined(__linux__)
#include <gio/gio.h>

int scui_sensor_proxy_has(const char *property, char *answer, int size) {
    GError *error = NULL;
    GVariant *reply = NULL;
    GDBusConnection *bus = g_bus_get_sync(G_BUS_TYPE_SYSTEM, NULL, &error);
    if (bus != NULL) {
        reply = g_dbus_connection_call_sync(
            bus, "net.hadess.SensorProxy", "/net/hadess/SensorProxy", "org.freedesktop.DBus.Properties",
            "Get", g_variant_new("(ss)", "net.hadess.SensorProxy", property), G_VARIANT_TYPE("(v)"),
            G_DBUS_CALL_FLAGS_NONE, 2000, NULL, &error);
        g_object_unref(bus);
    }
    if (reply == NULL) {
        g_strlcpy(answer, error->message, (gsize)size);
        g_error_free(error);
        return 0;
    }
    GVariant *value = NULL;
    g_variant_get(reply, "(v)", &value);
    int result = g_variant_is_of_type(value, G_VARIANT_TYPE_BOOLEAN) && g_variant_get_boolean(value);
    g_strlcpy(answer, result ? "true" : "false", (gsize)size);
    g_variant_unref(value);
    g_variant_unref(reply);
    return result;
}

#else
int scui_sensor_proxy_has(const char *property, char *answer, int size) {
    (void)property;
    g_strlcpy(answer, "Linux only", (gsize)size);
    return 0;
}
#endif
