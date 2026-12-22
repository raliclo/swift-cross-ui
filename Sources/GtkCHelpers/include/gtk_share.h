#ifndef GTK_SHARE_H
#define GTK_SHARE_H

#include <gtk/gtk.h>

// The share sheet of GtkBackend on Linux and WSL. See gtk_share.c.
// GtkBackend 在 Linux 與 WSL 上的分享表單。見 gtk_share.c。

typedef struct scui_share_sheet scui_share_sheet;

// The sheet is mapped with a size. `targets` is one name per line.
// 表單已 map 且有尺寸。`targets` 一行一個名稱。
typedef void (*scui_share_presented)(void *context, const char *evidence, const char *targets);
// Called once, last; the sheet is gone after it. `status`: 1 `text` is the target's name, 0
// cancelled, -1 `text` says what failed.
// 最後呼叫一次；之後表單就不存在了。`status`:1 表示 `text` 是目標名稱,0 是取消,-1 表示 `text` 說明什麼失敗了。
typedef void (*scui_share_finished)(void *context, int status, const char *text);

// `text` may be NULL. `links` are URIs, `files` paths; both end with NULL.
// `text` 可為 NULL。`links` 是 URI,`files` 是路徑；兩者都以 NULL 結尾。
scui_share_sheet *scui_share_sheet_present(GtkWindow *parent, const char *title,
                                           const char *subject, const char *text,
                                           const char *const *links, const char *const *files,
                                           scui_share_presented presented,
                                           scui_share_finished finished, void *context);
void scui_share_sheet_dismiss(scui_share_sheet *sheet);

// The HWND of a realized window; NULL before that and on other platforms.
// 已 realize 之視窗的 HWND;在那之前與其他平台上為 NULL。
void *scui_window_hwnd(GtkWidget *window);

#endif
