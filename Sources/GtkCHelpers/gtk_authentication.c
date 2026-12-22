// Authentication on Linux.
//
// A finger: fprintd (net.reactivated.Fprint, system bus), the service GNOME, KDE and pam_fprintd
// use. It has no user interface, so the dialog here says what to do and what went wrong.
//
// The password: PAM, which every distribution has, and which lets a process check the password of
// the user it runs as (pam_unix through the set-uid unix_chkpwd), as screen lockers do. polkit was
// looked at and not used: CheckAuthorization answers only for an action that a root-owned .policy
// file in /usr/share/polkit-1/actions declares, so a library cannot use it for an app that was not
// installed by a package, and another package's action would show that package's text. PAM's
// polkit-1 service is used where there is one, so the rules are those of the system's own dialog.
//
// PAM is opened at run time, like libsecret, so building needs no header of it.
//
// Linux 上的驗證。指紋:fprintd(net.reactivated.Fprint,system bus),GNOME、KDE 與 pam_fprintd 使用的服務。它沒有使用者介面，
// 所以由這裡的對話框說明該做什麼、哪裡出錯。密碼:PAM,每個發行版都有，並讓行程檢查執行它的使用者自己的密碼(pam_unix 經由
// set-uid 的 unix_chkpwd),如同螢幕鎖定程式。查過 polkit 而不使用:CheckAuthorization 只對 /usr/share/polkit-1/actions 裡由 root
// 擁有的 .policy 檔所宣告的 action 回答，因此函式庫無法替不是以套件安裝的 app 使用它，而借用別的套件的 action 會顯示那個套件的文字。
// 有 PAM 的 polkit-1 service 時就用它，規則便與系統自己的對話框相同。PAM 與 libsecret 一樣在執行期開啟，建置不需要它的標頭。

#include "include/gtk_authentication.h"

#if defined(__linux__)
#include <dlfcn.h>
#include <pwd.h>
#include <stdlib.h>
#include <string.h>
#include <unistd.h>

#define FPRINT "net.reactivated.Fprint"
#define FPRINT_DEVICE FPRINT ".Device"
#define TRIES 3

// ------------------------------------------------------------------------------------ PAM
// The part of security/pam_appl.h used here; unchanged since Linux-PAM 0.x.
// 這裡用到的 security/pam_appl.h;自 Linux-PAM 0.x 起未曾改變。

typedef struct {
    int style; // 1 echo off, 2 echo on, 3 error, 4 info
    const char *text;
} PamMessage;
typedef struct {
    char *text;
    int code; // unused, zero / 未使用，為零
} PamResponse;
typedef struct {
    int (*converse)(int count, const PamMessage **messages, PamResponse **responses, void *data);
    void *data;
} PamConversation;

static struct {
    int (*start)(const char *service, const char *user, const PamConversation *conversation,
                 void **handle);
    int (*authenticate)(void *handle, int flags);
    int (*account)(void *handle, int flags);
    int (*end)(void *handle, int status);
    const char *(*strerror)(void *handle, int status);
    char *load_error;
} pam;

enum { PAM_OK = 0, PAM_BUFFER = 5, PAM_AUTH_ERROR = 7, PAM_MAX_TRIES = 11, PAM_NEW_TOKEN = 12,
       PAM_CONVERSATION = 19, PAM_NO_EMPTY_PASSWORD = 1 };

static gboolean load_pam(void) {
    static gsize once = 0;
    if (g_once_init_enter(&once)) {
        void *library = dlopen("libpam.so.0", RTLD_NOW | RTLD_GLOBAL);
        if (library == NULL) {
            const char *reason = dlerror();
            pam.load_error = g_strdup_printf("dlopen: %s", reason != NULL ? reason : "no reason");
        } else {
            pam.start = (void *)dlsym(library, "pam_start");
            pam.authenticate = (void *)dlsym(library, "pam_authenticate");
            pam.account = (void *)dlsym(library, "pam_acct_mgmt");
            pam.end = (void *)dlsym(library, "pam_end");
            pam.strerror = (void *)dlsym(library, "pam_strerror");
            if (!pam.start || !pam.authenticate || !pam.account || !pam.end || !pam.strerror) {
                pam.load_error = g_strdup("libpam.so.0 lacks pam_start or pam_authenticate");
            }
        }
        g_once_init_leave(&once, 1);
    }
    return pam.load_error == NULL;
}

