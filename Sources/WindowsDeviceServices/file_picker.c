#ifdef _WIN32

// The system's file dialog as a picker of photos and of contact files: IFileOpenDialog on the
// Pictures or the Contacts folder. Not Windows.Storage.Pickers.FileOpenPicker, which does not open
// in a process that runs as administrator, cannot limit how many are chosen, and starts only in a
// folder of its own list.
//
// The dialog has a thread of its own, so the app's main thread goes on while it is up; Show still
// disables the owner window. It says that it is up through its own events, and can be closed from code.
//
// 以系統的檔案對話框作為照片與聯絡人檔案的選擇器：在「圖片」或「連絡人」資料夾上的 IFileOpenDialog。沒有使用
// Windows.Storage.Pickers.FileOpenPicker:它在以系統管理員身分執行的行程中無法開啟、不能限制選擇數量，而且只能從它自己清單中的資料夾開始。
// 對話框有自己的執行緒，所以它開著時 app 的主執行緒照常執行；Show 仍會停用擁有者視窗。它經由自己的事件表明已出現，也可以從程式碼關閉。

#include "include/WindowsDeviceServices.h"

#define COBJMACROS
#define WIN32_LEAN_AND_MEAN
#include <windows.h>
#include <objbase.h>
#include <shlobj.h>
#include <shobjidl.h>
#include <stdio.h>
#include <stdlib.h>

struct scui_win_files {
    IFileDialogEvents events; // first, so the sink is the picker itself / 放在最前面，事件接收者就是選擇器自己
    LONG references;
    HWND owner;
    wchar_t *title, *filterName, *filterPattern, *tooMany;
    int folder, maximum;
    char *chosen; // of a list: the lines, by number / 清單所選的行號
    HWND volatile dialog;
    LONG volatile closing;
    scui_win_files_finished finished;
    void *context;
};

static void release_files(scui_win_files *files) {
    if (InterlockedDecrement(&files->references) == 0) {
        free(files->title);
        free(files->filterName);
        free(files->filterPattern);
        free(files->tooMany);
        free(files->chosen);
        free(files);
    }
}

// ---------------------------------------------------------------------------- events / 事件

static HRESULT STDMETHODCALLTYPE sink_query(IFileDialogEvents *sink, REFIID iid, void **out) {
    if (IsEqualIID(iid, &IID_IUnknown) || IsEqualIID(iid, &IID_IFileDialogEvents)) {
        *out = sink;
        sink->lpVtbl->AddRef(sink);
        return S_OK;
    }
    *out = NULL;
    return E_NOINTERFACE;
}
static ULONG STDMETHODCALLTYPE sink_add(IFileDialogEvents *sink) {
    return InterlockedIncrement(&((scui_win_files *)sink)->references);
}
static ULONG STDMETHODCALLTYPE sink_release(IFileDialogEvents *sink) {
    release_files((scui_win_files *)sink);
    return 1;
}

// More than were asked for: say so and keep the dialog open. / 超過要求的數量：告知並讓對話框保持開啟。
static HRESULT STDMETHODCALLTYPE sink_ok(IFileDialogEvents *sink, IFileDialog *dialog) {
    scui_win_files *files = (scui_win_files *)sink;
    IFileOpenDialog *open = NULL;
    IShellItemArray *chosen = NULL;
    DWORD count = 0;
    if (files->maximum > 1 &&
        SUCCEEDED(IFileDialog_QueryInterface(dialog, &IID_IFileOpenDialog, (void **)&open)) &&
        SUCCEEDED(IFileOpenDialog_GetResults(open, &chosen))) {
        IShellItemArray_GetCount(chosen, &count);
    }
    if (chosen != NULL) IShellItemArray_Release(chosen);
    if (open != NULL) IFileOpenDialog_Release(open);
    if (files->maximum > 1 && count > (DWORD)files->maximum) {
        MessageBoxW(files->dialog, files->tooMany, files->title, MB_OK | MB_ICONINFORMATION);
        return S_FALSE;
    }
    return S_OK;
}
static HRESULT STDMETHODCALLTYPE sink_changing(IFileDialogEvents *sink, IFileDialog *dialog,
                                               IShellItem *folder) {
    (void)sink, (void)dialog, (void)folder;
    return S_OK;
}

