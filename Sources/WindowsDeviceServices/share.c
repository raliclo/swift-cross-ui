// The Windows share UI (DataTransferManager) for a window that has no CoreWindow, through
// IDataTransferManagerInterop. / 經由 IDataTransferManagerInterop,為沒有 CoreWindow 的視窗開啟 Windows 分享 UI。

#ifdef _WIN32

#include "include/WindowsDeviceServices.h"
#include "winrt_support.h"
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

#define MANAGER_CLASS L"Windows.ApplicationModel.DataTransfer.DataTransferManager"

typedef struct {
    INT64 value;
} EventToken;

static const IID unknownID = {0, 0, 0, {0xC0, 0, 0, 0, 0, 0, 0, 0x46}};
static const IID inspectableID = {
    0xAF86E2E0, 0xB12D, 0x4C6A, {0x9C, 0x5A, 0xD7, 0xAA, 0x65, 0x10, 0x1E, 0x90}};
static const IID agileObjectID = {
    0x94EA2B94, 0xE9CC, 0x49E0, {0xC0, 0xFF, 0xEE, 0x64, 0xCA, 0x8F, 0x5B, 0x90}};
static const IID managerInteropID = {
    0x3A3DCD6C, 0x3EAB, 0x43DC, {0xBC, 0xDE, 0x45, 0x67, 0x1C, 0xE8, 0x00, 0xC8}};
static const IID managerID = {
    0xA5CAEE9B, 0x8708, 0x49D1, {0x8D, 0x36, 0x67, 0xD2, 0x5A, 0x8D, 0xA0, 0x0C}};
static const IID managerStatics2ID = {
    0xC54EC2EC, 0x9F97, 0x4D63, {0x98, 0x68, 0x39, 0x5E, 0x27, 0x1A, 0xD8, 0xF5}};
static const IID package2ID = {
    0x041C1FE9, 0x2409, 0x45E1, {0xA5, 0x38, 0x4C, 0x53, 0xEE, 0xEE, 0x04, 0xA7}};
static const IID package3ID = {
    0x88F31F5D, 0x787B, 0x4D32, {0x96, 0x5A, 0xA9, 0x83, 0x81, 0x05, 0xA0, 0x56}};
static const IID package4ID = {
    0x13A24EC8, 0x9382, 0x536F, {0x85, 0x2A, 0x30, 0x45, 0xE1, 0xB2, 0x9A, 0x3B}};
static const IID uriFactoryID = {
    0x44A9796F, 0x723E, 0x4FDF, {0xA2, 0x18, 0x03, 0x3E, 0x75, 0xB0, 0xC0, 0x84}};
static const IID storageFileStaticsID = {
    0x5984C710, 0xDAF2, 0x43C8, {0x8B, 0xB4, 0xA4, 0xD3, 0xEA, 0xCF, 0xD0, 0x3F}};
static const IID storageItemID = {
    0x4207A996, 0xCA2F, 0x42F7, {0xBD, 0xE8, 0x8B, 0x10, 0x45, 0x7A, 0x7F, 0x30}};
static const IID storageItemsID = { // IIterable<IStorageItem>
    0xBB8B8418, 0x65D1, 0x544B, {0xB0, 0x83, 0x6D, 0x17, 0x2F, 0x56, 0x8C, 0x73}};
static const IID storageItemIteratorID = { // IIterator<IStorageItem>
    0x05B487C2, 0x3830, 0x5D3C, {0x98, 0xDA, 0x25, 0xFA, 0x11, 0x54, 0x2D, 0xBD}};
// TypedEventHandler<sender, args>, one IID per pair. / 每一對 sender 與 args 一個 IID。
static const IID dataRequestedHandlerID = {
    0xEC6F9CC8, 0x46D0, 0x5E0E, {0xB4, 0xD2, 0x7D, 0x77, 0x73, 0xAE, 0x37, 0xA0}};
static const IID targetChosenHandlerID = {
    0xC4AC1BA2, 0x7851, 0x5A44, {0xBC, 0x8D, 0x3D, 0x7C, 0x71, 0x3F, 0x1F, 0x41}};