// The PAM service that asks as the system's own dialogs do. / 與系統自己的對話框同樣詢問方式的 PAM service。
static const char *pam_service(void) {
    static const char *const services[] = {"polkit-1", "system-auth", "common-auth", "login"};
    static const char *const directories[] = {"/etc/pam.d", "/usr/lib/pam.d", "/usr/share/pam.d"};
    for (gsize i = 0; i < G_N_ELEMENTS(services); i++) {
        for (gsize j = 0; j < G_N_ELEMENTS(directories); j++) {
            char *path = g_build_filename(directories[j], services[i], NULL);
            gboolean exists = g_file_test(path, G_FILE_TEST_IS_REGULAR);
            g_free(path);
            if (exists) {
                return services[i];
            }
        }
    }
    return NULL;
}

static char *user_name(void) {
    struct passwd *entry = getpwuid(getuid());
    return g_strdup(entry != NULL ? entry->pw_name : g_get_user_name());
}

// Whether the account has a password: `passwd -S` answers a user about their own account on Debian,
// Ubuntu and Arch ("runner L ..."). Where only root may ask, it is taken to have one.
// 帳號有沒有密碼：在 Debian、Ubuntu 與 Arch 上,`passwd -S` 會回答使用者關於自己帳號的狀態(「runner L ...」)。只有 root 能問的地方，
// 視為有密碼。
static int password_state(char **answer) {
    if (!load_pam()) {
        *answer = g_strdup(pam.load_error);
        return SCUI_AUTH_UNAVAILABLE;
    }
    const char *service = pam_service();
    if (service == NULL) {
        *answer = g_strdup("no polkit-1, system-auth, common-auth or login service in pam.d");
        return SCUI_AUTH_UNAVAILABLE;
    }
    char *user = user_name(), *output = NULL;
    char *arguments[] = {"passwd", "-S", user, NULL};
    int state = SCUI_AUTH_READY;
    g_spawn_sync(NULL, arguments, NULL, G_SPAWN_SEARCH_PATH | G_SPAWN_STDERR_TO_DEV_NULL, NULL, NULL,
                 &output, NULL, NULL, NULL);
    char **words = g_strsplit(output != NULL ? g_strchomp(output) : "", " ", 3);
    const char *flag = g_strv_length(words) >= 2 ? words[1] : "not told";
    if (g_str_has_prefix(flag, "L") || strcmp(flag, "NP") == 0) {
        state = SCUI_AUTH_NOT_SET;
    }
    *answer = g_strdup_printf("PAM service %s; passwd -S: %s", service, flag);
    g_strfreev(words);
    g_free(output);
    g_free(user);
    return state;
}

// ------------------------------------------------------------------------- what can be used

typedef struct {
    scui_auth_known known;
    void *context;
    int finger, password;
    char *finger_answer, *password_answer;
} Query;

static GVariant *fprint_call(GDBusConnection *bus, const char *path, const char *interface,
                             const char *method, GVariant *arguments, const char *type,
                             GError **error) {
    return g_dbus_connection_call_sync(bus, FPRINT, path, interface, method, arguments,
                                       type != NULL ? G_VARIANT_TYPE(type) : NULL,
                                       G_DBUS_CALL_FLAGS_NONE, 10000, NULL, error);
}

static char *default_device(GDBusConnection *bus, GError **error) {
    GVariant *reply = fprint_call(bus, "/net/reactivated/Fprint/Manager", FPRINT ".Manager",
                                  "GetDefaultDevice", NULL, "(o)", error);
    char *path = NULL;
    if (reply != NULL) {
        g_variant_get(reply, "(o)", &path);
        g_variant_unref(reply);
    }
    return path;
}

