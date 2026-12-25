// Declared in include/camera.h. / 宣告在 include/camera.h。

#include "camera.h"

#include <android/native_window_jni.h>
#include <camera/NdkCameraDevice.h>
#include <camera/NdkCameraManager.h>
#include <dlfcn.h>
#include <pthread.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

#define CAMERA_CALLS(call)                       \
    call(ACameraManager_create)                  \
    call(ACameraManager_delete)                  \
    call(ACameraManager_getCameraIdList)         \
    call(ACameraManager_deleteCameraIdList)      \
    call(ACameraManager_getCameraCharacteristics) \
    call(ACameraManager_openCamera)              \
    call(ACameraMetadata_getConstEntry)          \
    call(ACameraMetadata_free)                   \
    call(ACameraDevice_close)                    \
    call(ACameraDevice_createCaptureRequest)     \
    call(ACameraDevice_createCaptureSession)     \
    call(ACameraCaptureSession_setRepeatingRequest) \
    call(ACameraCaptureSession_close)            \
    call(ACameraOutputTarget_create)             \
    call(ACameraOutputTarget_free)               \
    call(ACaptureRequest_addTarget)              \
    call(ACaptureRequest_free)                   \
    call(ACaptureSessionOutput_create)           \
    call(ACaptureSessionOutput_free)             \
    call(ACaptureSessionOutputContainer_create)  \
    call(ACaptureSessionOutputContainer_add)     \
    call(ACaptureSessionOutputContainer_free)

