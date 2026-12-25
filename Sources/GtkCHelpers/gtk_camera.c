// The camera on Linux: GStreamer, on a thread of its own from start to stop.
//
// GStreamer lists every camera the machine has -- PipeWire's nodes, which include the libcamera ones of
// laptops, and V4L2's where PipeWire does not run -- and turns what a webcam sends (MJPEG, YUYV, NV12) into
// BGRx. PipeWire's own library gives the bytes as the camera sent them. GStreamer is loaded when a camera is
// asked for, so an app without one does not link it. What it needs at run time: gstreamer1.0-plugins-base and
// -good, and gstreamer1.0-pipewire for PipeWire.
//
// Inside Flatpak or Snap there is no /dev/video: org.freedesktop.portal.Camera (xdg-desktop-portal) asks the
// user, and hands over a PipeWire connection that shows the cameras and nothing else. SCUI_CAMERA_PORTAL=1
// takes that way outside a sandbox, for tests.
//
// Linux 上的相機:GStreamer,從啟動到停止都在自己的執行緒上。GStreamer 會列出機器上的每個相機——PipeWire 的 node(包括筆電的 libcamera 相機),以及沒有執行 PipeWire 時的
// V4L2——並把網路攝影機送出的格式(MJPEG、YUYV、NV12)轉成 BGRx;PipeWire 自己的函式庫只給相機送出的原始位元組。要求相機時才載入 GStreamer,所以沒有用到的 app 不會連結它。
// 執行期需要 gstreamer1.0-plugins-base 與 -good,PipeWire 另需 gstreamer1.0-pipewire。Flatpak 或 Snap 裡沒有 /dev/video:由 org.freedesktop.portal.Camera(xdg-desktop-portal)
// 詢問使用者，並交出一條只看得到相機的 PipeWire 連線。SCUI_CAMERA_PORTAL=1 可在 sandbox 之外走這條路，供測試使用。

#include "include/gtk_camera.h"

#include <glib.h>

#if defined(__linux__)
#include <dlfcn.h>
#include <errno.h>
#include <gio/gio.h>
#include <gio/gunixfdlist.h>
#include <glob.h>
#include <string.h>
#include <unistd.h>

#define PORTAL "org.freedesktop.portal.Desktop"
#define PORTAL_PATH "/org/freedesktop/portal/desktop"
#define PORTAL_CAMERA "org.freedesktop.portal.Camera"

// The part of GStreamer used here, by name: its objects are GObjects, and none of its structures is read.
// 這裡用到的 GStreamer,以名稱取得：它的物件都是 GObject,而且不讀取它的任何結構。
#define GST_CALLS(call)                                                                              \
    call(gboolean, init_check, (int *, char ***, GError **))                                        \
    call(GObject *, device_monitor_new, (void))                                                      \
    call(guint, device_monitor_add_filter, (GObject *, const char *, void *))                       \
    call(GList *, device_monitor_get_devices, (GObject *))                                          \
    call(char *, device_get_display_name, (GObject *))                                              \
    call(void *, device_get_properties, (GObject *))                                                \
    call(GObject *, device_create_element, (GObject *, const char *))                              \
    call(void *, device_get_caps, (GObject *))                                                       \
    call(const char *, structure_get_string, (const void *, const char *))                         \
    call(gboolean, structure_get_int, (const void *, const char *, int *))                         \
    call(void, structure_free, (void *))                                                             \
    call(GObject *, parse_launch, (const char *, GError **))                                        \
    call(GObject *, element_factory_make, (const char *, const char *))                            \
    call(GObject *, bin_get_by_name, (GObject *, const char *))                                    \
    call(gboolean, bin_add, (GObject *, GObject *))                                                  \
    call(gboolean, element_link, (GObject *, GObject *))                                            \
    call(int, element_set_state, (GObject *, int))                                                   \
    call(GObject *, element_get_bus, (GObject *))                                                    \
    call(void *, bus_pop_filtered, (GObject *, int))                                                 \
    call(void, message_parse_error, (void *, GError **, char **))                                   \
    call(void *, caps_from_string, (const char *))                                                   \
    call(guint, caps_get_size, (void *))                                                             \
    call(void *, caps_get_structure, (void *, guint))                                                \
    call(const char *, structure_get_name, (const void *))                                          \
    call(void *, sample_get_buffer, (void *))                                                        \
    call(void *, sample_get_caps, (void *))                                                          \
    call(gsize, buffer_get_size, (void *))                                                           \
    call(gsize, buffer_extract, (void *, gsize, void *, gsize))                                    \
    call(void, mini_object_unref, (void *))                                                          \
    call(void, object_unref, (void *))