static int finger_state(char **answer) {
    GError *error = NULL;
    int state = SCUI_AUTH_BROKEN;
    const char *call = "g_bus_get(system)";
    char *device = NULL;
    GDBusConnection *bus = g_bus_get_sync(G_BUS_TYPE_SYSTEM, NULL, &error);
    if (bus != NULL) {
        call = "fprintd Manager.GetDefaultDevice";
        device = default_device(bus, &error);
    }
    if (device != NULL) {
        call = "fprintd Device.ListEnrolledFingers";
        GVariant *reply = fprint_call(bus, device, FPRINT_DEVICE, "ListEnrolledFingers",
                                      g_variant_new("(s)", ""), "(as)", &error);
        if (reply != NULL) {
            char **fingers = NULL;
            g_variant_get(reply, "(^as)", &fingers);
            guint count = g_strv_length(fingers);
            state = count > 0 ? SCUI_AUTH_READY : SCUI_AUTH_NOT_SET;
            *answer = g_strdup_printf("%s: %u fingers", call, count);
            g_strfreev(fingers);
            g_variant_unref(reply);
        }
    }
    if (error != NULL) {
        char *name = g_dbus_error_get_remote_error(error);
        g_dbus_error_strip_remote_error(error);
        if (g_strcmp0(name, FPRINT ".Error.NoEnrolledPrints") == 0) {
            state = SCUI_AUTH_NOT_SET;
        } else if (bus == NULL || g_strcmp0(name, FPRINT ".Error.NoSuchDevice") == 0 ||
                   g_error_matches(error, G_DBUS_ERROR, G_DBUS_ERROR_SERVICE_UNKNOWN) ||
                   g_error_matches(error, G_DBUS_ERROR, G_DBUS_ERROR_NAME_HAS_NO_OWNER) ||
                   g_error_matches(error, G_DBUS_ERROR, G_DBUS_ERROR_SPAWN_SERVICE_NOT_FOUND)) {
            state = SCUI_AUTH_UNAVAILABLE;
        }
        *answer = g_strdup_printf("%s: %s%s%s", call, name != NULL ? name : "",
                                  name != NULL ? ": " : "", error->message);
        g_free(name);
        g_error_free(error);
    }
    g_free(device);
    g_clear_object(&bus);
    return state;
}

static gboolean report_query(gpointer data) {
    Query *query = data;
    query->known(query->context, query->finger, query->finger_answer, query->password,
                 query->password_answer);
    g_free(query->finger_answer);
    g_free(query->password_answer);
    g_free(query);
    return G_SOURCE_REMOVE;
}

static gpointer query_thread(gpointer data) {
    Query *query = data;
    query->finger = finger_state(&query->finger_answer);
    query->password = password_state(&query->password_answer);
    g_idle_add(report_query, query);
    return NULL;
}

void scui_auth_query(scui_auth_known known, void *context) {
    Query *query = g_new0(Query, 1);
    query->known = known;
    query->context = context;
    // Off the main thread: starting fprintd can take seconds. / 不在主執行緒上：啟動 fprintd 可能要數秒。
    g_thread_unref(g_thread_new("scui-auth-query", query_thread, query));
}

// ------------------------------------------------------------------------------- the dialog

struct scui_auth {
    int references;
    gboolean is_finished;
    scui_auth_finished finished;
    void *context;
    GtkWindow *window;
    GtkLabel *status;
    GtkWidget *entry; // NULL without a password / 不接受密碼時為 NULL
    GtkWidget *unlock;
    gboolean password;
    int finger_misses, password_misses;
    GDBusConnection *bus;
    char *device;
    guint verify_status;
};

static void drop(scui_auth *auth) {
    if (--auth->references == 0) {
        g_clear_object(&auth->bus);
        g_free(auth->device);
        g_free(auth);
    }
}

static void fprint_send(scui_auth *auth, const char *method, GVariant *arguments,
                        GAsyncReadyCallback done) {
    if (done != NULL) {
        auth->references++;
    }
    g_dbus_connection_call(auth->bus, FPRINT, auth->device, FPRINT_DEVICE, method, arguments, NULL,
                           G_DBUS_CALL_FLAGS_NONE, -1, NULL, done, auth);
}

static void finish(scui_auth *auth, int status, const char *call, const char *answer) {
    if (auth->is_finished) {
        return;
    }
    auth->is_finished = TRUE;
    if (auth->verify_status != 0) {
        g_dbus_connection_signal_unsubscribe(auth->bus, auth->verify_status);
        fprint_send(auth, "VerifyStop", NULL, NULL);
        fprint_send(auth, "Release", NULL, NULL);
    }
    gtk_window_destroy(auth->window);
    auth->finished(auth->context, status, call, answer);
    drop(auth);
}

static void say(scui_auth *auth, const char *text) {
    if (!auth->is_finished) {
        gtk_label_set_text(auth->status, text);
    }
}

// The finger cannot be used any more: with a password the dialog stays for that.
// 指紋無法再使用：若接受密碼，對話框就留著等密碼。
static void finger_over(scui_auth *auth, int status, const char *call, const char *answer) {
    if (auth->password) {
        say(auth, "The fingerprint cannot be used. Enter your password.");
    } else {
        finish(auth, status, call, answer);
    }
}

