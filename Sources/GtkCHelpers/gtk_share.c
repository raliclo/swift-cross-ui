// The share sheet of GtkBackend on Linux and WSL.
//
// Linux has no share service to call: xdg-desktop-portal's data/ defines no share interface, and
// the request for one (issue #12, "Add a sharing portal") is still open (checked 2026-12-22). What
// a session does have is the pieces such a sheet is made of, so this is one:
//
// - Copy, to the clipboard: text, or files as a file manager copies them.
// - Email, through the portal (org.freedesktop.portal.Email, which takes attachments), else the
//   default mailto: application when there is no file to attach.
// - Every application that opens the item: the ones registered for the files' type, or for the
//   link's scheme.
// - Every paired device in reach, through KDE Connect, which opens the link there: the link of a user
//   activity (UserActivity.link) goes on in the app on the other device. See gtk_user_activity.c.
//
// GtkBackend 在 Linux 與 WSL 上的分享表單。Linux 沒有可呼叫的分享服務:xdg-desktop-portal 的 data/ 沒有定義分享介面，
// 而要求加入的 issue #12「Add a sharing portal」仍未關閉(2026-12-22 查證)。但工作階段有組成這種表單的各個部分，所以這裡
// 就做一個：複製到剪貼簿(文字，或像檔案管理員那樣複製檔案);郵件，經由 portal(可帶附件),否則在沒有附件時用預設的
// mailto: app;每個能開啟該項目的 app(為檔案類型或連結的 scheme 所登記的);以及經由 KDE Connect 送到每一台已配對且連得到的
// 裝置，由它開啟連結：使用者活動的連結(UserActivity.link)會在另一台裝置的 app 中繼續。見 gtk_user_activity.c。

#include "include/gtk_share.h"
#include "include/gtk_user_activity.h"

#include <string.h>

#if defined(__linux__)
#include <fcntl.h>
#include <gio/gunixfdlist.h>
#include <unistd.h>

#define EMAIL_INTERFACE "org.freedesktop.portal.Email"

struct scui_share_sheet {
    GtkWindow *window;
    char *subject;
    char *text; // message, texts and links, a line each / 訊息、文字與連結，各佔一行
    char **links;
    char **files;
    GString *targets;
    gboolean portal_email;
    gboolean is_finished;
    scui_share_presented presented;
    scui_share_finished finished;
    void *context;
};

static void finish(scui_share_sheet *sheet, int status, const char *text) {
    if (sheet->is_finished) {
        return;
    }
    sheet->is_finished = TRUE;
    sheet->finished(sheet->context, status, text);
    gtk_window_destroy(sheet->window); // frees the sheet, see free_sheet / 會釋放 sheet,見 free_sheet
}

static void free_sheet(gpointer data) {
    scui_share_sheet *sheet = data;
    g_free(sheet->subject);
    g_free(sheet->text);
    g_strfreev(sheet->links);
    g_strfreev(sheet->files);
    g_string_free(sheet->targets, TRUE);
    g_free(sheet);
}

// ------------------------------------------------------------------------------- targets / 目標

static void copy_clicked(GtkButton *button, gpointer data) {
    scui_share_sheet *sheet = data;
    GdkContentProvider *providers[2];
    gsize count = 0;
    if (sheet->files[0] != NULL) {
        GSList *list = NULL;
        for (int i = 0; sheet->files[i] != NULL; i++) {
            list = g_slist_append(list, g_file_new_for_path(sheet->files[i]));
        }
        GdkFileList *files = gdk_file_list_new_from_list(list);
        g_slist_free_full(list, g_object_unref);
        providers[count++] = gdk_content_provider_new_typed(GDK_TYPE_FILE_LIST, files);
        g_boxed_free(GDK_TYPE_FILE_LIST, files);
    }
    if (sheet->text != NULL) {
        providers[count++] = gdk_content_provider_new_typed(G_TYPE_STRING, sheet->text);
    }
    GdkContentProvider *content =
        count == 1 ? providers[0] : gdk_content_provider_new_union(providers, count);
    gboolean copied =
        gdk_clipboard_set_content(gtk_widget_get_clipboard(GTK_WIDGET(button)), content);
    g_object_unref(content);
    finish(sheet, copied ? 1 : -1, copied ? "Copy" : "GDK refused the clipboard content");
}

