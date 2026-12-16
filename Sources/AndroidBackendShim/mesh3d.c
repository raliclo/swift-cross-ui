// A `Mesh3DScene` drawn with OpenGL ES 2.0 on an ANativeWindow, from C.
//
// Until 2026-12-17 this was Mesh3DSurfaceView.kt, a GLSurfaceView subclass of 629
// lines. Its rules are kept here one for one, because each of them was paid for:
//
// - **Draw only when asked.** GLSurfaceView's RENDERMODE_WHEN_DIRTY: a frame is drawn
//   on request, when a window arrives and when its size changes, never on a loop of
//   its own. P72's acceptance test is a frame count that stops when the app's clock
//   stops; a self-driving renderer is exactly what it exists to detect.
// - **No matrix arithmetic here.** The MVP and normal matrices arrive multiplied, from
//   `Mesh3DMatrix4` in SwiftCrossUI, the code the Metal renderer uses.
// - **The shader is the Metal one, transliterated**: Lambert against one directional
//   light plus a fixed 0.25 ambient.
// - **Per mesh, the Metal choices**: indexed triangles, or lines and points from the
//   vertex array, never lit; `depthTested == false` always passes and writes no depth;
//   opaque meshes first, then the translucent ones blended without depth writes.
// - **32-bit indices** when the context has them (GLES 3, or OES_element_index_uint);
//   otherwise triangles past index 65,535 are refused with one warning, never truncated.
// - **A depth buffer is asked for** (RGBA 8888, depth 16), as setEGLConfigChooser(8, 8,
//   8, 8, 16, 0) did: without one the far faces of a cube draw over the near ones.
// - **A dedicated thread with its own EGL context**, as GLSurfaceView's GLThread. The
//   context outlives the window: when the surface is destroyed (the activity stopped)
//   only the EGL window surface goes, and the program is reused when a new window
//   arrives -- GLSurfaceView kept its context the same way when it was not paused, and
//   nothing ever called its onPause. A lost context (EGL_CONTEXT_LOST) is rebuilt.
//
// Moved for the Android-JNI plan, route C (testapp/plan/plan-android-jni.md, section 2).
// What it saves: the per-frame Java arrays and direct buffers (the vertex array was
// copied into a new direct FloatBuffer on every geometry change, and every per-mesh
// array was copied on every frame), and the JNI crossing of every setter.
//
// 在 ANativeWindow 上以 OpenGL ES 2.0 繪製的 `Mesh3DScene`,寫在 C 裡。
//
// 2026-12-17 之前它是 Mesh3DSurfaceView.kt,一個 629 行的 GLSurfaceView 子類別。它的規則在此逐條保留，
// 因為每一條都付過代價：
//
// - **只在被要求時才畫。** 即 GLSurfaceView 的 RENDERMODE_WHEN_DIRTY:有要求時、window 到來時、尺寸改變時
//   各畫一幀，從不自己跑迴圈。P72 的驗收標準是「app 的時鐘停下時跟著停」的幀計數;它存在就是為了抓出自己在跑
//   的 renderer。
// - **此處沒有矩陣運算。** MVP 與法線矩陣由 SwiftCrossUI 的 `Mesh3DMatrix4` 乘好送來，與 Metal renderer 同一份。
// - **著色器是 Metal 那一份的音譯**:一盞方向光的 Lambert 加固定 0.25 環境光。
// - **逐 mesh 的選擇與 Metal 相同**:帶索引的三角形，或依頂點陣列畫的線與點、永不打光;`depthTested == false`
//   一律通過且不寫深度；先畫不透明的，再畫半透明的、混色且不寫深度。
// - **32 位元索引**:context 有支援時(GLES 3 或 OES_element_index_uint)使用；否則索引超過 65,535 的三角形
//   拒畫並警告一次，絕不截斷。
// - **要求深度緩衝區**(RGBA 8888、深度 16),與 setEGLConfigChooser(8, 8, 8, 8, 16, 0) 相同：少了它，立方體
//   的遠側面會蓋過近側面。
// - **專用執行緒、自己的 EGL context**,如同 GLSurfaceView 的 GLThread。context 比 window 活得久:surface
//   被銷毀(activity 停止)時只拿掉 EGL window surface,新 window 到來時沿用 program——GLSurfaceView 在未
//   pause 時也這樣保留 context,而從來沒有人呼叫它的 onPause。context 遺失(EGL_CONTEXT_LOST)時重建。
//
// 依 Android-JNI 計畫的路線 C 移過來(testapp/plan/plan-android-jni.md 第 2 節)。省下的是：每次幾何改變都要
// 複製到新的 direct FloatBuffer 的頂點陣列、每幀都要複製的逐 mesh 陣列，以及每個 setter 的 JNI 往返。

#include "mesh3d.h"

#include <EGL/egl.h>
#include <GLES2/gl2.h>
#include <android/log.h>
#include <android/native_window.h>
#include <android/native_window_jni.h>
#include <jni.h>
#include <pthread.h>
#include <stdbool.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <time.h>
#include <errno.h>

