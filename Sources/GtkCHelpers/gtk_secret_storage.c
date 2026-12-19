// SecureStorage on Linux, through libsecret's non-variadic calls.
//
// **Why C, and why dlopen.** libsecret's convenient calls
// (secret_password_store_sync and friends) take their attributes as C varargs,
// which Swift cannot call; the `v` forms take a GHashTable and a SecretSchema
// struct, which is easiest to lay out here. The library is opened at run time
// rather than linked so that building GtkBackend does not need libsecret's
// headers: a Linux machine without libsecret still builds and runs every other
// part of an app, and SecureStorage there throws an error naming the library it
// could not load. libsecret-1.so.0 ships with every GNOME and KDE desktop
// (Ubuntu's libsecret-1-0).
//
// Values are stored as base64 text: the Secret Service's password calls carry
// text, and a SecureStorage value is bytes. Each item has the attributes
// `service` and `key` under the schema "dev.swiftcrossui.SecureStorage", in
// the default collection (gnome-keyring's "login").
//
// Linux 上的 SecureStorage,經由 libsecret 不帶可變參數的呼叫。
//
// **為何用 C、為何 dlopen。** libsecret 方便的那組呼叫(secret_password_store_sync 等)以 C 可變參數
// 傳屬性,Swift 無法呼叫；`v` 版本改收 GHashTable 與 SecretSchema 結構，在這裡排版最簡單。函式庫在執行期
// 開啟而非連結，所以建置 GtkBackend 不需要 libsecret 的標頭：沒有 libsecret 的 Linux 機器仍能建置並執行
// app 的其他部分，而 SecureStorage 在那裡會丟出錯誤，指名它載入不了的函式庫。libsecret-1.so.0 隨每個
// GNOME 與 KDE 桌面提供(Ubuntu 的 libsecret-1-0)。
//
// 值以 base64 文字存放:Secret Service 的 password 呼叫傳的是文字，而 SecureStorage 的值是位元組。每個項目
// 帶有 `service` 與 `key` 兩個屬性，schema 為 "dev.swiftcrossui.SecureStorage",放在預設 collection
// (gnome-keyring 的 "login")。

#include "include/gtk_secret_storage.h"

#include <glib.h>
#include <string.h>

#if defined(__linux__)
#include <dlfcn.h>
#include <gio/gio.h>


// libsecret's SecretSchema, as declared in secret-schema.h (stable since
// libsecret 0.7): a name, flags, 32 attribute slots ended by a NULL name, and
// reserved fields. / libsecret 的 SecretSchema,與 secret-schema.h 的宣告相同(自 0.7 起不變)。
typedef struct {
    const gchar *name;
    int type; // SECRET_SCHEMA_ATTRIBUTE_STRING = 0
} SCUISecretSchemaAttribute;

typedef struct {
    const gchar *name;
    int flags; // SECRET_SCHEMA_NONE = 0
    SCUISecretSchemaAttribute attributes[32];
    gint reserved;
    gpointer reserved1;
    gpointer reserved2;
    gpointer reserved3;
    gpointer reserved4;
    gpointer reserved5;
    gpointer reserved6;
    gpointer reserved7;
} SCUISecretSchema;

static const SCUISecretSchema scui_schema = {
    "dev.swiftcrossui.SecureStorage",
    0,
    {
        {"service", 0},
        {"key", 0},
        {NULL, 0},
    },
    0, NULL, NULL, NULL, NULL, NULL, NULL, NULL,
};

typedef gboolean (*scui_storev_fn)(const void *schema, GHashTable *attributes,
                                   const gchar *collection, const gchar *label,
                                   const gchar *password, void *cancellable,
                                   GError **error);
typedef gchar *(*scui_lookupv_fn)(const void *schema, GHashTable *attributes,
                                  void *cancellable, GError **error);
typedef gboolean (*scui_clearv_fn)(const void *schema, GHashTable *attributes,
                                   void *cancellable, GError **error);
typedef void (*scui_password_free_fn)(gchar *password);

static scui_storev_fn scui_storev;
static scui_lookupv_fn scui_lookupv;
static scui_clearv_fn scui_clearv;
static scui_password_free_fn scui_password_free;
static char *scui_load_error;

static void scui_load(void) {
    static gsize once = 0;
    if (g_once_init_enter(&once)) {
        void *library = dlopen("libsecret-1.so.0", RTLD_NOW | RTLD_LOCAL);
        if (library == NULL) {
            const char *reason = dlerror();
            scui_load_error = g_strdup_printf(
                "libsecret-1.so.0 could not be loaded (%s); install libsecret (Ubuntu: libsecret-1-0)",
                reason ? reason : "no reason given");
        } else {
            scui_storev = (scui_storev_fn)dlsym(library, "secret_password_storev_sync");
            scui_lookupv = (scui_lookupv_fn)dlsym(library, "secret_password_lookupv_sync");
            scui_clearv = (scui_clearv_fn)dlsym(library, "secret_password_clearv_sync");
            scui_password_free = (scui_password_free_fn)dlsym(library, "secret_password_free");
            if (!scui_storev || !scui_lookupv || !scui_clearv || !scui_password_free) {
                scui_load_error = g_strdup(
                    "libsecret-1.so.0 lacks secret_password_storev_sync, lookupv_sync, clearv_sync or free");
            }
        }
        g_once_init_leave(&once, 1);
    }
}

