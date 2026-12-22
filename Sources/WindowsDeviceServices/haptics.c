// Haptics on Windows, both ways Windows has of making something be felt.
//
// 1. Windows.Devices.Haptics.InputHapticsManager (Windows 11 24H2 with later updates): the haptic
//    touchpad, pen or mouse the user is working with.
// 2. Windows.Devices.Haptics.VibrationDevice: a vibration motor in the device itself.
//
// Neither class, or no device behind either, is "no haptic device"; the answer lists what each
// said, so an app or a test can show why.
//
// Windows 的觸覺，兩種途徑都用。1. InputHapticsManager:使用者正在使用的觸覺觸控板、筆或滑鼠。2. VibrationDevice:
// 裝置本身的震動馬達。兩個類別都沒有，或背後都沒有裝置，就是「沒有觸覺裝置」;回答會列出兩者各自說了什麼。

#ifdef _WIN32

#include "include/WindowsDeviceServices.h"
#include "winrt_support.h"
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

static const IID inputManagerStaticsID = {
    0x7BB40F77, 0xE187, 0x5322, {0x84, 0x4E, 0xAA, 0x58, 0x22, 0x3C, 0x28, 0x1A}};
static const IID vibrationDeviceStaticsID = {
    0x53E2EDED, 0x2290, 0x4AC9, {0x8E, 0xB3, 0x1A, 0x84, 0x12, 0x2E, 0xB7, 0x1C}};

typedef struct {
    uint16_t waveform;
    uint16_t fallback;
    double intensity;
    scui_win_haptics_done done;
    void *context;
    DWORD thread; // the UI thread, whose InputHapticsManager plays / UI 執行緒，由它的 InputHapticsManager 播放
    BOOL inputDevicePresent;
    BOOL retryInput; // the class answered E_NOINTERFACE / 類別回答了 E_NOINTERFACE
    char inputAnswer[384];
} HapticsRequest;

// What a class that is there but lacks the interface asked for does have, so that "not on this
// Windows" is shown and not assumed. / 類別存在卻沒有所要的介面時，它有的是什麼；如此「這個 Windows 上沒有」是有證據的，不是假定。
static void describe_factory(const wchar_t *name, char *text, size_t size) {
    static const IID inspectableID = {
        0xAF86E2E0, 0xB12D, 0x4C6A, {0x9C, 0x5A, 0xD7, 0xAA, 0x65, 0x10, 0x1E, 0x90}};
    void *factory = NULL;
    HRESULT result = scui_activation_factory(name, &inspectableID, &factory);
    if (FAILED(result)) {
        snprintf(text, size, "no factory (0x%08lX)", (unsigned long)result);
        return;
    }
    ULONG count = 0;
    IID *iids = NULL;
    SCUI_CALL(factory, 3, (void *, ULONG *, IID **))(factory, &count, &iids);
    int used = snprintf(text, size, "its factory has %lu interfaces:", (unsigned long)count);
    for (ULONG i = 0; i < count && i < 4 && used > 0 && (size_t)used < size; i++) {
        used += snprintf(text + used, size - (size_t)used, " %08lx-%04x-%04x-%02x%02x",
                         (unsigned long)iids[i].Data1, iids[i].Data2, iids[i].Data3,
                         iids[i].Data4[0], iids[i].Data4[1]);
    }
    CoTaskMemFree(iids);
    scui_object_release(factory);
}

