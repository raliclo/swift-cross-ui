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

    // A blend mode below reads its backdrop with a GSK copy node. On the macOS CI runner's
    // GL a copy of the window's own framebuffer came back as the plain window colour,
    // while copies inside an offscreen (an opacity group) were right, with blit or every GPU
    // feature turned off alike (CI 46799043476). Once set, the content and the window's
    // background are drawn into an isolated offscreen that replaces what is under the root,
    // so every copy reads an offscreen and a see-through hole stays see-through.
    // 下方的混合模式以 GSK copy 節點讀取背景。在 macOS CI runner 的 GL 上，複製視窗本身的 framebuffer 得到的是純視窗底色，
    // 而在離屏畫面(opacity 群組)內的複製是對的，關掉 blit 或所有 GPU 功能都一樣(CI 46799043476)。設定後，內容與
    // 視窗背景畫進一個隔離的離屏畫面，再取代 root 下方的東西，所以每個複製都讀離屏畫面，看穿的洞也仍然看穿。
    gboolean isolates_backdrop;
} GtkCustomRootWidget;

#define GTK_CUSTOM_ROOT_WIDGET_TYPE (gtk_custom_root_widget_get_type())

G_DECLARE_FINAL_TYPE(GtkCustomRootWidget, gtk_custom_root_widget, GTK, CUSTOM_ROOT_WIDGET, GtkWidget)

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

// Marks the root above `descendant` (if it has one yet) to draw its content offscreen; see
// isolates_backdrop. Returns the root when it was not marked before, else NULL.
// 標記 `descendant` 之上的 root(若已有)改在離屏畫面上繪製內容；見 isolates_backdrop。root 先前未標記時回傳它，否則 NULL。
GtkWidget *gtk_custom_root_widget_isolate_backdrop(GtkWidget *descendant);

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
