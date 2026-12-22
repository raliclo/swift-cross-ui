// Location on Linux.
//
// GeoClue (org.freedesktop.GeoClue2, on the system bus) is the location service of every Linux
// desktop. An app outside a sandbox talks to it directly, as WebKitGTK and Qt do; GeoClue asks the
// session's agent (the desktop shell) whether the app may, and answers Start with AccessDenied
// when not. Inside Flatpak or Snap the system bus is closed, and org.freedesktop.portal.Location
// (xdg-desktop-portal, session bus) is the way: it asks the user and speaks to GeoClue itself.
// SCUI_LOCATION_PORTAL=1 takes that way outside a sandbox, for tests.
//
// Each request has a GeoClue client of its own (CreateClient), because the distance threshold and
// the accuracy belong to the client, and GetClient gives a process the same one every time.
//
// Linux 上的位置。GeoClue(system bus 上的 org.freedesktop.GeoClue2)是每個 Linux 桌面的定位服務。sandbox 之外的 app 直接與它溝通，
// WebKitGTK 與 Qt 也是如此;GeoClue 會問 session 的 agent(桌面 shell)這個 app 可否使用，不可以時以 AccessDenied 回答 Start。在 Flatpak
// 或 Snap 裡 system bus 是關閉的，要走 org.freedesktop.portal.Location(xdg-desktop-portal,session bus):由它詢問使用者並與
// GeoClue 溝通。SCUI_LOCATION_PORTAL=1 可在 sandbox 之外走這條路，供測試使用。每個要求各有自己的 GeoClue client(CreateClient),
// 因為距離門檻與精確度屬於 client,而 GetClient 每次都給同一個行程同一個。

#include "include/gtk_location.h"

#include <glib.h>
#include <math.h>

#if defined(__linux__)
#include <gio/gio.h>
#include <string.h>
#include <unistd.h>

#define GEOCLUE "org.freedesktop.GeoClue2"
#define GEOCLUE_CLIENT GEOCLUE ".Client"
#define PORTAL "org.freedesktop.portal.Desktop"
#define PORTAL_PATH "/org/freedesktop/portal/desktop"
#define PORTAL_LOCATION "org.freedesktop.portal.Location"

struct scui_location {
    int references;
    gboolean stopped;
    gboolean portal;
    char *app_id;
    double accuracy;
    double distance;
    scui_location_event event;
    void *context;
    GCancellable *cancellable;
    GDBusConnection *bus;
    char *path; // GeoClue's client, or the portal's session / GeoClue 的 client,或 portal 的 session
    guint updated;
    guint response;
};

static gboolean use_portal(void) {
    const char *forced = g_getenv("SCUI_LOCATION_PORTAL");
    return (forced != NULL && strcmp(forced, "1") == 0) || access("/.flatpak-info", F_OK) == 0 ||
           g_getenv("SNAP") != NULL;
}

const char *scui_location_service(void) { return use_portal() ? "xdg-desktop-portal" : "GeoClue"; }

static scui_location *retain(scui_location *location) {
    location->references++;
    return location;
}

static void drop(scui_location *location) {
    if (--location->references > 0) {
        return;
    }
    g_clear_object(&location->cancellable);
    g_clear_object(&location->bus);
    g_free(location->path);
    g_free(location->app_id);
    g_free(location);
}

static void emit(scui_location *location, int status, const scui_location_fix *fix,
                 const char *call, const char *answer) {
    if (!location->stopped) {
        location->event(location->context, status, fix, call, answer);
    }
}

static int status_for(const GError *error) {
    if (g_error_matches(error, G_DBUS_ERROR, G_DBUS_ERROR_ACCESS_DENIED) ||
        g_error_matches(error, G_DBUS_ERROR, G_DBUS_ERROR_AUTH_FAILED)) {
        return SCUI_LOCATION_DENIED;
    }
    if (
        g_error_matches(error, G_DBUS_ERROR, G_DBUS_ERROR_SERVICE_UNKNOWN) ||
        g_error_matches(error, G_DBUS_ERROR, G_DBUS_ERROR_NAME_HAS_NO_OWNER) ||
        g_error_matches(error, G_DBUS_ERROR, G_DBUS_ERROR_NO_SERVER) ||
        g_error_matches(error, G_DBUS_ERROR, G_DBUS_ERROR_SPAWN_SERVICE_NOT_FOUND) ||
        g_error_matches(error, G_DBUS_ERROR, G_DBUS_ERROR_UNKNOWN_INTERFACE) ||
        g_error_matches(error, G_DBUS_ERROR, G_DBUS_ERROR_UNKNOWN_METHOD)) {
        return SCUI_LOCATION_UNAVAILABLE;
    }
    return SCUI_LOCATION_FAILED;
}

