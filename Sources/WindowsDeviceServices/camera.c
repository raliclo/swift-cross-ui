// The camera on Windows: Media Foundation's source reader, on a thread of its own from start to stop.
//
// MediaCapture (WinRT) is a layer over the same devices and the same camera service; the reader is the
// synchronous C interface to them, and converts what a webcam sends (NV12, YUY2, MJPEG) to RGB itself.
// Media Foundation is loaded when a camera is asked for: an app without one does not load it, and a Windows
// without it (an N edition, a Server without the feature) starts all the same.
//
// Whether the app may use the camera is asked of AppCapability("webcam"), which shows nothing; Windows has no
// question for a desktop app, only the switch in Settings (Privacy & security, Camera).
//
// Windows 上的相機:Media Foundation 的 source reader,從啟動到停止都在自己的執行緒上。MediaCapture(WinRT)是同一批裝置與同一個相機服務之上的一層;reader 是它們的同步 C 介面，
// 並自行把網路攝影機送出的格式(NV12、YUY2、MJPEG)轉成 RGB。要求相機時才載入 Media Foundation:沒有用到的 app 不會載入它，沒有它的 Windows(N 版、未安裝該功能的
// Server)也照樣能啟動。app 可否使用相機由 AppCapability("webcam") 回答，它不顯示任何東西;Windows 不會為桌面 app 詢問，只有設定中的開關(隱私權與安全性、相機)。

#ifdef _WIN32

#define COBJMACROS
#include "include/WindowsDeviceServices.h"
#include "winrt_support.h"
#include <initguid.h>
#include <cfgmgr32.h>
#include <mfapi.h>
#include <mferror.h>
#include <mfidl.h>
#include <mfreadwrite.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

// Not from mfuuid.lib. / 不取自 mfuuid.lib。
static const IID mediaSourceID = {
    0x279A808D, 0xAEC7, 0x40C8, {0x9C, 0x6B, 0xA6, 0xB4, 0x92, 0xC7, 0x8A, 0x66}};
static const IID buffer2DID = {
    0x7DC9D5F9, 0x9ED9, 0x44EC, {0x9B, 0xBF, 0x06, 0x00, 0xBB, 0x58, 0x9F, 0xBB}};
static const DEVPROPKEY instanceKey = {
    {0x78C34FC8, 0x104A, 0x4ACA, {0x9E, 0xA4, 0x52, 0x4D, 0x52, 0x99, 0x6E, 0x57}}, 256};
static const DEVPROPKEY locationKey = {
    {0x540B947E, 0x8B40, 0x45BC, {0xA8, 0xA2, 0x6A, 0x0B, 0x89, 0x4C, 0xBD, 0xA2}}, 9};

typedef struct {
    HRESULT(WINAPI *startup)(ULONG version, DWORD flags);
    HRESULT(WINAPI *shutdown)(void);
    HRESULT(WINAPI *createAttributes)(IMFAttributes **out, UINT32 size);
    HRESULT(WINAPI *createType)(IMFMediaType **out);
    HRESULT(WINAPI *devices)(IMFAttributes *attributes, IMFActivate ***out, UINT32 *count);
    HRESULT(WINAPI *reader)(IMFMediaSource *source, IMFAttributes *attributes, IMFSourceReader **out);
    CONFIGRET(WINAPI *interfaceProperty)(LPCWSTR name, const DEVPROPKEY *key, DEVPROPTYPE *type,
                                         PBYTE buffer, PULONG size, ULONG flags);
    CONFIGRET(WINAPI *locate)(PDEVINST device, DEVINSTID_W name, ULONG flags);
    CONFIGRET(WINAPI *property)(DEVINST device, const DEVPROPKEY *key, DEVPROPTYPE *type,
                                PBYTE buffer, PULONG size, ULONG flags);
} MediaCalls;

struct scui_win_camera {
    volatile LONG references;
    volatile LONG stopped;
    volatile LONG busy; // a picture is on its way to the screen / 有一張畫面正在前往螢幕的途中
    int position;
    int mirror;
    scui_win_camera_event event;
    void *context;
};

static void drop_camera(scui_win_camera *camera) {
    if (InterlockedDecrement(&camera->references) == 0) {
        free(camera);
    }
}

static void emit(scui_win_camera *camera, int status, const scui_win_camera_frame *frame,
                 const char *call, const char *answer) {
    camera->event(camera->context, status, frame, call, answer);
}

