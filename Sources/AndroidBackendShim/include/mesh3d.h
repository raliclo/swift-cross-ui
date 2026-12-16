#ifndef SCUI_MESH3D_H
#define SCUI_MESH3D_H

#include <stddef.h>
#include <stdint.h>

// The Mesh3DView renderer for AndroidBackend: OpenGL ES 2.0 through EGL on an
// ANativeWindow, drawn on a thread of its own. See mesh3d.c.
// AndroidBackend 的 Mesh3DView renderer:經 EGL 在 ANativeWindow 上以 OpenGL ES 2.0 繪製，
// 在自己的執行緒上畫。見 mesh3d.c。

typedef struct scui_mesh3d scui_mesh3d;

/// One drawn frame's figures, copied on the render thread.
/// 一幀畫完後的數字，在算繪執行緒上複製。
typedef struct scui_mesh3d_report {
    char renderer[256];
    int32_t drawable_width;
    int32_t drawable_height;
    int32_t frame_count;
    /// Microseconds until the GPU finished, or -1 when not measured.
    /// 到 GPU 完成為止的微秒數;沒有量測時為 -1。
    int64_t render_micros;
} scui_mesh3d_report;

/// Called on the render thread after every frame. It must not call JNI.
/// 每畫完一幀在算繪執行緒上呼叫。不得呼叫 JNI。
typedef void (*scui_mesh3d_frame_fn)(void *context, const scui_mesh3d_report *report);

/// Starts the render thread; it waits for a window. 啟動算繪執行緒;它會等待 window。
scui_mesh3d *scui_mesh3d_create(scui_mesh3d_frame_fn on_frame, void *context);
/// Stops and joins the render thread and frees everything. Any thread but the render thread.
/// 停止並 join 算繪執行緒、釋放一切。算繪執行緒以外的任何執行緒皆可呼叫。
void scui_mesh3d_destroy(scui_mesh3d *mesh);

/// `env` is the calling thread's JNIEnv*, `surface` an android.view.Surface jobject.
/// Returns 0 on success. `env` 是呼叫端執行緒的 JNIEnv*,`surface` 是 android.view.Surface 的 jobject。
int scui_mesh3d_surface_created(scui_mesh3d *mesh, void *env, void *surface);
void scui_mesh3d_surface_changed(scui_mesh3d *mesh, int32_t width, int32_t height);
/// Returns once the render thread has stopped using the window, as GLSurfaceView does.
/// 等算繪執行緒不再使用該 window 才返回，與 GLSurfaceView 相同。
void scui_mesh3d_surface_destroyed(scui_mesh3d *mesh);

/// Copies everything. One entry per mesh in `modes` .. `flags`: modes 0 indexed
/// triangles, 1 lines, 2 points; flags bit 0 lit, bit 1 depth-tested, bits 8-15
/// 255 x transparency. 全部複製。
void scui_mesh3d_set_geometry(
    scui_mesh3d *mesh,
    const float *vertices, size_t vertex_float_count,
    const int32_t *indices, size_t index_count,
    const int32_t *modes, const int32_t *starts, const int32_t *counts,
    const float *point_sizes, const int32_t *flags, size_t mesh_count);
/// Sixteen floats per mesh in each, column-major. 每個 mesh 各十六個 float,以行為主。
void scui_mesh3d_set_matrices(
    scui_mesh3d *mesh, const float *mvps, const float *normals, size_t mesh_count);
void scui_mesh3d_set_light(scui_mesh3d *mesh, float x, float y, float z);
void scui_mesh3d_set_background(scui_mesh3d *mesh, float r, float g, float b, float a);
void scui_mesh3d_set_measure_render_time(scui_mesh3d *mesh, int on);
/// Draws one frame when a window is there. 有 window 時畫一幀。
void scui_mesh3d_request_render(scui_mesh3d *mesh);

/// The latest frame's figures. 最近一幀的數字。
void scui_mesh3d_latest_report(scui_mesh3d *mesh, scui_mesh3d_report *out);

/// Asks for a frame and reads it back: RGBA, top row first, malloc'd (free it with
/// scui_mesh3d_free_pixels). NULL after `timeout_ms` or when there is no window.
/// 要求一幀並讀回:RGBA、第一列在最上、以 malloc 配置(以 scui_mesh3d_free_pixels 釋放)。
/// 超過 `timeout_ms` 或沒有 window 時為 NULL。
uint8_t *scui_mesh3d_snapshot(
    scui_mesh3d *mesh, int32_t timeout_ms, int32_t *width, int32_t *height);
void scui_mesh3d_free_pixels(uint8_t *pixels);

#endif