static void fprint_replied(GObject *source, GAsyncResult *result, gpointer data) {
    scui_auth *auth = data;
    GError *error = NULL;
    GVariant *reply = g_dbus_connection_call_finish(G_DBUS_CONNECTION(source), result, &error);
    if (reply != NULL) {
        g_variant_unref(reply);
    } else {
        if (!auth->is_finished) {
            finger_over(auth, SCUI_AUTH_FAILED, "fprintd Device.VerifyStart", error->message);
        }
        g_error_free(error);
    }
    drop(auth);
}

static void verify_status(GDBusConnection *bus, const gchar *sender, const gchar *path,
                          const gchar *interface, const gchar *signal, GVariant *parameters,
                          gpointer data) {
    (void)bus, (void)sender, (void)path, (void)interface, (void)signal;
    scui_auth *auth = data;
    const char *call = "fprintd Device.VerifyStatus";
    const char *result = NULL;
    gboolean done = FALSE;
    g_variant_get(parameters, "(&sb)", &result, &done);
    if (strcmp(result, "verify-match") == 0) {
        finish(auth, SCUI_AUTH_FINGER_MATCHED, call, result);
        return;
    }
    if (strcmp(result, "verify-no-match") == 0) {
        fprint_send(auth, "VerifyStop", NULL, NULL);
        if (++auth->finger_misses >= TRIES) {
            finger_over(auth, SCUI_AUTH_REJECTED, call, result);
            return;
        }
        say(auth, "That finger was not recognised. Try again.");
        fprint_send(auth, "VerifyStart", g_variant_new("(s)", "any"), fprint_replied);
        return;
    }
    if (done) { // verify-disconnected, verify-unknown-error
        finger_over(auth, SCUI_AUTH_FAILED, call, result);
        return;
    }
    say(auth, "Touch the fingerprint reader again."); // too short, not centred / 太短、沒有對準
}

static void got_device(GObject *source, GAsyncResult *result, gpointer data) {
    scui_auth *auth = data;
    GError *error = NULL;
    GVariant *reply = g_dbus_connection_call_finish(G_DBUS_CONNECTION(source), result, &error);
    if (reply == NULL) {
        if (!auth->is_finished) {
            finger_over(auth, SCUI_AUTH_FAILED, "fprintd Manager.GetDefaultDevice", error->message);
        }
        g_error_free(error);
    } else {
        g_variant_get(reply, "(o)", &auth->device);
        g_variant_unref(reply);
        if (!auth->is_finished) {
            auth->verify_status = g_dbus_connection_signal_subscribe(
                auth->bus, FPRINT, FPRINT_DEVICE, "VerifyStatus", auth->device, NULL,
                G_DBUS_SIGNAL_FLAGS_NONE, verify_status, auth, NULL);
            // Claim is answered before VerifyStart on one connection. A device another program holds
            // fails here, by name. / 在同一條連線上,Claim 先於 VerifyStart 得到回答。被其他程式占用的裝置會在這裡具名失敗。
            fprint_send(auth, "Claim", g_variant_new("(s)", ""), fprint_replied);
            fprint_send(auth, "VerifyStart", g_variant_new("(s)", "any"), fprint_replied);
        }
    }
    drop(auth);
}

static void got_bus(GObject *source, GAsyncResult *result, gpointer data) {
    (void)source;
    scui_auth *auth = data;
    GError *error = NULL;
    auth->bus = g_bus_get_finish(result, &error);
    if (auth->bus == NULL) {
        if (!auth->is_finished) {
            finger_over(auth, SCUI_AUTH_FAILED, "g_bus_get(system)", error->message);
        }
        g_error_free(error);
    } else if (!auth->is_finished) {
        auth->references++;
        g_dbus_connection_call(auth->bus, FPRINT, "/net/reactivated/Fprint/Manager",
                               FPRINT ".Manager", "GetDefaultDevice", NULL, G_VARIANT_TYPE("(o)"),
                               G_DBUS_CALL_FLAGS_NONE, -1, NULL, got_device, auth);
    }
    drop(auth);
}

// ----------------------------------------------------------------------------- the password

typedef struct {
    scui_auth *auth;
    char *password;
    const char *service;
    int code;
    char *answer;
} Check;

static int converse(int count, const PamMessage **messages, PamResponse **responses, void *data) {
    Check *check = data;
    if (count <= 0) {
        return PAM_CONVERSATION;
    }
    // Freed by PAM with free(). / 由 PAM 以 free() 釋放。
    PamResponse *answers = calloc((size_t)count, sizeof *answers);
    if (answers == NULL) {
        return PAM_BUFFER;
    }
    for (int i = 0; i < count; i++) {
        if (messages[i]->style == 1 || messages[i]->style == 2) {
            answers[i].text = strdup(check->password);
        }
    }
    *responses = answers;
    return PAM_OK;
}