static void email_with_portal(scui_share_sheet *sheet) {
    GError *error = NULL;
    GDBusConnection *bus = g_bus_get_sync(G_BUS_TYPE_SESSION, NULL, &error);
    GUnixFDList *descriptors = g_unix_fd_list_new();
    GVariantBuilder options, attachments;
    g_variant_builder_init(&options, G_VARIANT_TYPE_VARDICT);
    g_variant_builder_init(&attachments, G_VARIANT_TYPE("ah"));
    for (int i = 0; error == NULL && sheet->files[i] != NULL; i++) {
        int file = open(sheet->files[i], O_RDONLY | O_CLOEXEC);
        if (file < 0) {
            g_set_error(&error, G_IO_ERROR, G_IO_ERROR_NOT_FOUND, "cannot open %s",
                        sheet->files[i]);
            break;
        }
        int index = g_unix_fd_list_append(descriptors, file, &error);
        close(file);
        if (index >= 0) {
            g_variant_builder_add(&attachments, "h", index);
        }
    }
    if (sheet->subject != NULL) {
        g_variant_builder_add(&options, "{sv}", "subject", g_variant_new_string(sheet->subject));
    }
    if (sheet->text != NULL) {
        g_variant_builder_add(&options, "{sv}", "body", g_variant_new_string(sheet->text));
    }
    if (sheet->files[0] != NULL) {
        g_variant_builder_add(&options, "{sv}", "attachment_fds",
                              g_variant_builder_end(&attachments));
    } else {
        g_variant_builder_clear(&attachments);
    }
    GVariant *parameters =
        g_variant_ref_sink(g_variant_new("(s@a{sv})", "", g_variant_builder_end(&options)));
    if (error == NULL) {
        GVariant *reply = g_dbus_connection_call_with_unix_fd_list_sync(
            bus, "org.freedesktop.portal.Desktop", "/org/freedesktop/portal/desktop",
            EMAIL_INTERFACE, "ComposeEmail", parameters, G_VARIANT_TYPE("(o)"),
            G_DBUS_CALL_FLAGS_NONE, 5000, descriptors, NULL, NULL, &error);
        g_clear_pointer(&reply, g_variant_unref);
    }
    g_variant_unref(parameters);
    g_object_unref(descriptors);
    g_clear_object(&bus);
    finish(sheet, error == NULL ? 1 : -1, error == NULL ? "Email" : error->message);
    g_clear_error(&error);
}

static void email_clicked(GtkButton *button, gpointer data) {
    (void)button;
    scui_share_sheet *sheet = data;
    if (sheet->portal_email) {
        email_with_portal(sheet);
        return;
    }
    GError *error = NULL;
    char *subject = g_uri_escape_string(sheet->subject != NULL ? sheet->subject : "", NULL, FALSE);
    char *body = g_uri_escape_string(sheet->text != NULL ? sheet->text : "", NULL, FALSE);
    char *uri = g_strdup_printf("mailto:?subject=%s&body=%s", subject, body);
    gboolean opened = g_app_info_launch_default_for_uri(uri, NULL, &error);
    g_free(uri);
    g_free(body);
    g_free(subject);
    finish(sheet, opened ? 1 : -1, opened ? "Email" : error->message);
    g_clear_error(&error);
}

static void application_clicked(GtkButton *button, gpointer data) {
    scui_share_sheet *sheet = data;
    GAppInfo *application = g_object_get_data(G_OBJECT(button), "scui-application");
    GError *error = NULL;
    GList *uris = NULL;
    for (int i = 0; sheet->files[i] != NULL; i++) {
        uris = g_list_append(uris, g_filename_to_uri(sheet->files[i], NULL, NULL));
    }
    for (int i = 0; sheet->files[0] == NULL && sheet->links[i] != NULL; i++) {
        uris = g_list_append(uris, g_strdup(sheet->links[i]));
    }
    char *name = g_strdup(g_app_info_get_display_name(application));
    gboolean opened = g_app_info_launch_uris(application, uris, NULL, &error);
    g_list_free_full(uris, g_free);
    finish(sheet, opened ? 1 : -1, opened ? name : error->message);
    g_free(name);
    g_clear_error(&error);
}

