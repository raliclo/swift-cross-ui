// UnifiedPush over D-Bus, the connector side. See gtk_unifiedpush.h.
// 經由 D-Bus 的 UnifiedPush 連接端。見 gtk_unifiedpush.h。

#include "gtk_unifiedpush.h"

#include <string.h>

#define SCUI_UP_CONNECTOR_PATH "/org/unifiedpush/Connector"
#define SCUI_UP_DISTRIBUTOR_PATH "/org/unifiedpush/Distributor"
#define SCUI_UP_DISTRIBUTOR_PREFIX "org.unifiedpush.Distributor."

// Both connector interfaces: KUnifiedPush calls Connector1 for a client that
// registered through Distributor1 and Connector2 for one that used Distributor2.
// 兩個連接端介面都提供:KUnifiedPush 對經 Distributor1 註冊的 client 呼叫 Connector1,對經 Distributor2 的呼叫 Connector2。
static const char scui_up_connector_xml[] =
    "<node>"
    "  <interface name='org.unifiedpush.Connector2'>"
    "    <method name='Message'><arg name='args' type='a{sv}' direction='in'/>"
    "      <arg name='res' type='a{sv}' direction='out'/></method>"
    "    <method name='NewEndpoint'><arg name='args' type='a{sv}' direction='in'/>"
    "      <arg name='res' type='a{sv}' direction='out'/></method>"
    "    <method name='Unregistered'><arg name='args' type='a{sv}' direction='in'/>"
    "      <arg name='res' type='a{sv}' direction='out'/></method>"
    "  </interface>"
    "  <interface name='org.unifiedpush.Connector1'>"
    "    <method name='Message'><arg name='token' type='s' direction='in'/>"
    "      <arg name='message' type='ay' direction='in'/>"
    "      <arg name='messageIdentifier' type='s' direction='in'/></method>"
    "    <method name='NewEndpoint'><arg name='token' type='s' direction='in'/>"
    "      <arg name='endpoint' type='s' direction='in'/></method>"
    "    <method name='Unregistered'><arg name='token' type='s' direction='in'/></method>"
    "  </interface>"
    "</node>";

static ScuiUnifiedPushHandler scui_up_handler = NULL;
static GDBusConnection *scui_up_exported_on = NULL;

static const char *scui_up_lookup_string(GVariant *dict, const char *key) {
    const char *value = NULL;
    if (!g_variant_lookup(dict, key, "&s", &value)) return NULL;
    return value;
}

