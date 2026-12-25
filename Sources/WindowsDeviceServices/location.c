// Location on Windows: Windows.Devices.Geolocation.Geolocator.
//
// Each request has a thread of its own from start to stop. It owns the Geolocator and keeps the
// multithreaded apartment it was made in alive: neither a GTK nor a WinUI app has another one, and
// an apartment that ends takes its objects with it.
//
// Whether the app may is read from AppCapability("location"), which shows nothing; making a
// Geolocator is what shows Windows' question, so that is not done before the answer is known.
//
// Windows 上的位置:Windows.Devices.Geolocation.Geolocator。每個要求從啟動到停止都有自己的執行緒，由它持有 Geolocator,並讓建立它的
// 多執行緒 apartment 保持存活:GTK 與 WinUI app 都沒有別的這種 apartment,而 apartment 結束時會帶走它的物件。app 可否使用由
// AppCapability("location") 讀取，它不顯示任何東西；會顯示 Windows 詢問的是建立 Geolocator,所以在知道答案之前不建立。

#ifdef _WIN32

#include "include/WindowsDeviceServices.h"
#include "winrt_support.h"
#include <math.h>
#include <stdio.h>
#include <stdlib.h>

#define GEOLOCATOR L"Windows.Devices.Geolocation.Geolocator"

typedef struct {
    INT64 value;
} EventToken;

static const IID unknownID = {0, 0, 0, {0xC0, 0, 0, 0, 0, 0, 0, 0x46}};
static const IID agileObjectID = {
    0x94EA2B94, 0xE9CC, 0x49E0, {0xC0, 0xFF, 0xEE, 0x64, 0xCA, 0x8F, 0x5B, 0x90}};
static const IID activationFactoryID = {0x00000035, 0, 0, {0xC0, 0, 0, 0, 0, 0, 0, 0x46}};
static const IID geolocatorID = {
    0xA9C3BF62, 0x4524, 0x4989, {0x8A, 0xA9, 0xDE, 0x01, 0x9D, 0x2E, 0x55, 0x1F}};
static const IID geolocatorStaticsID = {
    0x9A8E7571, 0x2DF5, 0x4591, {0x9F, 0x87, 0xEB, 0x5F, 0xD8, 0x94, 0xE9, 0xB7}};
static const IID scalarAccuracyID = {
    0x96F5D3C1, 0xB80F, 0x460A, {0x99, 0x4D, 0xA9, 0x6C, 0x47, 0xA5, 0x1A, 0xA4}};
static const IID positionDataID = {
    0x95E634BE, 0xDBD6, 0x40AC, {0xB8, 0xF2, 0xA6, 0x5C, 0x03, 0x40, 0xD9, 0xA6}};
static const IID capabilityStaticsID = {
    0x7C353E2A, 0x46EE, 0x44E5, {0xAF, 0x3D, 0x6A, 0xD3, 0xFC, 0x49, 0xBD, 0x22}};
static const IID propertyValueStaticsID = {
    0x629BDBC8, 0xD932, 0x4FF4, {0x96, 0xB9, 0x8D, 0x96, 0xC5, 0xC1, 0xE8, 0x58}};
static const IID uint32ReferenceID = {
    0x513EF3AF, 0xE784, 0x5325, {0xA9, 0x1E, 0x97, 0xC2, 0xB8, 0x11, 0x1C, 0xF3}};
// TypedEventHandler<Geolocator, PositionChangedEventArgs> and <..., StatusChangedEventArgs>.
static const IID positionHandlerID = {
    0xDF3C6164, 0x4E7B, 0x5E8E, {0x9A, 0x7E, 0x13, 0xDA, 0x05, 0x9D, 0xEC, 0x1E}};
static const IID statusHandlerID = {
    0x97FCF582, 0xDE6B, 0x5CD3, {0x96, 0x90, 0xE2, 0xEC, 0xBB, 0x66, 0xDA, 0x4D}};