static GtkWidget *add_target(scui_share_sheet *sheet, GtkBox *box, const char *name, GIcon *icon,
                             GCallback clicked) {
    GtkWidget *row = gtk_box_new(GTK_ORIENTATION_HORIZONTAL, 12);
    if (icon != NULL) {
        gtk_box_append(GTK_BOX(row), gtk_image_new_from_gicon(icon));
    }
    gtk_box_append(GTK_BOX(row), gtk_label_new(name));
    GtkWidget *button = gtk_button_new();
    gtk_button_set_child(GTK_BUTTON(button), row);
    gtk_widget_add_css_class(button, "flat");
    gtk_accessible_update_property(GTK_ACCESSIBLE(button), GTK_ACCESSIBLE_PROPERTY_LABEL, name, -1);
    g_signal_connect(button, "clicked", clicked, sheet);
    gtk_box_append(box, button);
    g_string_append_printf(sheet->targets, "%s%s", sheet->targets->len > 0 ? "\n" : "", name);
    return button;
}

// ------------------------------------------------------------------- the user's other devices / 使用者的其他裝置

static void device_clicked(GtkButton *button, gpointer data) {
    scui_share_sheet *sheet = data;
    const char *id = g_object_get_data(G_OBJECT(button), "scui-device");
    char answer[512] = "";
    gboolean sent = TRUE;
    for (int i = 0; sent && sheet->files[i] != NULL; i++) {
        char *uri = g_filename_to_uri(sheet->files[i], NULL, NULL);
        sent = uri != NULL && scui_kdeconnect_send(id, uri, answer, sizeof answer);
        g_free(uri);
    }
    for (int i = 0; sent && sheet->links[i] != NULL; i++) {
        sent = scui_kdeconnect_send(id, sheet->links[i], answer, sizeof answer);
    }
    char *name = g_strdup(g_object_get_data(G_OBJECT(button), "scui-device-name"));
    finish(sheet, sent ? 1 : -1, sent ? name : answer);
    g_free(name);
}

typedef struct {
    scui_share_sheet *sheet;
    GtkBox *list;
} DeviceRows;

static void add_device(void *context, const char *id, const char *name) {
    DeviceRows *rows = context;
    GIcon *icon = g_themed_icon_new("send-to");
    char *title = g_strdup_printf("Send to %s", name);
    GtkWidget *button =
        add_target(rows->sheet, rows->list, title, icon, G_CALLBACK(device_clicked));
    g_object_set_data_full(G_OBJECT(button), "scui-device", g_strdup(id), g_free);
    g_object_set_data_full(G_OBJECT(button), "scui-device-name", g_strdup(name), g_free);
    g_free(title);
    g_object_unref(icon);
}

// The applications that open every file, or the first link. / 能開啟每個檔案、或第一個連結的 app。
static GList *applications_for(scui_share_sheet *sheet) {
    if (sheet->files[0] == NULL) {
        char *scheme = sheet->links[0] != NULL ? g_uri_parse_scheme(sheet->links[0]) : NULL;
        if (scheme == NULL) {
            return NULL;
        }
        char *type = g_strdup_printf("x-scheme-handler/%s", scheme);
        GList *result = g_app_info_get_all_for_type(type);
        g_free(type);
        g_free(scheme);
        return result;
    }
    GList *result = NULL;
    for (int i = 0; sheet->files[i] != NULL; i++) {
        GFile *file = g_file_new_for_path(sheet->files[i]);
        GFileInfo *info = g_file_query_info(file, G_FILE_ATTRIBUTE_STANDARD_CONTENT_TYPE,
                                            G_FILE_QUERY_INFO_NONE, NULL, NULL);
        const char *type = info != NULL ? g_file_info_get_content_type(info) : NULL;
        GList *all = type != NULL ? g_app_info_get_all_for_type(type) : NULL;
        if (i == 0) {
            result = all;
        } else {
            for (GList *item = result; item != NULL;) {
                GList *next = item->next;
                gboolean found = FALSE;
                for (GList *other = all; other != NULL && !found; other = other->next) {
                    found = g_app_info_equal(item->data, other->data);
                }
                if (!found) {
                    g_object_unref(item->data);
                    result = g_list_delete_link(result, item);
                }
                item = next;
            }
            g_list_free_full(all, g_object_unref);
        }
        g_clear_object(&info);
        g_object_unref(file);
    }
    return result;
}

// ----------------------------------------------------------------------------------- window / 視窗

