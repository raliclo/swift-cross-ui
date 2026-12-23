#ifndef GTK_PICKERS_H
#define GTK_PICKERS_H

#include <gtk/gtk.h>

// The photo and contact pickers of GtkBackend on Linux and WSL. See gtk_photos.c and gtk_contacts.c.
// GtkBackend 在 Linux 與 WSL 上的照片與聯絡人選擇器。見 gtk_photos.c 與 gtk_contacts.c。

// The picker is on screen, and how that is known. 選擇器已在畫面上，以及如何得知。
typedef void (*scui_picker_presented)(void *context, const char *service, const char *evidence);
// Called once, last. `status`: 1 `text` is the choice, 0 cancelled, -1 `text` says what failed, and
// `call` which call it was, of `service`.
// 最後呼叫一次。`status`:1 表示 `text` 是選擇的內容,0 是取消,-1 表示 `text` 說明什麼失敗,`call` 是 `service` 的哪個呼叫。
typedef void (*scui_picker_finished)(void *context, int status, const char *service,
                                     const char *call, const char *text);

typedef struct scui_file_picker scui_file_picker;
enum {
    SCUI_FILES_PICTURES = 0,
    SCUI_FILES_CONTACTS = 1,
};
// Files of `mime_types` (NULL-terminated; "image/*"), starting in Pictures, or in the home folder for
// contacts. The choice is URIs, one a line. `maximum` 0: no limit.
// 選擇 `mime_types`(以 NULL 結尾；「image/*」)的檔案，從「圖片」資料夾開始，聯絡人則從家目錄開始。選擇的內容是 URI,一行一個。
// `maximum` 為 0 表示沒有上限。
scui_file_picker *scui_file_picker_present(GtkWindow *parent, int folder, const char *title,
                                           const char *kind, const char *const *mime_types,
                                           int maximum, scui_picker_presented presented,
                                           scui_picker_finished finished, void *context);
void scui_file_picker_dismiss(scui_file_picker *picker);

// Every contact of the address books Evolution Data Server has, as vCards, read on another thread.
// `status` -2: the service is not there. The choice is the vCards' text.
// Evolution Data Server 各通訊錄中的所有聯絡人，以 vCard 表示，在另一個執行緒上讀取。`status` 為 -2 表示沒有這個服務。
// 得到的內容是 vCard 的文字。
void scui_contacts_load(scui_picker_finished loaded, void *context);

typedef struct scui_contact_sheet scui_contact_sheet;
// A window that lists `names`, with `details` under them, both NULL-terminated. The choice is the
// numbers of the chosen rows, from 0, one a line.
// 列出 `names` 的視窗，其下為 `details`,兩者都以 NULL 結尾。選擇的內容是所選各列的編號，從 0 起，一行一個。
scui_contact_sheet *scui_contact_sheet_present(GtkWindow *parent, const char *const *names,
                                               const char *const *details, gboolean multiple,
                                               const char *service, scui_picker_presented presented,
                                               scui_picker_finished finished, void *context);
void scui_contact_sheet_dismiss(scui_contact_sheet *sheet);

#endif
