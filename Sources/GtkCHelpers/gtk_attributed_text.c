// The text view of GtkBackend's attributed TextEditor: looks as text tags.
//
// A GtkTextBuffer keeps formatting as tags over ranges. Each look is one tag, named by its values, so ranges that look
// the same share it. The tags are made here because the calls that set and read a tag's properties are variadic, which
// Swift cannot call.
//
// Typing over a selection is a deletion and an insertion, two "changed" signals; GTK brackets them as one user action,
// so the change is reported when the action ends. Otherwise the text typed over a bold word would come out as if it
// had been typed after the word was gone.
//
// GtkBackend 帶屬性 TextEditor 的 text view:以 text tag 表示外觀。GtkTextBuffer 以涵蓋範圍的 tag 保存格式。每種外觀是一個 tag,以其值命名，
// 因此外觀相同的範圍共用一個。tag 在這裡建立，因為設定與讀取 tag 屬性的呼叫是可變參數函式,Swift 無法呼叫。
// 覆蓋選取而輸入是一次刪除加一次插入，即兩個 "changed" 訊號;GTK 把它們括成同一個使用者動作，所以變更在動作結束時才回報。否則覆蓋粗體字而輸入的文字，
// 結果會像是在那個字消失之後才輸入的。

#include "gtk_attributed_text.h"

typedef struct {
    scui_text_event changed;
    scui_text_event selection_moved;
    scui_text_event release;
    void *context;
    int depth;
    gboolean is_dirty;
    gboolean has_moved;
} watch;

static void report(watch *self) {
    if (self->depth > 0) return;
    gboolean is_dirty = self->is_dirty;
    gboolean has_moved = self->has_moved;
    self->is_dirty = FALSE;
    self->has_moved = FALSE;
    if (is_dirty) {
        self->changed(self->context);
    } else if (has_moved) {
        self->selection_moved(self->context);
    }
}

static void on_changed(GtkTextBuffer *buffer, gpointer data) {
    ((watch *)data)->is_dirty = TRUE;
    report(data);
}

static void on_begin(GtkTextBuffer *buffer, gpointer data) { ((watch *)data)->depth += 1; }

static void on_end(GtkTextBuffer *buffer, gpointer data) {
    ((watch *)data)->depth -= 1;
    report(data);
}

static void on_mark_set(GtkTextBuffer *buffer, const GtkTextIter *place, GtkTextMark *mark, gpointer data) {
    if (mark != gtk_text_buffer_get_insert(buffer) && mark != gtk_text_buffer_get_selection_bound(buffer)) return;
    ((watch *)data)->has_moved = TRUE;
    report(data);
}

static void free_watch(gpointer data) {
    watch *self = data;
    self->release(self->context);
    g_free(self);
}

void scui_text_buffer_watch(GtkTextBuffer *buffer, scui_text_event changed, scui_text_event selection_moved,
                            scui_text_event release, void *context) {
    watch *self = g_new0(watch, 1);
    self->changed = changed;
    self->selection_moved = selection_moved;
    self->release = release;
    self->context = context;
    g_signal_connect(buffer, "changed", G_CALLBACK(on_changed), self);
    g_signal_connect(buffer, "begin-user-action", G_CALLBACK(on_begin), self);
    g_signal_connect(buffer, "end-user-action", G_CALLBACK(on_end), self);
    g_signal_connect(buffer, "mark-set", G_CALLBACK(on_mark_set), self);
    g_object_set_data_full(G_OBJECT(buffer), "scui-text-watch", self, free_watch);
}

// Collapsing the selection to put it back afterwards would lose it on X11: that gives up PRIMARY and claims it again, and
// the notice of the loss, which arrives later, makes the buffer drop the selection it has by then.
// 先收起選取、之後再放回，在 X11 上會失去它：那會放棄 PRIMARY 再重新取得，而稍後才到的「已失去」通知會讓 buffer 丟掉當時的選取。
void scui_text_buffer_replace(GtkTextBuffer *buffer, int start, int end, const char *text, int moves_caret) {
    GtkTextIter from, to;
    gtk_text_buffer_get_iter_at_offset(buffer, &from, start);
    gtk_text_buffer_get_iter_at_offset(buffer, &to, end);
    gtk_text_buffer_begin_user_action(buffer);
    gtk_text_buffer_delete(buffer, &from, &to);
    gtk_text_buffer_insert(buffer, &from, text, -1);
    if (moves_caret) gtk_text_buffer_place_cursor(buffer, &from);
    gtk_text_buffer_end_user_action(buffer);
}

