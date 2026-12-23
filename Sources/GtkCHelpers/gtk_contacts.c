// GtkBackend's contact picker on Linux and WSL.
//
// Linux has no contact picker to call: xdg-desktop-portal's list of interfaces has none (checked
// 2026-12-24). What desktops share is Evolution Data Server, the store behind GNOME Contacts, Geary and
// Evolution, and behind the online accounts of GNOME's settings; its client library is libebook-1.2. So
// this reads its address books and shows a sheet of its own to choose from.
//
// libebook is loaded when the picker is opened, not linked: an app without it neither needs nor names it.
// Without the service the user chooses a vCard file instead, see GtkBackend+ContactPicker.swift.
//
// GtkBackend 在 Linux 與 WSL 上的聯絡人選擇器。Linux 沒有可呼叫的聯絡人選擇器:xdg-desktop-portal 的介面清單裡沒有(2026-12-24 查證)。各桌面共用的
// 是 Evolution Data Server,它是 GNOME 聯絡人、Geary、Evolution 以及 GNOME 設定中線上帳號背後的儲存庫，其 client 函式庫為 libebook-1.2。
// 所以這裡讀取它的通訊錄，並顯示自己的表單供選擇。libebook 在開啟選擇器時才載入，而不是連結：沒有用到它的 app 不需要它，也不會提到它。沒有這個
// 服務時改由使用者選擇 vCard 檔案，見 GtkBackend+ContactPicker.swift。

#include "include/gtk_pickers.h"

#include <string.h>

#if defined(__linux__)
#include <dlfcn.h>

#define EDS "Evolution Data Server"

// --------------------------------------------------------------------------------- reading / 讀取

typedef struct {
    int status;
    char *call, *text;
    scui_picker_finished loaded;
    void *context;
} Load;

typedef struct {
    void *(*registry_new)(GCancellable *, GError **);
    GList *(*registry_list)(void *registry, const char *extension);
    void *(*connect)(void *source, guint32 wait, GCancellable *, GError **);
    gboolean (*get_contacts)(void *client, const char *query, GSList **contacts, GCancellable *,
                             GError **);
    char *(*to_string)(void *vcard, int format);
    const char *(*display_name)(void *source);
} EBook;

static const char *load_library(EBook *book) {
    const char *names[] = {"libebook-1.2.so.21", "libebook-1.2.so.22", "libebook-1.2.so", NULL};
    void *library = NULL;
    for (int i = 0; library == NULL && names[i] != NULL; i++) {
        library = dlopen(names[i], RTLD_LAZY | RTLD_GLOBAL);
    }
    if (library == NULL) {
        return dlerror();
    }
    // Its dependencies are searched too. / 也會在它的相依函式庫中尋找。
    *(void **)&book->registry_new = dlsym(library, "e_source_registry_new_sync");
    *(void **)&book->registry_list = dlsym(library, "e_source_registry_list_enabled");
    *(void **)&book->connect = dlsym(library, "e_book_client_connect_sync");
    *(void **)&book->get_contacts = dlsym(library, "e_book_client_get_contacts_sync");
    *(void **)&book->to_string = dlsym(library, "e_vcard_to_string");
    *(void **)&book->display_name = dlsym(library, "e_source_get_display_name");
    return book->registry_new && book->registry_list && book->connect && book->get_contacts &&
                   book->to_string && book->display_name
               ? NULL
               : "a function of libebook is missing";
}

static gboolean is_absent(const GError *error) {
    return error->domain == G_DBUS_ERROR || error->domain == G_SPAWN_ERROR ||
           error->domain == G_SPAWN_EXIT_ERROR ||
           g_error_matches(error, G_IO_ERROR, G_IO_ERROR_NOT_FOUND) ||
           g_error_matches(error, G_IO_ERROR, G_IO_ERROR_FAILED);
}