static const IID shareCompletedHandlerID = {
    0xF8F7E24A, 0x56FE, 0x58DF, {0xBC, 0x15, 0x23, 0x65, 0xAE, 0xC0, 0x39, 0x66}};
static const IID shareCanceledHandlerID = {
    0xC156B0C3, 0x1CBC, 0x5CA4, {0x90, 0x1C, 0x62, 0xC5, 0xA8, 0xCA, 0x5C, 0xB5}};

struct scui_win_share {
    volatile LONG references;
    volatile LONG isFinished;
    HWND window;
    wchar_t *title, *description, *text, *link;
    wchar_t **paths;
    void **files; // IStorageItem
    int fileCount;
    void *manager;
    EventToken dataRequested, targetChosen;
    char target[256];
    scui_win_share_presented presented;
    scui_win_share_finished finished;
    void *context;
};

static wchar_t *copy_string(const uint16_t *string) {
    return string != NULL ? _wcsdup((const wchar_t *)string) : NULL;
}


static void retain_share(scui_win_share *share) { InterlockedIncrement(&share->references); }

static void drop_share(scui_win_share *share) {
    if (share == NULL || InterlockedDecrement(&share->references) != 0) {
        return;
    }
    for (int i = 0; i < share->fileCount; i++) {
        scui_object_release(share->files[i]);
        free(share->paths[i]);
    }
    free(share->files);
    free(share->paths);
    free(share->title);
    free(share->description);
    free(share->text);
    free(share->link);
    scui_object_release(share->manager);
    free(share);
}

static void finish(scui_win_share *share, int status, const char *text) {
    if (InterlockedExchange(&share->isFinished, 1) == 0) {
        share->finished(share->context, status, text);
    }
}

// ------------------------------------------------------------- event handlers / 事件處理器

typedef struct EventHandler {
    void **vtable;
    volatile LONG references;
    const IID *iid;
    scui_win_share *share;
    void (*invoke)(scui_win_share *share, void *arguments);
} EventHandler;

static ULONG STDMETHODCALLTYPE handler_add_ref(EventHandler *self) {
    return (ULONG)InterlockedIncrement(&self->references);
}

static ULONG STDMETHODCALLTYPE handler_release(EventHandler *self) {
    LONG left = InterlockedDecrement(&self->references);
    if (left == 0) {
        drop_share(self->share);
        free(self);
    }
    return (ULONG)left;
}

static HRESULT STDMETHODCALLTYPE handler_query(EventHandler *self, const IID *iid, void **out) {
    if (IsEqualIID(iid, &unknownID) || IsEqualIID(iid, &agileObjectID) ||
        IsEqualIID(iid, self->iid)) {
        handler_add_ref(self);
        *out = self;
        return S_OK;
    }
    *out = NULL;
    return E_NOINTERFACE;
}

static HRESULT STDMETHODCALLTYPE handler_invoke(EventHandler *self, void *sender, void *arguments) {
    (void)sender;
    self->invoke(self->share, arguments);
    return S_OK;
}

static void *handler_vtable[] = {(void *)handler_query, (void *)handler_add_ref,
                                 (void *)handler_release, (void *)handler_invoke};

// Adds a handler to the event whose `add_` method is slot `slot`; the event keeps the handler.
// 把處理器加到 `add_` 方法位於第 `slot` 格的事件；事件會保留處理器。
static HRESULT add_handler(void *source, int slot, const IID *iid, scui_win_share *share,
                           void (*invoke)(scui_win_share *, void *), EventToken *token) {
    EventHandler *handler = calloc(1, sizeof *handler);
    handler->vtable = handler_vtable;
    handler->references = 1;
    handler->iid = iid;
    handler->share = share;
    handler->invoke = invoke;
    retain_share(share);
    HRESULT result = SCUI_CALL(source, slot, (void *, void *, EventToken *))(source, handler, token);
    handler_release(handler);
    return result;
}

// ------------------------------------------- IIterable<IStorageItem> over the share's files

typedef struct {
    void **vtable;
    volatile LONG references;
    scui_win_share *share;
    int index;
    BOOL isIterator;
} FileSequence;

static FileSequence *make_sequence(scui_win_share *share, BOOL isIterator);