static void emit_result(scui_win_camera *camera, const char *call, HRESULT result) {
    char answer[96];
    const char *meaning =
        result == MF_E_VIDEO_RECORDING_DEVICE_INVALIDATED ? " (the camera is gone)"
        : result == MF_E_VIDEO_RECORDING_DEVICE_PREEMPTED ? " (another app took the camera)"
        : result == MF_E_HW_MFT_FAILED_START_STREAMING    ? " (the camera is in use)"
        : result == E_ACCESSDENIED                        ? " (E_ACCESSDENIED)"
                                                          : "";
    snprintf(answer, sizeof answer, "0x%08lX%s", (unsigned long)result, meaning);
    emit(camera, result == E_ACCESSDENIED ? SCUI_WIN_CAMERA_DENIED : SCUI_WIN_CAMERA_FAILED, NULL,
         call, answer);
}

// NULL, or the name of what is missing. / NULL,或缺少的東西的名稱。
static const char *load_media(MediaCalls *calls) {
    HMODULE platform = LoadLibraryW(L"mfplat.dll");
    HMODULE core = LoadLibraryW(L"mf.dll");
    HMODULE reader = LoadLibraryW(L"mfreadwrite.dll");
    HMODULE config = LoadLibraryW(L"cfgmgr32.dll");
    if (platform == NULL) return "LoadLibrary(mfplat.dll)";
    if (core == NULL) return "LoadLibrary(mf.dll)";
    if (reader == NULL) return "LoadLibrary(mfreadwrite.dll)";
    if (config == NULL) return "LoadLibrary(cfgmgr32.dll)";
    calls->startup = (void *)GetProcAddress(platform, "MFStartup");
    calls->shutdown = (void *)GetProcAddress(platform, "MFShutdown");
    calls->createAttributes = (void *)GetProcAddress(platform, "MFCreateAttributes");
    calls->createType = (void *)GetProcAddress(platform, "MFCreateMediaType");
    calls->devices = (void *)GetProcAddress(core, "MFEnumDeviceSources");
    calls->reader = (void *)GetProcAddress(reader, "MFCreateSourceReaderFromMediaSource");
    calls->interfaceProperty = (void *)GetProcAddress(config, "CM_Get_Device_Interface_PropertyW");
    calls->locate = (void *)GetProcAddress(config, "CM_Locate_DevNodeW");
    calls->property = (void *)GetProcAddress(config, "CM_Get_DevNode_PropertyW");
    if (!calls->startup || !calls->shutdown || !calls->createAttributes || !calls->createType ||
        !calls->devices || !calls->reader) {
        return "GetProcAddress(MFEnumDeviceSources and the calls around it)";
    }
    return NULL;
}

// Which side of the device the camera is on, from the firmware's _PLD (ACPI 6.1.8, bits 67-69), which
// Windows asks of every built-in camera. A webcam on a cable has none.
// 相機在裝置的哪一面，取自韌體的 _PLD(ACPI 6.1.8,第 67-69 位元);Windows 要求每個內建相機提供。接線的網路攝影機沒有。
static int position_of(const MediaCalls *calls, IMFActivate *device) {
    WCHAR link[512], instance[MAX_DEVICE_ID_LEN];
    UINT32 length = 0;
    BYTE place[64];
    ULONG size = sizeof instance;
    DEVPROPTYPE type = 0;
    DEVINST node = 0;
    if (!calls->interfaceProperty || !calls->locate || !calls->property ||
        FAILED(IMFActivate_GetString(device, &MF_DEVSOURCE_ATTRIBUTE_SOURCE_TYPE_VIDCAP_SYMBOLIC_LINK,
                                     link, 512, &length)) ||
        calls->interfaceProperty(link, &instanceKey, &type, (PBYTE)instance, &size, 0) != CR_SUCCESS ||
        calls->locate(&node, instance, CM_LOCATE_DEVNODE_NORMAL) != CR_SUCCESS) {
        return SCUI_WIN_CAMERA_ANYWHERE;
    }
    size = sizeof place;
    if (calls->property(node, &locationKey, &type, place, &size, 0) != CR_SUCCESS || size < 16) {
        return SCUI_WIN_CAMERA_ANYWHERE;
    }
    switch ((place[8] >> 3) & 7) {
    case 4: return SCUI_WIN_CAMERA_FRONT;
    case 5: return SCUI_WIN_CAMERA_BACK;
    default: return SCUI_WIN_CAMERA_ANYWHERE;
    }
}