// TRUE when the input device played it. / 輸入裝置播放了時為 TRUE。
static BOOL play_on_input_device(HapticsRequest *request) {
    void *statics = NULL;
    HRESULT result = scui_activation_factory(L"Windows.Devices.Haptics.InputHapticsManager",
                                             &inputManagerStaticsID, &statics);
    if (FAILED(result)) {
        char detail[256] = "";
        if (result == E_NOINTERFACE) {
            describe_factory(L"Windows.Devices.Haptics.InputHapticsManager", detail, sizeof detail);
        }
        request->retryInput = result == E_NOINTERFACE;
        snprintf(request->inputAnswer, sizeof request->inputAnswer,
                 "InputHapticsManager: RoGetActivationFactory(IInputHapticsManagerStatics) 0x%08lX%s%s",
                 (unsigned long)result, detail[0] != 0 ? ", " : "", detail);
        return FALSE;
    }
    boolean supported = 0, present = 0, sent = 0;
    HRESULT supportedResult = SCUI_CALL(statics, 6, (void *, boolean *))(statics, &supported);
    HRESULT presentResult = SCUI_CALL(statics, 7, (void *, boolean *))(statics, &present);
    request->inputDevicePresent = SUCCEEDED(presentResult) && present;
    if (!request->inputDevicePresent) {
        snprintf(request->inputAnswer, sizeof request->inputAnswer,
                 "InputHapticsManager: IsSupported %s (0x%08lX), IsHapticDevicePresent %s (0x%08lX)",
                 supported ? "true" : "false", (unsigned long)supportedResult,
                 present ? "true" : "false", (unsigned long)presentResult);
        scui_object_release(statics);
        return FALSE;
    }
    void *manager = NULL;
    result = GetCurrentThreadId() == request->thread
                 ? SCUI_CALL(statics, 8, (void *, void **))(statics, &manager)
                 : SCUI_CALL(statics, 9, (void *, UINT32, void **))(statics, request->thread, &manager);
    if (SUCCEEDED(result) && manager != NULL) {
        result = SCUI_CALL(manager, 10, (void *, UINT16, UINT16, DOUBLE, boolean *))(
            manager, request->waveform, request->fallback, request->intensity, &sent);
    }
    snprintf(request->inputAnswer, sizeof request->inputAnswer,
             "InputHapticsManager.TrySendHapticWaveform(0x%04X): %s (0x%08lX)", request->waveform,
             sent ? "true" : "false", (unsigned long)result);
    scui_object_release(manager);
    scui_object_release(statics);
    return SUCCEEDED(result) && sent;
}

// The device's feedback for `waveform`, else for `fallback`; NULL when it has neither.
// 裝置對應 `waveform` 的回饋，否則為 `fallback` 的；兩者都沒有時為 NULL。
static void *supported_feedback(void *controller, uint16_t waveform, uint16_t fallback) {
    void *view = NULL;
    void *chosen = NULL;
    BOOL exact = FALSE;
    if (FAILED(SCUI_CALL(controller, 7, (void *, void **))(controller, &view)) || view == NULL) {
        return NULL;
    }
    UINT32 count = 0;
    SCUI_CALL(view, 7, (void *, UINT32 *))(view, &count);
    for (UINT32 i = 0; i < count && !exact; i++) {
        void *feedback = NULL;
        UINT16 value = 0;
        if (FAILED(SCUI_CALL(view, 6, (void *, UINT32, void **))(view, i, &feedback)) ||
            feedback == NULL) {
            continue;
        }
        SCUI_CALL(feedback, 6, (void *, UINT16 *))(feedback, &value);
        if (value == waveform || (value == fallback && chosen == NULL)) {
            scui_object_release(chosen);
            chosen = feedback;
            exact = value == waveform;
        } else {
            scui_object_release(feedback);
        }
    }
    scui_object_release(view);
    return chosen;
}