// The reply of a call made for `location`, or NULL after its error was sent. Takes the reference
// the call held; the caller has `location` until it calls drop.
// 為 `location` 所做呼叫的回覆，或在送出錯誤之後回傳 NULL。
static GVariant *reply_of(GObject *source, GAsyncResult *result, scui_location *location,
                          const char *call) {
    GError *error = NULL;
    GVariant *reply = g_dbus_connection_call_finish(G_DBUS_CONNECTION(source), result, &error);
    if (reply == NULL) {
        char *name = g_dbus_error_get_remote_error(error);
        g_dbus_error_strip_remote_error(error);
        char *answer = g_strdup_printf("%s%s%s", name != NULL ? name : "", name != NULL ? ": " : "",
                                       error->message);
        emit(location, status_for(error), NULL, call, answer);
        g_free(answer);
        g_free(name);
        g_error_free(error);
    }
    return reply;
}

static double number(GVariant *dictionary, const char *key, double unknown_below) {
    double value = NAN;
    if (!g_variant_lookup(dictionary, key, "d", &value) || value < unknown_below) {
        return NAN;
    }
    return value;
}

// GeoClue's Location properties and the portal's location dictionary have the same keys.
// GeoClue 的 Location 屬性與 portal 的位置字典使用相同的鍵。
static void send_fix(scui_location *location, GVariant *dictionary, const char *call) {
    scui_location_fix fix = {
        .latitude = number(dictionary, "Latitude", -90),
        .longitude = number(dictionary, "Longitude", -180),
        .accuracy = number(dictionary, "Accuracy", 0),
        .altitude = number(dictionary, "Altitude", -1e7), // -DBL_MAX when unknown / 未知時為 -DBL_MAX
        .speed = number(dictionary, "Speed", 0),
        .heading = number(dictionary, "Heading", 0),
        .timestamp = (double)g_get_real_time() / 1e6,
    };
    guint64 seconds = 0, microseconds = 0;
    if (g_variant_lookup(dictionary, "Timestamp", "(tt)", &seconds, &microseconds) && seconds > 0) {
        fix.timestamp = (double)seconds + (double)microseconds / 1e6;
    }
    if (isnan(fix.latitude) || isnan(fix.longitude)) {
        emit(location, SCUI_LOCATION_WAITING, NULL, call, "a location without coordinates");
        return;
    }
    emit(location, SCUI_LOCATION_FIX, &fix, call, "a location");
}

// ------------------------------------------------------------------------------- GeoClue

static void geoclue_got_location(GObject *source, GAsyncResult *result, gpointer data) {
    scui_location *location = data;
    GVariant *reply = reply_of(source, result, location, "Location.GetAll");
    if (reply != NULL) {
        GVariant *properties = NULL;
        g_variant_get(reply, "(@a{sv})", &properties);
        send_fix(location, properties, "Client.LocationUpdated");
        g_variant_unref(properties);
        g_variant_unref(reply);
    }
    drop(location);
}

static void geoclue_updated(GDBusConnection *bus, const gchar *sender, const gchar *path,
                            const gchar *interface, const gchar *signal, GVariant *parameters,
                            gpointer data) {
    (void)sender, (void)path, (void)interface, (void)signal;
    scui_location *location = data;
    const char *old = NULL, *new = NULL;
    g_variant_get(parameters, "(&o&o)", &old, &new);
    if (location->stopped || strcmp(new, "/") == 0) {
        return;
    }
    g_dbus_connection_call(bus, GEOCLUE, new, "org.freedesktop.DBus.Properties", "GetAll",
                           g_variant_new("(s)", GEOCLUE ".Location"), G_VARIANT_TYPE("(a{sv})"),
                           G_DBUS_CALL_FLAGS_NONE, -1, location->cancellable, geoclue_got_location,
                           retain(location));
}