static void name_of(IMFActivate *device, char *name, int size) {
    WCHAR wide[128] = L"";
    UINT32 length = 0;
    IMFActivate_GetString(device, &MF_DEVSOURCE_ATTRIBUTE_FRIENDLY_NAME, wide, 128, &length);
    if (WideCharToMultiByte(CP_UTF8, 0, wide, -1, name, size, NULL, NULL) == 0) {
        name[0] = 0;
    }
}

// The largest picture up to 1920x1080 at 15 frames a second or more, then the faster one.
// 1920x1080 以內、每秒至少 15 幀的最大畫面；大小相同時取較快的。
static HRESULT choose_type(IMFSourceReader *reader) {
    const DWORD stream = (DWORD)MF_SOURCE_READER_FIRST_VIDEO_STREAM;
    IMFMediaType *best = NULL;
    UINT64 bestScore = 0;
    for (DWORD i = 0;; i++) {
        IMFMediaType *type = NULL;
        if (FAILED(IMFSourceReader_GetNativeMediaType(reader, stream, i, &type))) {
            break;
        }
        UINT64 size = 0, rate = 0;
        IMFMediaType_GetUINT64(type, &MF_MT_FRAME_SIZE, &size);
        IMFMediaType_GetUINT64(type, &MF_MT_FRAME_RATE, &rate);
        UINT32 width = (UINT32)(size >> 32), height = (UINT32)size;
        UINT32 below = (UINT32)rate, frames = below != 0 ? (UINT32)(rate >> 32) / below : 0;
        BOOL fits = width > 0 && height > 0 && width <= 1920 && height <= 1080 && frames >= 15;
        UINT64 score = fits ? ((UINT64)width * height << 16) + min(frames, 60) : 1;
        if (score > bestScore) {
            if (best != NULL) IMFMediaType_Release(best);
            best = type;
            bestScore = score;
        } else {
            IMFMediaType_Release(type);
        }
    }
    if (best == NULL) {
        return MF_E_NO_MORE_TYPES;
    }
    HRESULT result = IMFSourceReader_SetCurrentMediaType(reader, stream, NULL, best);
    IMFMediaType_Release(best);
    return result;
}

typedef struct {
    int width, height;
    LONG stride; // of the first row down, negative for a picture stored bottom up / 由第一列往下，圖片由下往上存放時為負
} Layout;

static HRESULT read_layout(IMFSourceReader *reader, Layout *layout) {
    IMFMediaType *type = NULL;
    HRESULT result = IMFSourceReader_GetCurrentMediaType(
        reader, (DWORD)MF_SOURCE_READER_FIRST_VIDEO_STREAM, &type);
    if (FAILED(result)) {
        return result;
    }
    UINT64 size = 0;
    UINT32 stride = 0;
    result = IMFMediaType_GetUINT64(type, &MF_MT_FRAME_SIZE, &size);
    layout->width = (int)(size >> 32);
    layout->height = (int)(UINT32)size;
    // Without the attribute an RGB picture is a bitmap's: bottom up. / 沒有這個屬性時,RGB 圖片與點陣圖相同：由下往上。
    layout->stride = SUCCEEDED(IMFMediaType_GetUINT32(type, &MF_MT_DEFAULT_STRIDE, &stride))
                         ? (LONG)stride : -(LONG)layout->width * 4;
    IMFMediaType_Release(type);
    return SUCCEEDED(result) && layout->width > 0 && layout->height > 0 ? S_OK : E_FAIL;
}

static void copy_rows(BYTE *to, const BYTE *top, LONG pitch, int width, int height, BOOL mirror) {
    for (int y = 0; y < height; y++) {
        const UINT32 *from = (const UINT32 *)(top + (ptrdiff_t)pitch * y);
        UINT32 *row = (UINT32 *)to + (size_t)y * (size_t)width;
        for (int x = 0; x < width; x++) {
            row[x] = from[mirror ? width - 1 - x : x] | 0xFF000000; // RGB32 has no alpha / RGB32 沒有 alpha
        }
    }
}