static void scui_up_method_call(
    GDBusConnection *connection,
    const gchar *sender,
    const gchar *object_path,
    const gchar *interface_name,
    const gchar *method_name,
    GVariant *parameters,
    GDBusMethodInvocation *invocation,
    gpointer user_data) {
    (void)connection; (void)sender; (void)object_path; (void)user_data;
    gboolean v2 = g_strcmp0(interface_name, "org.unifiedpush.Connector2") == 0;

    if (v2) {
        GVariant *args = NULL;
        g_variant_get(parameters, "(@a{sv})", &args);
        const char *token = scui_up_lookup_string(args, "token");
        GVariantBuilder reply;
        g_variant_builder_init(&reply, G_VARIANT_TYPE("a{sv}"));
        if (token == NULL) {
            // The spec: a call that does not follow it is ignored.
            // spec:不符合規格的呼叫一律忽略。
        } else if (g_strcmp0(method_name, "Message") == 0) {
            const char *id = scui_up_lookup_string(args, "id");
            GVariant *message = g_variant_lookup_value(args, "message", G_VARIANT_TYPE_BYTESTRING);
            gsize length = 0;
            const guint8 *bytes = message ? g_variant_get_fixed_array(message, &length, 1) : NULL;
            if (scui_up_handler) scui_up_handler(SCUI_UP_MESSAGE, token, id ? id : "", bytes, length);
            if (id) g_variant_builder_add(&reply, "{sv}", "id", g_variant_new_string(id));
            if (message) g_variant_unref(message);
        } else if (g_strcmp0(method_name, "NewEndpoint") == 0) {
            const char *endpoint = scui_up_lookup_string(args, "endpoint");
            if (endpoint && scui_up_handler)
                scui_up_handler(SCUI_UP_NEW_ENDPOINT, token, endpoint, NULL, 0);
        } else if (g_strcmp0(method_name, "Unregistered") == 0) {
            if (scui_up_handler) scui_up_handler(SCUI_UP_UNREGISTERED, token, "", NULL, 0);
        }
        g_variant_unref(args);
        g_dbus_method_invocation_return_value(invocation, g_variant_new("(a{sv})", &reply));
        return;
    }

    if (g_strcmp0(method_name, "Message") == 0) {
        const char *token = NULL, *id = NULL;
        GVariant *message = NULL;
        g_variant_get(parameters, "(&s@ay&s)", &token, &message, &id);
        gsize length = 0;
        const guint8 *bytes = g_variant_get_fixed_array(message, &length, 1);
        if (scui_up_handler) scui_up_handler(SCUI_UP_MESSAGE, token, id, bytes, length);
        g_variant_unref(message);
    } else if (g_strcmp0(method_name, "NewEndpoint") == 0) {
        const char *token = NULL, *endpoint = NULL;
        g_variant_get(parameters, "(&s&s)", &token, &endpoint);
        if (scui_up_handler) scui_up_handler(SCUI_UP_NEW_ENDPOINT, token, endpoint, NULL, 0);
    } else if (g_strcmp0(method_name, "Unregistered") == 0) {
        const char *token = NULL;
        g_variant_get(parameters, "(&s)", &token);
        if (scui_up_handler) scui_up_handler(SCUI_UP_UNREGISTERED, token, "", NULL, 0);
    }
    g_dbus_method_invocation_return_value(invocation, NULL);
}

static const GDBusInterfaceVTable scui_up_vtable = {scui_up_method_call, NULL, NULL, {0}};

gboolean scui_unifiedpush_export_connector(
    GDBusConnection *connection, ScuiUnifiedPushHandler handler, gchar **error_message) {
    scui_up_handler = handler;
    if (scui_up_exported_on == connection) return TRUE;

    GError *error = NULL;
    GDBusNodeInfo *node = g_dbus_node_info_new_for_xml(scui_up_connector_xml, &error);
    if (node == NULL) {
        if (error_message) *error_message = g_strdup(error->message);
        g_error_free(error);
        return FALSE;
    }
    for (int i = 0; node->interfaces[i] != NULL; i++) {
        guint id = g_dbus_connection_register_object(
            connection, SCUI_UP_CONNECTOR_PATH, node->interfaces[i], &scui_up_vtable, NULL, NULL,
            &error);
        if (id == 0) {
            if (error_message)
                *error_message = g_strdup_printf(
                    "registering %s at %s: %s", node->interfaces[i]->name, SCUI_UP_CONNECTOR_PATH,
                    error->message);
            g_error_free(error);
            g_dbus_node_info_unref(node);
            return FALSE;
        }
    }
    g_dbus_node_info_unref(node);
    scui_up_exported_on = connection;
    return TRUE;
}

static gint scui_up_compare(gconstpointer a, gconstpointer b) {
    return g_strcmp0(*(const char *const *)a, *(const char *const *)b);
}

