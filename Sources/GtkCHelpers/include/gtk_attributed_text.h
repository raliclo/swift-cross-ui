#ifndef GTK_ATTRIBUTED_TEXT_H
#define GTK_ATTRIBUTED_TEXT_H

#include <gtk/gtk.h>

// The text view of GtkBackend's attributed TextEditor. See gtk_attributed_text.c.
// GtkBackend 帶屬性 TextEditor 的 text view。見 gtk_attributed_text.c。

// How a range looks. Colours count only where the flag before them is set.
// 一段範圍的外觀。顏色只在其前面的旗標設定時有效。
typedef struct {
    double size; // CSS pixels / CSS 像素
    int weight;
    int italic;
    int monospaced;
    int has_foreground;
    GdkRGBA foreground;
    int has_background;
    GdkRGBA background;
    int underline;
    int has_underline_color;
    GdkRGBA underline_color;
    int strikethrough;
    int has_strikethrough_color;
    GdkRGBA strikethrough_color;
} scui_text_style;

typedef void (*scui_text_event)(void *context);
typedef void (*scui_text_style_run)(void *context, int start, int end, const scui_text_style *style);

// `changed` once per user action, when it is over; `selection_moved` when the caret or the selection moved without one.
// `release` gives `context` back when the buffer goes away.
// 每個使用者動作結束時呼叫一次 `changed`;沒有動作而插入點或選取移動時呼叫 `selection_moved`。buffer 消失時以 `release` 歸還 `context`。
void scui_text_buffer_watch(GtkTextBuffer *buffer, scui_text_event changed, scui_text_event selection_moved,
                            scui_text_event release, void *context);

// Offsets are in characters (code points), as GtkTextIter counts them. / 位移以字元(code point)計，與 GtkTextIter 相同。
// The caret goes after the text only with `moves_caret`; otherwise it and the selection stay with the text around them.
// 只有 `moves_caret` 時插入點才移到文字之後;否則插入點與選取都跟著周圍的文字。
void scui_text_buffer_replace(GtkTextBuffer *buffer, int start, int end, const char *text, int moves_caret);
void scui_text_buffer_set_style(GtkTextBuffer *buffer, int start, int end, const scui_text_style *style);
void scui_text_buffer_each_style(GtkTextBuffer *buffer, scui_text_style_run run, void *context);
void scui_text_buffer_get_selection(GtkTextBuffer *buffer, int *start, int *end);
void scui_text_buffer_set_selection(GtkTextBuffer *buffer, int start, int end);

// The height of the whole text in lines of `width` pixels. / 整段文字以 `width` 像素換行時的高度。
int scui_text_view_height(GtkTextView *view, int width);

#endif