static DWORD WINAPI play_on_vibration_device(LPVOID parameter) {
    HapticsRequest *request = parameter;
    char answer[768];
    int status = 0;
    const char *call = "VibrationDevice.GetDefaultAsync";
    HRESULT apartment = scui_ro_initialize();

    // E_NOINTERFACE on the UI thread is also what a class of the other apartment gives when its
    // interface has no proxy, so ask once more from here before believing it.
    // UI 執行緒上的 E_NOINTERFACE,也是屬於另一種 apartment 的類別在其介面沒有 proxy 時的回答，所以相信之前在這裡再問一次。
    if (request->retryInput && play_on_input_device(request)) {
        request->done(request->context, 1, "InputHapticsManager.TrySendHapticWaveformWithIntensity",
                      request->inputAnswer);
        if (SUCCEEDED(apartment)) {
            scui_ro_uninitialize();
        }
        free(request);
        return 0;
    }

    void *statics = NULL, *operation = NULL, *device = NULL, *controller = NULL, *feedback = NULL;
    int access = -1; // VibrationAccessStatus: 0 allowed, 1 by user, 2 by system, 3 energy saver
    HRESULT result = scui_activation_factory(L"Windows.Devices.Haptics.VibrationDevice",
                                             &vibrationDeviceStaticsID, &statics);
    if (SUCCEEDED(result)) {
        if (SUCCEEDED(SCUI_CALL(statics, 6, (void *, void **))(statics, &operation)) &&
            operation != NULL) {
            if (SUCCEEDED(scui_await(operation, 3000))) {
                SCUI_CALL(operation, 8, (void *, int *))(operation, &access);
            }
            scui_object_release(operation);
            operation = NULL;
        }
        result = SCUI_CALL(statics, 9, (void *, void **))(statics, &operation);
        if (SUCCEEDED(result)) {
            result = scui_await(operation, 3000);
        }
        if (SUCCEEDED(result)) {
            result = SCUI_CALL(operation, 8, (void *, void **))(operation, &device);
        }
    }
    if (FAILED(result)) {
        // Asked and got an error, not "none". A machine whose class cannot be made has no service.
        // 問了卻得到錯誤，不是「沒有」。類別無法建立的機器沒有這個服務。
        status = statics == NULL ? 0 : -1;
        snprintf(answer, sizeof answer, "0x%08lX; %s", (unsigned long)result, request->inputAnswer);
    } else if (device == NULL) {
        status = request->inputDevicePresent ? -1 : 0;
        snprintf(answer, sizeof answer, "null, access status %d; %s", access, request->inputAnswer);
    } else {
        call = "SimpleHapticsController.SendHapticFeedbackWithIntensity";
        result = SCUI_CALL(device, 7, (void *, void **))(device, &controller);
        if (SUCCEEDED(result) && controller != NULL) {
            feedback = supported_feedback(controller, request->waveform, request->fallback);
        }
        if (feedback == NULL) {
            status = -1;
            snprintf(answer, sizeof answer, "the device has neither waveform 0x%04X nor 0x%04X",
                     request->waveform, request->fallback);
        } else {
            boolean graded = 0;
            SCUI_CALL(controller, 8, (void *, boolean *))(controller, &graded);
            result = graded ? SCUI_CALL(controller, 14, (void *, void *, DOUBLE))(
                                  controller, feedback, request->intensity)
                            : SCUI_CALL(controller, 13, (void *, void *))(controller, feedback);
            status = SUCCEEDED(result) && access <= 0 ? 1 : -1;
            snprintf(answer, sizeof answer, "0x%08lX, access status %d", (unsigned long)result,
                     access);
        }
    }
    scui_object_release(feedback);
    scui_object_release(controller);
    scui_object_release(device);
    scui_object_release(operation);
    scui_object_release(statics);
    if (SUCCEEDED(apartment)) {
        scui_ro_uninitialize();
    }
    request->done(request->context, status, call, answer);
    free(request);
    return 0;
}

void scui_win_haptics_play(uint16_t waveform, uint16_t fallback, double intensity,
                           scui_win_haptics_done done, void *context) {
    HapticsRequest *request = calloc(1, sizeof *request);
    request->waveform = waveform;
    request->fallback = fallback;
    request->intensity = intensity;
    request->done = done;
    request->context = context;
    request->thread = GetCurrentThreadId();
    if (play_on_input_device(request)) {
        done(context, 1, "InputHapticsManager.TrySendHapticWaveformWithIntensity",
             request->inputAnswer);
        free(request);
        return;
    }
    // The vibration device is reached through async operations, which must not block the UI thread.
    // 震動裝置要經由非同步作業取得，不可以卡住 UI 執行緒。
    HANDLE thread = CreateThread(NULL, 0, play_on_vibration_device, request, 0, NULL);
    if (thread == NULL) {
        done(context, -1, "CreateThread", "no thread to ask the vibration device on");
        free(request);
        return;
    }
    CloseHandle(thread);
}

#else
typedef int scui_win_haptics_is_windows_only;
#endif