static void load(GTask *task, gpointer source, gpointer data, GCancellable *cancellable) {
    (void)source, (void)cancellable;
    Load *load = data;
    EBook book = {0};
    load->status = -2;
    const char *missing = load_library(&book);
    if (missing != NULL) {
        load->call = g_strdup("dlopen(libebook-1.2)");
        load->text = g_strdup(missing);
        g_task_return_boolean(task, TRUE);
        return;
    }
    GError *error = NULL;
    void *registry = book.registry_new(NULL, &error);
    if (registry == NULL) {
        load->status = is_absent(error) ? -2 : -1;
        load->call = g_strdup("e_source_registry_new_sync");
        load->text = g_strdup(error->message);
        g_error_free(error);
        g_task_return_boolean(task, TRUE);
        return;
    }
    // One book that does not answer (an account offline) does not hide the others.
    // 一本沒有回應的通訊錄(離線的帳號)不會讓其他的消失。
    GString *cards = g_string_new(NULL);
    GString *refusals = g_string_new(NULL);
    int opened = 0;
    GList *sources = book.registry_list(registry, "Address Book");
    for (GList *item = sources; item != NULL; item = item->next) {
        GSList *contacts = NULL;
        void *client = book.connect(item->data, 5, NULL, &error);
        // Every contact: "x" exists in all of them. / 所有聯絡人。
        if (client != NULL &&
            book.get_contacts(client, "(contains \"x-evolution-any-field\" \"\")", &contacts, NULL,
                              &error)) {
            opened++;
            for (GSList *contact = contacts; contact != NULL; contact = contact->next) {
                char *text = book.to_string(contact->data, 1); // EVC_FORMAT_VCARD_30
                g_string_append_printf(cards, "%s\r\n", text);
                g_free(text);
            }
            g_slist_free_full(contacts, g_object_unref);
        }
        if (error != NULL) {
            g_string_append_printf(refusals, "%s: %s; ", book.display_name(item->data),
                                   error->message);
            g_clear_error(&error);
        }
        g_clear_object((GObject **)&client);
    }
    int count = (int)g_list_length(sources);
    g_list_free_full(sources, g_object_unref);
    g_object_unref(registry);
    if (opened > 0 || count == 0) {
        load->status = 1;
        load->call = g_strdup_printf("%d of %d address books", opened, count);
        load->text = g_string_free(cards, FALSE);
        g_string_free(refusals, TRUE);
    } else {
        load->status = -1;
        load->call = g_strdup("e_book_client_connect_sync");
        load->text = g_string_free(refusals, FALSE);
        g_string_free(cards, TRUE);
    }
    g_task_return_boolean(task, TRUE);
}

static void loaded(GObject *source, GAsyncResult *result, gpointer data) {
    (void)source, (void)result;
    Load *load = data;
    load->loaded(load->context, load->status, EDS, load->call, load->text);
    g_free(load->call);
    g_free(load->text);
    g_free(load);
}

void scui_contacts_load(scui_picker_finished callback, void *context) {
    Load *data = g_new0(Load, 1);
    data->loaded = callback;
    data->context = context;
    GTask *task = g_task_new(NULL, NULL, loaded, data);
    g_task_set_task_data(task, data, NULL);
    g_task_run_in_thread(task, load);
    g_object_unref(task);
}

// ----------------------------------------------------------------------------------- sheet / 表單

struct scui_contact_sheet {
    GtkWindow *window;
    GtkListBox *list;
    GtkWidget *choose;
    char *search; // lowercase / 小寫
    char *service;
    gboolean multiple;
    gboolean is_finished;
    scui_picker_presented presented;
    scui_picker_finished finished;
    void *context;
};

static void finish(scui_contact_sheet *sheet, int status, const char *text) {
    if (sheet->is_finished) {
        return;
    }
    sheet->is_finished = TRUE;
    sheet->finished(sheet->context, status, sheet->service, "the contact list", text);
    gtk_window_destroy(sheet->window); // frees the sheet, see free_sheet / 會釋放 sheet,見 free_sheet
}

static void free_sheet(gpointer data) {
    scui_contact_sheet *sheet = data;
    g_free(sheet->search);
    g_free(sheet->service);
    g_free(sheet);
}