static char *color_name(int is_set, const GdkRGBA *color) {
    return is_set ? gdk_rgba_to_string(color) : g_strdup("-");
}

static PangoFontDescription *font_description(const scui_text_style *style) {
    PangoFontDescription *font = pango_font_description_new();
    pango_font_description_set_absolute_size(font, style->size * PANGO_SCALE);
    pango_font_description_set_weight(font, style->weight);
    pango_font_description_set_style(font, style->italic ? PANGO_STYLE_ITALIC : PANGO_STYLE_NORMAL);
    if (style->monospaced) pango_font_description_set_family(font, "monospace");
    return font;
}

static GtkTextTag *tag_for(GtkTextBuffer *buffer, const scui_text_style *style) {
    GtkTextTagTable *table = gtk_text_buffer_get_tag_table(buffer);
    char *foreground = color_name(style->has_foreground, &style->foreground);
    char *background = color_name(style->has_background, &style->background);
    char *underline = color_name(style->has_underline_color, &style->underline_color);
    char *strikethrough = color_name(style->has_strikethrough_color, &style->strikethrough_color);
    char *name = g_strdup_printf("scui %.2f %d %d %d %s %s %d %s %d %s", style->size, style->weight, style->italic,
                                 style->monospaced, foreground, background, style->underline, underline,
                                 style->strikethrough, strikethrough);
    GtkTextTag *tag = gtk_text_tag_table_lookup(table, name);
    if (!tag) {
        PangoFontDescription *font = font_description(style);
        tag = gtk_text_tag_new(name);
        g_object_set(tag, "font-desc", font, NULL);
        pango_font_description_free(font);
        if (style->has_foreground) g_object_set(tag, "foreground-rgba", &style->foreground, NULL);
        if (style->has_background) g_object_set(tag, "background-rgba", &style->background, NULL);
        if (style->underline) g_object_set(tag, "underline", PANGO_UNDERLINE_SINGLE, NULL);
        if (style->has_underline_color) g_object_set(tag, "underline-rgba", &style->underline_color, NULL);
        if (style->strikethrough) g_object_set(tag, "strikethrough", TRUE, NULL);
        if (style->has_strikethrough_color) {
            g_object_set(tag, "strikethrough-rgba", &style->strikethrough_color, NULL);
        }
        gtk_text_tag_table_add(table, tag);
        g_object_unref(tag);
    }
    g_free(name);
    g_free(foreground);
    g_free(background);
    g_free(underline);
    g_free(strikethrough);
    return tag;
}

void scui_text_buffer_set_style(GtkTextBuffer *buffer, int start, int end, const scui_text_style *style) {
    GtkTextIter from, to;
    gtk_text_buffer_get_iter_at_offset(buffer, &from, start);
    gtk_text_buffer_get_iter_at_offset(buffer, &to, end);
    gtk_text_buffer_remove_all_tags(buffer, &from, &to);
    gtk_text_buffer_apply_tag(buffer, tag_for(buffer, style), &from, &to);
}

static int read_color(GtkTextTag *tag, const char *flag, const char *property, GdkRGBA *color) {
    gboolean is_set = FALSE;
    GdkRGBA *value = NULL;
    g_object_get(tag, flag, &is_set, property, &value, NULL);
    if (is_set && value) *color = *value;
    int found = is_set && value;
    if (value) gdk_rgba_free(value);
    return found;
}