gchar *scui_unifiedpush_find_distributor(
    GDBusConnection *connection, const char *preferred, gchar **error_message) {
    GError *error = NULL;
    GVariant *reply = g_dbus_connection_call_sync(
        connection, "org.freedesktop.DBus", "/org/freedesktop/DBus", "org.freedesktop.DBus",
        "ListNames", NULL, G_VARIANT_TYPE("(as)"), G_DBUS_CALL_FLAGS_NONE, 5000, NULL, &error);
    if (reply == NULL) {
        if (error_message) *error_message = g_strdup_printf("ListNames: %s", error->message);
        g_error_free(error);
        return NULL;
    }
    GPtrArray *found = g_ptr_array_new_with_free_func(g_free);
    GVariantIter *names = NULL;
    const char *name = NULL;
    g_variant_get(reply, "(as)", &names);
    while (g_variant_iter_loop(names, "&s", &name)) {
        if (g_str_has_prefix(name, SCUI_UP_DISTRIBUTOR_PREFIX)) g_ptr_array_add(found, g_strdup(name));
    }
    g_variant_iter_free(names);
    g_variant_unref(reply);

    gchar *chosen = NULL;
    if (found->len > 0) {
        g_ptr_array_sort(found, scui_up_compare);
        for (guint i = 0; preferred && i < found->len; i++) {
            const char *candidate = g_ptr_array_index(found, i);
            if (g_strcmp0(candidate, preferred) == 0
                || g_strcmp0(candidate + strlen(SCUI_UP_DISTRIBUTOR_PREFIX), preferred) == 0)
                chosen = g_strdup(candidate);
        }
        if (chosen == NULL) chosen = g_strdup(g_ptr_array_index(found, 0));
    } else if (error_message) {
        *error_message = g_strdup(
            "no UnifiedPush distributor on the D-Bus session bus (no name begins with "
            SCUI_UP_DISTRIBUTOR_PREFIX "); install one, for example KUnifiedPush");
    }
    g_ptr_array_free(found, TRUE);
    return chosen;
}

typedef struct {
    GDBusConnection *connection;
    gchar *distributor, *service, *token, *description;
    ScuiUnifiedPushRegistered done;
} ScuiUpRegistration;

static void scui_up_registration_free(ScuiUpRegistration *registration) {
    g_object_unref(registration->connection);
    g_free(registration->distributor);
    g_free(registration->service);
    g_free(registration->token);
    g_free(registration->description);
    g_free(registration);
}

static void scui_up_register_v1_done(GObject *source, GAsyncResult *result, gpointer user_data) {
    ScuiUpRegistration *registration = user_data;
    GError *error = NULL;
    GVariant *reply = g_dbus_connection_call_finish(G_DBUS_CONNECTION(source), result, &error);
    if (reply == NULL) {
        registration->done(FALSE, error->message, 1);
        g_error_free(error);
    } else {
        const char *outcome = NULL, *reason = NULL;
        g_variant_get(reply, "(&s&s)", &outcome, &reason);
        // Distributor1 answers "NEW_ENDPOINT" (or "REGISTRATION_SUCCEEDED").
        // Distributor1 回答 "NEW_ENDPOINT"(或 "REGISTRATION_SUCCEEDED")。
        gboolean ok = g_strcmp0(outcome, "REGISTRATION_FAILED") != 0;
        registration->done(ok, ok ? outcome : reason, 1);
        g_variant_unref(reply);
    }
    scui_up_registration_free(registration);
}

static void scui_up_register_v2_done(GObject *source, GAsyncResult *result, gpointer user_data) {
    ScuiUpRegistration *registration = user_data;
    GError *error = NULL;
    GVariant *reply = g_dbus_connection_call_finish(G_DBUS_CONNECTION(source), result, &error);
    if (reply == NULL) {
        if (g_error_matches(error, G_DBUS_ERROR, G_DBUS_ERROR_UNKNOWN_METHOD)
            || g_error_matches(error, G_DBUS_ERROR, G_DBUS_ERROR_UNKNOWN_INTERFACE)) {
            g_error_free(error);
            g_dbus_connection_call(
                registration->connection, registration->distributor, SCUI_UP_DISTRIBUTOR_PATH,
                "org.unifiedpush.Distributor1", "Register",
                g_variant_new(
                    "(sss)", registration->service, registration->token,
                    registration->description),
                G_VARIANT_TYPE("(ss)"), G_DBUS_CALL_FLAGS_NONE, 60000, NULL,
                scui_up_register_v1_done, registration);
            return;
        }
        registration->done(FALSE, error->message, 2);
        g_error_free(error);
        scui_up_registration_free(registration);
        return;
    }
    GVariant *res = NULL;
    g_variant_get(reply, "(@a{sv})", &res);
    const char *success = scui_up_lookup_string(res, "success");
    const char *reason = scui_up_lookup_string(res, "reason");
    gboolean ok = g_strcmp0(success, "REGISTRATION_SUCCEEDED") == 0;
    registration->done(ok, ok ? success : (reason ? reason : "REGISTRATION_FAILED"), 2);
    g_variant_unref(res);
    g_variant_unref(reply);
    scui_up_registration_free(registration);
}