#define TAG "SwiftCrossUI"

static const char *VERTEX_SHADER =
    "uniform mat4 uMvp;\n"
    "uniform mat4 uNormal;\n"
    "uniform float uPointSize;\n"
    "attribute vec3 aPosition;\n"
    "attribute vec3 aNormal;\n"
    "attribute vec3 aColour;\n"
    "varying vec3 vNormal;\n"
    "varying vec3 vColour;\n"
    "void main() {\n"
    "    gl_Position = uMvp * vec4(aPosition, 1.0);\n"
    // Read by the rasteriser for GL_POINTS only, as Metal's [[point_size]] is.
    // 只有 GL_POINTS 會讀它，與 Metal 的 [[point_size]] 相同。
    "    gl_PointSize = uPointSize;\n"
    "    vNormal = (uNormal * vec4(aNormal, 0.0)).xyz;\n"
    "    vColour = aColour;\n"
    "}\n";

static const char *FRAGMENT_SHADER =
    "precision mediump float;\n"
    "uniform vec3 uLight;\n"
    "uniform float uLit;\n"
    "uniform float uOpacity;\n"
    "varying vec3 vNormal;\n"
    "varying vec3 vColour;\n"
    "void main() {\n"
    "    if (uLit < 0.5) {\n"
    "        gl_FragColor = vec4(vColour, uOpacity);\n"
    "        return;\n"
    "    }\n"
    "    vec3 n = normalize(vNormal);\n"
    "    vec3 l = normalize(-uLight);\n"
    "    float lambert = max(dot(n, l), 0.0);\n"
    "    gl_FragColor = vec4(vColour * (0.25 + 0.75 * lambert), uOpacity);\n"
    "}\n";

/// Geometry owned by whoever holds the pointer; handed from the setter to the
/// render thread whole, so a million vertices are not copied on every frame.
/// 幾何資料歸持有指標者所有;由 setter 整份交給算繪執行緒，百萬個頂點不必每幀複製。
typedef struct geometry {
    float *vertices;
    size_t vertex_float_count;
    int32_t *indices;
    size_t index_count;
    int32_t *modes, *starts, *counts, *flags;
    float *point_sizes;
    size_t mesh_count;
} geometry;

struct scui_mesh3d {
    pthread_mutex_t lock;
    pthread_cond_t cond;
    pthread_t thread;
    scui_mesh3d_frame_fn on_frame;
    void *context;

    // Requests, under `lock`. / 要求，受 `lock` 保護。
    bool exiting;
    ANativeWindow *pending_window;  // a new window for the render thread to take
    bool release_window;            // the surface is going: let go of the current one
    bool window_released;           // the render thread's answer to release_window
    int32_t width, height;          // from surfaceChanged, as GLSurfaceView used them
    bool render_requested;
    bool measure;

    geometry *pending_geometry;     // set by the setter, taken by the render thread
    float *mvps, *normals;
    size_t matrix_count;
    float light[3];
    float background[4];

    bool capture_requested;
    bool capture_done;
    uint8_t *captured;
    int32_t captured_width, captured_height;

    scui_mesh3d_report latest;

    // Render thread only. / 僅限算繪執行緒。
    EGLDisplay display;
    EGLConfig config;
    EGLContext egl_context;
    EGLSurface surface;
    ANativeWindow *window;
    GLuint program;
    GLint a_position, a_normal, a_colour;
    GLint u_mvp, u_normal, u_light, u_point_size, u_lit, u_opacity;
    bool uint32_indices;
    bool refused_wide_indices;
    geometry *current;
    uint16_t *short_indices;        // only when the context has no 32-bit indices
    bool short_indices_valid;
    char renderer_name[256];
    int32_t frame_count;
};

static void free_geometry(geometry *g) {
    if (!g) return;
    free(g->vertices);
    free(g->indices);
    free(g->modes);
    free(g->starts);
    free(g->counts);
    free(g->flags);
    free(g->point_sizes);
    free(g);
}

static void *copy_of(const void *source, size_t bytes) {
    if (!source || bytes == 0) return NULL;
    void *copy = malloc(bytes);
    if (copy) memcpy(copy, source, bytes);
    return copy;
}

static int64_t now_nanos(void) {
    struct timespec ts;
    clock_gettime(CLOCK_MONOTONIC, &ts);
    return (int64_t)ts.tv_sec * 1000000000LL + ts.tv_nsec;
}

// ---------------------------------------------------------------- GL program

static GLuint compile(GLenum type, const char *source) {
    GLuint shader = glCreateShader(type);
    glShaderSource(shader, 1, &source, NULL);
    glCompileShader(shader);
    GLint status = 0;
    glGetShaderiv(shader, GL_COMPILE_STATUS, &status);
    if (!status) {
        char log[1024] = {0};
        glGetShaderInfoLog(shader, sizeof log, NULL, log);
        __android_log_print(ANDROID_LOG_ERROR, TAG, "Mesh3D shader compile failed: %s", log);
        glDeleteShader(shader);
        return 0;
    }
    return shader;
}