// ------------------------------------------------------------------------------- permission

// Of location and the camera alike. / 位置與相機共用。
int scui_capability_access(const wchar_t *capabilityName, char *answer, int size) {
    static const char *const names[] = {"DeniedBySystem", "NotDeclaredByApp", "DeniedByUser",
                                        "UserPromptRequired", "Allowed"};
    void *statics = NULL, *capability = NULL;
    int status = -1; // AppCapabilityAccessStatus
    HRESULT result =
        scui_activation_factory(L"Windows.Security.Authorization.AppCapabilityAccess.AppCapability",
                                &capabilityStaticsID, &statics);
    if (SUCCEEDED(result)) {
        SCUIString name = scui_string_make(capabilityName);
        result = SCUI_CALL(statics, 8, (void *, SCUIString, void **))(statics, name, &capability);
        scui_string_delete(name);
    }
    if (SUCCEEDED(result)) {
        result = SCUI_CALL(capability, 9, (void *, int *))(capability, &status);
    }
    scui_object_release(capability);
    scui_object_release(statics);
    if (FAILED(result) || status < 0 || status > 4) {
        snprintf(answer, (size_t)size, "0x%08lX, status %d", (unsigned long)result, status);
        return SCUI_WIN_ACCESS_NOT_ASKED;
    }
    snprintf(answer, (size_t)size, "%s", names[status]);
    switch (status) {
    case 4: return SCUI_WIN_ACCESS_ALLOWED;
    case 3: return SCUI_WIN_ACCESS_NOT_ASKED;
    case 0: return SCUI_WIN_ACCESS_OFF;
    default: return SCUI_WIN_ACCESS_DENIED;
    }
}

int scui_win_location_status(char *answer, int size) {
    return scui_capability_access(L"location", answer, size);
}

int scui_win_camera_access(char *answer, int size) {
    return scui_capability_access(L"webcam", answer, size);
}

typedef struct {
    void *operation;
    scui_win_location_access done;
    void *context;
} AccessRequest;

static DWORD WINAPI wait_for_access(LPVOID parameter) {
    AccessRequest *request = parameter;
    HRESULT apartment = scui_ro_initialize();
    int access = -1; // GeolocationAccessStatus: 0 unspecified, 1 allowed, 2 denied
    // The user takes as long as they like. / 使用者要多久就多久。
    HRESULT result = scui_await(request->operation, 24 * 3600 * 1000);
    if (SUCCEEDED(result)) {
        result = SCUI_CALL(request->operation, 8, (void *, int *))(request->operation, &access);
    }
    char known[96], answer[192];
    int status = scui_win_location_status(known, sizeof known);
    snprintf(answer, sizeof answer, "0x%08lX, GeolocationAccessStatus %d; AppCapability %s",
             (unsigned long)result, access, known);
    if (access == 1) {
        status = SCUI_WIN_ACCESS_ALLOWED;
    } else if (status == SCUI_WIN_ACCESS_ALLOWED || (access == 2 && status == SCUI_WIN_ACCESS_NOT_ASKED)) {
        status = SCUI_WIN_ACCESS_DENIED;
    }
    request->done(request->context, status, "Geolocator.RequestAccessAsync", answer);
    scui_object_release(request->operation);
    free(request);
    if (SUCCEEDED(apartment)) {
        scui_ro_uninitialize();
    }
    return 0;
}