static ULONG STDMETHODCALLTYPE sequence_add_ref(FileSequence *self) {
    return (ULONG)InterlockedIncrement(&self->references);
}

static ULONG STDMETHODCALLTYPE sequence_release(FileSequence *self) {
    LONG left = InterlockedDecrement(&self->references);
    if (left == 0) {
        drop_share(self->share);
        free(self);
    }
    return (ULONG)left;
}

static HRESULT STDMETHODCALLTYPE sequence_query(FileSequence *self, const IID *iid, void **out) {
    if (IsEqualIID(iid, &unknownID) || IsEqualIID(iid, &inspectableID) ||
        IsEqualIID(iid, &agileObjectID) ||
        IsEqualIID(iid, self->isIterator ? &storageItemIteratorID : &storageItemsID)) {
        sequence_add_ref(self);
        *out = self;
        return S_OK;
    }
    *out = NULL;
    return E_NOINTERFACE;
}

static HRESULT STDMETHODCALLTYPE sequence_iids(FileSequence *self, ULONG *count, IID **iids) {
    (void)self;
    *count = 0;
    *iids = NULL;
    return S_OK;
}

static HRESULT STDMETHODCALLTYPE sequence_class_name(FileSequence *self, SCUIString *name) {
    (void)self;
    *name = NULL;
    return S_OK;
}

static HRESULT STDMETHODCALLTYPE sequence_trust(FileSequence *self, int *trust) {
    (void)self;
    *trust = 0;
    return S_OK;
}

static HRESULT STDMETHODCALLTYPE sequence_first(FileSequence *self, void **iterator) {
    *iterator = make_sequence(self->share, TRUE);
    return S_OK;
}

static HRESULT STDMETHODCALLTYPE iterator_current(FileSequence *self, void **item) {
    *item = NULL;
    if (self->index >= self->share->fileCount) {
        return E_BOUNDS;
    }
    return scui_object_query(self->share->files[self->index], &storageItemID, item);
}

static HRESULT STDMETHODCALLTYPE iterator_has_current(FileSequence *self, boolean *has) {
    *has = self->index < self->share->fileCount;
    return S_OK;
}

static HRESULT STDMETHODCALLTYPE iterator_move_next(FileSequence *self, boolean *has) {
    if (self->index < self->share->fileCount) {
        self->index++;
    }
    return iterator_has_current(self, has);
}

static HRESULT STDMETHODCALLTYPE iterator_get_many(FileSequence *self, UINT32 capacity,
                                                   void **items, UINT32 *count) {
    *count = 0;
    while (*count < capacity && self->index < self->share->fileCount) {
        HRESULT result = iterator_current(self, &items[*count]);
        if (FAILED(result)) {
            return result;
        }
        (*count)++;
        self->index++;
    }
    return S_OK;
}

static void *iterable_vtable[] = {
    (void *)sequence_query,      (void *)sequence_add_ref, (void *)sequence_release,
    (void *)sequence_iids,       (void *)sequence_class_name, (void *)sequence_trust,
    (void *)sequence_first};
static void *iterator_vtable[] = {
    (void *)sequence_query,      (void *)sequence_add_ref,     (void *)sequence_release,
    (void *)sequence_iids,       (void *)sequence_class_name,  (void *)sequence_trust,
    (void *)iterator_current,    (void *)iterator_has_current, (void *)iterator_move_next,
    (void *)iterator_get_many};

static FileSequence *make_sequence(scui_win_share *share, BOOL isIterator) {
    FileSequence *sequence = calloc(1, sizeof *sequence);
    sequence->vtable = isIterator ? iterator_vtable : iterable_vtable;
    sequence->references = 1;
    sequence->share = share;
    sequence->isIterator = isIterator;
    retain_share(share);
    return sequence;
}