static GtkCheckButton *check_of(GtkListBoxRow *row) {
    return g_object_get_data(G_OBJECT(row), "scui-check");
}

static void choose_clicked(GtkButton *button, gpointer data) {
    (void)button;
    scui_contact_sheet *sheet = data;
    GString *rows = g_string_new(NULL);
    GtkListBoxRow *row;
    for (int i = 0; (row = gtk_list_box_get_row_at_index(sheet->list, i)) != NULL; i++) {
        if (gtk_check_button_get_active(check_of(row))) {
            g_string_append_printf(rows, "%d\n", i);
        }
    }
    if (rows->len > 0) {
        finish(sheet, 1, rows->str);
    }
    g_string_free(rows, TRUE);
}

static void toggled(GtkCheckButton *check, gpointer data) {
    (void)check;
    scui_contact_sheet *sheet = data;
    gboolean any = FALSE;
    GtkListBoxRow *row;
    for (int i = 0; !any && (row = gtk_list_box_get_row_at_index(sheet->list, i)) != NULL; i++) {
        any = gtk_check_button_get_active(check_of(row));
    }
    gtk_widget_set_sensitive(sheet->choose, any);
}

// A row is as good as its box. / 點整列等於點它的核取方塊。
static void row_activated(GtkListBox *list, GtkListBoxRow *row, gpointer data) {
    (void)list, (void)data;
    GtkCheckButton *check = check_of(row);
    gtk_check_button_set_active(check, !gtk_check_button_get_active(check));
}

static gboolean row_matches(GtkListBoxRow *row, gpointer data) {
    scui_contact_sheet *sheet = data;
    const char *text = g_object_get_data(G_OBJECT(row), "scui-text");
    return sheet->search == NULL || strstr(text, sheet->search) != NULL;
}

static void search_changed(GtkSearchEntry *entry, gpointer data) {
    scui_contact_sheet *sheet = data;
    g_free(sheet->search);
    sheet->search = g_utf8_strdown(gtk_editable_get_text(GTK_EDITABLE(entry)), -1);
    gtk_list_box_invalidate_filter(sheet->list);
}

// Enter in the search field: takes the one contact it found, then, with nothing left to take, chooses.
// 在搜尋欄按 Enter:選取找到的那一個聯絡人；沒有可再選取的之後就完成選擇。
static void search_entered(GtkSearchEntry *entry, gpointer data) {
    (void)entry;
    scui_contact_sheet *sheet = data;
    GtkListBoxRow *row, *found = NULL;
    int count = 0;
    for (int i = 0; (row = gtk_list_box_get_row_at_index(sheet->list, i)) != NULL; i++) {
        if (row_matches(row, sheet)) {
            found = row;
            count++;
        }
    }
    if (count == 1 && !gtk_check_button_get_active(check_of(found))) {
        gtk_check_button_set_active(check_of(found), TRUE);
    } else if (count > 0) {
        choose_clicked(NULL, sheet);
    }
}

static gboolean close_requested(GtkWindow *window, gpointer data) {
    (void)window;
    finish(data, 0, "");
    return TRUE;
}

static void cancel_clicked(GtkButton *button, gpointer data) {
    (void)button;
    finish(data, 0, "");
}

// Its parent closed, taking it along. / 父視窗關閉，連帶關閉它。
static void destroyed(GtkWidget *window, gpointer data) {
    (void)window;
    scui_contact_sheet *sheet = data;
    if (!sheet->is_finished) {
        sheet->is_finished = TRUE;
        sheet->finished(sheet->context, 0, sheet->service, "the contact list", "");
    }
}

static gboolean key_pressed(GtkEventControllerKey *controller, guint key, guint code,
                            GdkModifierType state, gpointer data) {
    (void)controller, (void)code, (void)state;
    if (key != GDK_KEY_Escape) {
        return FALSE;
    }
    finish(data, 0, "");
    return TRUE;
}