void scui_win_location_request_access(scui_win_location_access done, void *context) {
    void *statics = NULL, *operation = NULL;
    const char *call = "RoGetActivationFactory(IGeolocatorStatics)";
    HRESULT result = scui_activation_factory(GEOLOCATOR, &geolocatorStaticsID, &statics);
    if (SUCCEEDED(result)) {
        call = "Geolocator.RequestAccessAsync";
        result = SCUI_CALL(statics, 6, (void *, void **))(statics, &operation);
    }
    AccessRequest *request = SUCCEEDED(result) ? calloc(1, sizeof *request) : NULL;
    HANDLE thread = NULL;
    if (request != NULL) {
        request->operation = operation;
        request->done = done;
        request->context = context;
        thread = CreateThread(NULL, 0, wait_for_access, request, 0, NULL);
    }
    if (thread != NULL) {
        CloseHandle(thread);
    } else {
        char answer[32];
        snprintf(answer, sizeof answer, "0x%08lX", (unsigned long)result);
        done(context, statics == NULL ? SCUI_WIN_ACCESS_UNAVAILABLE : SCUI_WIN_ACCESS_NOT_ASKED, call,
             answer);
        scui_object_release(operation);
        free(request);
    }
    scui_object_release(statics);
}

// --------------------------------------------------------------------------------- updates

struct scui_win_location {
    volatile LONG references;
    HANDLE stop;
    double accuracy;
    scui_win_location_event event;
    void *context;
};

static void drop_location(scui_win_location *location) {
    if (InterlockedDecrement(&location->references) == 0) {
        CloseHandle(location->stop);
        free(location);
    }
}

static void emit(scui_win_location *location, int status, const scui_win_location_fix *fix,
                 const char *call, const char *answer) {
    location->event(location->context, status, fix, call, answer);
}

typedef struct EventHandler {
    void **vtable;
    volatile LONG references;
    const IID *iid;
    scui_win_location *location;
    void (*invoke)(scui_win_location *location, void *arguments);
} EventHandler;

static ULONG STDMETHODCALLTYPE handler_add_ref(EventHandler *self) {
    return (ULONG)InterlockedIncrement(&self->references);
}