static void read_tag(GtkTextTag *tag, scui_text_style *style) {
    PangoFontDescription *font = NULL;
    PangoUnderline underline = PANGO_UNDERLINE_NONE;
    gboolean strikethrough = FALSE;
    g_object_get(tag, "font-desc", &font, "underline", &underline, "strikethrough", &strikethrough, NULL);
    if (font) {
        PangoFontMask set = pango_font_description_get_set_fields(font);
        if (set & PANGO_FONT_MASK_SIZE) style->size = (double)pango_font_description_get_size(font) / PANGO_SCALE;
        if (set & PANGO_FONT_MASK_WEIGHT) style->weight = pango_font_description_get_weight(font);
        if (set & PANGO_FONT_MASK_STYLE) {
            style->italic = pango_font_description_get_style(font) != PANGO_STYLE_NORMAL;
        }
        if (set & PANGO_FONT_MASK_FAMILY) {
            style->monospaced = g_strcmp0(pango_font_description_get_family(font), "monospace") == 0;
        }
        pango_font_description_free(font);
    }
    if (underline != PANGO_UNDERLINE_NONE) style->underline = 1;
    if (strikethrough) style->strikethrough = 1;
    style->has_foreground |= read_color(tag, "foreground-set", "foreground-rgba", &style->foreground);
    style->has_background |= read_color(tag, "background-set", "background-rgba", &style->background);
    style->has_underline_color |= read_color(tag, "underline-rgba-set", "underline-rgba", &style->underline_color);
    style->has_strikethrough_color |=
        read_color(tag, "strikethrough-rgba-set", "strikethrough-rgba", &style->strikethrough_color);
}

void scui_text_buffer_each_style(GtkTextBuffer *buffer, scui_text_style_run run, void *context) {
    GtkTextIter from, to;
    gtk_text_buffer_get_start_iter(buffer, &from);
    while (!gtk_text_iter_is_end(&from)) {
        scui_text_style style = {0};
        GSList *tags = gtk_text_iter_get_tags(&from);
        for (GSList *next = tags; next; next = next->next) read_tag(next->data, &style);
        g_slist_free(tags);
        to = from;
        gtk_text_iter_forward_to_tag_toggle(&to, NULL);
        run(context, gtk_text_iter_get_offset(&from), gtk_text_iter_get_offset(&to), &style);
        from = to;
    }
}

void scui_text_buffer_get_selection(GtkTextBuffer *buffer, int *start, int *end) {
    GtkTextIter from, to;
    gtk_text_buffer_get_selection_bounds(buffer, &from, &to);
    *start = gtk_text_iter_get_offset(&from);
    *end = gtk_text_iter_get_offset(&to);
}

void scui_text_buffer_set_selection(GtkTextBuffer *buffer, int start, int end) {
    GtkTextIter from, to;
    gtk_text_buffer_get_iter_at_offset(buffer, &from, start);
    gtk_text_buffer_get_iter_at_offset(buffer, &to, end);
    gtk_text_buffer_select_range(buffer, &to, &from);
}

typedef struct {
    const char *text;
    PangoAttrList *attributes;
} height_run;

static void add_font(void *context, int start, int end, const scui_text_style *style) {
    height_run *run = context;
    PangoFontDescription *font = font_description(style);
    PangoAttribute *attribute = pango_attr_font_desc_new(font);
    attribute->start_index = g_utf8_offset_to_pointer(run->text, start) - run->text;
    attribute->end_index = g_utf8_offset_to_pointer(run->text, end) - run->text;
    pango_attr_list_insert(run->attributes, attribute);
    pango_font_description_free(font);
}

// GtkTextView measures the lines at the width it has, not at the one asked about, so the text is laid out here.
// GtkTextView 以目前的寬度而非詢問的寬度量測各行，因此在這裡排版。
int scui_text_view_height(GtkTextView *view, int width) {
    GtkTextBuffer *buffer = gtk_text_view_get_buffer(view);
    GtkTextIter from, to;
    gtk_text_buffer_get_bounds(buffer, &from, &to);
    char *text = gtk_text_buffer_get_text(buffer, &from, &to, FALSE);
    PangoLayout *layout = gtk_widget_create_pango_layout(GTK_WIDGET(view), text);
    PangoAttrList *attributes = pango_attr_list_new();
    height_run run = {text, attributes};
    scui_text_buffer_each_style(buffer, add_font, &run);
    pango_layout_set_attributes(layout, attributes);
    pango_layout_set_width(layout, width * PANGO_SCALE);
    pango_layout_set_wrap(layout, PANGO_WRAP_WORD_CHAR);
    int height = 0;
    pango_layout_get_pixel_size(layout, NULL, &height);
    pango_attr_list_unref(attributes);
    g_object_unref(layout);
    g_free(text);
    return height;
}