// Logged rather than swallowed: a zero program draws nothing, and "nothing drew" is
// indistinguishable from "the scene was empty" on a screen.
// 記錄下來而不是吞掉：為零的 program 什麼都不畫，而「什麼都沒畫」在螢幕上與「場景是空的」無法區分。
static GLuint build_program(void) {
    GLuint vertex = compile(GL_VERTEX_SHADER, VERTEX_SHADER);
    GLuint fragment = compile(GL_FRAGMENT_SHADER, FRAGMENT_SHADER);
    if (!vertex || !fragment) {
        if (vertex) glDeleteShader(vertex);
        if (fragment) glDeleteShader(fragment);
        return 0;
    }
    GLuint program = glCreateProgram();
    glAttachShader(program, vertex);
    glAttachShader(program, fragment);
    glLinkProgram(program);
    glDeleteShader(vertex);
    glDeleteShader(fragment);
    GLint status = 0;
    glGetProgramiv(program, GL_LINK_STATUS, &status);
    if (!status) {
        char log[1024] = {0};
        glGetProgramInfoLog(program, sizeof log, NULL, log);
        __android_log_print(ANDROID_LOG_ERROR, TAG, "Mesh3D program link failed: %s", log);
        glDeleteProgram(program);
        return 0;
    }
    return program;
}

static bool has_extension(const char *extensions, const char *name) {
    if (!extensions) return false;
    size_t length = strlen(name);
    const char *at = extensions;
    while ((at = strstr(at, name)) != NULL) {
        bool starts = at == extensions || at[-1] == ' ';
        bool ends = at[length] == ' ' || at[length] == '\0';
        if (starts && ends) return true;
        at += length;
    }
    return false;
}

/// What GLSurfaceView's onSurfaceCreated did, run once per EGL context.
/// GLSurfaceView 的 onSurfaceCreated 所做的事，每個 EGL context 一次。
static void context_created(scui_mesh3d *m) {
    m->program = build_program();
    m->a_position = glGetAttribLocation(m->program, "aPosition");
    m->a_normal = glGetAttribLocation(m->program, "aNormal");
    m->a_colour = glGetAttribLocation(m->program, "aColour");
    m->u_mvp = glGetUniformLocation(m->program, "uMvp");
    m->u_normal = glGetUniformLocation(m->program, "uNormal");
    m->u_light = glGetUniformLocation(m->program, "uLight");
    m->u_point_size = glGetUniformLocation(m->program, "uPointSize");
    m->u_lit = glGetUniformLocation(m->program, "uLit");
    m->u_opacity = glGetUniformLocation(m->program, "uOpacity");
    glEnable(GL_DEPTH_TEST);
    const char *version = (const char *)glGetString(GL_VERSION);
    const char *extensions = (const char *)glGetString(GL_EXTENSIONS);
    const char *renderer = (const char *)glGetString(GL_RENDERER);
    m->uint32_indices = (version && strncmp(version, "OpenGL ES 3", 11) == 0)
        || has_extension(extensions, "GL_OES_element_index_uint");
    // The same string the Kotlin renderer reported, "<GL_RENDERER> / <GL_VERSION>": P72's
    // action-file coordinates depend on how many lines it wraps to.
    // 與 Kotlin renderer 回報的字串相同:P72 動作檔的座標取決於它折成幾行。
    snprintf(m->renderer_name, sizeof m->renderer_name, "%s / %s",
             renderer ? renderer : "", version ? version : "");
    m->short_indices_valid = false;
}

// ---------------------------------------------------------------- EGL

static bool choose_config(scui_mesh3d *m) {
    const EGLint attributes[] = {
        EGL_RENDERABLE_TYPE, EGL_OPENGL_ES2_BIT,
        EGL_SURFACE_TYPE, EGL_WINDOW_BIT,
        EGL_RED_SIZE, 8, EGL_GREEN_SIZE, 8, EGL_BLUE_SIZE, 8, EGL_ALPHA_SIZE, 8,
        EGL_DEPTH_SIZE, 16, EGL_STENCIL_SIZE, 0,
        EGL_NONE,
    };
    EGLint count = 0;
    if (!eglChooseConfig(m->display, attributes, NULL, 0, &count) || count <= 0) return false;
    EGLConfig *configs = calloc((size_t)count, sizeof *configs);
    if (!configs) return false;
    eglChooseConfig(m->display, attributes, configs, count, &count);
    // As GLSurfaceView's ComponentSizeChooser: the first config whose colour sizes are
    // exactly 8888 and whose depth and stencil are at least what was asked. EGL sorts
    // larger colour buffers first, so the first match is not always the first config.
    // 與 GLSurfaceView 的 ComponentSizeChooser 相同：第一個顏色恰為 8888、深度與 stencil 不少於要求的
    // config。EGL 把顏色較大的排在前面，所以第一個相符的不一定是第一個 config。
    bool found = false;
    for (EGLint i = 0; i < count && !found; i++) {
        EGLint r, g, b, a, d, s;
        eglGetConfigAttrib(m->display, configs[i], EGL_RED_SIZE, &r);
        eglGetConfigAttrib(m->display, configs[i], EGL_GREEN_SIZE, &g);
        eglGetConfigAttrib(m->display, configs[i], EGL_BLUE_SIZE, &b);
        eglGetConfigAttrib(m->display, configs[i], EGL_ALPHA_SIZE, &a);
        eglGetConfigAttrib(m->display, configs[i], EGL_DEPTH_SIZE, &d);
        eglGetConfigAttrib(m->display, configs[i], EGL_STENCIL_SIZE, &s);
        if (r == 8 && g == 8 && b == 8 && a == 8 && d >= 16 && s >= 0) {
            m->config = configs[i];
            found = true;
        }
    }
    free(configs);
    return found;
}