#define CAMERA_MEMBER(name) __typeof__(&name) name;
#define CAMERA_LOAD(name) \
    if ((*(void **)&ndk.name = dlsym(library, #name)) == NULL) return #name;

static struct {
    CAMERA_CALLS(CAMERA_MEMBER)
} ndk;

// NULL, or what is missing. / NULL,或缺少的東西。
static const char *load_calls(void) {
    static void *library = NULL;
    if (library == NULL) {
        library = dlopen("libcamera2ndk.so", RTLD_NOW);
    }
    if (library == NULL) {
        return "libcamera2ndk.so";
    }
    CAMERA_CALLS(CAMERA_LOAD)
    return NULL;
}

static int tell(android_camera_event event, void *context, const char *call, camera_status_t status) {
    char answer[64];
    const char *name = status == ACAMERA_ERROR_PERMISSION_DENIED   ? " (PERMISSION_DENIED)"
                       : status == ACAMERA_ERROR_CAMERA_IN_USE     ? " (CAMERA_IN_USE)"
                       : status == ACAMERA_ERROR_MAX_CAMERA_IN_USE ? " (MAX_CAMERA_IN_USE)"
                       : status == ACAMERA_ERROR_CAMERA_DISABLED   ? " (CAMERA_DISABLED)"
                                                                   : "";
    snprintf(answer, sizeof answer, "%d%s", status, name);
    int result = status == ACAMERA_ERROR_PERMISSION_DENIED ? ANDROID_CAMERA_DENIED : ANDROID_CAMERA_FAILED;
    event(context, result, call, answer);
    return result;
}

// ------------------------------------------------------------------------------------ which

static int32_t number(const ACameraMetadata *facts, uint32_t tag, int32_t otherwise) {
    ACameraMetadata_const_entry entry;
    if (ndk.ACameraMetadata_getConstEntry(facts, tag, &entry) != ACAMERA_OK || entry.count == 0) {
        return otherwise;
    }
    return entry.type == ACAMERA_TYPE_BYTE ? entry.data.u8[0] : entry.data.i32[0];
}

// The largest picture up to 1920x1440 with the sensor's own shape, which shows all it sees; else the largest.
// 1920x1440 以內、與感光元件形狀相同的最大畫面，這樣才看得到它所見的全部；沒有時取最大的。
static void choose_size(const ACameraMetadata *facts, android_camera_facts *out) {
    enum { PRIVATE_FORMAT = 0x22, OUTPUT = 0 };
    ACameraMetadata_const_entry area, sizes;
    double shape = 4.0 / 3.0;
    if (ndk.ACameraMetadata_getConstEntry(facts, ACAMERA_SENSOR_INFO_ACTIVE_ARRAY_SIZE, &area) == ACAMERA_OK &&
        area.count == 4 && area.data.i32[3] > 0) {
        shape = (double)area.data.i32[2] / area.data.i32[3];
    }
    out->width = 640;
    out->height = 480;
    if (ndk.ACameraMetadata_getConstEntry(facts, ACAMERA_SCALER_AVAILABLE_STREAM_CONFIGURATIONS, &sizes) !=
        ACAMERA_OK) {
        return;
    }
    int64_t best = 0;
    for (uint32_t i = 0; i + 3 < sizes.count; i += 4) {
        const int32_t *size = sizes.data.i32 + i; // format, width, height, input
        if (size[0] != PRIVATE_FORMAT || size[3] != OUTPUT || size[1] > 1920 || size[2] > 1440) {
            continue;
        }
        double off = (double)size[1] / size[2] / shape;
        int64_t score = (int64_t)size[1] * size[2] + (off > 0.97 && off < 1.03 ? (int64_t)1 << 40 : 0);
        if (score > best) {
            best = score;
            out->width = size[1];
            out->height = size[2];
        }
    }
}

int android_camera_find(int32_t position, android_camera_facts *out, android_camera_event event,
                        void *context) {
    const char *missing = load_calls();
    if (missing != NULL) {
        event(context, ANDROID_CAMERA_FAILED, missing, "not on this Android");
        return ANDROID_CAMERA_FAILED;
    }
    ACameraManager *manager = ndk.ACameraManager_create();
    ACameraIdList *list = NULL;
    camera_status_t status = ndk.ACameraManager_getCameraIdList(manager, &list);
    int result = 0, found = 0;
    if (status != ACAMERA_OK) {
        result = tell(event, context, "ACameraManager_getCameraIdList", status);
    } else if (list->numCameras == 0) {
        event(context, ANDROID_CAMERA_UNAVAILABLE, "ACameraManager_getCameraIdList", "0 cameras");
        result = ANDROID_CAMERA_UNAVAILABLE;
    }
    for (int i = 0; result == 0 && i < list->numCameras; i++) {
        ACameraMetadata *facts = NULL;
        if (ndk.ACameraManager_getCameraCharacteristics(manager, list->cameraIds[i], &facts) != ACAMERA_OK) {
            continue;
        }
        int32_t facing = number(facts, ACAMERA_LENS_FACING, ACAMERA_LENS_FACING_EXTERNAL);
        int32_t side = facing == ACAMERA_LENS_FACING_FRONT  ? ANDROID_CAMERA_FRONT
                       : facing == ACAMERA_LENS_FACING_BACK ? ANDROID_CAMERA_BACK
                                                            : ANDROID_CAMERA_ANYWHERE;
        if (!found || (side == position && out->position != position)) {
            found = 1;
            snprintf(out->id, sizeof out->id, "%s", list->cameraIds[i]);
            out->position = side;
            out->orientation = number(facts, ACAMERA_SENSOR_ORIENTATION, 0);
            choose_size(facts, out);
        }
        ndk.ACameraMetadata_free(facts);
    }
    if (result == 0 && !found) {
        event(context, ANDROID_CAMERA_FAILED, "ACameraManager_getCameraCharacteristics", "none could be read");
        result = ANDROID_CAMERA_FAILED;
    }
    if (list != NULL) {
        ndk.ACameraManager_deleteCameraIdList(list);
    }
    ndk.ACameraManager_delete(manager);
    return result;
}

// ---------------------------------------------------------------------------------- running

struct android_camera {
    pthread_mutex_t lock; // guards `closed`, held while `event` runs / 保護 `closed`,`event` 執行期間持有
    int closed;
    android_camera_event event;
    void *context;
    ACameraManager *manager;
    ACameraDevice *device;
    ANativeWindow *window;
    ACaptureSessionOutputContainer *outputs;
    ACaptureSessionOutput *output;
    ACameraOutputTarget *target;
    ACaptureRequest *request;
    ACameraCaptureSession *session;
};

static void send(android_camera *camera, int status, const char *call, const char *answer) {
    pthread_mutex_lock(&camera->lock);
    if (!camera->closed) {
        camera->event(camera->context, status, call, answer);
        camera->closed = status < 0;
    }
    pthread_mutex_unlock(&camera->lock);
}

static void device_disconnected(void *context, ACameraDevice *device) {
    (void)device;
    send(context, ANDROID_CAMERA_FAILED, "ACameraDevice_StateCallbacks.onDisconnected",
         "another app has the camera, or it was switched off");
}

static void device_failed(void *context, ACameraDevice *device, int error) {
    static const char *const names[] = {"0", "ERROR_CAMERA_IN_USE", "ERROR_MAX_CAMERAS_IN_USE",
                                        "ERROR_CAMERA_DISABLED", "ERROR_CAMERA_DEVICE", "ERROR_CAMERA_SERVICE"};
    (void)device;
    send(context, ANDROID_CAMERA_FAILED, "ACameraDevice_StateCallbacks.onError",
         error > 0 && error < 6 ? names[error] : "unknown");
}

static void session_closed(void *context, ACameraCaptureSession *session) { (void)context, (void)session; }
static void session_ready(void *context, ACameraCaptureSession *session) { (void)context, (void)session; }
static void session_active(void *context, ACameraCaptureSession *session) {
    (void)session;
    send(context, ANDROID_CAMERA_RUNNING, "ACameraCaptureSession_setRepeatingRequest", "active");
}

android_camera *android_camera_open(const char *id, void *env, void *surface, android_camera_event event,
                                    void *context) {
    const char *call = "ACameraManager_openCamera";
    android_camera *camera = calloc(1, sizeof *camera);
    pthread_mutex_init(&camera->lock, NULL);
    camera->event = event;
    camera->context = context;
    camera->manager = ndk.ACameraManager_create();
    camera->window = ANativeWindow_fromSurface(env, surface);
    ACameraDevice_StateCallbacks device = {
        .context = camera, .onDisconnected = device_disconnected, .onError = device_failed};
    ACameraCaptureSession_stateCallbacks session = {
        .context = camera, .onClosed = session_closed, .onReady = session_ready, .onActive = session_active};
    camera_status_t status = ACAMERA_ERROR_INVALID_PARAMETER;
    if (camera->window != NULL) {
        status = ndk.ACameraManager_openCamera(camera->manager, id, &device, &camera->device);
    }
#define STEP(name, ...)                      \
    if (status == ACAMERA_OK) {              \
        call = #name;                        \
        status = ndk.name(__VA_ARGS__);      \
    }
    STEP(ACaptureSessionOutputContainer_create, &camera->outputs)
    STEP(ACaptureSessionOutput_create, camera->window, &camera->output)
    STEP(ACaptureSessionOutputContainer_add, camera->outputs, camera->output)
    STEP(ACameraOutputTarget_create, camera->window, &camera->target)
    STEP(ACameraDevice_createCaptureRequest, camera->device, TEMPLATE_PREVIEW, &camera->request)
    STEP(ACaptureRequest_addTarget, camera->request, camera->target)
    STEP(ACameraDevice_createCaptureSession, camera->device, camera->outputs, &session, &camera->session)
    STEP(ACameraCaptureSession_setRepeatingRequest, camera->session, NULL, 1, &camera->request, NULL)
#undef STEP
    if (status != ACAMERA_OK) {
        pthread_mutex_lock(&camera->lock);
        if (!camera->closed) {
            tell(event, context, call, status);
        }
        camera->closed = 1;
        pthread_mutex_unlock(&camera->lock);
    }
    return camera;
}

void android_camera_close(android_camera *camera) {
    pthread_mutex_lock(&camera->lock);
    camera->closed = 1;
    pthread_mutex_unlock(&camera->lock);
    // Closing the device waits for its callbacks. / 關閉 device 會等待它的 callback 結束。
    if (camera->session != NULL) ndk.ACameraCaptureSession_close(camera->session);
    if (camera->device != NULL) ndk.ACameraDevice_close(camera->device);
    if (camera->request != NULL) ndk.ACaptureRequest_free(camera->request);
    if (camera->target != NULL) ndk.ACameraOutputTarget_free(camera->target);
    if (camera->output != NULL) ndk.ACaptureSessionOutput_free(camera->output);
    if (camera->outputs != NULL) ndk.ACaptureSessionOutputContainer_free(camera->outputs);
    if (camera->window != NULL) ANativeWindow_release(camera->window);
    ndk.ACameraManager_delete(camera->manager);
    pthread_mutex_destroy(&camera->lock);
    free(camera);
}
