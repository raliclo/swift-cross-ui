// GtkBackend's photo picker on Linux and WSL, and its picker of contact files.
//
// Linux has no picker of photos: xdg-desktop-portal's list of interfaces has none (checked
// 2026-12-24), and its FileChooser with a filter of images is what desktops show for one; GNOME's and
// KDE's show thumbnails. GtkFileDialog uses that portal where a desktop has it and GTK's own dialog
// elsewhere, and hands the portal the parent window under X11 and Wayland, so it is used for both.
//
// GtkBackend 在 Linux 與 WSL 上的照片選擇器，以及聯絡人檔案的選擇器。Linux 沒有照片選擇器:xdg-desktop-portal 的介面清單裡沒有(2026-12-24
// 查證),各桌面以帶有圖片過濾器的 FileChooser 作為照片選擇器;GNOME 與 KDE 的都會顯示縮圖。桌面有這個 portal 時 GtkFileDialog 會使用它，
// 沒有時使用 GTK 自己的對話框，而且在 X11 與 Wayland 下都會把父視窗交給 portal,所以兩種情況都用它。

#include "include/gtk_pickers.h"

#if defined(__linux__)

#define SERVICE "GtkFileDialog"

struct scui_file_picker {
    GtkWindow *parent; // weak / 弱引用
    GtkFileDialog *dialog;
    GCancellable *cancellable;
    int maximum;
    gboolean is_presented;
    guint watch;
    int waited;
    scui_picker_presented presented;
    scui_picker_finished finished;
    void *context;
};

static const char *call_of(scui_file_picker *picker) {
    return picker->maximum == 1 ? "gtk_file_dialog_open" : "gtk_file_dialog_open_multiple";
}

static void end(scui_file_picker *picker, int status, const char *text) {
    picker->finished(picker->context, status, SERVICE, call_of(picker), text);
    g_clear_handle_id(&picker->watch, g_source_remove);
    g_clear_weak_pointer(&picker->parent);
    g_object_unref(picker->dialog);
    g_object_unref(picker->cancellable);
    g_free(picker);
}

// GTK's own dialog is a window of this process. The portal's is not, but takes the focus away.
// GTK 自己的對話框是這個行程的視窗。portal 的不是，但會取走焦點。
static gboolean look_for_dialog(gpointer data) {
    scui_file_picker *picker = data;
    char *evidence = NULL;
    GListModel *windows = gtk_window_get_toplevels();
    for (guint i = 0; evidence == NULL && i < g_list_model_get_n_items(windows); i++) {
        GtkWidget *window = g_list_model_get_item(windows, i);
        if (strstr(G_OBJECT_TYPE_NAME(window), "FileChooser") != NULL &&
            gtk_widget_get_mapped(window) && gtk_widget_get_width(window) > 0) {
            evidence = g_strdup_printf("a %s of %dx%d is mapped", G_OBJECT_TYPE_NAME(window),
                                       gtk_widget_get_width(window), gtk_widget_get_height(window));
        }
        g_object_unref(window);
    }
    if (evidence == NULL && picker->parent != NULL && !gtk_window_is_active(picker->parent) &&
        picker->waited > 5) {
        evidence = g_strdup("the desktop portal's dialog took the focus from the window");
    }
    if (evidence == NULL && ++picker->waited < 100) {
        return G_SOURCE_CONTINUE;
    }
    picker->watch = 0;
    if (evidence == NULL) {
        evidence = g_strdup("asked for; no window of it seen in 10 s");
    }
    picker->is_presented = TRUE;
    picker->presented(picker->context, SERVICE, evidence);
    g_free(evidence);
    return G_SOURCE_REMOVE;
}

static void open_dialog(scui_file_picker *picker);

static void warned(GObject *source, GAsyncResult *result, gpointer data) {
    gtk_alert_dialog_choose_finish(GTK_ALERT_DIALOG(source), result, NULL);
    open_dialog(data);
}