static bool ensure_context(scui_mesh3d *m) {
    if (m->egl_context != EGL_NO_CONTEXT) return true;
    if (m->display == EGL_NO_DISPLAY) {
        EGLDisplay display = eglGetDisplay(EGL_DEFAULT_DISPLAY);
        if (display == EGL_NO_DISPLAY || !eglInitialize(display, NULL, NULL)) {
            __android_log_print(ANDROID_LOG_ERROR, TAG,
                                "Mesh3D: eglInitialize failed (0x%x)", eglGetError());
            return false;
        }
        m->display = display;
        if (!choose_config(m)) {
            __android_log_print(ANDROID_LOG_ERROR, TAG,
                                "Mesh3D: no EGL config with RGBA 8888 and a 16-bit depth buffer");
            eglTerminate(m->display);
            m->display = EGL_NO_DISPLAY;
            return false;
        }
    }
    const EGLint attributes[] = {EGL_CONTEXT_CLIENT_VERSION, 2, EGL_NONE};
    m->egl_context = eglCreateContext(m->display, m->config, EGL_NO_CONTEXT, attributes);
    if (m->egl_context == EGL_NO_CONTEXT) {
        __android_log_print(ANDROID_LOG_ERROR, TAG,
                            "Mesh3D: eglCreateContext failed (0x%x)", eglGetError());
        return false;
    }
    m->program = 0;
    return true;
}

static void destroy_surface(scui_mesh3d *m) {
    if (m->surface != EGL_NO_SURFACE) {
        eglMakeCurrent(m->display, EGL_NO_SURFACE, EGL_NO_SURFACE, EGL_NO_CONTEXT);
        eglDestroySurface(m->display, m->surface);
        m->surface = EGL_NO_SURFACE;
    }
}

static void destroy_context(scui_mesh3d *m) {
    destroy_surface(m);
    if (m->egl_context != EGL_NO_CONTEXT) {
        eglMakeCurrent(m->display, EGL_NO_SURFACE, EGL_NO_SURFACE, EGL_NO_CONTEXT);
        eglDestroyContext(m->display, m->egl_context);
        m->egl_context = EGL_NO_CONTEXT;
    }
    m->program = 0;
}

/// A window surface current on this thread, or false. 本執行緒上已 current 的 window surface,否則 false。
static bool ensure_surface(scui_mesh3d *m) {
    if (!m->window) return false;
    if (!ensure_context(m)) return false;
    if (m->surface == EGL_NO_SURFACE) {
        EGLint format = 0;
        eglGetConfigAttrib(m->display, m->config, EGL_NATIVE_VISUAL_ID, &format);
        ANativeWindow_setBuffersGeometry(m->window, 0, 0, format);
        m->surface = eglCreateWindowSurface(m->display, m->config, m->window, NULL);
        if (m->surface == EGL_NO_SURFACE) {
            __android_log_print(ANDROID_LOG_ERROR, TAG,
                                "Mesh3D: eglCreateWindowSurface failed (0x%x)", eglGetError());
            return false;
        }
    }
    if (!eglMakeCurrent(m->display, m->surface, m->surface, m->egl_context)) {
        EGLint error = eglGetError();
        __android_log_print(ANDROID_LOG_WARN, TAG, "Mesh3D: eglMakeCurrent failed (0x%x)", error);
        if (error == EGL_CONTEXT_LOST) destroy_context(m);
        else destroy_surface(m);
        return false;
    }
    if (m->program == 0) context_created(m);
    return true;
}

// ---------------------------------------------------------------- drawing

static void bind(GLint attribute, const float *vertices, int offset_in_floats) {
    if (attribute < 0) return;
    glVertexAttribPointer((GLuint)attribute, 3, GL_FLOAT, GL_FALSE, 9 * sizeof(float),
                          vertices + offset_in_floats);
    glEnableVertexAttribArray((GLuint)attribute);
}