void scui_unifiedpush_register(
    GDBusConnection *connection,
    const char *distributor,
    const char *service,
    const char *token,
    const char *description,
    ScuiUnifiedPushRegistered done) {
    ScuiUpRegistration *registration = g_new0(ScuiUpRegistration, 1);
    registration->connection = g_object_ref(connection);
    registration->distributor = g_strdup(distributor);
    registration->service = g_strdup(service);
    registration->token = g_strdup(token);
    registration->description = g_strdup(description ? description : "");
    registration->done = done;

    GVariantBuilder args;
    g_variant_builder_init(&args, G_VARIANT_TYPE("a{sv}"));
    g_variant_builder_add(&args, "{sv}", "service", g_variant_new_string(service));
    g_variant_builder_add(&args, "{sv}", "token", g_variant_new_string(token));
    if (description && *description)
        g_variant_builder_add(&args, "{sv}", "description", g_variant_new_string(description));
    // The distributor answers once its push server has a topic for us, so
    // the timeout is a network round trip, not a local call.
    // distributor 要等推播伺服器為我們建好 topic 才回答，所以逾時是一次網路往返而非本機呼叫。
    g_dbus_connection_call(
        connection, distributor, SCUI_UP_DISTRIBUTOR_PATH, "org.unifiedpush.Distributor2",
        "Register", g_variant_new("(a{sv})", &args), G_VARIANT_TYPE("(a{sv})"),
        G_DBUS_CALL_FLAGS_NONE, 60000, NULL, scui_up_register_v2_done, registration);
}

void scui_unifiedpush_unregister(
    GDBusConnection *connection, const char *distributor, const char *token) {
    GVariantBuilder args;
    g_variant_builder_init(&args, G_VARIANT_TYPE("a{sv}"));
    g_variant_builder_add(&args, "{sv}", "token", g_variant_new_string(token));
    g_dbus_connection_call(
        connection, distributor, SCUI_UP_DISTRIBUTOR_PATH, "org.unifiedpush.Distributor2",
        "Unregister", g_variant_new("(a{sv})", &args), NULL, G_DBUS_CALL_FLAGS_NONE, 5000, NULL,
        NULL, NULL);
    g_dbus_connection_call(
        connection, distributor, SCUI_UP_DISTRIBUTOR_PATH, "org.unifiedpush.Distributor1",
        "Unregister", g_variant_new("(s)", token), NULL, G_DBUS_CALL_FLAGS_NO_AUTO_START, 5000,
        NULL, NULL, NULL);
}

static ScuiUnifiedPushOpened scui_up_opened = NULL;

static void scui_up_open_activated(GSimpleAction *action, GVariant *parameter, gpointer user_data) {
    (void)action; (void)user_data;
    if (scui_up_opened && parameter) scui_up_opened(g_variant_get_string(parameter, NULL));
}

void scui_unifiedpush_install_open_action(GApplication *application, ScuiUnifiedPushOpened opened) {
    scui_up_opened = opened;
    if (g_action_map_lookup_action(G_ACTION_MAP(application), "scui-push-open")) return;
    GSimpleAction *action = g_simple_action_new("scui-push-open", G_VARIANT_TYPE_STRING);
    g_signal_connect(action, "activate", G_CALLBACK(scui_up_open_activated), NULL);
    g_action_map_add_action(G_ACTION_MAP(application), G_ACTION(action));
    g_object_unref(action);
}

void scui_unifiedpush_show_notification(
    GApplication *application,
    const char *id,
    const char *title,
    const char *body,
    const char *target) {
    GNotification *notification = g_notification_new(title && *title ? title : g_get_application_name());
    if (body && *body) g_notification_set_body(notification, body);
    g_notification_set_default_action_and_target(
        notification, "app.scui-push-open", "s", target ? target : "");
    g_application_send_notification(application, id, notification);
    g_object_unref(notification);
}