static void wipe(char *text) {
    if (text != NULL) {
        explicit_bzero(text, strlen(text));
        g_free(text);
    }
}

static gboolean password_checked(gpointer data) {
    Check *check = data;
    scui_auth *auth = check->auth;
    char *call = g_strdup_printf("pam_authenticate(%s)", check->service);
    if (!auth->is_finished) {
        if (check->code == PAM_OK) {
            finish(auth, SCUI_AUTH_PASSWORD_MATCHED, call, check->answer);
        } else if (check->code != PAM_AUTH_ERROR && check->code != PAM_MAX_TRIES) {
            finish(auth, SCUI_AUTH_FAILED, call, check->answer);
        } else if (++auth->password_misses >= TRIES || check->code == PAM_MAX_TRIES) {
            finish(auth, SCUI_AUTH_REJECTED, call, check->answer);
        } else {
            say(auth, "That password is wrong. Try again.");
            gtk_widget_set_sensitive(auth->entry, TRUE);
            gtk_widget_set_sensitive(auth->unlock, TRUE);
            gtk_editable_set_text(GTK_EDITABLE(auth->entry), "");
            gtk_widget_grab_focus(auth->entry);
        }
    }
    g_free(call);
    g_free(check->answer);
    g_free(check);
    drop(auth);
    return G_SOURCE_REMOVE;
}

static gpointer check_password(gpointer data) {
    Check *check = data;
    char *user = user_name();
    void *handle = NULL;
    PamConversation conversation = {converse, check};
    int code = pam.start(check->service, user, &conversation, &handle);
    if (code == PAM_OK) {
        // An account without a password is not authenticated by pressing Return.
        // 沒有密碼的帳號不可以按 Return 就通過驗證。
        code = pam.authenticate(handle, PAM_NO_EMPTY_PASSWORD);
    }
    if (code == PAM_OK) {
        code = pam.account(handle, PAM_NO_EMPTY_PASSWORD);
        if (code == PAM_NEW_TOKEN) { // right, but expired: still the owner / 正確但已過期：仍是主人
            code = PAM_OK;
        }
    }
    check->code = code;
    check->answer = g_strdup_printf("%d %s", code, pam.strerror(handle, code));
    if (handle != NULL) {
        pam.end(handle, code);
    }
    wipe(check->password);
    g_free(user);
    g_idle_add(password_checked, check);
    return NULL;
}

static void submit(GtkWidget *widget, gpointer data) {
    (void)widget;
    scui_auth *auth = data;
    const char *text = gtk_editable_get_text(GTK_EDITABLE(auth->entry));
    if (auth->is_finished || *text == 0 || !gtk_widget_get_sensitive(auth->entry)) {
        return;
    }
    Check *check = g_new0(Check, 1);
    check->auth = auth;
    check->password = g_strdup(text);
    check->service = pam_service();
    auth->references++;
    gtk_widget_set_sensitive(auth->entry, FALSE);
    gtk_widget_set_sensitive(auth->unlock, FALSE);
    say(auth, "Checking…");
    // Off the main thread: PAM waits about two seconds after a wrong password.
    // 不在主執行緒上：密碼錯誤後 PAM 會等待約兩秒。
    g_thread_unref(g_thread_new("scui-auth-pam", check_password, check));
}

// ------------------------------------------------------------------------- opening and closing

static void cancel_clicked(GtkWidget *widget, gpointer data) {
    (void)widget;
    finish(data, SCUI_AUTH_CANCELLED, "the dialog", "Cancel");
}

static gboolean close_requested(GtkWindow *window, gpointer data) {
    (void)window;
    finish(data, SCUI_AUTH_CANCELLED, "the dialog", "closed");
    return TRUE;
}

static gboolean key_pressed(GtkEventControllerKey *controller, guint key, guint code,
                            GdkModifierType state, gpointer data) {
    (void)controller, (void)code, (void)state;
    if (key == GDK_KEY_Escape) {
        finish(data, SCUI_AUTH_CANCELLED, "the dialog", "Escape");
        return TRUE;
    }
    return FALSE;
}