/// RGBA, top row first: OpenGL reads bottom-up and WidgetSnapshot is top-down.
/// RGBA、第一列在最上:OpenGL 由下而上讀，WidgetSnapshot 由上而下。
static uint8_t *read_pixels(int32_t width, int32_t height) {
    if (width <= 0 || height <= 0) return NULL;
    size_t row = (size_t)width * 4;
    uint8_t *bottom_up = malloc(row * (size_t)height);
    uint8_t *top_down = malloc(row * (size_t)height);
    if (!bottom_up || !top_down) {
        free(bottom_up);
        free(top_down);
        return NULL;
    }
    glPixelStorei(GL_PACK_ALIGNMENT, 4);
    glReadPixels(0, 0, width, height, GL_RGBA, GL_UNSIGNED_BYTE, bottom_up);
    for (int32_t y = 0; y < height; y++) {
        memcpy(top_down + (size_t)y * row, bottom_up + (size_t)(height - 1 - y) * row, row);
    }
    free(bottom_up);
    return top_down;
}

/// One frame, what GLSurfaceView's onDrawFrame did, then the swap.
/// 一幀，即 GLSurfaceView 的 onDrawFrame 所做的事，之後 swap。
static void draw_frame(scui_mesh3d *m) {
    // Taken under the lock: new geometry whole, the small per-frame values copied.
    // 在鎖內取得：新的幾何整份接手，每幀的小數值則複製。
    pthread_mutex_lock(&m->lock);
    bool measuring = m->measure;
    int32_t width = m->width, height = m->height;
    geometry *incoming = m->pending_geometry;
    m->pending_geometry = NULL;
    size_t matrix_count = m->matrix_count;
    float *mvps = copy_of(m->mvps, matrix_count * 16 * sizeof(float));
    float *normals = copy_of(m->normals, matrix_count * 16 * sizeof(float));
    float light[3], background[4];
    memcpy(light, m->light, sizeof light);
    memcpy(background, m->background, sizeof background);
    bool capturing = m->capture_requested;
    m->capture_requested = false;
    pthread_mutex_unlock(&m->lock);

    int64_t started = measuring ? now_nanos() : 0;

    if (incoming) {
        free_geometry(m->current);
        m->current = incoming;
        m->short_indices_valid = false;
    }
    geometry *g = m->current;
    const void *index_data = NULL;
    GLenum index_type = GL_UNSIGNED_INT;
    if (g && g->index_count > 0) {
        if (m->uint32_indices) {
            index_data = g->indices;
        } else {
            if (!m->short_indices_valid) {
                free(m->short_indices);
                m->short_indices = NULL;
                bool narrow = true;
                for (size_t i = 0; i < g->index_count; i++) {
                    if (g->indices[i] < 0 || g->indices[i] > 0xFFFF) { narrow = false; break; }
                }
                if (narrow) {
                    m->short_indices = malloc(g->index_count * sizeof(uint16_t));
                    if (m->short_indices) {
                        for (size_t i = 0; i < g->index_count; i++) {
                            m->short_indices[i] = (uint16_t)g->indices[i];
                        }
                    }
                } else if (!m->refused_wide_indices) {
                    m->refused_wide_indices = true;
                    __android_log_write(ANDROID_LOG_WARN, TAG,
                        "render warning (the app keeps running; lines and points are still "
                        "drawn): this GLES context has no OES_element_index_uint and the "
                        "scene's triangles use indices past 65,535, so they are not drawn "
                        "rather than drawn wrong. What to change: a GLES 3 device, or "
                        "fewer than 65,536 vertices before the last triangle mesh.");
                }
                m->short_indices_valid = true;
            }
            index_data = m->short_indices;
            index_type = GL_UNSIGNED_SHORT;
        }
    }

    glViewport(0, 0, width, height);
    glClearColor(background[0], background[1], background[2], background[3]);
    // Depth writes back on before the clear: glClear honours glDepthMask, and an overlay
    // drawn last in the previous frame left it off, which would keep that frame's depth.
    // 清除前先把深度寫入打開:glClear 會遵守 glDepthMask,而上一幀最後畫的覆蓋層把它關掉了。
    glDepthMask(GL_TRUE);
    glDepthFunc(GL_LESS);
    glClear(GL_COLOR_BUFFER_BIT | GL_DEPTH_BUFFER_BIT);

    if (m->program != 0 && g && g->vertices) {
        glUseProgram(m->program);
        glUniform3f(m->u_light, light[0], light[1], light[2]);
        bind(m->a_position, g->vertices, 0);
        bind(m->a_normal, g->vertices, 3);
        bind(m->a_colour, g->vertices, 6);

        // Opaque meshes first, in scene order; then the translucent ones (flags bits 8-15
        // hold 255 x transparency), blended over them with no depth writes. See Mesh3D.opacity.
        // 先畫不透明的 mesh、依場景順序；再畫半透明的(flags 第 8-15 位存 255 x 透明度),混色且不寫深度。
        glBlendFuncSeparate(GL_SRC_ALPHA, GL_ONE_MINUS_SRC_ALPHA, GL_ONE, GL_ONE_MINUS_SRC_ALPHA);
        for (int pass = 0; pass < 2; pass++) {
            if (pass == 1) glEnable(GL_BLEND);
            for (size_t i = 0; i < g->mesh_count; i++) {
                if (i >= matrix_count || !mvps || !normals) break;
                int32_t count = g->counts[i];
                if (count <= 0) continue;
                int32_t flags = g->flags[i];
                int32_t transparency = (flags >> 8) & 255;
                if ((transparency != 0) != (pass == 1)) continue;
                glUniform1f(m->u_opacity, 1.0f - (float)transparency / 255.0f);
                glUniformMatrix4fv(m->u_mvp, 1, GL_FALSE, mvps + i * 16);
                glUniformMatrix4fv(m->u_normal, 1, GL_FALSE, normals + i * 16);
                glUniform1f(m->u_point_size, g->point_sizes[i]);
                glUniform1f(m->u_lit, (flags & 1) ? 1.0f : 0.0f);
                if (flags & 2) {
                    glDepthFunc(GL_LESS);
                    glDepthMask(pass == 0 ? GL_TRUE : GL_FALSE);
                } else {
                    glDepthFunc(GL_ALWAYS);
                    glDepthMask(GL_FALSE);
                }
                int32_t start = g->starts[i];
                switch (g->modes[i]) {
                    case 0:
                        if (index_data) {
                            size_t size = index_type == GL_UNSIGNED_INT ? 4 : 2;
                            glDrawElements(GL_TRIANGLES, count, index_type,
                                           (const uint8_t *)index_data + (size_t)start * size);
                        }
                        break;
                    case 1: glDrawArrays(GL_LINES, start, count); break;
                    case 2: glDrawArrays(GL_POINTS, start, count); break;
                    default: break;
                }
            }
        }
        glDisable(GL_BLEND);
        glDepthMask(GL_TRUE);
        glDepthFunc(GL_LESS);
        if (m->a_position >= 0) glDisableVertexAttribArray((GLuint)m->a_position);
        if (m->a_normal >= 0) glDisableVertexAttribArray((GLuint)m->a_normal);
        if (m->a_colour >= 0) glDisableVertexAttribArray((GLuint)m->a_colour);
    }
    free(mvps);
    free(normals);

    // Before on_frame, so the report carries this frame's figure, not the previous one's.
    // 在 on_frame 之前，好讓回報帶的是這一幀的數字，而不是上一幀的。
    int64_t micros = -1;
    if (measuring) {
        glFinish();
        micros = (now_nanos() - started) / 1000;
    }
    m->frame_count += 1;
    scui_mesh3d_report report;
    memcpy(report.renderer, m->renderer_name, sizeof report.renderer);
    report.drawable_width = width;
    report.drawable_height = height;
    report.frame_count = m->frame_count;
    report.render_micros = micros;
    pthread_mutex_lock(&m->lock);
    m->latest = report;
    pthread_mutex_unlock(&m->lock);
    if (m->on_frame) m->on_frame(m->context, &report);

    if (capturing) {
        uint8_t *pixels = read_pixels(width, height);
        pthread_mutex_lock(&m->lock);
        free(m->captured);
        m->captured = pixels;
        m->captured_width = width;
        m->captured_height = height;
        m->capture_done = true;
        pthread_cond_broadcast(&m->cond);
        pthread_mutex_unlock(&m->lock);
    }

    if (!eglSwapBuffers(m->display, m->surface)) {
        EGLint error = eglGetError();
        __android_log_print(ANDROID_LOG_WARN, TAG, "Mesh3D: eglSwapBuffers failed (0x%x)", error);
        // A lost context is rebuilt on the next frame; a bad surface waits for a new window.
        // context 遺失時下一幀重建;surface 壞掉時等新的 window。
        if (error == EGL_CONTEXT_LOST) destroy_context(m);
        else destroy_surface(m);
    }
}