static void geoclue_got_level(GObject *source, GAsyncResult *result, gpointer data) {
    scui_location *location = data;
    GVariant *reply = g_dbus_connection_call_finish(G_DBUS_CONNECTION(source), result, NULL);
    if (reply != NULL) {
        GVariant *value = NULL;
        g_variant_get(reply, "(v)", &value);
        if (g_variant_is_of_type(value, G_VARIANT_TYPE_UINT32) && g_variant_get_uint32(value) == 0) {
            emit(location, SCUI_LOCATION_WAITING, NULL, "Manager.AvailableAccuracyLevel",
                 "0: no source, or location is off in the desktop's settings");
        }
        g_variant_unref(value);
        g_variant_unref(reply);
    }
    drop(location);
}

static void geoclue_started(GObject *source, GAsyncResult *result, gpointer data) {
    scui_location *location = data;
    GVariant *reply = reply_of(source, result, location, "Client.Start");
    if (reply != NULL) {
        g_variant_unref(reply);
        emit(location, SCUI_LOCATION_STARTED, NULL, "Client.Start", "started");
        if (!location->stopped) {
            g_dbus_connection_call(
                location->bus, GEOCLUE, "/org/freedesktop/GeoClue2/Manager",
                "org.freedesktop.DBus.Properties", "Get",
                g_variant_new("(ss)", GEOCLUE ".Manager", "AvailableAccuracyLevel"),
                G_VARIANT_TYPE("(v)"), G_DBUS_CALL_FLAGS_NONE, -1, location->cancellable,
                geoclue_got_level, retain(location));
        }
    }
    drop(location);
}

static void geoclue_set(scui_location *location, const char *property, GVariant *value) {
    // Sent in order on one connection, so all are set when Start arrives; Start reports what is
    // wrong. / 在同一條連線上依序送出，所以 Start 抵達時都已設定；有問題時由 Start 回報。
    g_dbus_connection_call(location->bus, GEOCLUE, location->path,
                           "org.freedesktop.DBus.Properties", "Set",
                           g_variant_new("(ssv)", GEOCLUE_CLIENT, property, value), NULL,
                           G_DBUS_CALL_FLAGS_NONE, -1, NULL, NULL, NULL);
}

static guint32 geoclue_level(double accuracy) {
    if (accuracy <= 50) return 8;     // exact
    if (accuracy <= 1000) return 6;   // street
    if (accuracy <= 10000) return 5;  // neighbourhood
    if (accuracy <= 50000) return 4;  // city
    return 1;                         // country
}

static void geoclue_got_client(GObject *source, GAsyncResult *result, gpointer data) {
    scui_location *location = data;
    // Without an agent for the user GeoClue never answers, and the call times out: say what is missing.
    // 使用者沒有 agent 時 GeoClue 永遠不回答，呼叫會逾時：說明缺了什麼。
    GVariant *reply = reply_of(source, result, location,
                               "Manager.CreateClient (answered once the session has a GeoClue agent)");
    if (reply != NULL) {
        g_variant_get(reply, "(o)", &location->path);
        g_variant_unref(reply);
        if (location->stopped) { // stopped while it was being made / 建立途中就被停止
            g_dbus_connection_call(location->bus, GEOCLUE, "/org/freedesktop/GeoClue2/Manager",
                                   GEOCLUE ".Manager", "DeleteClient",
                                   g_variant_new("(o)", location->path), NULL,
                                   G_DBUS_CALL_FLAGS_NONE, -1, NULL, NULL, NULL);
        } else {
            location->updated = g_dbus_connection_signal_subscribe(
                location->bus, GEOCLUE, GEOCLUE_CLIENT, "LocationUpdated", location->path, NULL,
                G_DBUS_SIGNAL_FLAGS_NONE, geoclue_updated, location, NULL);
            geoclue_set(location, "DesktopId", g_variant_new_string(location->app_id));
            geoclue_set(location, "DistanceThreshold",
                        g_variant_new_uint32((guint32)MIN(location->distance, 4e9)));
            geoclue_set(location, "RequestedAccuracyLevel",
                        g_variant_new_uint32(geoclue_level(location->accuracy)));
            // No timeout: the agent may be asking the user. / 沒有逾時:agent 可能正在詢問使用者。
            g_dbus_connection_call(location->bus, GEOCLUE, location->path, GEOCLUE_CLIENT, "Start",
                                   NULL, NULL, G_DBUS_CALL_FLAGS_NONE, G_MAXINT,
                                   location->cancellable, geoclue_started, retain(location));
        }
    }
    drop(location);
}