#define GST_MEMBER(type, name, arguments) type(*name) arguments;
#define GST_LOAD(type, name, arguments) \
    if ((*(void **)&gst.name = dlsym(library, "gst_" #name)) == NULL) return "gst_" #name;

static struct {
    GST_CALLS(GST_MEMBER)
} gst;

enum { STATE_NULL = 1, STATE_PLAYING = 4, STATE_CHANGE_FAILURE = 0 }; // GstState, GstStateChangeReturn
enum { MESSAGE_EOS = 1 << 0, MESSAGE_ERROR = 1 << 1 };                // GstMessageType

struct scui_camera {
    int references; // atomic
    int stopped;    // atomic
    int busy;       // atomic; a picture is on its way to the screen / 有一張畫面正在前往螢幕的途中
    gboolean ended; // under `closing_lock` / 由 `closing_lock` 保護
    gboolean only_ask;
    int position;
    int mirror;
    scui_camera_event event;
    void *context;
};

int scui_camera_uses_portal(void) {
    const char *forced = g_getenv("SCUI_CAMERA_PORTAL");
    return (forced != NULL && strcmp(forced, "1") == 0) || access("/.flatpak-info", F_OK) == 0 ||
           g_getenv("SNAP") != NULL;
}

static void drop(scui_camera *camera) {
    if (g_atomic_int_dec_and_test(&camera->references)) {
        g_free(camera);
    }
}

// Stopped cameras whose device is still open. V4L2 has one user at a time, so a camera that replaces another one
// waits for it. / 已停止但裝置仍開著的相機。V4L2 同時只能有一個使用者，所以取代另一個相機的相機要等它關閉。
static int closing = 0;
static GMutex closing_lock;
static GCond closing_done;

static void wait_for_others(void) {
    gint64 deadline = g_get_monotonic_time() + 5 * G_USEC_PER_SEC;
    g_mutex_lock(&closing_lock);
    while (closing > 0 && g_cond_wait_until(&closing_done, &closing_lock, deadline)) {
    }
    g_mutex_unlock(&closing_lock);
}

static void end(scui_camera *camera) {
    g_mutex_lock(&closing_lock);
    camera->ended = TRUE;
    if (camera->stopped) {
        closing--;
        g_cond_broadcast(&closing_done);
    }
    g_mutex_unlock(&closing_lock);
    drop(camera);
}

static gboolean is_stopped(scui_camera *camera) { return g_atomic_int_get(&camera->stopped); }

static void emit(scui_camera *camera, int status, const scui_camera_frame *frame, const char *call,
                 const char *answer) {
    if (!is_stopped(camera)) {
        camera->event(camera->context, status, frame, call, answer);
    }
}

// NULL, or what is missing. / NULL,或缺少的東西。
static const char *load_gstreamer(void) {
    static void *library = NULL;
    static GMutex lock;
    g_autoptr(GMutexLocker) locker = g_mutex_locker_new(&lock);
    (void)locker;
    if (library == NULL) {
        library = dlopen("libgstreamer-1.0.so.0", RTLD_NOW | RTLD_LOCAL);
    }
    if (library == NULL) {
        return "libgstreamer-1.0.so.0";
    }
    GST_CALLS(GST_LOAD)
    return NULL;
}

// ---------------------------------------------------------------------------- the portal

typedef struct {
    gboolean answered;
    guint32 response;
} Answer;

static void portal_answered(GDBusConnection *bus, const gchar *sender, const gchar *path,
                            const gchar *interface, const gchar *signal, GVariant *parameters,
                            gpointer data) {
    (void)bus, (void)sender, (void)path, (void)interface, (void)signal;
    Answer *answer = data;
    g_variant_get(parameters, "(u@a{sv})", &answer->response, NULL);
    answer->answered = TRUE;
}

static void emit_error(scui_camera *camera, const char *call, GError *error) {
    gboolean none = g_error_matches(error, G_DBUS_ERROR, G_DBUS_ERROR_SERVICE_UNKNOWN) ||
                    g_error_matches(error, G_DBUS_ERROR, G_DBUS_ERROR_NAME_HAS_NO_OWNER) ||
                    g_error_matches(error, G_DBUS_ERROR, G_DBUS_ERROR_UNKNOWN_INTERFACE) ||
                    g_error_matches(error, G_DBUS_ERROR, G_DBUS_ERROR_UNKNOWN_METHOD) ||
                    g_error_matches(error, G_DBUS_ERROR, G_DBUS_ERROR_INVALID_ARGS);
    gboolean refused = g_error_matches(error, G_DBUS_ERROR, G_DBUS_ERROR_ACCESS_DENIED) ||
                       strstr(error->message, "NotAllowed") != NULL;
    char *text = none ? g_strdup_printf("%s (no desktop portal with a camera interface answers)",
                                        error->message)
                      : g_strdup(error->message);
    emit(camera, refused ? SCUI_CAMERA_DENIED : SCUI_CAMERA_FAILED, NULL, call, text);
    g_free(text);
    g_error_free(error);
}

// The PipeWire connection of the portal, or -1 after its answer was sent.
// portal 的 PipeWire 連線；已送出它的回答時為 -1。
static int open_portal(scui_camera *camera) {
    GError *error = NULL;
    GMainContext *loop = g_main_context_new(); // the answer is a signal, heard on this thread / 回答是一個 signal,在這條執行緒上接收
    int connection = -1;
    g_main_context_push_thread_default(loop);
    GDBusConnection *bus = g_bus_get_sync(G_BUS_TYPE_SESSION, NULL, &error);
    if (bus == NULL) {
        emit_error(camera, "g_bus_get(session)", error);
        goto done;
    }
    GVariant *reply = g_dbus_connection_call_sync(
        bus, PORTAL, PORTAL_PATH, "org.freedesktop.DBus.Properties", "Get",
        g_variant_new("(ss)", PORTAL_CAMERA, "IsCameraPresent"), G_VARIANT_TYPE("(v)"),
        G_DBUS_CALL_FLAGS_NONE, -1, NULL, &error);
    if (reply == NULL) {
        emit_error(camera, "Camera.IsCameraPresent", error);
        goto done;
    }
    GVariant *value = NULL;
    g_variant_get(reply, "(v)", &value);
    gboolean present = g_variant_is_of_type(value, G_VARIANT_TYPE_BOOLEAN) && g_variant_get_boolean(value);
    g_variant_unref(value);
    g_variant_unref(reply);
    if (!present) {
        emit(camera, SCUI_CAMERA_UNAVAILABLE, NULL, "Camera.IsCameraPresent", "false");
        goto done;
    }

    // The request's path is known before it exists, so its answer cannot be missed.
    // 要求的路徑在它存在之前就已知，所以不會錯過它的回答。
    static int next = 0;
    char *token = g_strdup_printf("scui_camera_%d", g_atomic_int_add(&next, 1));
    char *sender = g_strdelimit(g_strdup(g_dbus_connection_get_unique_name(bus) + 1), ".", '_');
    char *request = g_strdup_printf(PORTAL_PATH "/request/%s/%s", sender, token);
    Answer answer = {0};
    guint heard = g_dbus_connection_signal_subscribe(bus, PORTAL, "org.freedesktop.portal.Request",
                                                     "Response", request, NULL, G_DBUS_SIGNAL_FLAGS_NONE,
                                                     portal_answered, &answer, NULL);
    GVariantBuilder options;
    g_variant_builder_init(&options, G_VARIANT_TYPE_VARDICT);
    g_variant_builder_add(&options, "{sv}", "handle_token", g_variant_new_string(token));
    reply = g_dbus_connection_call_sync(bus, PORTAL, PORTAL_PATH, PORTAL_CAMERA, "AccessCamera",
                                        g_variant_new("(a{sv})", &options), G_VARIANT_TYPE("(o)"),
                                        G_DBUS_CALL_FLAGS_NONE, -1, NULL, &error);
    gboolean allowed = FALSE;
    if (reply == NULL) {
        emit_error(camera, "Camera.AccessCamera", error);
    } else {
        g_variant_unref(reply);
        // The user takes as long as they like. / 使用者要多久就多久。
        while (!answer.answered && !is_stopped(camera)) {
            if (!g_main_context_iteration(loop, FALSE)) {
                g_usleep(50 * 1000);
            }
        }
        char *text = g_strdup_printf("Response %u", answer.response);
        allowed = answer.answered && answer.response == 0;
        if (!allowed) {
            emit(camera, SCUI_CAMERA_DENIED, NULL, "Camera.AccessCamera", text);
        } else if (camera->only_ask) {
            emit(camera, SCUI_CAMERA_ALLOWED, NULL, "Camera.AccessCamera", text);
        }
        g_free(text);
    }
    g_dbus_connection_signal_unsubscribe(bus, heard);
    g_free(request);
    g_free(sender);
    g_free(token);

    if (allowed && !camera->only_ask && !is_stopped(camera)) {
        GUnixFDList *files = NULL;
        reply = g_dbus_connection_call_with_unix_fd_list_sync(
            bus, PORTAL, PORTAL_PATH, PORTAL_CAMERA, "OpenPipeWireRemote",
            g_variant_new("(a{sv})", NULL), G_VARIANT_TYPE("(h)"), G_DBUS_CALL_FLAGS_NONE, -1, NULL,
            &files, NULL, &error);
        if (reply != NULL) {
            gint32 index = 0;
            g_variant_get(reply, "(h)", &index);
            connection = g_unix_fd_list_get(files, index, &error);
            g_variant_unref(reply);
        }
        g_clear_object(&files);
        if (connection < 0) {
            emit_error(camera, "Camera.OpenPipeWireRemote", error);
        }
    }
done:
    g_clear_object(&bus);
    g_main_context_pop_thread_default(loop);
    g_main_context_unref(loop);
    return connection;
}

// ------------------------------------------------------------------------------ the camera

static int position_of(GObject *device) {
    int position = SCUI_CAMERA_ANYWHERE;
    void *properties = gst.device_get_properties(device);
    if (properties != NULL) {
        const char *place = gst.structure_get_string(properties, "api.libcamera.location");
        if (g_strcmp0(place, "front") == 0) {
            position = SCUI_CAMERA_FRONT;
        } else if (g_strcmp0(place, "back") == 0) {
            position = SCUI_CAMERA_BACK;
        }
        gst.structure_free(properties);
    }
    return position;
}

// A camera this user may not open is in no list: ask the files. / 使用者無權開啟的相機不會出現在任何清單裡：改問檔案。
static gboolean is_locked(char **file) {
    glob_t found;
    gboolean locked = FALSE;
    if (glob("/dev/video*", 0, NULL, &found) == 0) {
        for (size_t i = 0; i < found.gl_pathc && !locked; i++) {
            if (access(found.gl_pathv[i], R_OK | W_OK) != 0 && errno == EACCES) {
                *file = g_strdup_printf("open(%s)", found.gl_pathv[i]);
                locked = TRUE;
            }
        }
    }
    globfree(&found);
    return locked;
}

// The largest picture up to 1920x1080, by name: a range of sizes would let PipeWire take its smallest. Of two
// alike the MJPEG one, since a webcam sends large raw pictures only a few times a second.
// 1920x1080 以內的最大畫面，以確切尺寸指定：給範圍的話 PipeWire 會取最小的。相同大小時取 MJPEG,因為網路攝影機每秒只送得出幾張大的原始畫面。
static char *best_size(GObject *device) {
    void *caps = gst.device_get_caps(device);
    char *best = NULL;
    int score = 0;
    for (guint i = 0; caps != NULL && i < gst.caps_get_size(caps); i++) {
        void *structure = gst.caps_get_structure(caps, i);
        const char *name = gst.structure_get_name(structure);
        int width = 0, height = 0;
        gboolean jpeg = strcmp(name, "image/jpeg") == 0;
        if ((!jpeg && strcmp(name, "video/x-raw") != 0) ||
            !gst.structure_get_int(structure, "width", &width) ||
            !gst.structure_get_int(structure, "height", &height) || width > 1920 || height > 1080 ||
            width * height * 2 + jpeg <= score) {
            continue;
        }
        score = width * height * 2 + jpeg;
        g_free(best);
        best = g_strdup_printf("%s,width=(int)%d,height=(int)%d", name, width, height);
    }
    if (caps != NULL) {
        gst.mini_object_unref(caps);
    }
    return best;
}

// The element of the camera on the wanted side, else of the first; NULL after the answer was sent.
// 所要那一面的相機的 element,沒有時取第一個；已送出回答時為 NULL。
static GObject *find_camera(scui_camera *camera, char **name, int *position, char **size) {
    GObject *monitor = gst.device_monitor_new();
    gst.device_monitor_add_filter(monitor, "Video/Source", NULL);
    GList *devices = gst.device_monitor_get_devices(monitor);
    GObject *chosen = NULL, *element = NULL;
    for (GList *item = devices; item != NULL; item = item->next) {
        int side = position_of(item->data);
        if (chosen == NULL || (side == camera->position && *position != side)) {
            chosen = item->data;
            *position = side;
        }
    }
    if (chosen != NULL) {
        *name = gst.device_get_display_name(chosen);
        *size = best_size(chosen);
        element = gst.device_create_element(chosen, "camera");
        if (element == NULL) {
            emit(camera, SCUI_CAMERA_FAILED, NULL, "gst_device_create_element", *name);
        }
    } else {
        char *file = NULL;
        if (is_locked(&file)) {
            emit(camera, SCUI_CAMERA_DENIED, NULL, file, strerror(EACCES));
        } else {
            emit(camera, SCUI_CAMERA_UNAVAILABLE, NULL, "GstDeviceMonitor(Video/Source)", "0 devices");
        }
        g_free(file);
    }
    g_list_free_full(devices, (GDestroyNotify)gst.object_unref);
    gst.object_unref(monitor);
    return element;
}

// TRUE when the pipeline has ended, after saying why. / pipeline 已結束時為 TRUE,並已說明原因。
static gboolean has_ended(scui_camera *camera, GObject *bus) {
    void *message = gst.bus_pop_filtered(bus, MESSAGE_ERROR);
    if (message != NULL) {
        GError *error = NULL;
        char *details = NULL;
        gst.message_parse_error(message, &error, &details);
        char *answer = g_strdup_printf("%s %s", error->message, details != NULL ? details : "");
        gboolean refused = strstr(answer, "ermission denied") != NULL;
        emit(camera, refused ? SCUI_CAMERA_DENIED : SCUI_CAMERA_FAILED, NULL, "GStreamer", answer);
        g_free(answer);
        g_free(details);
        g_error_free(error);
    } else if ((message = gst.bus_pop_filtered(bus, MESSAGE_EOS)) != NULL) {
        emit(camera, SCUI_CAMERA_FAILED, NULL, "GStreamer", "the camera stopped sending");
    } else {
        return FALSE;
    }
    gst.mini_object_unref(message);
    return TRUE;
}

static void send_frame(scui_camera *camera, void *sample, const char *name, int position,
                       guint8 **pixels, gsize *room) {
    void *structure = gst.caps_get_structure(gst.sample_get_caps(sample), 0);
    void *buffer = gst.sample_get_buffer(sample);
    int width = 0, height = 0;
    gst.structure_get_int(structure, "width", &width);
    gst.structure_get_int(structure, "height", &height);
    gsize size = (gsize)width * (gsize)height * 4;
    if (size == 0 || gst.buffer_get_size(buffer) < size ||
        !g_atomic_int_compare_and_exchange(&camera->busy, 0, 1)) {
        return;
    }
    if (*room < size) {
        *pixels = g_realloc(*pixels, size);
        *room = size;
    }
    gst.buffer_extract(buffer, 0, *pixels, size);
    gboolean mirror = camera->mirror >= 0 ? camera->mirror : position == SCUI_CAMERA_FRONT;
    for (int y = 0; y < height; y++) {
        guint8 *row = *pixels + (gsize)y * (gsize)width * 4;
        for (int x = 0; x < width; x++) {
            row[x * 4 + 3] = 255; // BGRx: the fourth byte says nothing / BGRx:第四個位元組沒有意義
        }
        for (int x = 0; mirror && x < width / 2; x++) {
            guint32 left, right;
            memcpy(&left, row + x * 4, 4);
            memcpy(&right, row + (width - 1 - x) * 4, 4);
            memcpy(row + x * 4, &right, 4);
            memcpy(row + (width - 1 - x) * 4, &left, 4);
        }
    }
    scui_camera_frame frame = {name, position, mirror, width, height, *pixels};
    emit(camera, SCUI_CAMERA_FRAME, &frame, "GStreamer", "a frame");
}

static void run_pipeline(scui_camera *camera, GObject *source, const char *name, int position,
                         const char *wanted) {
    GError *error = NULL;
    GObject *pipeline = gst.parse_launch(
        "capsfilter name=size ! decodebin ! videoconvert ! video/x-raw,format=BGRx ! "
        "appsink name=out sync=false max-buffers=1 drop=true",
        &error);
    if (pipeline == NULL) {
        emit(camera, SCUI_CAMERA_FAILED, NULL, "gst_parse_launch", error->message);
        g_clear_error(&error);
        gst.object_unref(source);
        return;
    }
    g_clear_error(&error); // set for a missing decoder too, which may not be needed / 缺少解碼器時也會設定，而它未必用得到
    // The portal does not list sizes: the camera's own first choice. / portal 不列出尺寸：由相機自己的第一選擇決定。
    void *caps = gst.caps_from_string(wanted != NULL ? wanted : "video/x-raw;image/jpeg");
    GObject *size = gst.bin_get_by_name(pipeline, "size");
    GObject *out = gst.bin_get_by_name(pipeline, "out");
    GObject *bus = gst.element_get_bus(pipeline);
    guint8 *pixels = NULL;
    gsize room = 0;
    g_object_set(size, "caps", caps, NULL);
    gst.mini_object_unref(caps);
    if (!gst.bin_add(pipeline, source) || !gst.element_link(source, size) ||
        gst.element_set_state(pipeline, STATE_PLAYING) == STATE_CHANGE_FAILURE) {
        if (!has_ended(camera, bus)) {
            emit(camera, SCUI_CAMERA_FAILED, NULL, "gst_element_set_state(PLAYING)", "GST_STATE_CHANGE_FAILURE");
        }
    } else {
        gint64 last = g_get_monotonic_time();
        while (!is_stopped(camera)) {
            void *sample = NULL;
            g_signal_emit_by_name(out, "try-pull-sample", (guint64)200 * 1000 * 1000, &sample);
            if (sample != NULL) {
                last = g_get_monotonic_time();
                send_frame(camera, sample, name, position, &pixels, &room);
                gst.mini_object_unref(sample);
            } else if (has_ended(camera, bus)) {
                break;
            } else if (g_get_monotonic_time() - last > 15 * G_USEC_PER_SEC) {
                emit(camera, SCUI_CAMERA_FAILED, NULL, "GStreamer", "no frame for 15 seconds");
                break;
            }
        }
    }
    gst.element_set_state(pipeline, STATE_NULL);
    g_free(pixels);
    gst.object_unref(bus);
    gst.object_unref(out);
    gst.object_unref(size);
    gst.object_unref(pipeline);
}

static gpointer run_camera(gpointer data) {
    scui_camera *camera = data;
    int connection = -1;
    if (scui_camera_uses_portal()) {
        connection = open_portal(camera);
        if (connection < 0) {
            end(camera);
            return NULL;
        }
    }
    wait_for_others();
    const char *missing = load_gstreamer();
    GError *error = NULL;
    if (missing != NULL) {
        const char *answer = dlerror();
        emit(camera, SCUI_CAMERA_FAILED, NULL, missing,
             answer != NULL ? answer : "not in this GStreamer");
    } else if (!gst.init_check(NULL, NULL, &error)) {
        emit(camera, SCUI_CAMERA_FAILED, NULL, "gst_init_check", error != NULL ? error->message : "false");
        g_clear_error(&error);
    } else {
        char *name = NULL, *size = NULL;
        int position = SCUI_CAMERA_ANYWHERE;
        GObject *source = NULL;
        if (connection >= 0) {
            source = gst.element_factory_make("pipewiresrc", "camera");
            if (source != NULL) {
                g_object_set(source, "fd", connection, NULL); // it closes the file / 由它關閉檔案
                name = g_strdup("the portal's camera");
                connection = -1;
            } else {
                emit(camera, SCUI_CAMERA_FAILED, NULL, "gst_element_factory_make(pipewiresrc)",
                     "NULL: gstreamer1.0-pipewire is not installed");
            }
        } else {
            source = find_camera(camera, &name, &position, &size);
        }
        if (source != NULL) {
            run_pipeline(camera, source, name, position, size);
        }
        g_free(size);
        g_free(name);
    }
    if (connection >= 0) {
        close(connection);
    }
    end(camera);
    return NULL;
}

static scui_camera *start(int position, int mirror, gboolean only_ask, scui_camera_event event,
                          void *context) {
    scui_camera *camera = g_new0(scui_camera, 1);
    camera->references = 2; // the caller's and the thread's / 呼叫者與執行緒各一
    camera->only_ask = only_ask;
    camera->position = position;
    camera->mirror = mirror;
    camera->event = event;
    camera->context = context;
    g_thread_unref(g_thread_new("scui-camera", run_camera, camera));
    return camera;
}

scui_camera *scui_camera_start(int position, int mirror, scui_camera_event event, void *context) {
    return start(position, mirror, FALSE, event, context);
}

scui_camera *scui_camera_ask(scui_camera_event event, void *context) {
    return start(SCUI_CAMERA_ANYWHERE, 0, TRUE, event, context);
}

void scui_camera_next(scui_camera *camera) { g_atomic_int_set(&camera->busy, 0); }

void scui_camera_stop(scui_camera *camera) {
    g_mutex_lock(&closing_lock);
    g_atomic_int_set(&camera->stopped, 1);
    if (!camera->ended) {
        closing++;
    }
    g_mutex_unlock(&closing_lock);
    drop(camera);
}

#else

int scui_camera_uses_portal(void) { return 0; }

scui_camera *scui_camera_start(int position, int mirror, scui_camera_event event, void *context) {
    (void)position, (void)mirror, (void)event, (void)context;
    return NULL;
}

scui_camera *scui_camera_ask(scui_camera_event event, void *context) {
    (void)event, (void)context;
    return NULL;
}

void scui_camera_next(scui_camera *camera) { (void)camera; }

void scui_camera_stop(scui_camera *camera) { (void)camera; }

#endif