static gboolean close_requested(GtkWindow *window, gpointer data) {
    (void)window;
    finish(data, 0, "");
    return TRUE;
}

// Its parent closed, taking it along. / 父視窗關閉，連帶關閉它。
static void destroyed(GtkWidget *window, gpointer data) {
    (void)window;
    scui_share_sheet *sheet = data;
    if (!sheet->is_finished) {
        sheet->is_finished = TRUE;
        sheet->finished(sheet->context, 0, "");
    }
}

static void cancel_clicked(GtkButton *button, gpointer data) {
    (void)button;
    finish(data, 0, "");
}

static gboolean key_pressed(GtkEventControllerKey *controller, guint key, guint code,
                            GdkModifierType state, gpointer data) {
    (void)controller;
    (void)code;
    (void)state;
    if (key != GDK_KEY_Escape) {
        return FALSE;
    }
    finish(data, 0, "");
    return TRUE;
}

// Drawn once: mapped and laid out. / 已繪製一次:map 完成且已排版。
static gboolean first_frame(GtkWidget *widget, GdkFrameClock *clock, gpointer data) {
    (void)clock;
    scui_share_sheet *sheet = data;
    int width = gtk_widget_get_width(widget), height = gtk_widget_get_height(widget);
    if (!gtk_widget_get_mapped(widget) || width <= 0 || height <= 0) {
        return G_SOURCE_CONTINUE;
    }
    char *evidence = g_strdup_printf("the sheet's GtkWindow is mapped at %dx%d", width, height);
    sheet->presented(sheet->context, evidence, sheet->targets->str);
    g_free(evidence);
    return G_SOURCE_REMOVE;
}

static void build_window(scui_share_sheet *sheet, GtkWindow *parent, const char *title,
                         GList *applications) {
    GtkWidget *window = gtk_window_new();
    sheet->window = GTK_WINDOW(window);
    gtk_window_set_title(sheet->window, "Share");
    gtk_window_set_modal(sheet->window, TRUE);
    gtk_window_set_default_size(sheet->window, 360, 380);
    if (parent != NULL) {
        gtk_window_set_transient_for(sheet->window, parent);
        gtk_window_set_destroy_with_parent(sheet->window, TRUE);
    }
    g_object_set_data_full(G_OBJECT(window), "scui-share-sheet", sheet, free_sheet);
    g_signal_connect(window, "close-request", G_CALLBACK(close_requested), sheet);
    g_signal_connect(window, "destroy", G_CALLBACK(destroyed), sheet);
    GtkEventController *keys = gtk_event_controller_key_new();
    g_signal_connect(keys, "key-pressed", G_CALLBACK(key_pressed), sheet);
    gtk_widget_add_controller(window, keys);

    GtkWidget *content = gtk_box_new(GTK_ORIENTATION_VERTICAL, 12);
    gtk_widget_set_margin_top(content, 16);
    gtk_widget_set_margin_bottom(content, 16);
    gtk_widget_set_margin_start(content, 16);
    gtk_widget_set_margin_end(content, 16);
    GtkWidget *heading = gtk_label_new(title);
    gtk_label_set_ellipsize(GTK_LABEL(heading), PANGO_ELLIPSIZE_MIDDLE);
    gtk_widget_add_css_class(heading, "heading");
    gtk_box_append(GTK_BOX(content), heading);

    GtkWidget *list = gtk_box_new(GTK_ORIENTATION_VERTICAL, 4);
    GIcon *icon = g_themed_icon_new("edit-copy");
    add_target(sheet, GTK_BOX(list), "Copy", icon, G_CALLBACK(copy_clicked));
    g_object_unref(icon);
    GAppInfo *mail = g_app_info_get_default_for_uri_scheme("mailto");
    if (sheet->portal_email || (mail != NULL && sheet->files[0] == NULL)) {
        icon = g_themed_icon_new("mail-unread");
        add_target(sheet, GTK_BOX(list), "Email", icon, G_CALLBACK(email_clicked));
        g_object_unref(icon);
    }
    g_clear_object(&mail);
    if (sheet->links[0] != NULL || sheet->files[0] != NULL) {
        DeviceRows rows = {sheet, GTK_BOX(list)};
        scui_kdeconnect_devices(add_device, &rows, NULL, 0);
    }
    for (GList *item = applications; item != NULL; item = item->next) {
        GAppInfo *application = item->data;
        if (!g_app_info_should_show(application)) {
            continue;
        }
        GtkWidget *button =
            add_target(sheet, GTK_BOX(list), g_app_info_get_display_name(application),
                       g_app_info_get_icon(application), G_CALLBACK(application_clicked));
        g_object_set_data_full(G_OBJECT(button), "scui-application", g_object_ref(application),
                               g_object_unref);
    }
    GtkWidget *scroller = gtk_scrolled_window_new();
    gtk_scrolled_window_set_child(GTK_SCROLLED_WINDOW(scroller), list);
    gtk_widget_set_vexpand(scroller, TRUE);
    gtk_box_append(GTK_BOX(content), scroller);

    GtkWidget *cancel = gtk_button_new_with_label("Cancel");
    g_signal_connect(cancel, "clicked", G_CALLBACK(cancel_clicked), sheet);
    gtk_box_append(GTK_BOX(content), cancel);
    gtk_window_set_child(sheet->window, content);
    gtk_widget_add_tick_callback(window, first_frame, sheet, NULL);
    gtk_window_present(sheet->window);
}