// ---------------------------------------------------------------------------- the portal

static void portal_updated(GDBusConnection *bus, const gchar *sender, const gchar *path,
                           const gchar *interface, const gchar *signal, GVariant *parameters,
                           gpointer data) {
    (void)bus, (void)sender, (void)path, (void)interface, (void)signal;
    scui_location *location = data;
    const char *session = NULL;
    GVariant *dictionary = NULL;
    g_variant_get(parameters, "(&o@a{sv})", &session, &dictionary);
    if (location->path != NULL && strcmp(session, location->path) == 0) {
        send_fix(location, dictionary, "Location.LocationUpdated");
    }
    g_variant_unref(dictionary);
}

static void portal_responded(GDBusConnection *bus, const gchar *sender, const gchar *path,
                             const gchar *interface, const gchar *signal, GVariant *parameters,
                             gpointer data) {
    (void)sender, (void)path, (void)interface, (void)signal;
    scui_location *location = data;
    guint32 response = 2;
    g_variant_get(parameters, "(u@a{sv})", &response, NULL);
    g_dbus_connection_signal_unsubscribe(bus, location->response);
    location->response = 0;
    char *answer = g_strdup_printf("Response %u", response);
    emit(location,
         response == 0   ? SCUI_LOCATION_STARTED
         : response == 1 ? SCUI_LOCATION_DENIED
                         : SCUI_LOCATION_FAILED,
         NULL, "Location.Start", answer);
    g_free(answer);
}

static void portal_start_sent(GObject *source, GAsyncResult *result, gpointer data) {
    scui_location *location = data;
    GVariant *reply = reply_of(source, result, location, "Location.Start");
    if (reply != NULL) {
        g_variant_unref(reply);
    }
    drop(location);
}

static char *portal_token(void) {
    static guint next = 0;
    return g_strdup_printf("scui_location_%u", next++);
}

static void portal_got_session(GObject *source, GAsyncResult *result, gpointer data) {
    scui_location *location = data;
    GVariant *reply = reply_of(source, result, location, "Location.CreateSession");
    if (reply != NULL) {
        g_variant_get(reply, "(o)", &location->path);
        g_variant_unref(reply);
        if (location->stopped) {
            g_dbus_connection_call(location->bus, PORTAL, location->path,
                                   "org.freedesktop.portal.Session", "Close", NULL, NULL,
                                   G_DBUS_CALL_FLAGS_NONE, -1, NULL, NULL, NULL);
        } else {
            location->updated = g_dbus_connection_signal_subscribe(
                location->bus, PORTAL, PORTAL_LOCATION, "LocationUpdated", PORTAL_PATH, NULL,
                G_DBUS_SIGNAL_FLAGS_NONE, portal_updated, location, NULL);
            // The request's path is known before it exists, so its answer cannot be missed.
            // 要求的路徑在它存在之前就已知，所以不會錯過它的回答。
            char *token = portal_token();
            char *sender = g_strdelimit(
                g_strdup(g_dbus_connection_get_unique_name(location->bus) + 1), ".", '_');
            char *request = g_strdup_printf(PORTAL_PATH "/request/%s/%s", sender, token);
            location->response = g_dbus_connection_signal_subscribe(
                location->bus, PORTAL, "org.freedesktop.portal.Request", "Response", request, NULL,
                G_DBUS_SIGNAL_FLAGS_NONE, portal_responded, location, NULL);
            GVariantBuilder options;
            g_variant_builder_init(&options, G_VARIANT_TYPE_VARDICT);
            g_variant_builder_add(&options, "{sv}", "handle_token", g_variant_new_string(token));
            g_dbus_connection_call(location->bus, PORTAL, PORTAL_PATH, PORTAL_LOCATION, "Start",
                                   g_variant_new("(osa{sv})", location->path, "", &options),
                                   G_VARIANT_TYPE("(o)"), G_DBUS_CALL_FLAGS_NONE, G_MAXINT,
                                   location->cancellable, portal_start_sent, retain(location));
            g_free(request);
            g_free(sender);
            g_free(token);
        }
    }
    drop(location);
}

static guint32 portal_level(double accuracy) {
    if (accuracy <= 50) return 5;     // exact
    if (accuracy <= 1000) return 4;   // street
    if (accuracy <= 10000) return 3;  // neighbourhood
    if (accuracy <= 50000) return 2;  // city
    return 1;                         // country
}