scui_auth *scui_auth_present(GtkWindow *parent, const char *reason, gboolean finger,
                             gboolean password, scui_auth_finished finished, void *context) {
    scui_auth *auth = g_new0(scui_auth, 1);
    auth->references = 1;
    auth->finished = finished;
    auth->context = context;
    auth->password = password;

    GtkWidget *window = gtk_window_new();
    auth->window = GTK_WINDOW(window);
    gtk_window_set_title(auth->window, "Authentication required");
    gtk_window_set_modal(auth->window, TRUE);
    gtk_window_set_resizable(auth->window, FALSE);
    if (parent != NULL) {
        gtk_window_set_transient_for(auth->window, parent);
        gtk_window_set_destroy_with_parent(auth->window, FALSE);
    }
    g_signal_connect(window, "close-request", G_CALLBACK(close_requested), auth);
    GtkEventController *keys = gtk_event_controller_key_new();
    gtk_event_controller_set_propagation_phase(keys, GTK_PHASE_CAPTURE);
    g_signal_connect(keys, "key-pressed", G_CALLBACK(key_pressed), auth);
    gtk_widget_add_controller(window, keys);

    GtkWidget *content = gtk_box_new(GTK_ORIENTATION_VERTICAL, 12);
    gtk_widget_set_margin_top(content, 20);
    gtk_widget_set_margin_bottom(content, 20);
    gtk_widget_set_margin_start(content, 20);
    gtk_widget_set_margin_end(content, 20);
    GtkWidget *heading = gtk_label_new(reason);
    gtk_label_set_wrap(GTK_LABEL(heading), TRUE);
    gtk_label_set_max_width_chars(GTK_LABEL(heading), 40);
    gtk_widget_add_css_class(heading, "heading");
    gtk_box_append(GTK_BOX(content), heading);
    char *user = user_name();
    char *hint = finger && password
                     ? g_strdup_printf("Touch the fingerprint reader, or enter the password of %s.", user)
                 : finger ? g_strdup("Touch the fingerprint reader.")
                          : g_strdup_printf("Enter the password of %s.", user);
    GtkWidget *status = gtk_label_new(hint);
    gtk_label_set_wrap(GTK_LABEL(status), TRUE);
    gtk_label_set_max_width_chars(GTK_LABEL(status), 40);
    auth->status = GTK_LABEL(status);
    gtk_box_append(GTK_BOX(content), status);
    g_free(hint);
    g_free(user);

    GtkWidget *buttons = gtk_box_new(GTK_ORIENTATION_HORIZONTAL, 8);
    gtk_widget_set_halign(buttons, GTK_ALIGN_END);
    GtkWidget *cancel = gtk_button_new_with_label("Cancel");
    g_signal_connect(cancel, "clicked", G_CALLBACK(cancel_clicked), auth);
    gtk_box_append(GTK_BOX(buttons), cancel);
    if (password) {
        auth->entry = gtk_password_entry_new();
        gtk_password_entry_set_show_peek_icon(GTK_PASSWORD_ENTRY(auth->entry), TRUE);
        g_signal_connect(auth->entry, "activate", G_CALLBACK(submit), auth);
        gtk_box_append(GTK_BOX(content), auth->entry);
        auth->unlock = gtk_button_new_with_label("Unlock");
        gtk_widget_add_css_class(auth->unlock, "suggested-action");
        g_signal_connect(auth->unlock, "clicked", G_CALLBACK(submit), auth);
        gtk_box_append(GTK_BOX(buttons), auth->unlock);
    }
    gtk_box_append(GTK_BOX(content), buttons);
    gtk_window_set_child(auth->window, content);
    gtk_window_present(auth->window);
    if (auth->entry != NULL) {
        gtk_widget_grab_focus(auth->entry);
    }
    if (finger) {
        auth->references++;
        g_bus_get(G_BUS_TYPE_SYSTEM, NULL, got_bus, auth);
    }
    return auth;
}

void scui_auth_cancel(scui_auth *auth) {
    finish(auth, SCUI_AUTH_CANCELLED, "the app", "cancelled");
}

#else

void scui_auth_query(scui_auth_known known, void *context) {
    known(context, SCUI_AUTH_UNAVAILABLE, "only for Linux", SCUI_AUTH_UNAVAILABLE, "only for Linux");
}

scui_auth *scui_auth_present(GtkWindow *parent, const char *reason, gboolean finger,
                             gboolean password, scui_auth_finished finished, void *context) {
    (void)parent, (void)reason, (void)finger, (void)password;
    finished(context, SCUI_AUTH_FAILED, "scui_auth_present", "only for Linux");
    return NULL;
}

void scui_auth_cancel(scui_auth *auth) { (void)auth; }

#endif