// The Email portal answers with its version when a desktop implements it.
// 桌面有實作時,Email portal 會回答它的版本。
static gboolean has_email_portal(void) {
    GDBusConnection *bus = g_bus_get_sync(G_BUS_TYPE_SESSION, NULL, NULL);
    if (bus == NULL) {
        return FALSE;
    }
    GVariant *reply = g_dbus_connection_call_sync(
        bus, "org.freedesktop.portal.Desktop", "/org/freedesktop/portal/desktop",
        "org.freedesktop.DBus.Properties", "Get", g_variant_new("(ss)", EMAIL_INTERFACE, "version"),
        G_VARIANT_TYPE("(v)"), G_DBUS_CALL_FLAGS_NONE, 1500, NULL, NULL);
    gboolean result = reply != NULL;
    g_clear_pointer(&reply, g_variant_unref);
    g_object_unref(bus);
    return result;
}

scui_share_sheet *scui_share_sheet_present(GtkWindow *parent, const char *title,
                                           const char *subject, const char *text,
                                           const char *const *links, const char *const *files,
                                           scui_share_presented presented,
                                           scui_share_finished finished, void *context) {
    scui_share_sheet *sheet = g_new0(scui_share_sheet, 1);
    sheet->subject = g_strdup(subject);
    sheet->links = g_strdupv((char **)links);
    sheet->files = g_strdupv((char **)files);
    sheet->targets = g_string_new(NULL);
    sheet->presented = presented;
    sheet->finished = finished;
    sheet->context = context;
    GString *body = g_string_new(text);
    for (int i = 0; links[i] != NULL; i++) {
        g_string_append_printf(body, "%s%s", body->len > 0 ? "\n" : "", links[i]);
    }
    sheet->text = body->len > 0 ? g_string_free(body, FALSE) : (g_string_free(body, TRUE), NULL);
    sheet->portal_email = has_email_portal();

    GList *applications = applications_for(sheet);
    build_window(sheet, parent, title, applications);
    g_list_free_full(applications, g_object_unref);
    return sheet;
}

void scui_share_sheet_dismiss(scui_share_sheet *sheet) { finish(sheet, 0, ""); }

#else

scui_share_sheet *scui_share_sheet_present(GtkWindow *parent, const char *title,
                                           const char *subject, const char *text,
                                           const char *const *links, const char *const *files,
                                           scui_share_presented presented,
                                           scui_share_finished finished, void *context) {
    (void)parent, (void)title, (void)subject, (void)text, (void)links, (void)files;
    (void)presented;
    finished(context, -1, "only for Linux");
    return NULL;
}

void scui_share_sheet_dismiss(scui_share_sheet *sheet) { (void)sheet; }

#endif

#ifdef _WIN32
#include <gdk/win32/gdkwin32.h>

void *scui_window_hwnd(GtkWidget *window) {
    GdkSurface *surface = gtk_native_get_surface(GTK_NATIVE(window));
    return surface != NULL ? gdk_win32_surface_get_handle(surface) : NULL;
}
#else
void *scui_window_hwnd(GtkWidget *window) {
    (void)window;
    return NULL;
}
#endif
