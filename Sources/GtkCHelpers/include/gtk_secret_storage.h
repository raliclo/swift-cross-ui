#ifndef GTK_SECRET_STORAGE_H
#define GTK_SECRET_STORAGE_H

// SecureStorage on Linux: the Secret Service (gnome-keyring, KWallet's
// Secret Service, KeePassXC) through libsecret. See gtk_secret_storage.c.
//
// Linux 上的 SecureStorage:經由 libsecret 使用 Secret Service(gnome-keyring、KWallet 的 Secret
// Service、KeePassXC)。見 gtk_secret_storage.c。

#ifdef __cplusplus
extern "C" {
#endif

// Each call returns 1 on success, 0 when there is no value (lookup only) and
// -1 on failure, with *error_message set to a string the caller frees with
// scui_secret_free. On other platforms every call fails and says so.
// 每個呼叫成功時回傳 1,沒有值時回傳 0(僅 lookup),失敗時回傳 -1,並把 *error_message 設為一個由呼叫者以
// scui_secret_free 釋放的字串。在其他平台上每個呼叫都失敗並說明原因。

int scui_secret_store(const char *service, const char *key, const char *label,
                      const char *value, char **error_message);
int scui_secret_lookup(const char *service, const char *key, char **value,
                       char **error_message);
int scui_secret_clear(const char *service, const char *key, char **error_message);
void scui_secret_free(char *string);

#ifdef __cplusplus
}
#endif

#endif