static HRESULT copy_sample(IMFSample *sample, const Layout *layout, BOOL mirror, BYTE *pixels) {
    IMFMediaBuffer *buffer = NULL;
    IMF2DBuffer *surface = NULL;
    HRESULT result = IMFSample_ConvertToContiguousBuffer(sample, &buffer);
    if (FAILED(result)) {
        return result;
    }
    BYTE *bytes = NULL;
    LONG pitch = 0;
    if (SUCCEEDED(IMFMediaBuffer_QueryInterface(buffer, &buffer2DID, (void **)&surface))) {
        result = IMF2DBuffer_Lock2D(surface, &bytes, &pitch); // the first row / 第一列
        if (SUCCEEDED(result)) {
            copy_rows(pixels, bytes, pitch, layout->width, layout->height, mirror);
            IMF2DBuffer_Unlock2D(surface);
        }
        IMF2DBuffer_Release(surface);
    } else {
        DWORD length = 0;
        LONG row = labs(layout->stride);
        result = IMFMediaBuffer_Lock(buffer, &bytes, NULL, &length);
        if (SUCCEEDED(result)) {
            if ((UINT64)row * (UINT64)layout->height <= length) {
                const BYTE *top =
                    layout->stride < 0 ? bytes + (size_t)row * (size_t)(layout->height - 1) : bytes;
                copy_rows(pixels, top, layout->stride, layout->width, layout->height, mirror);
            } else {
                result = E_BOUNDS;
            }
            IMFMediaBuffer_Unlock(buffer);
        }
    }
    IMFMediaBuffer_Release(buffer);
    return result;
}

static void read_frames(scui_win_camera *camera, IMFSourceReader *reader, const char *name,
                        int position) {
    const DWORD stream = (DWORD)MF_SOURCE_READER_FIRST_VIDEO_STREAM;
    BOOL mirror = camera->mirror >= 0 ? camera->mirror : position == SCUI_WIN_CAMERA_FRONT;
    Layout layout = {0};
    BYTE *pixels = NULL;
    const char *call = "IMFSourceReader.GetCurrentMediaType";
    HRESULT result = read_layout(reader, &layout);
    while (SUCCEEDED(result) && !camera->stopped) {
        DWORD flags = 0;
        INT64 time = 0;
        IMFSample *sample = NULL;
        call = "IMFSourceReader.ReadSample";
        result = IMFSourceReader_ReadSample(reader, stream, 0, NULL, &flags, &time, &sample);
        if (SUCCEEDED(result) && (flags & MF_SOURCE_READERF_ENDOFSTREAM)) {
            result = MF_E_END_OF_STREAM;
        }
        if (SUCCEEDED(result) && ((flags & MF_SOURCE_READERF_CURRENTMEDIATYPECHANGED) || pixels == NULL)) {
            free(pixels);
            pixels = NULL;
            result = read_layout(reader, &layout);
            if (SUCCEEDED(result)) {
                pixels = malloc((size_t)layout.width * (size_t)layout.height * 4);
            }
        }
        if (SUCCEEDED(result) && sample != NULL && pixels != NULL && !camera->stopped &&
            InterlockedCompareExchange(&camera->busy, 1, 0) == 0) {
            result = copy_sample(sample, &layout, mirror, pixels);
            if (SUCCEEDED(result)) {
                scui_win_camera_frame frame = {name, position, mirror, layout.width, layout.height, pixels};
                emit(camera, SCUI_WIN_CAMERA_FRAME, &frame, call, "a frame");
            }
        }
        if (sample != NULL) {
            IMFSample_Release(sample);
        }
    }
    free(pixels);
    if (FAILED(result) && !camera->stopped) {
        emit_result(camera, call, result);
    }
}