// The first event, once the dialog has its window: note it, and show the photos as pictures.
// 對話框有了視窗之後的第一個事件：記下它，並以圖片的方式顯示照片。
static HRESULT STDMETHODCALLTYPE sink_changed(IFileDialogEvents *sink, IFileDialog *dialog) {
    scui_win_files *files = (scui_win_files *)sink;
    IOleWindow *window = NULL;
    HWND handle = NULL;
    if (SUCCEEDED(IFileDialog_QueryInterface(dialog, &IID_IOleWindow, (void **)&window))) {
        IOleWindow_GetWindow(window, &handle);
        IOleWindow_Release(window);
        files->dialog = handle;
    }
    if (files->closing) {
        IFileDialog_Close(dialog, HRESULT_FROM_WIN32(ERROR_CANCELLED));
        return S_OK;
    }
    IServiceProvider *services = NULL;
    IFolderView2 *view = NULL;
    if (files->folder == SCUI_WIN_FILES_PICTURES &&
        SUCCEEDED(IFileDialog_QueryInterface(dialog, &IID_IServiceProvider, (void **)&services))) {
        // SID_SFolderView is IFolderView's own id. / SID_SFolderView 就是 IFolderView 自己的 id。
        if (SUCCEEDED(IServiceProvider_QueryService(services, &IID_IFolderView, &IID_IFolderView2,
                                                    (void **)&view))) {
            IFolderView2_SetViewModeAndIconSize(view, FVM_THUMBNAIL, 128);
            IFolderView2_Release(view);
        }
        IServiceProvider_Release(services);
    }
    return S_OK;
}
static HRESULT STDMETHODCALLTYPE sink_ignore(IFileDialogEvents *sink, IFileDialog *dialog) {
    (void)sink, (void)dialog;
    return S_OK;
}
static HRESULT STDMETHODCALLTYPE sink_share(IFileDialogEvents *sink, IFileDialog *dialog,
                                            IShellItem *item, FDE_SHAREVIOLATION_RESPONSE *answer) {
    (void)sink, (void)dialog, (void)item;
    *answer = FDESVR_DEFAULT;
    return S_OK;
}
static HRESULT STDMETHODCALLTYPE sink_overwrite(IFileDialogEvents *sink, IFileDialog *dialog,
                                                IShellItem *item, FDE_OVERWRITE_RESPONSE *answer) {
    (void)sink, (void)dialog, (void)item;
    *answer = FDEOR_DEFAULT;
    return S_OK;
}

static IFileDialogEventsVtbl sinkCalls = {
    sink_query,  sink_add,   sink_release, sink_ok,        sink_changing,
    sink_changed, sink_ignore, sink_share, sink_ignore, sink_overwrite,
};

// ---------------------------------------------------------------------------- dialog / 對話框

// The paths as UTF-8, one a line. / 路徑，UTF-8,一行一個。
static char *paths_of(IFileOpenDialog *dialog, HRESULT *result) {
    IShellItemArray *chosen = NULL;
    *result = IFileOpenDialog_GetResults(dialog, &chosen);
    if (FAILED(*result)) {
        return NULL;
    }
    DWORD count = 0;
    IShellItemArray_GetCount(chosen, &count);
    char *text = calloc(1, 1);
    size_t length = 0;
    for (DWORD i = 0; i < count && text != NULL; i++) {
        IShellItem *item = NULL;
        wchar_t *path = NULL;
        if (SUCCEEDED(IShellItemArray_GetItemAt(chosen, i, &item))) {
            if (SUCCEEDED(IShellItem_GetDisplayName(item, SIGDN_FILESYSPATH, &path))) {
                int size = WideCharToMultiByte(CP_UTF8, 0, path, -1, NULL, 0, NULL, NULL);
                char *longer = realloc(text, length + (size_t)size + 1);
                if (longer != NULL) {
                    text = longer;
                    WideCharToMultiByte(CP_UTF8, 0, path, -1, text + length, size, NULL, NULL);
                    length += (size_t)size;
                    text[length - 1] = '\n';
                    text[length] = 0;
                }
                CoTaskMemFree(path);
            }
            IShellItem_Release(item);
        }
    }
    IShellItemArray_Release(chosen);
    return text;
}

