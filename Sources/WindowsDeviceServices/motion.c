// Motion sensors on Windows: Windows.Devices.Sensors.
//
// Accelerometer, Gyrometer, Magnetometer and OrientationSensor are four classes with one shape:
// GetDefault in the statics' slot 6, the same six slots in the object, a reading in slot 6 of the
// event's arguments. So there is one implementation, and a table of names.
//
// Each request has a thread of its own from start to stop, for the reason location.c gives.
//
// Windows 上的動作感測器:Windows.Devices.Sensors。Accelerometer、Gyrometer、Magnetometer 與 OrientationSensor 是形狀相同的四個類別:statics 的第 6 格是
// GetDefault,物件的六格相同，事件引數的第 6 格是讀數。所以只有一份實作與一張名稱表。每個要求從啟動到停止都有自己的執行緒，理由見 location.c。

#ifdef _WIN32

#include "include/WindowsDeviceServices.h"
#include "winrt_support.h"
#include <stdio.h>
#include <stdlib.h>

typedef struct {
    INT64 value;
} EventToken;

typedef struct {
    const wchar_t *class;
    const char *name;
    IID statics;
    // TypedEventHandler<class, its ReadingChangedEventArgs>, computed as WinRT names generic interfaces.
    // TypedEventHandler<類別，它的 ReadingChangedEventArgs>,依 WinRT 對泛型介面的命名規則計算。
    IID handler;
} Kind;

static const Kind kinds[] = {
    {L"Windows.Devices.Sensors.Accelerometer", "Accelerometer.GetDefault()",
     {0xA5E28B74, 0x5A87, 0x4A2D, {0xBE, 0xCC, 0x0F, 0x90, 0x6E, 0xA0, 0x61, 0xDD}},
     {0xA5E83E40, 0xB597, 0x5B83, {0x92, 0xF5, 0x5B, 0xED, 0x39, 0x26, 0xCA, 0x80}}},
    {L"Windows.Devices.Sensors.Gyrometer", "Gyrometer.GetDefault()",
     {0x83B6E7C9, 0xE49D, 0x4B39, {0x86, 0xE6, 0xCD, 0x55, 0x4B, 0xE4, 0xC5, 0xC1}},
     {0x15171524, 0x5786, 0x59A5, {0xAF, 0x5B, 0xA0, 0x12, 0x45, 0x72, 0x6C, 0x44}}},
    {L"Windows.Devices.Sensors.Magnetometer", "Magnetometer.GetDefault()",
     {0x853C64CC, 0x0698, 0x4DDA, {0xA6, 0xDF, 0x9C, 0xB9, 0xCC, 0x4A, 0xB4, 0x0A}},
     {0xF9A0DA76, 0xC4FD, 0x50AB, {0x98, 0xB6, 0xBF, 0xD2, 0x6D, 0x6D, 0x3D, 0x82}}},
    // IOrientationSensorStatics2: relative to where it started, without the magnetometer.
    // IOrientationSensorStatics2:相對於啟動時的方向，不使用磁力計。
    {L"Windows.Devices.Sensors.OrientationSensor", "OrientationSensor.GetDefaultForRelativeReadings()",
     {0x59DA0D0B, 0xD40A, 0x4C71, {0x92, 0x76, 0x8A, 0x27, 0x2A, 0x0A, 0x66, 0x19}},
     {0x91AE0C43, 0xE1F7, 0x577D, {0xA1, 0x61, 0x8A, 0xAF, 0x27, 0x5E, 0xB9, 0x27}}},
};

static const IID unknownID = {0, 0, 0, {0xC0, 0, 0, 0, 0, 0, 0, 0x46}};
static const IID agileObjectID = {
    0x94EA2B94, 0xE9CC, 0x49E0, {0xC0, 0xFF, 0xEE, 0x64, 0xCA, 0x8F, 0x5B, 0x90}};

struct scui_win_motion {
    volatile LONG references;
    HANDLE stop;
    int kind;
    UINT32 interval;
    scui_win_motion_event event;
    void *context;
};

static void drop_motion(scui_win_motion *motion) {
    if (InterlockedDecrement(&motion->references) == 0) {
        CloseHandle(motion->stop);
        free(motion);
    }
}

static void emit(scui_win_motion *motion, int status, const double *values, double time,
                 const char *call, const char *answer) {
    motion->event(motion->context, status, values, time, call, answer);
}

// Sends an I...Reading. The magnetometer's numbers are floats, the orientation's in an ISensorQuaternion.
// 送出一個 I...Reading。磁力計的數字是 float,姿態的數字在 ISensorQuaternion 裡。
static HRESULT send_reading(scui_win_motion *motion, void *reading) {
    double values[4] = {0, 0, 0, 0}; // x, y, z, w
    INT64 time = 0;                  // 100 ns since 1601 / 自 1601 年起，每單位 100 ns
    HRESULT result = SCUI_CALL(reading, 6, (void *, INT64 *))(reading, &time);
    if (motion->kind == SCUI_WIN_MOTION_ORIENTATION) {
        void *quaternion = NULL;
        if (SUCCEEDED(result)) {
            result = SCUI_CALL(reading, 8, (void *, void **))(reading, &quaternion);
        }
        static const int slots[] = {7, 8, 9, 6}; // W is first there / 那裡 W 在最前面
        for (int i = 0; i < 4 && SUCCEEDED(result); i++) {
            float value = 0;
            result = SCUI_CALL(quaternion, slots[i], (void *, float *))(quaternion, &value);
            values[i] = value;
        }
        scui_object_release(quaternion);
    } else {
        for (int i = 0; i < 3 && SUCCEEDED(result); i++) {
            if (motion->kind == SCUI_WIN_MOTION_MAGNETOMETER) {
                float value = 0;
                result = SCUI_CALL(reading, 7 + i, (void *, float *))(reading, &value);
                values[i] = value;
            } else {
                result = SCUI_CALL(reading, 7 + i, (void *, double *))(reading, &values[i]);
            }
        }
    }
    if (SUCCEEDED(result)) {
        emit(motion, SCUI_WIN_MOTION_READING, values, (double)time / 1e7, "", "");
    }
    return result;
}