// StorageFile.GetFileFromPathAsync for each path, on a thread of its own: waiting for an async
// operation on the UI thread could deadlock it. / 對每個路徑呼叫 GetFileFromPathAsync,在自己的執行緒上進行：
// 在 UI 執行緒上等待非同步作業可能造成死結。
static DWORD WINAPI resolve_files(LPVOID parameter) {
    scui_win_share *share = parameter;
    HRESULT apartment = scui_ro_initialize();
    void *statics = NULL;
    HRESULT result =
        scui_activation_factory(L"Windows.Storage.StorageFile", &storageFileStaticsID, &statics);
    for (int i = 0; SUCCEEDED(result) && i < share->fileCount; i++) {
        void *operation = NULL;
        SCUIString path = scui_string_make(share->paths[i]);
        result = SCUI_CALL(statics, 6, (void *, SCUIString, void **))(statics, path, &operation);
        scui_string_delete(path);
        if (SUCCEEDED(result)) {
            result = scui_await(operation, 5000);
        }
        if (SUCCEEDED(result)) {
            result = SCUI_CALL(operation, 8, (void *, void **))(operation, &share->files[i]);
        }
        scui_object_release(operation);
    }
    scui_object_release(statics);
    if (SUCCEEDED(apartment)) {
        scui_ro_uninitialize();
    }
    return (DWORD)result;
}

// ------------------------------------------------------------------------ the share UI's events

static void share_completed(scui_win_share *share, void *arguments) {
    void *target = NULL;
    SCUIString name = NULL;
    if (share->target[0] == 0 && arguments != NULL &&
        SUCCEEDED(SCUI_CALL(arguments, 6, (void *, void **))(arguments, &target)) &&
        target != NULL) {
        SCUI_CALL(target, 6, (void *, SCUIString *))(target, &name);
        WideCharToMultiByte(CP_UTF8, 0, scui_string_buffer(name), -1, share->target,
                            sizeof share->target, NULL, NULL);
        scui_string_delete(name);
        scui_object_release(target);
    }
    finish(share, SCUI_WIN_SHARE_COMPLETED, share->target);
}

static void share_canceled(scui_win_share *share, void *arguments) {
    (void)arguments;
    finish(share, SCUI_WIN_SHARE_CANCELED, "");
}

static void target_chosen(scui_win_share *share, void *arguments) {
    SCUIString name = NULL;
    if (arguments != NULL &&
        SUCCEEDED(SCUI_CALL(arguments, 6, (void *, SCUIString *))(arguments, &name))) {
        WideCharToMultiByte(CP_UTF8, 0, scui_string_buffer(name), -1, share->target,
                            sizeof share->target, NULL, NULL);
        scui_string_delete(name);
    }
}

static HRESULT set_link(void *package, const wchar_t *link) {
    void *factory = NULL, *uri = NULL, *package2 = NULL;
    HRESULT result = scui_activation_factory(L"Windows.Foundation.Uri", &uriFactoryID, &factory);
    SCUIString string = scui_string_make(link);
    if (SUCCEEDED(result)) {
        result = SCUI_CALL(factory, 6, (void *, SCUIString, void **))(factory, string, &uri);
    }
    if (SUCCEEDED(result)) {
        result = scui_object_query(package, &package2ID, &package2);
    }
    if (SUCCEEDED(result)) {
        // SetWebLink takes http and https only; SetApplicationLink any other scheme.
        // SetWebLink 只接受 http 與 https;其他 scheme 用 SetApplicationLink。
        BOOL web = _wcsnicmp(link, L"http:", 5) == 0 || _wcsnicmp(link, L"https:", 6) == 0;
        result = SCUI_CALL(package2, web ? 7 : 6, (void *, void *))(package2, uri);
    }
    scui_string_delete(string);
    scui_object_release(package2);
    scui_object_release(uri);
    scui_object_release(factory);
    return result;
}