static ULONG STDMETHODCALLTYPE handler_release(EventHandler *self) {
    LONG left = InterlockedDecrement(&self->references);
    if (left == 0) {
        drop_location(self->location);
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
    self->invoke(self->location, arguments);
    return S_OK;
}

static void *handler_vtable[] = {(void *)handler_query, (void *)handler_add_ref,
                                 (void *)handler_release, (void *)handler_invoke};

static HRESULT add_handler(void *source, int slot, const IID *iid, scui_win_location *location,
                           void (*invoke)(scui_win_location *, void *), EventToken *token) {
    EventHandler *handler = calloc(1, sizeof *handler);
    handler->vtable = handler_vtable;
    handler->references = 1;
    handler->iid = iid;
    handler->location = location;
    handler->invoke = invoke;
    InterlockedIncrement(&location->references);
    HRESULT result = SCUI_CALL(source, slot, (void *, void *, EventToken *))(source, handler, token);
    handler_release(handler);
    return result;
}

// An IReference<double> property; NAN for null. / IReference<double> 屬性；null 時為 NAN。
static double optional_double(void *object, int slot) {
    void *reference = NULL;
    double value = NAN;
    if (SUCCEEDED(SCUI_CALL(object, slot, (void *, void **))(object, &reference)) &&
        reference != NULL && FAILED(SCUI_CALL(reference, 6, (void *, double *))(reference, &value))) {
        value = NAN;
    }
    scui_object_release(reference);
    return value;
}

static void position_changed(scui_win_location *location, void *arguments) {
    static const char *const sources[] = {"cellular", "satellite", "Wi-Fi", "IP address",
                                          "unknown", "default", "obfuscated"};
    const char *call = "Geolocator.PositionChanged";
    void *position = NULL, *coordinate = NULL, *data = NULL;
    scui_win_location_fix fix = {NAN, NAN, NAN, NAN, NAN, NAN, NAN, 0};
    HRESULT result = SCUI_CALL(arguments, 6, (void *, void **))(arguments, &position);
    if (SUCCEEDED(result)) {
        result = SCUI_CALL(position, 6, (void *, void **))(position, &coordinate);
    }
    if (SUCCEEDED(result)) {
        result = SCUI_CALL(coordinate, 6, (void *, double *))(coordinate, &fix.latitude);
    }
    if (SUCCEEDED(result)) {
        result = SCUI_CALL(coordinate, 7, (void *, double *))(coordinate, &fix.longitude);
    }
    if (SUCCEEDED(result)) {
        INT64 time = 0; // 100 ns since 1601 / 自 1601 年起，每單位 100 ns
        int source = 4;
        SCUI_CALL(coordinate, 9, (void *, double *))(coordinate, &fix.accuracy);
        fix.altitude = optional_double(coordinate, 8);
        fix.altitudeAccuracy = optional_double(coordinate, 10);
        fix.heading = optional_double(coordinate, 11);
        fix.speed = optional_double(coordinate, 12);
        SCUI_CALL(coordinate, 13, (void *, INT64 *))(coordinate, &time);
        fix.timestamp = (double)time / 1e7 - 11644473600.0;
        if (SUCCEEDED(scui_object_query(coordinate, &positionDataID, &data))) {
            SCUI_CALL(data, 6, (void *, int *))(data, &source);
        }
        emit(location, SCUI_WIN_LOCATION_FIX, &fix, call,
             source >= 0 && source < 7 ? sources[source] : "a new source");
    } else {
        char answer[32];
        snprintf(answer, sizeof answer, "0x%08lX", (unsigned long)result);
        emit(location, SCUI_WIN_LOCATION_WAITING, NULL, call, answer);
    }
    scui_object_release(data);
    scui_object_release(coordinate);
    scui_object_release(position);
}

static void report_status(scui_win_location *location, int status) {
    static const char *const names[] = {"Ready",    "Initializing",   "NoData",
                                        "Disabled", "NotInitialized", "NotAvailable"};
    char known[96], answer[160];
    if (status == 0) {
        return; // a position follows / 接著會有位置
    }
    scui_win_location_status(known, sizeof known);
    snprintf(answer, sizeof answer, "%s; AppCapability %s",
             status > 0 && status < 6 ? names[status] : "unknown", known);
    emit(location,
         status == 3   ? SCUI_WIN_LOCATION_DISABLED
         : status == 5 ? SCUI_WIN_LOCATION_UNAVAILABLE
                       : SCUI_WIN_LOCATION_WAITING,
         NULL, "Geolocator.LocationStatus", answer);
}

static void status_changed(scui_win_location *location, void *arguments) {
    int status = 0;
    if (SUCCEEDED(SCUI_CALL(arguments, 6, (void *, int *))(arguments, &status))) {
        report_status(location, status);
    }
}

// DesiredAccuracyInMeters takes an IReference<UInt32>, which PropertyValue makes.
// DesiredAccuracyInMeters 接受 IReference<UInt32>,由 PropertyValue 建立。
static HRESULT set_accuracy(void *geolocator, double meters) {
    if (meters <= 0) {
        return SCUI_CALL(geolocator, 7, (void *, int))(geolocator, 1); // PositionAccuracy.High
    }
    void *statics = NULL, *value = NULL, *reference = NULL, *scalar = NULL;
    HRESULT result = scui_activation_factory(L"Windows.Foundation.PropertyValue",
                                             &propertyValueStaticsID, &statics);
    if (SUCCEEDED(result)) {
        result = SCUI_CALL(statics, 11, (void *, UINT32, void **))(
            statics, (UINT32)(meters < 4e9 ? meters : 4e9), &value);
    }
    if (SUCCEEDED(result)) {
        result = scui_object_query(value, &uint32ReferenceID, &reference);
    }
    if (SUCCEEDED(result)) {
        result = scui_object_query(geolocator, &scalarAccuracyID, &scalar);
    }
    if (SUCCEEDED(result)) {
        result = SCUI_CALL(scalar, 7, (void *, void *))(scalar, reference);
    }
    scui_object_release(scalar);
    scui_object_release(reference);
    scui_object_release(value);
    scui_object_release(statics);
    return result;
}

static DWORD WINAPI run_location(LPVOID parameter) {
    scui_win_location *location = parameter;
    HRESULT apartment = scui_ro_initialize();
    void *factory = NULL, *instance = NULL, *geolocator = NULL;
    EventToken position = {0}, status = {0};
    const char *call = "RoGetActivationFactory(Geolocator)";
    HRESULT result = scui_activation_factory(GEOLOCATOR, &activationFactoryID, &factory);
    BOOL exists = SUCCEEDED(result);
    if (SUCCEEDED(result)) {
        call = "Geolocator()";
        result = SCUI_CALL(factory, 6, (void *, void **))(factory, &instance);
    }
    if (SUCCEEDED(result)) {
        result = scui_object_query(instance, &geolocatorID, &geolocator);
    }
    if (SUCCEEDED(result)) {
        call = "Geolocator.DesiredAccuracy";
        result = set_accuracy(geolocator, location->accuracy);
    }
    if (SUCCEEDED(result)) {
        // By time and not by MovementThreshold: a Geolocator with only a threshold went silent once
        // another one of the app was gone (CI run 51162092794, both backends). LocationSession filters.
        // 依時間而非 MovementThreshold:只有門檻的 Geolocator 在 app 的另一個 Geolocator 消失後就不再送出任何東西(CI run
        // 51162092794,兩個 backend 皆然)。由 LocationSession 篩選。
        call = "Geolocator.ReportInterval";
        result = SCUI_CALL(geolocator, 11, (void *, UINT32))(geolocator, 1000);
    }
    if (SUCCEEDED(result)) {
        call = "Geolocator.StatusChanged";
        result = add_handler(geolocator, 17, &statusHandlerID, location, status_changed, &status);
    }
    if (SUCCEEDED(result)) {
        call = "Geolocator.PositionChanged";
        result = add_handler(geolocator, 15, &positionHandlerID, location, position_changed, &position);
    }
    if (FAILED(result)) {
        char answer[32];
        snprintf(answer, sizeof answer, "0x%08lX", (unsigned long)result);
        emit(location,
             !exists                     ? SCUI_WIN_LOCATION_UNAVAILABLE
             : result == E_ACCESSDENIED ? SCUI_WIN_LOCATION_DISABLED
                                         : SCUI_WIN_LOCATION_FAILED,
             NULL, call, answer);
    }
    WaitForSingleObject(location->stop, INFINITE);
    if (position.value != 0) {
        SCUI_CALL(geolocator, 16, (void *, EventToken))(geolocator, position);
    }
    if (status.value != 0) {
        SCUI_CALL(geolocator, 18, (void *, EventToken))(geolocator, status);
    }
    scui_object_release(geolocator);
    scui_object_release(instance);
    scui_object_release(factory);
    if (SUCCEEDED(apartment)) {
        scui_ro_uninitialize();
    }
    drop_location(location);
    return 0;
}

scui_win_location *scui_win_location_start(double accuracy, scui_win_location_event event,
                                           void *context) {
    scui_win_location *location = calloc(1, sizeof *location);
    location->references = 2; // the caller's and the thread's / 呼叫者與執行緒各一
    location->stop = CreateEventW(NULL, TRUE, FALSE, NULL);
    location->accuracy = accuracy;
    location->event = event;
    location->context = context;
    HANDLE thread = CreateThread(NULL, 0, run_location, location, 0, NULL);
    if (thread == NULL) {
        event(context, SCUI_WIN_LOCATION_FAILED, NULL, "CreateThread", "no thread");
        drop_location(location);
    } else {
        CloseHandle(thread);
    }
    return location;
}

void scui_win_location_stop(scui_win_location *location) {
    SetEvent(location->stop);
    drop_location(location);
}

#else
typedef int scui_win_location_is_windows_only;
#endif
