#ifndef __ROOT_WIDGET_H__
#define __ROOT_WIDGET_H__

#include <gdk/gdk.h>
#include <gtk/gtk.h>
#include <glib-object.h>

#ifdef __cplusplus
extern "C" {
#endif /* __cplusplus */

typedef struct {
    gint width;
    gint height;
} CustomWidgetSize;

typedef struct _GtkCustomRootWidget {
    GtkWidget parent_instance;
  
    gint minimum_width;
    gint minimum_height;
    gint allocated_width;
    gint allocated_height;
    gboolean has_been_allocated;

    void *resize_callback_data;
    void (*resize_callback)(void*, CustomWidgetSize);

    GtkWidget *child;
    gboolean blending;
    GtkWidget *window_background;
} GtkCustomRootWidget;

#define GTK_CUSTOM_ROOT_WIDGET_TYPE (gtk_custom_root_widget_get_type())

G_DECLARE_FINAL_TYPE(GtkCustomRootWidget, gtk_custom_root_widget, GTK, CUSTOM_ROOT_WIDGET, GtkWidget)

// The rewrite blend (gtk_blend_rewrite.c): while `blending`, the root draws its tree into a node,
// gives each blend marker in it its backdrop, and draws the window background itself first, from
// `window_background` (a style-only "window" node), while the window draws none, so a
// destinationOut hole with no group reaches the screen as alpha 0. Set by scui_blend_note; cleared
// when a frame has no marker left.
// 改寫式混合(gtk_blend_rewrite.c):`blending` 時,root 把它的樹畫成節點，給其中每個混合標記它的背景，並且先自己畫出
// 視窗背景(取自 `window_background`,一個只提供樣式的 "window" 節點),視窗本身則不畫，讓沒有群組的 destinationOut 洞以
// alpha 0 抵達螢幕。由 scui_blend_note 設定；某一幀已沒有任何標記時清除。
void gtk_custom_root_widget_set_blending(GtkCustomRootWidget *root, gboolean blending);

GtkSizeRequestMode gtk_custom_root_widget_size_request_mode(GtkWidget *widget);

void gtk_custom_root_widget_measure(
    GtkWidget *widget,
    GtkOrientation orientation,
    int for_size,
    int *minimum,
    int *natural,
    int *minimum_baseline,
    int *natural_baseline
);

void gtk_custom_root_widget_allocate(
    GtkWidget *widget,
    int width,
    int height,
    int baseline
);

GtkWidget *gtk_custom_root_widget_new(void);

void gtk_custom_root_widget_set_child(GtkCustomRootWidget *self, GtkWidget *child);

void gtk_custom_root_widget_get_size(GtkCustomRootWidget *widget, gint *width, gint *height);

void gtk_custom_root_widget_set_minimum_size(
    GtkCustomRootWidget *self,
    gint minimum_width,
    gint minimum_height
);

void gtk_custom_root_widget_preempt_allocated_size(
    GtkCustomRootWidget *self,
    gint allocated_width,
    gint allocated_height
);

void gtk_custom_root_widget_set_resize_callback(
    GtkCustomRootWidget *self,
    void (*callback)(void*, CustomWidgetSize),
    void *data
);

#ifdef __cplusplus
}
#endif /* __cplusplus */

#endif /* __ROOT_WIDGET_H__ */