// Drawn once: mapped and laid out. / 已繪製一次:map 完成且已排版。
static gboolean first_frame(GtkWidget *widget, GdkFrameClock *clock, gpointer data) {
    (void)clock;
    scui_contact_sheet *sheet = data;
    int width = gtk_widget_get_width(widget), height = gtk_widget_get_height(widget);
    if (!gtk_widget_get_mapped(widget) || width <= 0 || height <= 0) {
        return G_SOURCE_CONTINUE;
    }
    int rows = 0;
    while (gtk_list_box_get_row_at_index(sheet->list, rows) != NULL) {
        rows++;
    }
    char *evidence = g_strdup_printf("the list's GtkWindow is mapped at %dx%d with %d contacts",
                                     width, height, rows);
    sheet->presented(sheet->context, sheet->service, evidence);
    g_free(evidence);
    return G_SOURCE_REMOVE;
}

static GtkWidget *row_for(scui_contact_sheet *sheet, GtkCheckButton **group, const char *name,
                          const char *detail) {
    GtkWidget *names = gtk_box_new(GTK_ORIENTATION_VERTICAL, 2);
    GtkWidget *title = gtk_label_new(name), *subtitle = gtk_label_new(detail);
    gtk_label_set_xalign(GTK_LABEL(title), 0);
    gtk_label_set_xalign(GTK_LABEL(subtitle), 0);
    gtk_label_set_ellipsize(GTK_LABEL(subtitle), PANGO_ELLIPSIZE_END);
    gtk_widget_add_css_class(subtitle, "dim-label");
    gtk_widget_add_css_class(subtitle, "caption");
    gtk_box_append(GTK_BOX(names), title);
    if (*detail != 0) {
        gtk_box_append(GTK_BOX(names), subtitle);
    } else {
        g_object_ref_sink(subtitle);
        g_object_unref(subtitle);
    }
    GtkWidget *check = gtk_check_button_new();
    gtk_accessible_update_property(GTK_ACCESSIBLE(check), GTK_ACCESSIBLE_PROPERTY_LABEL, name, -1);
    if (!sheet->multiple) { // round, one at a time / 圓形，一次一個
        gtk_check_button_set_group(GTK_CHECK_BUTTON(check), *group);
        *group = GTK_CHECK_BUTTON(check);
    }
    g_signal_connect(check, "toggled", G_CALLBACK(toggled), sheet);
    GtkWidget *content = gtk_box_new(GTK_ORIENTATION_HORIZONTAL, 12);
    gtk_widget_set_margin_top(content, 6);
    gtk_widget_set_margin_bottom(content, 6);
    gtk_widget_set_margin_start(content, 6);
    gtk_box_append(GTK_BOX(content), check);
    gtk_box_append(GTK_BOX(content), names);
    GtkWidget *row = gtk_list_box_row_new();
    gtk_list_box_row_set_child(GTK_LIST_BOX_ROW(row), content);
    char *all = g_strdup_printf("%s %s", name, detail);
    g_object_set_data(G_OBJECT(row), "scui-check", check);
    g_object_set_data_full(G_OBJECT(row), "scui-text", g_utf8_strdown(all, -1), g_free);
    g_free(all);
    return row;
}