static void *render_thread(void *argument) {
    scui_mesh3d *m = argument;
    pthread_setname_np(pthread_self(), "Mesh3D GL");
    pthread_mutex_lock(&m->lock);
    for (;;) {
        if (m->release_window) {
            m->release_window = false;
            pthread_mutex_unlock(&m->lock);
            destroy_surface(m);
            if (m->window) {
                ANativeWindow_release(m->window);
                m->window = NULL;
            }
            pthread_mutex_lock(&m->lock);
            m->window_released = true;
            pthread_cond_broadcast(&m->cond);
            continue;
        }
        if (m->exiting) break;
        if (m->pending_window) {
            ANativeWindow *window = m->pending_window;
            m->pending_window = NULL;
            pthread_mutex_unlock(&m->lock);
            destroy_surface(m);
            if (m->window) ANativeWindow_release(m->window);
            m->window = window;
            pthread_mutex_lock(&m->lock);
            // A new window is drawn once, as GLSurfaceView drew after onSurfaceCreated.
            // 新的 window 畫一次，如同 GLSurfaceView 在 onSurfaceCreated 之後所做。
            m->render_requested = true;
            continue;
        }
        bool ready = m->window && m->width > 0 && m->height > 0;
        if (m->render_requested && ready) {
            m->render_requested = false;
            pthread_mutex_unlock(&m->lock);
            bool drawn = ensure_surface(m);
            if (drawn) draw_frame(m);
            pthread_mutex_lock(&m->lock);
            // No surface to draw on: a capture waiting for this frame gets nothing now.
            // 沒有可畫的 surface:等這一幀的擷取現在就得到「沒有」。
            if (!drawn && m->capture_requested) {
                m->capture_requested = false;
                m->capture_done = true;
                pthread_cond_broadcast(&m->cond);
            }
            continue;
        }
        // Nothing drawable: a pending capture cannot be answered, so say so now rather
        // than after the caller's timeout.
        // 沒有可畫的東西：待處理的擷取無法回應，現在就說，而不是等呼叫端逾時。
        if (m->capture_requested && !ready) {
            m->capture_requested = false;
            m->capture_done = true;
            pthread_cond_broadcast(&m->cond);
        }
        pthread_cond_wait(&m->cond, &m->lock);
    }
    pthread_mutex_unlock(&m->lock);

    destroy_context(m);
    if (m->window) {
        ANativeWindow_release(m->window);
        m->window = NULL;
    }
    if (m->display != EGL_NO_DISPLAY) {
        eglTerminate(m->display);
        m->display = EGL_NO_DISPLAY;
    }
    return NULL;
}

