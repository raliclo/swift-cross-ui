#ifndef GTK_AUTHENTICATION_H
#define GTK_AUTHENTICATION_H

#include <gtk/gtk.h>

// Authenticating the user on Linux: fprintd for a finger, PAM for the account's password.
// See gtk_authentication.c. / 在 Linux 上驗證使用者:指紋用 fprintd,帳號密碼用 PAM。見 gtk_authentication.c。

enum {
    SCUI_AUTH_READY = 1,
    SCUI_AUTH_NOT_SET = 0,      // a reader without a finger, or an account without a password
                                // 有辨識器但沒有指紋，或帳號沒有密碼
    SCUI_AUTH_UNAVAILABLE = -1, // no reader, no fprintd, no PAM / 沒有辨識器、沒有 fprintd、沒有 PAM
    SCUI_AUTH_BROKEN = -2,      // there, and answered with something else / 存在，但回答了其他東西
};

// What can be used. `finger` and `password` are one of the above, `finger_answer` and
// `password_answer` what was asked and answered. Called once, on the main thread.
// 可以使用什麼。`finger` 與 `password` 為上列之一，兩個 answer 是問了什麼與得到的回答。在主執行緒上呼叫一次。
typedef void (*scui_auth_known)(void *context, int finger, const char *finger_answer, int password,
                                const char *password_answer);
void scui_auth_query(scui_auth_known known, void *context);

typedef struct scui_auth scui_auth;

enum {
    SCUI_AUTH_FINGER_MATCHED = 1,
    SCUI_AUTH_PASSWORD_MATCHED = 2,
    SCUI_AUTH_CANCELLED = 0,
    SCUI_AUTH_REJECTED = -1,
    SCUI_AUTH_FAILED = -2,
};

// Called once, last, on the main thread; the dialog is gone after it.
// 最後在主執行緒上呼叫一次；之後對話框就不存在了。
typedef void (*scui_auth_finished)(void *context, int status, const char *call, const char *answer);

// Opens a dialog that takes a finger, a password, or either. / 開啟接受指紋、密碼或兩者皆可的對話框。
scui_auth *scui_auth_present(GtkWindow *parent, const char *reason, gboolean finger,
                             gboolean password, scui_auth_finished finished, void *context);
void scui_auth_cancel(scui_auth *auth);

#endif