typedef struct EventHandler {
    void **vtable;
    volatile LONG references;
    scui_win_motion *motion;
} EventHandler;

static ULONG STDMETHODCALLTYPE handler_add_ref(EventHandler *self) {
    return (ULONG)InterlockedIncrement(&self->references);
}

static ULONG STDMETHODCALLTYPE handler_release(EventHandler *self) {
    LONG left = InterlockedDecrement(&self->references);
    if (left == 0) {
        drop_motion(self->motion);
        free(self);
    }
    return (ULONG)left;
}

static HRESULT STDMETHODCALLTYPE handler_query(EventHandler *self, const IID *iid, void **out) {
    if (IsEqualIID(iid, &unknownID) || IsEqualIID(iid, &agileObjectID) ||
        IsEqualIID(iid, &kinds[self->motion->kind].handler)) {
        handler_add_ref(self);
        *out = self;
        return S_OK;
    }
    *out = NULL;
    return E_NOINTERFACE;
}

static HRESULT STDMETHODCALLTYPE handler_invoke(EventHandler *self, void *sender, void *arguments) {
    (void)sender;
    void *reading = NULL;
    if (SUCCEEDED(SCUI_CALL(arguments, 6, (void *, void **))(arguments, &reading)) &&
        reading != NULL) {
        send_reading(self->motion, reading);
    }
    scui_object_release(reading);
    return S_OK;
}

static void *handler_vtable[] = {(void *)handler_query, (void *)handler_add_ref,
                                 (void *)handler_release, (void *)handler_invoke};

static DWORD WINAPI run_motion(LPVOID parameter) {
    scui_win_motion *motion = parameter;
    const Kind *kind = &kinds[motion->kind];
    HRESULT apartment = scui_ro_initialize();
    void *statics = NULL, *sensor = NULL;
    EventToken token = {0};
    UINT32 shortest = 0;
    const char *call = kind->name;
    HRESULT result = scui_activation_factory(kind->class, &kind->statics, &statics);
    if (SUCCEEDED(result)) {
        result = SCUI_CALL(statics, 6, (void *, void **))(statics, &sensor);
    }
    BOOL absent = SUCCEEDED(result) && sensor == NULL;
    if (sensor != NULL) {
        SCUI_CALL(sensor, 7, (void *, UINT32 *))(sensor, &shortest);
        call = "ReportInterval";
        result = SCUI_CALL(sensor, 8, (void *, UINT32))(
            sensor, motion->interval > shortest ? motion->interval : shortest);
    }
    if (sensor != NULL && SUCCEEDED(result)) {
        call = "ReadingChanged";
        EventHandler *handler = calloc(1, sizeof *handler);
        handler->vtable = handler_vtable;
        handler->references = 1;
        handler->motion = motion;
        InterlockedIncrement(&motion->references);
        result = SCUI_CALL(sensor, 10, (void *, void *, EventToken *))(sensor, handler, &token);
        handler_release(handler);
    }
    if (FAILED(result) || absent) {
        char answer[64];
        snprintf(answer, sizeof answer, absent ? "null: no such sensor" : "0x%08lX",
                 (unsigned long)result);
        emit(motion,
             absent || statics == NULL ? SCUI_WIN_MOTION_UNAVAILABLE
             : result == E_ACCESSDENIED ? SCUI_WIN_MOTION_DENIED
                                        : SCUI_WIN_MOTION_FAILED,
             NULL, 0, call, answer);
    } else {
        // ReadingChanged is about changes: a device lying still has a reading to give now.
        // ReadingChanged 只關乎變化：靜止的裝置現在就有一筆讀數可給。
        void *reading = NULL;
        if (SUCCEEDED(SCUI_CALL(sensor, 6, (void *, void **))(sensor, &reading)) && reading != NULL) {
            send_reading(motion, reading);
        }
        scui_object_release(reading);
    }
    WaitForSingleObject(motion->stop, INFINITE);
    if (token.value != 0) {
        SCUI_CALL(sensor, 11, (void *, EventToken))(sensor, token);
        SCUI_CALL(sensor, 8, (void *, UINT32))(sensor, 0); // back to the default / 回到預設值
    }
    scui_object_release(sensor);
    scui_object_release(statics);
    if (SUCCEEDED(apartment)) {
        scui_ro_uninitialize();
    }
    drop_motion(motion);
    return 0;
}

scui_win_motion *scui_win_motion_start(int kind, uint32_t interval, scui_win_motion_event event,
                                       void *context) {
    scui_win_motion *motion = calloc(1, sizeof *motion);
    motion->references = 2; // the caller's and the thread's / 呼叫者與執行緒各一
    motion->stop = CreateEventW(NULL, TRUE, FALSE, NULL);
    motion->kind = kind;
    motion->interval = interval;
    motion->event = event;
    motion->context = context;
    HANDLE thread = CreateThread(NULL, 0, run_motion, motion, 0, NULL);
    if (thread == NULL) {
        event(context, SCUI_WIN_MOTION_FAILED, NULL, 0, "CreateThread", "no thread");
        drop_motion(motion);
    } else {
        CloseHandle(thread);
    }
    return motion;
}

void scui_win_motion_stop(scui_win_motion *motion) {
    SetEvent(motion->stop);
    drop_motion(motion);
}

#else
typedef int scui_win_motion_is_windows_only;
#endif