// ---------------------------------------------------------------- API

scui_mesh3d *scui_mesh3d_create(scui_mesh3d_frame_fn on_frame, void *context) {
    scui_mesh3d *m = calloc(1, sizeof *m);
    if (!m) return NULL;
    pthread_mutex_init(&m->lock, NULL);
    pthread_cond_init(&m->cond, NULL);
    m->on_frame = on_frame;
    m->context = context;
    m->light[0] = -0.4f;
    m->light[1] = -0.7f;
    m->light[2] = -0.6f;
    m->background[3] = 1.0f;
    m->latest.render_micros = -1;
    m->display = EGL_NO_DISPLAY;
    m->egl_context = EGL_NO_CONTEXT;
    m->surface = EGL_NO_SURFACE;
    if (pthread_create(&m->thread, NULL, render_thread, m) != 0) {
        __android_log_write(ANDROID_LOG_ERROR, TAG, "Mesh3D: could not start the render thread");
        pthread_cond_destroy(&m->cond);
        pthread_mutex_destroy(&m->lock);
        free(m);
        return NULL;
    }
    return m;
}

void scui_mesh3d_destroy(scui_mesh3d *m) {
    if (!m) return;
    pthread_mutex_lock(&m->lock);
    m->exiting = true;
    pthread_cond_broadcast(&m->cond);
    pthread_mutex_unlock(&m->lock);
    pthread_join(m->thread, NULL);
    if (m->pending_window) ANativeWindow_release(m->pending_window);
    free_geometry(m->pending_geometry);
    free_geometry(m->current);
    free(m->short_indices);
    free(m->mvps);
    free(m->normals);
    free(m->captured);
    pthread_cond_destroy(&m->cond);
    pthread_mutex_destroy(&m->lock);
    free(m);
}

int scui_mesh3d_surface_created(scui_mesh3d *m, void *env, void *surface) {
    if (!m || !env || !surface) return -1;
    ANativeWindow *window = ANativeWindow_fromSurface((JNIEnv *)env, (jobject)surface);
    if (!window) {
        __android_log_write(ANDROID_LOG_ERROR, TAG, "Mesh3D: ANativeWindow_fromSurface returned NULL");
        return -1;
    }
    pthread_mutex_lock(&m->lock);
    if (m->pending_window) ANativeWindow_release(m->pending_window);
    m->pending_window = window;
    pthread_cond_broadcast(&m->cond);
    pthread_mutex_unlock(&m->lock);
    return 0;
}

void scui_mesh3d_surface_changed(scui_mesh3d *m, int32_t width, int32_t height) {
    if (!m) return;
    pthread_mutex_lock(&m->lock);
    m->width = width;
    m->height = height;
    // GLSurfaceView drew after every size change, WHEN_DIRTY or not.
    // GLSurfaceView 每次尺寸改變後都會畫，不論是否 WHEN_DIRTY。
    m->render_requested = true;
    pthread_cond_broadcast(&m->cond);
    pthread_mutex_unlock(&m->lock);
}

void scui_mesh3d_surface_destroyed(scui_mesh3d *m) {
    if (!m) return;
    pthread_mutex_lock(&m->lock);
    if (m->pending_window) {
        ANativeWindow_release(m->pending_window);
        m->pending_window = NULL;
    }
    m->release_window = true;
    m->window_released = false;
    m->width = 0;
    m->height = 0;
    pthread_cond_broadcast(&m->cond);
    // The surface is invalid once surfaceDestroyed returns, so wait for the render
    // thread to let go of it, as GLSurfaceView's surfaceDestroyed does.
    // surfaceDestroyed 返回後 surface 即失效，所以等算繪執行緒放開它，與 GLSurfaceView 的 surfaceDestroyed 相同。
    while (!m->window_released && !m->exiting) pthread_cond_wait(&m->cond, &m->lock);
    pthread_mutex_unlock(&m->lock);
}