// -------------------------------------------------------------------------- start and stop

static void got_bus(GObject *source, GAsyncResult *result, gpointer data) {
    (void)source;
    scui_location *location = data;
    GError *error = NULL;
    location->bus = g_bus_get_finish(result, &error);
    if (location->bus == NULL) {
        emit(location, SCUI_LOCATION_UNAVAILABLE, NULL,
             location->portal ? "g_bus_get(session)" : "g_bus_get(system)", error->message);
        g_error_free(error);
    } else if (!location->stopped && location->portal) {
        char *token = portal_token();
        GVariantBuilder options;
        g_variant_builder_init(&options, G_VARIANT_TYPE_VARDICT);
        g_variant_builder_add(&options, "{sv}", "session_handle_token", g_variant_new_string(token));
        g_variant_builder_add(&options, "{sv}", "distance-threshold",
                              g_variant_new_uint32((guint32)MIN(location->distance, 4e9)));
        g_variant_builder_add(&options, "{sv}", "accuracy",
                              g_variant_new_uint32(portal_level(location->accuracy)));
        g_dbus_connection_call(location->bus, PORTAL, PORTAL_PATH, PORTAL_LOCATION, "CreateSession",
                               g_variant_new("(a{sv})", &options), G_VARIANT_TYPE("(o)"),
                               G_DBUS_CALL_FLAGS_NONE, -1, NULL, portal_got_session,
                               retain(location));
        g_free(token);
    } else if (!location->stopped) {
        g_dbus_connection_call(location->bus, GEOCLUE, "/org/freedesktop/GeoClue2/Manager",
                               GEOCLUE ".Manager", "CreateClient", NULL, G_VARIANT_TYPE("(o)"),
                               G_DBUS_CALL_FLAGS_NONE, -1, NULL, geoclue_got_client,
                               retain(location));
    }
    drop(location);
}

scui_location *scui_location_start(const char *app_id, double accuracy, double distance,
                                   scui_location_event event, void *context) {
    scui_location *location = g_new0(scui_location, 1);
    location->references = 1;
    location->portal = use_portal();
    location->app_id = g_strdup(app_id);
    location->accuracy = accuracy;
    location->distance = distance;
    location->event = event;
    location->context = context;
    location->cancellable = g_cancellable_new();
    g_bus_get(location->portal ? G_BUS_TYPE_SESSION : G_BUS_TYPE_SYSTEM, NULL, got_bus,
              retain(location));
    return location;
}

void scui_location_stop(scui_location *location) {
    location->stopped = TRUE;
    g_cancellable_cancel(location->cancellable);
    if (location->bus != NULL) {
        if (location->updated != 0) {
            g_dbus_connection_signal_unsubscribe(location->bus, location->updated);
        }
        if (location->response != 0) {
            g_dbus_connection_signal_unsubscribe(location->bus, location->response);
        }
        if (location->path != NULL && location->portal) {
            g_dbus_connection_call(location->bus, PORTAL, location->path,
                                   "org.freedesktop.portal.Session", "Close", NULL, NULL,
                                   G_DBUS_CALL_FLAGS_NONE, -1, NULL, NULL, NULL);
        } else if (location->path != NULL) {
            // Deleting the client stops it too; Stop says so to an older GeoClue.
            // 刪除 client 也會停止它;Stop 是說給較舊的 GeoClue 聽的。
            g_dbus_connection_call(location->bus, GEOCLUE, location->path, GEOCLUE_CLIENT, "Stop",
                                   NULL, NULL, G_DBUS_CALL_FLAGS_NONE, -1, NULL, NULL, NULL);
            g_dbus_connection_call(location->bus, GEOCLUE, "/org/freedesktop/GeoClue2/Manager",
                                   GEOCLUE ".Manager", "DeleteClient",
                                   g_variant_new("(o)", location->path), NULL,
                                   G_DBUS_CALL_FLAGS_NONE, -1, NULL, NULL, NULL);
        }
    }
    drop(location);
}

#else

const char *scui_location_service(void) { return "none"; }

scui_location *scui_location_start(const char *app_id, double accuracy, double distance,
                                   scui_location_event event, void *context) {
    (void)app_id, (void)accuracy, (void)distance, (void)event, (void)context;
    return NULL;
}

void scui_location_stop(scui_location *location) { (void)location; }

#endif