static void data_requested(scui_win_share *share, void *arguments) {
    void *request = NULL, *package = NULL, *properties = NULL, *events = NULL;
    EventToken token;
    HRESULT result = SCUI_CALL(arguments, 6, (void *, void **))(arguments, &request);
    if (SUCCEEDED(result)) {
        result = SCUI_CALL(request, 6, (void *, void **))(request, &package);
    }
    if (SUCCEEDED(result)) {
        result = SCUI_CALL(package, 7, (void *, void **))(package, &properties);
    }
    if (SUCCEEDED(result)) {
        SCUIString title = scui_string_make(share->title);
        SCUIString description = scui_string_make(share->description);
        result = SCUI_CALL(properties, 7, (void *, SCUIString))(properties, title);
        if (description != NULL) {
            SCUI_CALL(properties, 9, (void *, SCUIString))(properties, description);
        }
        scui_string_delete(title);
        scui_string_delete(description);
    }
    if (SUCCEEDED(result) && share->text != NULL) {
        SCUIString text = scui_string_make(share->text);
        result = SCUI_CALL(package, 16, (void *, SCUIString))(package, text);
        scui_string_delete(text);
    }
    if (SUCCEEDED(result) && share->link != NULL) {
        result = set_link(package, share->link);
    }
    if (SUCCEEDED(result) && share->fileCount > 0) {
        FileSequence *files = make_sequence(share, FALSE);
        result = SCUI_CALL(package, 23, (void *, void *, boolean))(package, files, 1);
        sequence_release(files);
    }
    if (SUCCEEDED(result)) {
        if (SUCCEEDED(scui_object_query(package, &package3ID, &events))) {
            add_handler(events, 6, &shareCompletedHandlerID, share, share_completed, &token);
            scui_object_release(events);
        }
        if (SUCCEEDED(scui_object_query(package, &package4ID, &events))) {
            add_handler(events, 6, &shareCanceledHandlerID, share, share_canceled, &token);
            scui_object_release(events);
        }
    }
    scui_object_release(properties);
    scui_object_release(package);
    scui_object_release(request);
    if (SUCCEEDED(result)) {
        // Answered once: the next share of this window adds its own handler.
        // 只回答一次：這個視窗的下一次分享會加上自己的處理器。
        SCUI_CALL(share->manager, 7, (void *, EventToken))(share->manager, share->dataRequested);
        share->presented(share->context,
                         "DataTransferManager.DataRequested was raised and the DataPackage filled");
    } else {
        char message[128];
        snprintf(message, sizeof message, "filling the DataPackage: 0x%08lX", (unsigned long)result);
        finish(share, SCUI_WIN_SHARE_FAILED, message);
    }
}

scui_win_share *scui_win_share_present(void *window, const uint16_t *title,
                                       const uint16_t *description, const uint16_t *text,
                                       const uint16_t *link, const uint16_t *const *files,
                                       int fileCount, scui_win_share_presented presented,
                                       scui_win_share_finished finished, void *context) {
    char message[256];
    void *statics = NULL, *interop = NULL;
    boolean supported = 0;
    HRESULT result = scui_activation_factory(MANAGER_CLASS, &managerStatics2ID, &statics);
    if (SUCCEEDED(result)) {
        result = SCUI_CALL(statics, 6, (void *, boolean *))(statics, &supported);
        scui_object_release(statics);
    }
    if (FAILED(result) || !supported) {
        snprintf(message, sizeof message, "DataTransferManager.IsSupported: %s (0x%08lX)",
                 supported ? "true" : "false", (unsigned long)result);
        finished(context, SCUI_WIN_SHARE_UNSUPPORTED, message);
        return NULL;
    }

    scui_win_share *share = calloc(1, sizeof *share);
    share->references = 1;
    share->window = window;
    share->title = copy_string(title);
    share->description = copy_string(description);
    share->text = copy_string(text);
    share->link = copy_string(link);
    share->fileCount = fileCount;
    share->paths = calloc((size_t)fileCount + 1, sizeof *share->paths);
    share->files = calloc((size_t)fileCount + 1, sizeof *share->files);
    for (int i = 0; i < fileCount; i++) {
        share->paths[i] = copy_string(files[i]);
    }
    share->presented = presented;
    share->finished = finished;
    share->context = context;

    const char *call = "StorageFile.GetFileFromPathAsync";
    if (fileCount > 0) {
        HANDLE thread = CreateThread(NULL, 0, resolve_files, share, 0, NULL);
        DWORD code = (DWORD)E_FAIL;
        if (thread != NULL) {
            WaitForSingleObject(thread, INFINITE); // each wait inside is bounded / 裡面的每個等待都有上限
            GetExitCodeThread(thread, &code);
            CloseHandle(thread);
        }
        result = (HRESULT)code;
    }
    if (SUCCEEDED(result)) {
        call = "RoGetActivationFactory(IDataTransferManagerInterop)";
        result = scui_activation_factory(MANAGER_CLASS, &managerInteropID, &interop);
    }
    // IDataTransferManagerInterop is an IUnknown, so its own methods start at slot 3.
    // IDataTransferManagerInterop 是 IUnknown,所以它自己的方法從第 3 格開始。
    if (SUCCEEDED(result)) {
        call = "IDataTransferManagerInterop.GetForWindow";
        result = SCUI_CALL(interop, 3, (void *, HWND, const IID *, void **))(
            interop, share->window, &managerID, &share->manager);
    }
    if (SUCCEEDED(result)) {
        call = "DataTransferManager.add_DataRequested";
        result = add_handler(share->manager, 6, &dataRequestedHandlerID, share, data_requested,
                             &share->dataRequested);
    }
    if (SUCCEEDED(result)) {
        add_handler(share->manager, 8, &targetChosenHandlerID, share, target_chosen,
                    &share->targetChosen);
        call = "IDataTransferManagerInterop.ShowShareUIForWindow";
        result = SCUI_CALL(interop, 4, (void *, HWND))(interop, share->window);
    }
    scui_object_release(interop);
    if (FAILED(result)) {
        snprintf(message, sizeof message, "%s: 0x%08lX", call, (unsigned long)result);
        finish(share, SCUI_WIN_SHARE_FAILED, message);
        drop_share(share);
        return NULL;
    }
    return share;
}