scui_contact_sheet *scui_contact_sheet_present(GtkWindow *parent, const char *const *names,
                                               const char *const *details, gboolean multiple,
                                               const char *service, scui_picker_presented presented,
                                               scui_picker_finished finished, void *context) {
    scui_contact_sheet *sheet = g_new0(scui_contact_sheet, 1);
    sheet->multiple = multiple;
    sheet->service = g_strdup(service);
    sheet->presented = presented;
    sheet->finished = finished;
    sheet->context = context;

    GtkWidget *window = gtk_window_new();
    sheet->window = GTK_WINDOW(window);
    gtk_window_set_title(sheet->window, multiple ? "Choose contacts" : "Choose a contact");
    gtk_window_set_modal(sheet->window, TRUE);
    gtk_window_set_default_size(sheet->window, 380, 460);
    if (parent != NULL) {
        gtk_window_set_transient_for(sheet->window, parent);
        gtk_window_set_destroy_with_parent(sheet->window, TRUE);
    }
    g_object_set_data_full(G_OBJECT(window), "scui-contact-sheet", sheet, free_sheet);
    g_signal_connect(window, "close-request", G_CALLBACK(close_requested), sheet);
    g_signal_connect(window, "destroy", G_CALLBACK(destroyed), sheet);
    GtkEventController *keys = gtk_event_controller_key_new();
    gtk_event_controller_set_propagation_phase(keys, GTK_PHASE_CAPTURE);
    g_signal_connect(keys, "key-pressed", G_CALLBACK(key_pressed), sheet);
    gtk_widget_add_controller(window, keys);

    GtkWidget *content = gtk_box_new(GTK_ORIENTATION_VERTICAL, 12);
    gtk_widget_set_margin_top(content, 16);
    gtk_widget_set_margin_bottom(content, 16);
    gtk_widget_set_margin_start(content, 16);
    gtk_widget_set_margin_end(content, 16);
    GtkWidget *search = gtk_search_entry_new();
    g_signal_connect(search, "search-changed", G_CALLBACK(search_changed), sheet);
    g_signal_connect(search, "activate", G_CALLBACK(search_entered), sheet);
    gtk_box_append(GTK_BOX(content), search);

    GtkWidget *list = gtk_list_box_new();
    sheet->list = GTK_LIST_BOX(list);
    sheet->choose = gtk_button_new_with_label("Choose");
    gtk_list_box_set_selection_mode(sheet->list, GTK_SELECTION_NONE);
    gtk_list_box_set_filter_func(sheet->list, row_matches, sheet, NULL);
    gtk_list_box_set_placeholder(sheet->list, gtk_label_new("No contacts"));
    g_signal_connect(list, "row-activated", G_CALLBACK(row_activated), sheet);
    GtkCheckButton *group = NULL;
    for (int i = 0; names[i] != NULL; i++) {
        gtk_list_box_append(sheet->list, row_for(sheet, &group, names[i], details[i]));
    }
    GtkWidget *scroller = gtk_scrolled_window_new();
    gtk_scrolled_window_set_child(GTK_SCROLLED_WINDOW(scroller), list);
    gtk_widget_set_vexpand(scroller, TRUE);
    gtk_box_append(GTK_BOX(content), scroller);

    GtkWidget *buttons = gtk_box_new(GTK_ORIENTATION_HORIZONTAL, 12);
    gtk_widget_set_halign(buttons, GTK_ALIGN_END);
    GtkWidget *cancel = gtk_button_new_with_label("Cancel");
    g_signal_connect(cancel, "clicked", G_CALLBACK(cancel_clicked), sheet);
    gtk_widget_add_css_class(sheet->choose, "suggested-action");
    gtk_widget_set_sensitive(sheet->choose, FALSE);
    g_signal_connect(sheet->choose, "clicked", G_CALLBACK(choose_clicked), sheet);
    gtk_box_append(GTK_BOX(buttons), cancel);
    gtk_box_append(GTK_BOX(buttons), sheet->choose);
    gtk_box_append(GTK_BOX(content), buttons);
    gtk_window_set_child(sheet->window, content);
    gtk_window_set_default_widget(sheet->window, sheet->choose);
    gtk_widget_add_tick_callback(window, first_frame, sheet, NULL);
    gtk_window_present(sheet->window);
    return sheet;
}

void scui_contact_sheet_dismiss(scui_contact_sheet *sheet) { finish(sheet, 0, ""); }

#else

void scui_contacts_load(scui_picker_finished callback, void *context) {
    callback(context, -2, "", "", "only for Linux");
}

scui_contact_sheet *scui_contact_sheet_present(GtkWindow *parent, const char *const *names,
                                               const char *const *details, gboolean multiple,
                                               const char *service, scui_picker_presented presented,
                                               scui_picker_finished finished, void *context) {
    (void)parent, (void)names, (void)details, (void)multiple, (void)service, (void)presented;
    finished(context, -1, "", "", "only for Linux");
    return NULL;
}

void scui_contact_sheet_dismiss(scui_contact_sheet *sheet) { (void)sheet; }

#endif