void scui_mesh3d_set_geometry(
    scui_mesh3d *m,
    const float *vertices, size_t vertex_float_count,
    const int32_t *indices, size_t index_count,
    const int32_t *modes, const int32_t *starts, const int32_t *counts,
    const float *point_sizes, const int32_t *flags, size_t mesh_count
) {
    if (!m) return;
    geometry *g = calloc(1, sizeof *g);
    if (!g) return;
    g->vertices = copy_of(vertices, vertex_float_count * sizeof(float));
    g->vertex_float_count = g->vertices ? vertex_float_count : 0;
    g->indices = copy_of(indices, index_count * sizeof(int32_t));
    g->index_count = g->indices ? index_count : 0;
    g->modes = copy_of(modes, mesh_count * sizeof(int32_t));
    g->starts = copy_of(starts, mesh_count * sizeof(int32_t));
    g->counts = copy_of(counts, mesh_count * sizeof(int32_t));
    g->flags = copy_of(flags, mesh_count * sizeof(int32_t));
    g->point_sizes = copy_of(point_sizes, mesh_count * sizeof(float));
    bool complete = g->modes && g->starts && g->counts && g->flags && g->point_sizes;
    g->mesh_count = complete ? mesh_count : 0;
    pthread_mutex_lock(&m->lock);
    free_geometry(m->pending_geometry);
    m->pending_geometry = g;
    pthread_mutex_unlock(&m->lock);
}

void scui_mesh3d_set_matrices(
    scui_mesh3d *m, const float *mvps, const float *normals, size_t mesh_count
) {
    if (!m) return;
    float *new_mvps = copy_of(mvps, mesh_count * 16 * sizeof(float));
    float *new_normals = copy_of(normals, mesh_count * 16 * sizeof(float));
    pthread_mutex_lock(&m->lock);
    free(m->mvps);
    free(m->normals);
    m->mvps = new_mvps;
    m->normals = new_normals;
    m->matrix_count = (new_mvps && new_normals) ? mesh_count : 0;
    pthread_mutex_unlock(&m->lock);
}

void scui_mesh3d_set_light(scui_mesh3d *m, float x, float y, float z) {
    if (!m) return;
    pthread_mutex_lock(&m->lock);
    m->light[0] = x;
    m->light[1] = y;
    m->light[2] = z;
    pthread_mutex_unlock(&m->lock);
}

void scui_mesh3d_set_background(scui_mesh3d *m, float r, float g, float b, float a) {
    if (!m) return;
    pthread_mutex_lock(&m->lock);
    m->background[0] = r;
    m->background[1] = g;
    m->background[2] = b;
    m->background[3] = a;
    pthread_mutex_unlock(&m->lock);
}

void scui_mesh3d_set_measure_render_time(scui_mesh3d *m, int on) {
    if (!m) return;
    pthread_mutex_lock(&m->lock);
    m->measure = on != 0;
    pthread_mutex_unlock(&m->lock);
}

void scui_mesh3d_request_render(scui_mesh3d *m) {
    if (!m) return;
    pthread_mutex_lock(&m->lock);
    m->render_requested = true;
    pthread_cond_broadcast(&m->cond);
    pthread_mutex_unlock(&m->lock);
}

void scui_mesh3d_latest_report(scui_mesh3d *m, scui_mesh3d_report *out) {
    if (!m || !out) return;
    pthread_mutex_lock(&m->lock);
    *out = m->latest;
    pthread_mutex_unlock(&m->lock);
}

uint8_t *scui_mesh3d_snapshot(
    scui_mesh3d *m, int32_t timeout_ms, int32_t *width, int32_t *height
) {
    if (width) *width = 0;
    if (height) *height = 0;
    if (!m) return NULL;
    struct timespec deadline;
    clock_gettime(CLOCK_REALTIME, &deadline);
    deadline.tv_sec += timeout_ms / 1000;
    deadline.tv_nsec += (long)(timeout_ms % 1000) * 1000000L;
    if (deadline.tv_nsec >= 1000000000L) {
        deadline.tv_sec += 1;
        deadline.tv_nsec -= 1000000000L;
    }
    pthread_mutex_lock(&m->lock);
    free(m->captured);
    m->captured = NULL;
    m->capture_done = false;
    m->capture_requested = true;
    m->render_requested = true;
    pthread_cond_broadcast(&m->cond);
    // A bounded wait, not forever: a surface not yet created never draws, and a snapshot
    // that hangs the UI thread is worse than one that returns nothing.
    // 有上限的等待，不是永遠：尚未建立的 surface 永遠不會畫，而把 UI 執行緒卡住的快照比什麼都不回傳更糟。
    int status = 0;
    while (!m->capture_done && status != ETIMEDOUT) {
        status = pthread_cond_timedwait(&m->cond, &m->lock, &deadline);
    }
    uint8_t *pixels = m->captured;
    m->captured = NULL;
    if (pixels) {
        if (width) *width = m->captured_width;
        if (height) *height = m->captured_height;
    }
    m->capture_requested = false;
    pthread_mutex_unlock(&m->lock);
    return pixels;
}

void scui_mesh3d_free_pixels(uint8_t *pixels) {
    free(pixels);
}