void scui_win_share_show_again(scui_win_share *share) {
    void *interop = NULL;
    if (SUCCEEDED(scui_activation_factory(MANAGER_CLASS, &managerInteropID, &interop))) {
        SCUI_CALL(interop, 4, (void *, HWND))(interop, share->window);
        scui_object_release(interop);
    }
}

int scui_win_share_foreground(scui_win_share *share, char *name, int size) {
    HWND front = GetForegroundWindow();
    DWORD process = 0;
    name[0] = 0;
    if (front == NULL || front == share->window) {
        return 0;
    }
    GetWindowThreadProcessId(front, &process);
    if (process == GetCurrentProcessId()) {
        return 0;
    }
    wchar_t class[128] = L"", path[MAX_PATH] = L"";
    DWORD length = MAX_PATH;
    GetClassNameW(front, class, 128);
    HANDLE handle = OpenProcess(PROCESS_QUERY_LIMITED_INFORMATION, FALSE, process);
    if (handle != NULL) {
        QueryFullProcessImageNameW(handle, 0, path, &length);
        CloseHandle(handle);
    }
    const wchar_t *file = wcsrchr(path, L'\\');
    snprintf(name, (size_t)size, "%ls (%ls)", class, file != NULL ? file + 1 : L"unknown process");
    return 1;
}

void scui_win_share_dismiss(scui_win_share *share) {
    char name[256];
    if (scui_win_share_foreground(share, name, sizeof name)) {
        // Goes to the window in front, which is the share UI and not this app. Having made the
        // last input also lets this process take the foreground back.
        // 送到前景的視窗，也就是分享 UI 而不是本 app。身為最後一個輸入來源，本行程也因此能取回前景。
        INPUT keys[2] = {{.type = INPUT_KEYBOARD, .ki = {.wVk = VK_ESCAPE}},
                         {.type = INPUT_KEYBOARD, .ki = {.wVk = VK_ESCAPE, .dwFlags = KEYEVENTF_KEYUP}}};
        SendInput(2, keys, sizeof keys[0]);
    }
    SetForegroundWindow(share->window);
}

void scui_win_share_release(scui_win_share *share) {
    // The manager lives as long as the window, and its handlers hold the share.
    // manager 與視窗同壽，而它的處理器持有這個 share。
    SCUI_CALL(share->manager, 7, (void *, EventToken))(share->manager, share->dataRequested);
    SCUI_CALL(share->manager, 9, (void *, EventToken))(share->manager, share->targetChosen);
    drop_share(share);
}

#else
typedef int scui_win_share_is_windows_only;
#endif