static DWORD WINAPI run_dialog(void *parameter) {
    scui_win_files *files = parameter;
    IFileOpenDialog *dialog = NULL;
    const char *call = "CoInitializeEx";
    char *paths = NULL;
    HRESULT result = CoInitializeEx(NULL, COINIT_APARTMENTTHREADED | COINIT_DISABLE_OLE1DDE);
    BOOL initialized = SUCCEEDED(result);
    if (initialized) {
        call = "CoCreateInstance(FileOpenDialog)";
        result = CoCreateInstance(&CLSID_FileOpenDialog, NULL, CLSCTX_INPROC_SERVER,
                                  &IID_IFileOpenDialog, (void **)&dialog);
    }
    if (dialog != NULL) {
        FILEOPENDIALOGOPTIONS options = 0;
        IFileOpenDialog_GetOptions(dialog, &options);
        IFileOpenDialog_SetOptions(dialog, options | FOS_FORCEFILESYSTEM | FOS_FILEMUSTEXIST |
                                               (files->maximum == 1 ? 0 : FOS_ALLOWMULTISELECT));
        IFileOpenDialog_SetTitle(dialog, files->title);
        COMDLG_FILTERSPEC filter = {files->filterName, files->filterPattern};
        IFileOpenDialog_SetFileTypes(dialog, 1, &filter);
        IShellItem *folder = NULL;
        const GUID *known = files->folder == SCUI_WIN_FILES_PICTURES ? &FOLDERID_Pictures
                                                                     : &FOLDERID_Contacts;
        // The default folder, not a forced one: the dialog reopens where the user last was.
        // 是預設資料夾而非強制：對話框會重新開在使用者上次所在的位置。
        if (SUCCEEDED(SHGetKnownFolderItem(known, KF_FLAG_DEFAULT, NULL, &IID_IShellItem,
                                           (void **)&folder))) {
            IFileOpenDialog_SetDefaultFolder(dialog, folder);
            IShellItem_Release(folder);
        }
        DWORD cookie = 0;
        IFileOpenDialog_Advise(dialog, &files->events, &cookie);
        call = "IFileOpenDialog.Show";
        result = files->closing ? HRESULT_FROM_WIN32(ERROR_CANCELLED)
                                : IFileOpenDialog_Show(dialog, files->owner);
        files->dialog = NULL;
        IFileOpenDialog_Unadvise(dialog, cookie);
        if (SUCCEEDED(result)) {
            call = "IFileOpenDialog.GetResults";
            paths = paths_of(dialog, &result);
        }
        IFileOpenDialog_Release(dialog);
    }
    if (initialized) {
        CoUninitialize();
    }
    if (paths != NULL) {
        files->finished(files->context, 1, call, paths);
    } else if (result == HRESULT_FROM_WIN32(ERROR_CANCELLED)) {
        files->finished(files->context, 0, call, "");
    } else {
        char text[32];
        snprintf(text, sizeof text, "0x%08lx", (unsigned long)result);
        files->finished(files->context, -1, call, text);
    }
    free(paths);
    release_files(files);
    return 0;
}

// ------------------------------------------------------------------------------ list / 清單

// A plain list of names to choose from, for a file that holds several contacts.
// 供選擇的名稱清單，用於含有多個聯絡人的檔案。
enum { LIST_ID = 100 };

static void place(HWND dialog, HWND control, int x, int y, int width, int height) {
    RECT area = {x, y, x + width, y + height};
    MapDialogRect(dialog, &area);
    SetWindowPos(control, NULL, area.left, area.top, area.right - area.left, area.bottom - area.top,
                 SWP_NOZORDER);
}

static INT_PTR CALLBACK list_message(HWND dialog, UINT message, WPARAM first, LPARAM second) {
    if (message == WM_INITDIALOG) {
        scui_win_files *files = (scui_win_files *)second;
        SetWindowLongPtrW(dialog, GWLP_USERDATA, second);
        SetWindowTextW(dialog, files->title);
        DWORD style = WS_CHILD | WS_VISIBLE | WS_TABSTOP;
        HWND controls[3] = {
            CreateWindowExW(WS_EX_CLIENTEDGE, L"LISTBOX", L"",
                            style | WS_VSCROLL | LBS_NOTIFY | LBS_NOINTEGRALHEIGHT |
                                (files->maximum == 1 ? 0 : LBS_EXTENDEDSEL),
                            0, 0, 0, 0, dialog, (HMENU)(INT_PTR)LIST_ID, NULL, NULL),
            CreateWindowExW(0, L"BUTTON", L"OK", style | BS_DEFPUSHBUTTON, 0, 0, 0, 0, dialog,
                            (HMENU)(INT_PTR)IDOK, NULL, NULL),
            CreateWindowExW(0, L"BUTTON", L"Cancel", style, 0, 0, 0, 0, dialog,
                            (HMENU)(INT_PTR)IDCANCEL, NULL, NULL),
        };
        for (int i = 0; i < 3; i++) {
            SendMessageW(controls[i], WM_SETFONT, SendMessageW(dialog, WM_GETFONT, 0, 0), TRUE);
        }
        place(dialog, controls[0], 7, 7, 206, 176);
        place(dialog, controls[1], 109, 189, 50, 14);
        place(dialog, controls[2], 163, 189, 50, 14);
        // One name a line. / 一行一個名稱。
        wchar_t *names = _wcsdup(files->filterPattern), *rest = NULL;
        for (wchar_t *name = wcstok(names, L"\n", &rest); name != NULL; name = wcstok(NULL, L"\n", &rest)) {
            SendMessageW(controls[0], LB_ADDSTRING, 0, (LPARAM)name);
        }
        free(names);
        SetFocus(controls[0]);
        files->dialog = dialog;
        if (files->closing) {
            EndDialog(dialog, IDCANCEL);
        }
        return FALSE; // the focus is set / 已設定焦點
    }
    scui_win_files *files = (scui_win_files *)GetWindowLongPtrW(dialog, GWLP_USERDATA);
    if (message != WM_COMMAND || files == NULL) {
        return FALSE;
    }
    BOOL chose = LOWORD(first) == IDOK ||
                 (LOWORD(first) == LIST_ID && HIWORD(first) == LBN_DBLCLK);
    if (chose) {
        HWND list = GetDlgItem(dialog, LIST_ID);
        LRESULT count = SendMessageW(list, LB_GETCOUNT, 0, 0);
        char *text = calloc((size_t)count * 12 + 1, 1);
        size_t length = 0;
        for (LRESULT i = 0; i < count && text != NULL; i++) {
            if (SendMessageW(list, LB_GETSEL, (WPARAM)i, 0) > 0) {
                length += (size_t)snprintf(text + length, 12, "%ld\n", (long)i);
            }
        }
        if (length == 0) { // nothing selected yet / 尚未選取任何項目
            free(text);
            return TRUE;
        }
        files->chosen = text;
        EndDialog(dialog, IDOK);
    } else if (LOWORD(first) == IDCANCEL) {
        EndDialog(dialog, IDCANCEL);
    }
    return TRUE;
}