static DWORD WINAPI run_camera(LPVOID parameter) {
    scui_win_camera *camera = parameter;
    HRESULT apartment = CoInitializeEx(NULL, COINIT_MULTITHREADED);
    MediaCalls calls = {0};
    const char *missing = load_media(&calls);
    if (missing != NULL) {
        char answer[96];
        snprintf(answer, sizeof answer, "error %lu: this Windows has no Media Foundation", GetLastError());
        emit(camera, SCUI_WIN_CAMERA_FAILED, NULL, missing, answer);
        goto done;
    }
    HRESULT result = calls.startup(MF_VERSION, 0);
    if (FAILED(result)) {
        emit_result(camera, "MFStartup", result);
        goto done;
    }
    IMFAttributes *kind = NULL, *options = NULL;
    IMFActivate **devices = NULL, *device = NULL;
    IMFMediaSource *source = NULL;
    IMFSourceReader *reader = NULL;
    IMFMediaType *output = NULL;
    UINT32 count = 0;
    int position = SCUI_WIN_CAMERA_ANYWHERE;
    char name[256] = "";
    const char *call = "MFEnumDeviceSources(video capture)";
    result = calls.createAttributes(&kind, 1);
    if (SUCCEEDED(result)) {
        IMFAttributes_SetGUID(kind, &MF_DEVSOURCE_ATTRIBUTE_SOURCE_TYPE,
                              &MF_DEVSOURCE_ATTRIBUTE_SOURCE_TYPE_VIDCAP_GUID);
        result = calls.devices(kind, &devices, &count);
    }
    if (SUCCEEDED(result) && count == 0) {
        emit(camera, SCUI_WIN_CAMERA_UNAVAILABLE, NULL, call, "0 devices");
        goto release;
    }
    // The one on the wanted side, else the first. / 所要那一面的相機，沒有時取第一個。
    for (UINT32 i = 0; SUCCEEDED(result) && i < count; i++) {
        int side = position_of(&calls, devices[i]);
        if (i == 0 || side == camera->position) {
            device = devices[i];
            position = side;
        }
        if (side == camera->position) {
            break;
        }
    }
    if (SUCCEEDED(result)) {
        name_of(device, name, sizeof name);
        call = "IMFActivate.ActivateObject(IMFMediaSource)";
        result = IMFActivate_ActivateObject(device, &mediaSourceID, (void **)&source);
    }
    if (SUCCEEDED(result)) {
        call = "MFCreateSourceReaderFromMediaSource";
        result = calls.createAttributes(&options, 1);
    }
    if (SUCCEEDED(result)) {
        IMFAttributes_SetUINT32(options, &MF_SOURCE_READER_ENABLE_ADVANCED_VIDEO_PROCESSING, TRUE);
        result = calls.reader(source, options, &reader);
    }
    if (SUCCEEDED(result)) {
        call = "IMFSourceReader.SetCurrentMediaType(native)";
        result = choose_type(reader);
    }
    if (SUCCEEDED(result)) {
        call = "IMFSourceReader.SetCurrentMediaType(RGB32)";
        result = calls.createType(&output);
    }
    if (SUCCEEDED(result)) {
        IMFMediaType_SetGUID(output, &MF_MT_MAJOR_TYPE, &MFMediaType_Video);
        IMFMediaType_SetGUID(output, &MF_MT_SUBTYPE, &MFVideoFormat_RGB32);
        result = IMFSourceReader_SetCurrentMediaType(
            reader, (DWORD)MF_SOURCE_READER_FIRST_VIDEO_STREAM, NULL, output);
    }
    if (SUCCEEDED(result)) {
        read_frames(camera, reader, name, position);
    } else {
        emit_result(camera, call, result);
    }
release:
    if (output != NULL) IMFMediaType_Release(output);
    if (reader != NULL) IMFSourceReader_Release(reader);
    if (options != NULL) IMFAttributes_Release(options);
    if (source != NULL) { // the reader leaves a source it was given running / reader 會讓交給它的 source 繼續執行
        IMFMediaSource_Shutdown(source);
        IMFMediaSource_Release(source);
    }
    for (UINT32 i = 0; i < count; i++) {
        IMFActivate_Release(devices[i]);
    }
    CoTaskMemFree(devices);
    if (kind != NULL) IMFAttributes_Release(kind);
    calls.shutdown();
done:
    if (SUCCEEDED(apartment)) {
        CoUninitialize();
    }
    drop_camera(camera);
    return 0;
}

scui_win_camera *scui_win_camera_start(int position, int mirror, scui_win_camera_event event,
                                       void *context) {
    scui_win_camera *camera = calloc(1, sizeof *camera);
    camera->references = 2; // the caller's and the thread's / 呼叫者與執行緒各一
    camera->position = position;
    camera->mirror = mirror;
    camera->event = event;
    camera->context = context;
    HANDLE thread = CreateThread(NULL, 0, run_camera, camera, 0, NULL);
    if (thread == NULL) {
        event(context, SCUI_WIN_CAMERA_FAILED, NULL, "CreateThread", "no thread");
        drop_camera(camera);
    } else {
        CloseHandle(thread);
    }
    return camera;
}

void scui_win_camera_next(scui_win_camera *camera) { InterlockedExchange(&camera->busy, 0); }

void scui_win_camera_stop(scui_win_camera *camera) {
    InterlockedExchange(&camera->stopped, 1);
    drop_camera(camera);
}

#else
typedef int scui_win_camera_is_windows_only;
#endif