static GHashTable *scui_attributes(const char *service, const char *key) {
    GHashTable *attributes = g_hash_table_new(g_str_hash, g_str_equal);
    g_hash_table_insert(attributes, (gpointer) "service", (gpointer)service);
    g_hash_table_insert(attributes, (gpointer) "key", (gpointer)key);
    return attributes;
}

// The status a GError becomes: -3 locked (SECRET_ERROR_IS_LOCKED, 2 in libsecret's
// "secret-error" domain), -4 access denied (D-Bus), -2 no store (no Secret Service on
// the bus, no bus to reach), -1 anything else. See the header.
// GError 轉成的狀態：-3 被鎖住,-4 拒絕存取(D-Bus),-2 沒有存放區(bus 上沒有 Secret Service、連不到 bus),-1 其他。
static int scui_status_for(GError *error) {
    if (error == NULL) return -1;
    if (error->domain == g_quark_from_static_string("secret-error")) {
        return error->code == 2 ? -3 : -1;
    }
    if (error->domain == G_DBUS_ERROR) {
        switch (error->code) {
        case G_DBUS_ERROR_ACCESS_DENIED:
        case G_DBUS_ERROR_AUTH_FAILED:
            return -4;
        case G_DBUS_ERROR_SERVICE_UNKNOWN:
        case G_DBUS_ERROR_NAME_HAS_NO_OWNER:
        case G_DBUS_ERROR_NO_SERVER:
        case G_DBUS_ERROR_SPAWN_EXEC_FAILED:
        case G_DBUS_ERROR_SPAWN_CHILD_EXITED:
        case G_DBUS_ERROR_SPAWN_SERVICE_NOT_FOUND:
            return -2;
        default:
            return -1;
        }
    }
    // GIO could not reach a bus at all (no DBUS_SESSION_BUS_ADDRESS, no X11 to autolaunch).
    // GIO 根本連不到 bus(沒有 DBUS_SESSION_BUS_ADDRESS、沒有可自動啟動的 X11)。
    if (error->domain == G_IO_ERROR) return -2;
    return -1;
}

static char *scui_error_text(const char *operation, GError *error) {
    char *text = g_strdup_printf("%s: %s (%s %d)", operation,
                                 error ? error->message : "failed with no GError",
                                 error ? g_quark_to_string(error->domain) : "-",
                                 error ? error->code : 0);
    // Freed by scui_secret_free (g_free). / 由 scui_secret_free(g_free)釋放。
    return text;

}

static int scui_unloaded(char **error_message) {
    *error_message = g_strdup(scui_load_error);
    return -2;
}

int scui_secret_store(const char *service, const char *key, const char *label,
                      const char *value, char **error_message) {
    scui_load();
    if (scui_load_error) return scui_unloaded(error_message);
    GHashTable *attributes = scui_attributes(service, key);
    GError *error = NULL;
    // NULL collection: the default one (SECRET_COLLECTION_DEFAULT is "default").
    // NULL collection:預設的那一個。
    gboolean ok = scui_storev(&scui_schema, attributes, NULL, label, value, NULL, &error);
    g_hash_table_unref(attributes);
    if (!ok) {
        int status = scui_status_for(error);
        *error_message = scui_error_text("secret_password_storev_sync", error);
        g_clear_error(&error);
        return status;
    }
    return 1;
}

int scui_secret_lookup(const char *service, const char *key, char **value,
                       char **error_message) {
    scui_load();
    if (scui_load_error) return scui_unloaded(error_message);
    GHashTable *attributes = scui_attributes(service, key);
    GError *error = NULL;
    gchar *password = scui_lookupv(&scui_schema, attributes, NULL, &error);
    g_hash_table_unref(attributes);
    if (error != NULL) {
        int status = scui_status_for(error);
        *error_message = scui_error_text("secret_password_lookupv_sync", error);
        g_clear_error(&error);
        if (password) scui_password_free(password);
        return status;
    }
    if (password == NULL) {
        return 0;
    }
    *value = g_strdup(password);
    scui_password_free(password);
    return 1;
}

int scui_secret_clear(const char *service, const char *key, char **error_message) {
    scui_load();
    if (scui_load_error) return scui_unloaded(error_message);
    GHashTable *attributes = scui_attributes(service, key);
    GError *error = NULL;
    // FALSE with no error means there was nothing to clear: not a failure.
    // 回傳 FALSE 而沒有錯誤，代表沒有東西可清除：不算失敗。
    scui_clearv(&scui_schema, attributes, NULL, &error);
    g_hash_table_unref(attributes);
    if (error != NULL) {
        int status = scui_status_for(error);
        *error_message = scui_error_text("secret_password_clearv_sync", error);
        g_clear_error(&error);
        return status;
    }
    return 1;
}

#else

static int scui_not_linux(char **error_message) {
    *error_message = g_strdup("libsecret is the Linux store; this platform has its own provider");
    return -1;
}

int scui_secret_store(const char *service, const char *key, const char *label,
                      const char *value, char **error_message) {
    (void)service; (void)key; (void)label; (void)value;
    return scui_not_linux(error_message);
}

int scui_secret_lookup(const char *service, const char *key, char **value,
                       char **error_message) {
    (void)service; (void)key; (void)value;
    return scui_not_linux(error_message);
}

int scui_secret_clear(const char *service, const char *key, char **error_message) {
    (void)service; (void)key;
    return scui_not_linux(error_message);
}

#endif

void scui_secret_free(char *string) {
    g_free(string);
}
