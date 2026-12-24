#include <gtk/gtk.h>
static void changed(GtkEditable *e, gpointer d) { (void)d; printf("text: %s\n", gtk_editable_get_text(e)); fflush(stdout); }
static void activate(GtkApplication *app, gpointer d) {
    (void)d;
    GtkWidget *w = gtk_application_window_new(app), *e = gtk_entry_new();
    gtk_window_set_default_size(GTK_WINDOW(w), 400, 200);
    g_signal_connect(e, "changed", G_CALLBACK(changed), NULL);
    gtk_window_set_child(GTK_WINDOW(w), e);
    gtk_window_present(GTK_WINDOW(w));
    gtk_widget_grab_focus(e);
}
int main(int c, char **v) {
    GtkApplication *a = gtk_application_new("dev.swiftcrossui.entry", G_APPLICATION_DEFAULT_FLAGS);
    g_signal_connect(a, "activate", G_CALLBACK(activate), NULL);
    return g_application_run(G_APPLICATION(a), c, v);
}