static void chosen(GObject *source, GAsyncResult *result, gpointer data) {
    scui_file_picker *picker = data;
    GError *error = NULL;
    GString *uris = g_string_new(NULL);
    guint count = 0;
    if (picker->maximum == 1) {
        GFile *file = gtk_file_dialog_open_finish(GTK_FILE_DIALOG(source), result, &error);
        if (file != NULL) {
            char *uri = g_file_get_uri(file);
            g_string_append_printf(uris, "%s\n", uri);
            g_free(uri);
            g_object_unref(file);
        }
    } else {
        GListModel *files =
            gtk_file_dialog_open_multiple_finish(GTK_FILE_DIALOG(source), result, &error);
        count = files != NULL ? g_list_model_get_n_items(files) : 0;
        for (guint i = 0; i < count; i++) {
            GFile *file = g_list_model_get_item(files, i);
            char *uri = g_file_get_uri(file);
            g_string_append_printf(uris, "%s\n", uri);
            g_free(uri);
            g_object_unref(file);
        }
        g_clear_object(&files);
    }
    if (error != NULL) {
        gboolean closed = g_error_matches(error, GTK_DIALOG_ERROR, GTK_DIALOG_ERROR_DISMISSED) ||
                          g_error_matches(error, GTK_DIALOG_ERROR, GTK_DIALOG_ERROR_CANCELLED) ||
                          g_error_matches(error, G_IO_ERROR, G_IO_ERROR_CANCELLED);
        end(picker, closed ? 0 : -1, closed ? "" : error->message);
        g_error_free(error);
    } else if (picker->maximum > 0 && count > (guint)picker->maximum) {
        // Neither the portal nor GTK can limit the number: say so and ask again.
        // portal 與 GTK 都無法限制數量：告知後再詢問一次。
        GtkAlertDialog *alert =
            gtk_alert_dialog_new("At most %d can be chosen; %u were.", picker->maximum, count);
        gtk_alert_dialog_choose(alert, picker->parent, picker->cancellable, warned, picker);
        g_object_unref(alert);
    } else {
        end(picker, 1, uris->str);
    }
    g_string_free(uris, TRUE);
}

static void open_dialog(scui_file_picker *picker) {
    if (picker->maximum == 1) {
        gtk_file_dialog_open(picker->dialog, picker->parent, picker->cancellable, chosen, picker);
    } else {
        gtk_file_dialog_open_multiple(picker->dialog, picker->parent, picker->cancellable, chosen,
                                      picker);
    }
}

scui_file_picker *scui_file_picker_present(GtkWindow *parent, int folder, const char *title,
                                           const char *kind, const char *const *mime_types,
                                           int maximum, scui_picker_presented presented,
                                           scui_picker_finished finished, void *context) {
    scui_file_picker *picker = g_new0(scui_file_picker, 1);
    g_set_weak_pointer(&picker->parent, parent);
    picker->dialog = gtk_file_dialog_new();
    picker->cancellable = g_cancellable_new();
    picker->maximum = maximum;
    picker->presented = presented;
    picker->finished = finished;
    picker->context = context;

    gtk_file_dialog_set_title(picker->dialog, title);
    GtkFileFilter *filter = gtk_file_filter_new();
    gtk_file_filter_set_name(filter, kind);
    for (int i = 0; mime_types[i] != NULL; i++) {
        gtk_file_filter_add_mime_type(filter, mime_types[i]);
    }
    GListStore *filters = g_list_store_new(GTK_TYPE_FILE_FILTER);
    g_list_store_append(filters, filter);
    gtk_file_dialog_set_filters(picker->dialog, G_LIST_MODEL(filters));
    gtk_file_dialog_set_default_filter(picker->dialog, filter);
    g_object_unref(filters);
    g_object_unref(filter);
    const char *path = folder == SCUI_FILES_PICTURES
                           ? g_get_user_special_dir(G_USER_DIRECTORY_PICTURES)
                           : g_get_home_dir();
    if (path != NULL && g_file_test(path, G_FILE_TEST_IS_DIR)) {
        GFile *file = g_file_new_for_path(path);
        gtk_file_dialog_set_initial_folder(picker->dialog, file);
        g_object_unref(file);
    }
    open_dialog(picker);
    picker->watch = g_timeout_add(100, look_for_dialog, picker);
    return picker;
}

void scui_file_picker_dismiss(scui_file_picker *picker) { g_cancellable_cancel(picker->cancellable); }

#else

scui_file_picker *scui_file_picker_present(GtkWindow *parent, int folder, const char *title,
                                           const char *kind, const char *const *mime_types,
                                           int maximum, scui_picker_presented presented,
                                           scui_picker_finished finished, void *context) {
    (void)parent, (void)folder, (void)title, (void)kind, (void)mime_types, (void)maximum;
    (void)presented;
    finished(context, -1, "", "", "only for Linux");
    return NULL;
}

void scui_file_picker_dismiss(scui_file_picker *picker) { (void)picker; }

#endif