static DWORD WINAPI run_list(void *parameter) {
    scui_win_files *files = parameter;
    // DLGTEMPLATE, then no menu, no class, no title, and the font. / DLGTEMPLATE,接著是無選單、無類別、無標題，以及字型。
    struct {
        DLGTEMPLATE dialog;
        WORD menu, class, title, points;
        WCHAR font[14];
    } template = {{WS_POPUP | WS_CAPTION | WS_SYSMENU | DS_MODALFRAME | DS_SHELLFONT | DS_CENTER, 0,
                   0, 0, 0, 220, 210},
                  0, 0, 0, 8, L"MS Shell Dlg"};
    INT_PTR result = DialogBoxIndirectParamW(GetModuleHandleW(NULL), &template.dialog, files->owner,
                                             list_message, (LPARAM)files);
    files->dialog = NULL;
    if (result == IDOK) {
        files->finished(files->context, 1, "DialogBoxIndirectParam", files->chosen);
    } else if (result == IDCANCEL) {
        files->finished(files->context, 0, "DialogBoxIndirectParam", "");
    } else {
        char text[32];
        snprintf(text, sizeof text, "error %lu", (unsigned long)GetLastError());
        files->finished(files->context, -1, "DialogBoxIndirectParam", text);
    }
    release_files(files);
    return 0;
}

scui_win_files *scui_win_files_present(void *window, int folder, const uint16_t *title,
                                       const uint16_t *filterName, const uint16_t *filterPattern,
                                       int maximum, const uint16_t *tooMany,
                                       scui_win_files_finished finished, void *context) {
    scui_win_files *files = calloc(1, sizeof *files);
    if (files == NULL) {
        return NULL;
    }
    files->events.lpVtbl = &sinkCalls;
    files->references = 2; // the caller's and the thread's / 呼叫者一份，執行緒一份
    files->owner = window;
    files->folder = folder;
    files->maximum = maximum;
    files->title = _wcsdup((const wchar_t *)title);
    files->filterName = _wcsdup((const wchar_t *)filterName);
    files->filterPattern = _wcsdup((const wchar_t *)filterPattern);
    files->tooMany = _wcsdup((const wchar_t *)tooMany);
    files->finished = finished;
    files->context = context;
    HANDLE thread = CreateThread(
        NULL, 0, folder == SCUI_WIN_FILES_LIST ? run_list : run_dialog, files, 0, NULL);
    if (thread == NULL) {
        release_files(files);
        release_files(files);
        return NULL;
    }
    CloseHandle(thread);
    return files;
}

int scui_win_files_shown(scui_win_files *files, char *evidence, int size) {
    HWND dialog = files->dialog;
    RECT frame;
    if (dialog == NULL || !IsWindowVisible(dialog) || !GetWindowRect(dialog, &frame)) {
        return 0;
    }
    char name[64] = "";
    GetClassNameA(dialog, name, sizeof name);
    snprintf(evidence, (size_t)size, "its window (%s) is visible at %ldx%ld", name,
             frame.right - frame.left, frame.bottom - frame.top);
    return 1;
}

void scui_win_files_dismiss(scui_win_files *files) {
    InterlockedExchange(&files->closing, 1);
    HWND dialog = files->dialog;
    if (dialog != NULL) {
        PostMessageW(dialog, WM_COMMAND, IDCANCEL, 0);
    }
}

void scui_win_files_release(scui_win_files *files) { release_files(files); }

#else
typedef int scui_file_picker_is_windows_only;
#endif
