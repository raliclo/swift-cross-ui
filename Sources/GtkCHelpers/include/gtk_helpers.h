#ifndef __GTK_HELPERS_H__
#define __GTK_HELPERS_H__

#include <gtk/gtk.h>

#ifdef __cplusplus
extern "C" {
#endif /* __cplusplus */

// Select a correct renderer before the first GTK window; preserve explicit overrides.
// 在第一個 GTK 視窗建立前選擇正確 renderer，保留明確指定的設定。
void scui_gtk_configure_renderer(void);

GtkWidget *wrapped_gtk_message_dialog_new(void);

// GTK_IS_LABEL is a macro, so Swift cannot see it. Needed to walk a widget tree
// and act only on the labels in it: a table cell holds an arbitrary view, and
// text selection is a property of GtkLabel rather than of a container.
GtkLabel *wrapped_gtk_widget_as_label(GtkWidget *widget);

// A GtkFixed that does not claim pointer events for itself. Implemented in
// gtk_passthrough_fixed.c, which explains why it exists and how it works.
//
// Declared here rather than in its own header: SwiftPM builds this target as an
// umbrella *directory* module, and a header added to that directory was not
// picked up by an incremental build -- Swift reported "cannot find
// gtk_passthrough_fixed_new in scope" while the file sat next to the others that
// worked. Adding to a header the module already knows about avoids depending on
// that refresh.
//
// 一個不會為自己攔截指標事件的 GtkFixed。實作位於 gtk_passthrough_fixed.c，該處說明了它存在的
// 理由與運作方式。
//
// 宣告放在此處而非自己的標頭檔：SwiftPM 將此 target 建置為 umbrella *目錄* 模組，而新增至該目錄
// 的標頭檔在增量建置中不會被採納——Swift 回報 `cannot find gtk_passthrough_fixed_new in scope`，
// 而該檔案就放在其他可用標頭的旁邊。改為加入模組已知的標頭檔，即可避免依賴那次重整。
GtkWidget *gtk_passthrough_fixed_new(void);

// Marks a passthrough fixed as drawing something, so it claims the points it
// covers again. For colour rectangles: a transparent one should let clicks
// through, an opaque one should not.
//
// A flag read at hit time rather than a can-target call, for two reasons. It
// leaves can-target free for allowsHitTesting(), which would otherwise be
// fighting over the same bit. And it composes with the event-controller test in
// `contains`, so a transparent colour carrying a tap gesture stays clickable
// whichever order the colour and the gesture are applied in.
//
// 將某個 passthrough fixed 標記為「有繪製內容」，使其重新攔截所覆蓋的點。用於色塊：透明的應讓
// 點擊穿透，不透明的則不應。
//
// 採用「在 hit 時讀取的旗標」而非直接呼叫 can-target，有兩個理由。其一，這讓 can-target 保留給
// allowsHitTesting() 使用，否則兩者會爭奪同一個位元。其二，它能與 `contains` 中的 event
// controller 判斷組合運作，因此帶有 tap gesture 的透明色塊無論「顏色」與「手勢」以何種順序套用，
// 都仍可點擊。
void gtk_passthrough_fixed_set_opaque(GtkWidget *widget, gboolean opaque);

// Draws the children through a VisualEffect colour chain -- blur, saturation,
// brightness, contrast, grayscale, hue rotation in degrees, colour inversion -- in the order and
// with the grayscale AppKitBackend draws. Identity values turn it off. See
// gtk_passthrough_fixed.c.
// 讓子元件經過 VisualEffect 的色彩鏈繪製——模糊、飽和度、亮度、對比、灰階、以度為單位的色相旋轉、顏色反轉——
// 順序與灰階皆與 AppKitBackend 相同。全部為單位值時即關閉。詳見 gtk_passthrough_fixed.c。
void gtk_passthrough_fixed_set_effect(
    GtkWidget *widget, float blur, float saturation, float brightness, float contrast,
    float grayscale, float hue_degrees, gboolean invert
);

// shadow(color:radius:x:y:) for a passthrough fixed: a drop shadow beneath its
// children; an alpha of 0 removes it. / passthrough fixed 的 shadow(color:radius:x:y:):
// 子元件下方的投影；alpha 為 0 時移除。
void gtk_passthrough_fixed_set_shadow(
    GtkWidget *widget, float red, float green, float blue, float alpha, float dx, float dy,
    float radius
);

// blendMode(_:) for a passthrough fixed: how its children, after the effect chain,
// combine with what is drawn behind it. The values are SwiftCrossUI's BlendMode
// cases in declaration order; SCUI_BLEND_NORMAL draws as usual. See
// scui_snapshot_blended in gtk_passthrough_fixed.c for the node each one is drawn by.
// passthrough fixed 的 blendMode(_:):其子元件(經過效果鏈之後)如何與後方已畫好的內容結合。各值依 SwiftCrossUI
// BlendMode 的宣告順序;SCUI_BLEND_NORMAL 照常繪製。每種模式由哪個節點繪製，見 gtk_passthrough_fixed.c 的
// scui_snapshot_blended。
enum {
    SCUI_BLEND_NORMAL = 0,
    SCUI_BLEND_MULTIPLY,
    SCUI_BLEND_SCREEN,
    SCUI_BLEND_OVERLAY,
    SCUI_BLEND_DARKEN,
    SCUI_BLEND_LIGHTEN,
    SCUI_BLEND_COLOR_DODGE,
    SCUI_BLEND_COLOR_BURN,
    SCUI_BLEND_SOFT_LIGHT,
    SCUI_BLEND_HARD_LIGHT,
    SCUI_BLEND_DIFFERENCE,
    SCUI_BLEND_EXCLUSION,
    SCUI_BLEND_HUE,
    SCUI_BLEND_SATURATION,
    SCUI_BLEND_COLOR,
    SCUI_BLEND_LUMINOSITY,
    SCUI_BLEND_SOURCE_ATOP,
    SCUI_BLEND_DESTINATION_OVER,
    SCUI_BLEND_DESTINATION_OUT,
    SCUI_BLEND_PLUS_DARKER,
    SCUI_BLEND_PLUS_LIGHTER,
};
// `opacity` is the container's own, applied to the content before blending while the
// widget stays at 1: GTK would otherwise draw it offscreen, where the copy sees no backdrop.
// `opacity` 是容器自己的不透明度，在混合前乘到內容上，widget 則維持 1:否則 GTK 會把它畫在離屏，copy 看不到背景。
void gtk_passthrough_fixed_set_blend_mode(GtkWidget *widget, int mode, float opacity);

// A material or a glass: see gtk_backdrop.c. Colours are red, green, blue, alpha; the path is
// in the verbs of gtk_passthrough_drawing_area_set_shape and in the widget's coordinates.
// 材質或玻璃，見 gtk_backdrop.c。顏色依序為紅、綠、藍、alpha;路徑使用 gtk_passthrough_drawing_area_set_shape 的
// verb,座標為 widget 自身的座標。
typedef struct _ScuiBackdrop ScuiBackdrop;
ScuiBackdrop *scui_backdrop_new(
    const unsigned char *verbs, int verb_count, const double *coords, int coord_count,
    gboolean even_odd, float blur, float saturation, const float fill[4],
    const float pressed_fill[4], const float edge[4]
);
void scui_backdrop_free(ScuiBackdrop *self);
gboolean scui_backdrop_get_pressed(const ScuiBackdrop *self);
void scui_backdrop_set_pressed(ScuiBackdrop *self, gboolean pressed);
// `group_depth` is which copy to paste for a glass in a group, or -1 to take one here.
// `to_group` leads from the coordinates here to that group's.
// `group_depth` 是群組中的玻璃要貼上哪一個 copy;-1 表示在此自行取得。`to_group`:由此處座標到該群組的座標。
void scui_backdrop_snapshot(
    const ScuiBackdrop *self, GtkSnapshot *snapshot, int group_depth,
    const graphene_matrix_t *to_group
);

// Gives a passthrough fixed a backdrop, which it then owns; NULL removes it.
// 給 passthrough fixed 一個 backdrop 並由它持有；NULL 則移除。
void gtk_passthrough_fixed_set_backdrop(GtkWidget *widget, ScuiBackdrop *backdrop);
// Whether the backdrop answers presses. / backdrop 是否對按壓做出反應。
void gtk_passthrough_fixed_set_backdrop_interactive(GtkWidget *widget, gboolean interactive);
// Whether the glass inside shares one copy of what is behind this container.
// 其中的玻璃是否共用一份此容器後方內容的 copy。
void gtk_passthrough_fixed_set_glass_group(GtkWidget *widget, gboolean glass_group);

// A GtkDrawingArea that does not claim pointer events for a path it did not
// fill. Implemented in gtk_passthrough_drawing_area.c, which records the
// measurement it came from.
//
// The container version above was not enough: `.border(_:width:)` is an
// overlaid stroked Rectangle, so the widget in the hit path is a DRAWING AREA,
// not a Fixed, and a plain one claims its whole allocation. Task #111 -- "a
// click inside a popover does nothing" -- was that border swallowing every
// click meant for the buttons it surrounded.
//
// Declared here rather than in its own header, for the umbrella-module reason
// recorded above gtk_passthrough_fixed_new -- and that note now covers SOURCE
// files too. Adding gtk_passthrough_drawing_area.c to this directory on
// 2026-09-10 produced `lld-link: error: undefined symbol:
// gtk_passthrough_drawing_area_new` from an incremental build: the declaration
// was visible, the definition was never compiled, and the failure reads as a
// missing library rather than a stale file list. `touch Package.swift` forces
// the replan that picks it up. Worth the two lines, because the error names the
// symbol and says nothing about the file that was skipped.
//
// 此宣告放在此處而非自己的標頭檔,理由同 gtk_passthrough_fixed_new 上方所記——而該註記現在也涵蓋
// **原始檔**。2026-09-10 將 gtk_passthrough_drawing_area.c 加入本目錄後,增量建置產生了
// `lld-link: error: undefined symbol: gtk_passthrough_drawing_area_new`:宣告看得見,定義卻從未
// 被編譯,而該錯誤讀起來像是缺少函式庫,而不是一份過期的檔案清單。`touch Package.swift` 可強制
// 重新規劃並納入它。值得寫這兩行,因為錯誤訊息指名的是符號,對「被略過的那個檔案」隻字未提。
//
// 一個不會為「自己並未填色的路徑」攔截指標事件的 GtkDrawingArea。實作位於
// gtk_passthrough_drawing_area.c，該處記錄了它所源自的那次量測。
//
// 上方的容器版本並不足夠：`.border(_:width:)` 是一個疊加其上、帶描邊的 Rectangle，因此位於命中
// 路徑上的 widget 是一個 **drawing area** 而非 Fixed，而一般的 drawing area 會攔截其整個配置範圍。
// 任務 #111——「在 popover 內點擊沒有反應」——正是那個邊框吞掉了每一次原本要給它所包圍之按鈕的點擊。
//
// 宣告放在此處而非自己的標頭檔，理由同 gtk_passthrough_fixed_new 上方所記的 umbrella 模組註記。
GtkWidget *gtk_passthrough_drawing_area_new(void);

// Marks a path widget as filling something, so it claims the points it covers
// again. A stroke-only path -- a border -- should let clicks through; a filled
// shape should not.
//
// 將某個路徑 widget 標記為「有填色」，使其重新攔截所覆蓋的點。只有描邊的路徑——例如邊框——應讓
// 點擊穿透；填實的形狀則不應。
void gtk_passthrough_drawing_area_set_opaque(GtkWidget *widget, gboolean opaque);

// Sets a draw function whose drawing may run `overflow` points past the widget on
// every side -- a stroke is centred on its path, so half of it lies outside the
// frame. See gtk_passthrough_drawing_area.c.
// 設定一個繪製函式，其繪製可以在每一邊超出 widget `overflow` 點——線條以路徑為中心，所以有一半落在框之外。
// 見 gtk_passthrough_drawing_area.c。
void gtk_passthrough_drawing_area_set_overflowing_draw_func(
    GtkWidget *widget, double overflow, GtkDrawingAreaDrawFunc draw, gpointer data,
    GDestroyNotify destroy
);

// How a shape's fill or stroke is painted, for gtk_passthrough_drawing_area_set_shape.
// kind 0 is the flat `rgba`; 1 a linear gradient from (geometry[0], geometry[1]) to
// (geometry[2], geometry[3]); 2 a radial gradient centred at (geometry[0], geometry[1])
// from radius geometry[2] to geometry[3]. Gradient points are unit points of the
// path's bounds, radii points (as SwiftUI's RadialGradient); 3 a conic gradient centred at
// (geometry[0], geometry[1]), a full turn from geometry[2] radians (from three o'clock,
// clockwise). `stops` holds `stop_count` groups
// of offset, red, green, blue, opacity. A path with no area paints `rgba`.
// 形狀的填色或線條如何上色，供 gtk_passthrough_drawing_area_set_shape 使用。kind 0 是平面色 `rgba`;1 是從
// (geometry[0], geometry[1]) 到 (geometry[2], geometry[3]) 的線性漸層;2 是以 (geometry[0], geometry[1]) 為中心、
// 半徑從 geometry[2] 到 geometry[3] 的放射漸層。漸層的點是路徑外框的單位座標，半徑以點為單位(同 SwiftUI)。`stops` 有
// `stop_count` 組 offset、紅、綠、藍、不透明度。沒有面積的路徑畫 `rgba`。
typedef struct {
    int kind;
    double rgba[4];
    double geometry[4];
    int stop_count;
    const double *stops;
} ScuiShapePaint;

// Whether gtk_passthrough_drawing_area_set_shape is available: GskPath needs GTK 4.14.
// gtk_passthrough_drawing_area_set_shape 是否可用:GskPath 需要 GTK 4.14。
gboolean gtk_passthrough_drawing_area_supports_shapes(void);

// Draws a path as GSK fill and stroke nodes rather than through cairo. `verbs` are
// 0 move to, 1 line to, 2 cubic to and 3 close, taking 2, 2, 6 and 0 of `coords`.
// The drawing is clipped `overflow` points past the widget on every side, as the
// overflowing draw function is. See gtk_passthrough_drawing_area.c.
// 以 GSK 的填色與線條節點畫出路徑，而不是經由 cairo。`verbs` 為 0 move to、1 line to、2 cubic to、3 close,
// 各取 `coords` 的 2、2、6、0 個值。繪製在每一邊超出 widget `overflow` 點處裁切，與可溢出的繪製函式相同。
// 見 gtk_passthrough_drawing_area.c。
void gtk_passthrough_drawing_area_set_shape(
    GtkWidget *widget, const unsigned char *verbs, int verb_count, const double *coords,
    int coord_count, gboolean even_odd, double line_width, int cap, int join,
    double miter_limit, const ScuiShapePaint *fill, const ScuiShapePaint *stroke,
    double overflow
);

// Paints a text widget (a GtkLabel) with `paint` (kind 1 or 2, as above, mapped onto
// the widget's bounds); NULL or kind 0 draws it as GtkLabel does. Drawn by the
// container it is in when that container snapshots its children (see
// scui_snapshot_children_painting_text and gtk_text_paint.c). Needs GTK 4.14.
// 以 `paint`(kind 1 或 2,同上，對應到 widget 的外框)為文字 widget(GtkLabel)上色;NULL 或 kind 0 時照 GtkLabel 原樣
// 繪製。由它所在的容器在 snapshot 子元件時畫出(見 scui_snapshot_children_painting_text 與 gtk_text_paint.c)。需要 GTK 4.14。
void scui_widget_set_text_paint(GtkWidget *widget, const ScuiShapePaint *paint);

// Snapshots `widget`'s children, each with a text paint as the alpha mask of its
// gradient. Returns FALSE, having drawn nothing, when no child has one, so the
// caller snapshots them as before.
// snapshot `widget` 的子元件，帶文字上色的子元件作為其漸層的 alpha 遮罩。沒有任何子元件帶文字上色時回傳 FALSE、
// 什麼都不畫，由呼叫端照舊 snapshot。
gboolean scui_snapshot_children_painting_text(GtkWidget *widget, GtkSnapshot *snapshot);

// A GtkFixed that clips its children to its own size request rather than letting
// them draw past it. This is the #389 clip: a plain GtkFixed measures to the
// bounding box of its children, so a child larger than the frame makes the
// container get allocated the child's size, and overflow: hidden then clips to
// that larger box -- i.e. not at all. This widget's measure returns its
// size request instead, so the allocation is the frame, and it also pushes a
// clip in snapshot so the cut happens regardless.
//
// 一個會將子元件裁切至「自身 size request」的 GtkFixed,而非任由子元件畫到框外。此即 #389 的裁切:
// 一般 GtkFixed 會 measure 成其子元件的外接框,因此比框更大的子元件會使容器被 allocate 成子元件的
// 尺寸,overflow: hidden 便裁到那個較大的框——形同沒裁。此 widget 的 measure 改為回傳其 size
// request,使 allocation 即為該框,並於 snapshot 中推入 clip,確保裁切確實發生。
GtkWidget *scui_clip_fixed_new(void);

// Sets the corner radius the clip follows. Zero, the default, clips to a plain
// rectangle -- what `clipped()` asks for. A positive radius makes the clip follow
// the rounded border, so `cornerRadius(r)` cuts the child to the rounded shape
// instead of leaving square corners showing underneath it.
//
// 設定裁切所依循的圓角半徑。預設為零，裁切為純矩形——即 `clipped()` 所要求者。正值會使裁切沿著
// 圓角邊框進行，因此 `cornerRadius(r)` 會將子元件裁成圓角形狀，而非在其下留下方形的角。
void scui_clip_fixed_set_corner_radius(GtkWidget *widget, int radius);

// Pins a window above every other window, or releases it. Returns whether the
// platform could honour the request at all.
//
// GTK 4 has no always-on-top API of its own: gtk_window_set_keep_above was GTK 3
// and was removed. On Windows that does not matter, because a GTK window is an
// ordinary HWND underneath and SetWindowPos works on it -- but reaching the HWND
// means gdk_win32_surface_get_handle, which lives behind a platform header Swift
// cannot see. Hence a helper: Swift passes a widget and a bool.
//
// On every other platform this returns FALSE and does nothing. Under Wayland a
// client cannot raise itself above another application by design. X11 has
// _NET_WM_STATE_ABOVE, which would work where the window manager implements it
// -- but WSLg's does not: measured 2026-08-26, its root _NET_SUPPORTED lists
// only _NET_WM_MOVERESIZE, _NET_WM_STATE, _NET_WM_STATE_FULLSCREEN and the two
// MAXIMIZED atoms. Re-check with `xprop -root _NET_SUPPORTED` before assuming
// that is still true, or before assuming it holds on a desktop Linux where it
// usually would.
//
// 將視窗釘在所有視窗之上，或解除之。回傳該平台是否有能力實現此請求。
//
// GTK 4 本身沒有置頂 API：gtk_window_set_keep_above 屬於 GTK 3 且已被移除。在 Windows 上這無妨，
// 因為 GTK 視窗底層就是一個普通的 HWND，SetWindowPos 對它有效——但要取得該 HWND 需要
// gdk_win32_surface_get_handle，而它位於 Swift 看不到的平台專屬標頭之後。因此設此輔助函式：
// Swift 只需傳入一個 widget 與一個 bool。
//
// 在其他所有平台上，此函式回傳 FALSE 且不做任何事。Wayland 依設計不允許 client 把自己抬到其他
// 應用程式之上。X11 有 _NET_WM_STATE_ABOVE，在窗口管理員有實作之處是可行的——但 WSLg 的並沒有：
// 實測於 2026-08-26，其 root 的 _NET_SUPPORTED 只列出 _NET_WM_MOVERESIZE、_NET_WM_STATE、
// _NET_WM_STATE_FULLSCREEN 與兩個 MAXIMIZED atom。在假定此事仍然成立之前，或在假定它於「通常會
// 支援」的桌面 Linux 上亦然之前，請以 `xprop -root _NET_SUPPORTED` 重新確認。
gboolean scui_window_set_topmost(GtkWidget *window, gboolean topmost);

// Whether scui_window_set_topmost can work here: always on Windows and macOS; on X11 only
// where the window manager lists _NET_WM_STATE_ABOVE in _NET_SUPPORTED (2026-10-20: WSLg's
// still does not); never under Wayland. GtkBackend offers `.floating` only when this is TRUE.
// scui_window_set_topmost 在此能否生效:Windows 與 macOS 一律可以;X11 只在視窗管理員於 _NET_SUPPORTED 列出
// _NET_WM_STATE_ABOVE 時(2026-10-20:WSLg 的仍然沒有);Wayland 永遠不行。GtkBackend 只在此為 TRUE 時提供 `.floating`。
gboolean scui_window_topmost_supported(void);

// Takes the icon off a window's platform window, after GTK's own icon name was
// cleared. Needed on Windows only: with no icon, GTK hands GDK an empty list,
// and GDK's Windows backend returns early on an empty list instead of clearing
// (gdk_win32_surface_set_icon_list), so the HWND kept the last icon -- P118's
// "none" step read it back on 2026-11-15. X11 deletes _NET_WM_ICON itself.
// Does nothing before the window is realized or on other platforms.
// 在 GTK 自己的圖示名稱清除之後，拿掉視窗的平台視窗圖示。只有 Windows 需要：沒有圖示時 GTK 交給 GDK 空清單，而 GDK 的
// Windows backend 遇到空清單直接返回、不清除(gdk_win32_surface_set_icon_list),HWND 因此保留上一個圖示——P118 的「無」
// 那一步於 2026-11-15 讀回了它。X11 會自己刪除 _NET_WM_ICON。視窗 realize 之前或其他平台上不做任何事。
void scui_window_clear_platform_icon(GtkWidget *window);

// The length in longs of the window's _NET_WM_ICON on X11, 0 when it has none,
// -1 when this is not an X11 window or it is not realized. Read-only; for P118
// to check that the icon reached the window manager, not only GTK.
// X11 上視窗 _NET_WM_ICON 的長度(以 long 計),沒有時為 0,不是 X11 視窗或尚未 realize 時為 -1。唯讀；供 P118 確認圖示
// 送到了視窗管理員，而不只是 GTK。
long scui_window_x11_icon_length(GtkWidget *window);

// Adds every .ttf in `directory` whose name starts with `prefix` (case-insensitive)
// to fontconfig, for this process only. Linux only; returns how many were added, 0
// elsewhere. Call before Pango builds its font map. See gtk_wsl_fonts.c.
// 把 `directory` 中名稱以 `prefix` 開頭(不分大小寫)的每個 .ttf 加入 fontconfig,僅限本行程。僅限 Linux;回傳
// 加入的數量，其他平台為 0。須在 Pango 建立 font map 之前呼叫。見 gtk_wsl_fonts.c。
int scui_add_font_files(const char *directory, const char *prefix);

// Asks Windows for a dark or light title bar. Returns whether the platform
// could honour it.
//
// Only Windows needs this, and only because a GTK window there wears a native
// Win32 title bar that knows nothing about GTK's theme. So a dark GTK app gets
// a light bar with dark buttons -- the one part of the window that visibly did
// not get the message. `DwmSetWindowAttribute` with
// DWMWA_USE_IMMERSIVE_DARK_MODE is what tells the compositor otherwise.
//
// The attribute is 20 on Windows 10 2004 and later, and was 19 on 1809. Both
// are tried, cheaply, because passing an unsupported attribute is an error
// return rather than a crash, and getting it wrong on an older build would show
// up as "the setting silently does nothing" -- which is the failure mode this
// whole area keeps producing.
//
// On Linux this returns FALSE and does nothing: GTK draws its own decorations
// there and they already follow the theme variant GtkBackend sets.
//
// 要求 Windows 使用深色或淺色標題列。回傳該平台是否能夠實現此請求。
//
// 只有 Windows 需要它，原因是 GTK 視窗在該處配戴的是原生 Win32 標題列，而後者對 GTK 的主題一無所知。
// 因此深色的 GTK app 會得到一條淺色標題列與深色按鈕——成為整個視窗中唯一「顯然沒有收到通知」的部分。
// 帶 DWMWA_USE_IMMERSIVE_DARK_MODE 的 `DwmSetWindowAttribute` 正是用來告知合成器的手段。
//
// 該屬性在 Windows 10 2004 及之後為 20，在 1809 為 19。兩者都會嘗試，成本極低，因為傳入不支援的
// 屬性只會得到錯誤回傳而非崩潰；而在較舊的組建上弄錯，症狀會是「該設定悄悄地毫無作用」——正是這個
// 領域不斷產生的那種失敗模式。
//
// 在 Linux 上此函式回傳 FALSE 且不做任何事：GTK 於該處自行繪製視窗裝飾，而它們已經跟隨 GtkBackend
// 所設定的主題變體。
gboolean scui_window_set_dark_titlebar(GtkWidget *window, gboolean dark);

// The scale the DISPLAY reports for the monitor this window is on -- 1.25 at
// 125% -- or 0 where that is not available. Implemented in gtk_window_scale.c.
//
// This exists because GDK on Windows does not carry it. Measured 2026-09-16
// with the display at 125%, driven by P42 --scale-probe, three readings two
// seconds apart:
//
//     GTK widget_scale_factor=1 surface_scale=1.0 surface_scale_factor=1
//
// `gdk_surface_get_scale` is the GTK 4.12 double, and GTK here is 4.22, so it
// is present and it answered 1.0. The display really was at 125%: the same app
// built against WinUIBackend, running minutes apart on the same desktop,
// recorded `scale factor -> 1.25`. So this is not "the integer API rounds" --
// GDK's fractional API returns the unscaled value too, and no GDK call on this
// platform states the display scale at all.
//
// Kept separate from `gdk_surface_get_scale` rather than replacing it: on
// Wayland and X11 that call IS the display's fraction and should stay the
// source. This helper returns 0 off Win32 for exactly that reason.
//
// 顯示器就「此視窗所在的那台螢幕」所回報的縮放比例——125% 時為 1.25——取不到時回傳 0。
// 實作位於 gtk_window_scale.c。
//
// 它之所以存在,是因為 **GDK 在 Windows 上並不攜帶這個值**。實測於 2026-09-16,顯示器設為 125%,
// 以 P42 --scale-probe 驅動,每兩秒一次、共三次讀數:
//
//     GTK widget_scale_factor=1 surface_scale=1.0 surface_scale_factor=1
//
// `gdk_surface_get_scale` 是 GTK 4.12 起提供的**倍精度小數**版本,而此處的 GTK 是 4.22,因此它
// 確實存在——而它回答 1.0。顯示器當時確實在 125%:同一支 app 以 WinUIBackend 建置、在同一個桌面上
// 相隔數分鐘執行,記錄到 `scale factor -> 1.25`。所以這不是「整數 API 會取整」——**GDK 的小數 API
// 同樣回傳未縮放的值**,在這個平台上沒有任何 GDK 呼叫陳述得出顯示器的縮放。
//
// 刻意與 `gdk_surface_get_scale` 並存而非取代它:在 Wayland 與 X11 上,那個呼叫回傳的就是顯示器的
// 小數,應繼續作為來源。本 helper 在非 Win32 上回傳 0,正是為此。
double scui_window_display_scale(GtkWidget *window);

// Every Win32 number that bears on the window's scale, in one newly-allocated
// string. The caller owns it and must g_free it. Diagnostics, not policy:
// nothing in the framework reads this, and P42's --scale-probe prints it.
//
// It exists because the first answer was measured and was still wrong.
// `GetDpiForWindow` reported 1.25 at 125%, which looked like the fix -- and
// then kept reporting 1.25 after the display was changed to 100%, across 99
// readings two seconds apart. The value was not stale by one sample; it never
// moved. That rules out the notification being the problem and points at the
// process's DPI awareness, which is what `awareness` here reports.
//
// 所有與該視窗縮放有關的 Win32 數字,集中於一個新配置的字串。呼叫端擁有它,必須 g_free。這是
// **診斷**而非政策:框架中沒有任何東西讀它,由 P42 的 --scale-probe 印出。
//
// 它之所以存在,是因為第一個答案量過了、卻仍然是錯的。`GetDpiForWindow` 在 125% 下回報 1.25,
// 看起來就是修好了——然後在顯示器被改成 100% 之後,它**繼續**回報 1.25,連續 99 次、每兩秒一次。
// 那個值不是慢了一拍,而是**從未移動**。這排除了「問題出在通知」,並指向行程的 DPI awareness,
// 亦即此處的 `awareness`。
char *scui_window_scale_diagnostics(GtkWidget *window);

// The room this window has on its screen, from its current top-left corner to
// the right and bottom edges of the work area -- the screen without the
// taskbar, or the panels on X11 -- less its client-side shadow, in GDK units.
// FALSE where it cannot be told. Implemented in gtk_window_workarea.c.
//
// GtkBackend caps a window's default size, and SwiftCrossUI's growth of it to
// fit its content, at this. Measured 2026-10-29 with P41 at 125% on a
// 1920x1080 display: the content grew the window to 1471 px, so its last row
// was below the screen and could not be clicked. From the corner rather than
// the whole work area, because a window as tall as the work area still runs
// off the bottom by however far down it was placed. Wayland gives no work
// area, so there it is the monitor's geometry.
//
// 這個視窗在螢幕上的空間：從它目前的左上角，到工作區(扣掉工作列的螢幕,X11 上扣掉面板)的右緣與下緣，再扣掉
// client-side 陰影，單位為 GDK 單位。取不到時回傳 FALSE。實作位於 gtk_window_workarea.c。
//
// GtkBackend 以此作為視窗預設尺寸、以及 SwiftCrossUI 為容納內容而把它撐大時的上限。2026-10-29 以 P41 在 125%、
// 1920x1080 的螢幕上實測：內容把視窗撐到 1471 px,最後一列落在螢幕下方、點不到。從左上角算而不是用整個工作區，
// 因為一個工作區那麼高的視窗，放得多低就會超出底部多少。Wayland 不提供工作區，那裡用的是顯示器的範圍。
gboolean scui_window_screen_space(GtkWidget *window, int *width, int *height);

// Moves a window to (x, y) pixels from its monitor's work-area corner, before
// it is shown or right after, realizing it first if needed. Windows and X11.
// GtkBackend uses it for action-file runs (DebugFeatures.replaysActionFile),
// so a replay does not start wherever Windows cascaded the window.
// 在視窗顯示之前或剛顯示之後，把它移到距所在顯示器工作區角落 (x, y) 像素的位置，必要時先 realize。只在 Windows 與 X11 上有效
// (Wayland 與 macOS 回傳 FALSE)。GtkBackend 在動作檔執行時使用(DebugFeatures.replaysActionFile),讓重放不從 Windows
// 層疊擺放的位置開始。
gboolean scui_window_place_in_work_area(GtkWidget *window, int x, int y);

// The NSWindow behind a realized GTK window on macOS; NULL elsewhere and before
// the window is realized. Implemented in gtk_window_native_macos.c.
//
// For the colour space. Measured 2026-10-14 on an MSI MD272UPS (a wide-gamut
// display) with P95: GtkBackend drew (0.4, 0.9, 1) as 0 237 255 and (0.8, 0.3,
// 0.25) as 241 70 69 in sRGB, and the same two values taken as the DISPLAY's
// colours and converted to sRGB by ColorSync are 0 238 255 and 241 69 68.
// AppKitBackend drew the second one 204 76 64, which is what it is in sRGB. GTK
// leaves its pixels untagged; GtkBackend tags the window.
//
// macOS 上一個已 realize 的 GTK 視窗背後的 NSWindow;其他平台、或 realize 之前為 NULL。實作位於
// gtk_window_native_macos.c。用於色彩空間:2026-10-14 在 MSI MD272UPS(廣色域螢幕)上以 P95 實測，
// GtkBackend 把 (0.4, 0.9, 1) 畫成 sRGB 的 0 237 255、把 (0.8, 0.3, 0.25) 畫成 241 70 69;同樣兩個值當成
// **螢幕的**顏色、經 ColorSync 換成 sRGB 則是 0 238 255 與 241 69 68。AppKitBackend 把後者畫成 204 76 64,
// 也就是它在 sRGB 的值。GTK 不為像素標記色彩空間;GtkBackend 為視窗標記。
void *scui_window_native_macos(GtkWidget *window);

// The HWND behind a GTK window; see gtk_window_native_windows.c. GTK 視窗背後的 HWND;見 gtk_window_native_windows.c。
void *scui_window_native_windows(GtkWidget *window);

// Keeps GDK's CVDisplayLink running while `keep` is 1 and lets GDK stop it
// again at 0, on macOS; returns 1 if that is in effect, 0 elsewhere or if GDK's
// imports could not be replaced. Implemented in gtk_display_link_macos.c.
//
// GDK 4.24 on macOS stops its display link after every presented frame and
// starts it again from the next paint, and a CVDisplayLink started less than
// about 10 ms before a refresh calls back one refresh later. Measured
// 2026-10-19 with P96 and testapp/test_support/measure/gtk_frame_trace.c: one
// CVDisplayLinkStart per frame, every start made 0-10 ms before the next
// callback slot waited a further 16.7 ms, so a frame whose tick and paint took
// more than about 6 ms ran at 30 fps, and P96 ticked 33-58 fps with the main
// thread mostly idle. GtkBackend turns this on while its frame clock runs.
//
// 在 macOS 上:`keep` 為 1 時讓 GDK 的 CVDisplayLink 持續運轉，為 0 時讓 GDK 能再次停掉它;此設定生效時
// 回傳 1,其他平台或 GDK 的引用無法替換時回傳 0。實作位於 gtk_display_link_macos.c。macOS 上的 GDK 4.24
// 在每一幀呈現之後停掉它的 display link,並在下一次繪製時再啟動;而在更新前不到約 10 毫秒才啟動的
// CVDisplayLink,會晚一個更新週期才 callback。2026-10-19 以 P96 與
// testapp/test_support/measure/gtk_frame_trace.c 實測：每幀一次 CVDisplayLinkStart,凡是在下一個
// callback 時槽前 0-10 毫秒才啟動的，都多等了 16.7 毫秒，因此 tick 加繪製超過約 6 毫秒的幀只有 30 fps,
// 而 P96 在 main thread 多半閒置的情況下只有 33-58 fps。GtkBackend 在它的 frame clock 運轉期間開啟此設定。
int scui_macos_display_link_keep_running(int keep);

// Takes one extra reference on every device the default seat removes, and
// never gives it back.
//
// It stops a crash inside GTK. Measured 2026-09-17 on Windows -gtk4, GTK
// 4.22.4, P11 --nested-slider, with a synthetic touch drag on the slider inside
// a vertical ScrollView. When the touch device was destroyed right after the
// UP event, 4 of 6 runs logged
// `gdk_device_get_display: assertion 'GDK_IS_DEVICE (device)' failed` about
// 50 ms later. Every crash report recorded an access violation at the same
// offset, gtk-4-1.dll+0x4ec0b1, which the GTK PDB resolves to
// `_gdk_win32_get_cursor_pos` (gdkevents-win32.c:166). A NULL display reaches
// it from `gdk_device_winpointer_query_state`. When the device was destroyed
// 3 s after UP instead, 0 of 6 runs crashed. The runs alternated.
//
// The mechanism, from the 4.22.4 source: on WM_POINTERDEVICECHANGE,
// `winpointer_enumerate_devices` drops both of GTK's own references -- the
// seat's and the device manager's -- while something in the gesture machinery
// still holds the raw pointer and queries it. The seat emits "device-removed"
// before either unref, which is why taking a reference there works. Real
// hardware reaches the same path: unplugging a touch screen or tablet, or a
// remote-desktop session dropping its touch device.
//
// The cost is one small GObject per device removal for the life of the process.
// A timed release was rejected. The 3 s figure is simply how long this one
// holder happened to wait, and a device unplugged mid-touch never delivers the
// UP that ends it.
//
// 為預設 seat 移除的每一個裝置多取一個參考,並且永不歸還。
//
// 它擋住的是 GTK 內部的崩潰。2026-09-17 於 Windows -gtk4(GTK 4.22.4)以 P11 --nested-slider 實測,
// 對垂直 ScrollView 內的滑桿做合成觸控拖曳。觸控裝置在 UP 之後立即銷毀時,6 輪中有 4 輪在約 50 ms
// 後記錄到 `gdk_device_get_display: assertion 'GDK_IS_DEVICE (device)' failed`。每一份崩潰報告都在
// 同一個位移 gtk-4-1.dll+0x4ec0b1 記錄到存取違規,GTK 的 PDB 將它解析為 `_gdk_win32_get_cursor_pos`
// (gdkevents-win32.c:166),NULL display 是從 `gdk_device_winpointer_query_state` 傳進去的。改為在
// UP 之後 3 秒才銷毀時,6 輪中 0 輪崩潰。兩種條件是交錯執行的。
//
// 機制(讀自 4.22.4 原始碼):收到 WM_POINTERDEVICECHANGE 時,`winpointer_enumerate_devices` 會丟掉
// GTK 自己的兩個參考(seat 的與 device manager 的),而手勢機制裡仍有東西握著裸指標並查詢它。seat 在
// 兩次 unref 之前發出 "device-removed",所以在那裡取參考有效。真實硬體也會走到同一條路:拔掉觸控螢幕
// 或繪圖板,或遠端桌面工作階段移除它的觸控裝置。
//
// 代價是每移除一個裝置,就留下一個小 GObject 直到行程結束。不採用定時釋放:3 秒只是這一個持有者
// 碰巧等待的時間,而在觸控途中被拔掉的裝置,永遠不會送出結束手勢的 UP。
void scui_retain_removed_devices(void);

// A browser inside a GtkBox `host`. Windows: WebView2 kept over the box as a
// child HWND (gtk_webview2.c). Linux/WSL: WebKitGTK 6.0 loaded with dlopen and
// appended to the box (gtk_webkit.c). Each file records why.
//
// If the engine cannot start, the box shows a label saying why and which
// package or file is missing. scui_webview_new returns NULL only on Windows
// builds made without WebView2.h -- ask scui_webview_is_compiled_in. The object
// lives as long as `host`. The callback receives the new top-level URI as UTF-8.
//
// 位於 GtkBox `host` 內的瀏覽器。Windows:以子 HWND 形式覆蓋在 box 上的 WebView2(gtk_webview2.c)。
// Linux/WSL:以 dlopen 載入、加進 box 的 WebKitGTK 6.0(gtk_webkit.c)。各檔記錄了理由。
//
// 引擎無法啟動時,box 內會顯示 label,說明原因以及缺少哪個套件或檔案。只有在沒有 WebView2.h 的
// Windows 建置上 scui_webview_new 才回傳 NULL——請用 scui_webview_is_compiled_in 詢問。此物件與
// `host` 同壽。回呼收到的是新的頂層 URI(UTF-8)。
typedef struct ScuiWebView ScuiWebView;
typedef void (*ScuiWebViewNavigatedFunc)(const char *uri, void *user_data);
gboolean scui_webview_is_compiled_in(void);
ScuiWebView *scui_webview_new(GtkWidget *host);
// `destroy` is called with `user_data` when the host widget is destroyed, so
// the caller can release whatever `user_data` keeps alive.
// host widget 銷毀時會以 `user_data` 呼叫 `destroy`,讓呼叫端釋放 `user_data` 所保住的東西。
void scui_webview_set_navigated_callback(
    ScuiWebView *view, ScuiWebViewNavigatedFunc callback, void *user_data,
    GDestroyNotify destroy
);
void scui_webview_navigate(ScuiWebView *view, const char *uri);
// NULL while nothing has failed; otherwise why the browser could not start.
// 尚未失敗時為 NULL;否則說明瀏覽器為何無法啟動。
const char *scui_webview_unavailable_reason(ScuiWebView *view);

// A page's camera/microphone request (getUserMedia), handed to Swift.
// WebKitGTK: the `permission-request` signal with a WebKitUserMediaPermissionRequest,
// one call for every kind asked for. WebView2: `PermissionRequested`, which
// WebView2 raises once per kind. `kinds` is SCUI_WEBVIEW_MEDIA_CAMERA and/or
// SCUI_WEBVIEW_MEDIA_MICROPHONE; `page_uri` is the requesting page's URI (UTF-8).
// The callback returns an SCUI_WEBVIEW_PERMISSION_* answer. LATER keeps the
// request open until scui_webview_permission_finish is called with it (exactly
// once); for the other answers `request` is finished on return and must not be
// kept. DEFAULT is the engine's own behaviour: WebView2's prompt; WebKitGTK has
// no prompt and denies.
//
// 頁面的相機/麥克風請求(getUserMedia),交給 Swift。WebKitGTK:帶 WebKitUserMediaPermissionRequest 的
// `permission-request` 訊號，一次呼叫包含所有索取的種類。WebView2:`PermissionRequested`,WebView2 每種各發一次。
// `kinds` 是 SCUI_WEBVIEW_MEDIA_CAMERA 與/或 SCUI_WEBVIEW_MEDIA_MICROPHONE;`page_uri` 是提出請求的頁面 URI(UTF-8)。
// 回呼回傳 SCUI_WEBVIEW_PERMISSION_* 之一。LATER 讓請求保持開啟，直到以它呼叫 scui_webview_permission_finish
// (恰好一次);其他回答在回傳時就結束 `request`,不得保留。DEFAULT 是引擎自己的行為:WebView2 會提示;WebKitGTK
// 沒有提示，會拒絕。
#define SCUI_WEBVIEW_MEDIA_CAMERA 1
#define SCUI_WEBVIEW_MEDIA_MICROPHONE 2
#define SCUI_WEBVIEW_PERMISSION_DENY 0
#define SCUI_WEBVIEW_PERMISSION_ALLOW 1
#define SCUI_WEBVIEW_PERMISSION_DEFAULT 2
#define SCUI_WEBVIEW_PERMISSION_LATER 3
typedef struct ScuiWebViewPermission ScuiWebViewPermission;
typedef int (*ScuiWebViewPermissionFunc)(
    ScuiWebViewPermission *request, const char *page_uri, int kinds, void *user_data
);
// `destroy` as for scui_webview_set_navigated_callback.
// `destroy` 與 scui_webview_set_navigated_callback 相同。
void scui_webview_set_permission_callback(
    ScuiWebView *view, ScuiWebViewPermissionFunc callback, void *user_data,
    GDestroyNotify destroy
);
// Answers a request the callback returned LATER for: allow (TRUE) or deny.
// 回答回呼曾回傳 LATER 的請求：允許(TRUE)或拒絕。
void scui_webview_permission_finish(ScuiWebViewPermission *request, gboolean allow);

// Swift suddenly stopped finding these corresponding `G_*` enum members on its
// own on macOS. Weirdly everything worked in one command run, and then it started
// failing in the next (with identical code). Then when I tried recreating the
// issue on my Mac I could, even though I successfully built Gtk/Gtk3 a few days
// earlier... I'm perplexed, but this does at least solve the issue
extern const GConnectFlags SHIM_G_CONNECT_AFTER;
extern const GConnectFlags SHIM_G_CONNECT_SWAPPED;
extern const GConnectFlags SHIM_G_CONNECT_DEFAULT;
extern const GApplicationFlags SHIM_G_APPLICATION_HANDLES_OPEN;

// Drag-and-drop (drop target) helpers. GtkDropTarget negotiates over GTypes,
// but the ones we want -- a string and a list of files -- are only reachable in
// C via macros (G_TYPE_STRING) or per-instance getters (GDK_TYPE_FILE_LIST),
// neither of which Swift can see. And a dropped GValue has to be turned into
// bytes, which means touching GdkFileList/GFile and the G_VALUE_HOLDS macros.
// All of that lives here so the Swift side deals only in GType and char*.
//
// Declared in this existing header, not a new one, for the umbrella-module
// reason noted above.
//
// 拖放（drop target）輔助函式。GtkDropTarget 以 GType 進行協商，但我們要的兩種——字串與檔案清單
// ——在 C 中只能透過巨集（G_TYPE_STRING）或每實例的 getter（GDK_TYPE_FILE_LIST）取得，兩者 Swift
// 都看不到。而放下的 GValue 也必須轉為位元組，這需碰觸 GdkFileList/GFile 與 G_VALUE_HOLDS 巨集。
// 這些全放在此處，讓 Swift 端只需處理 GType 與 char*。
//
// 宣告放於此既有標頭而非新標頭，理由同上方的 umbrella 模組註記。

// The GType a drop target should accept for plain UTF-8 text.
GType scui_gtype_string(void);

// The GType a drop target should accept for one or more files.
GType scui_gtype_file_list(void);

// G_TYPE_BOOLEAN, for the same reason the two above exist: it is a macro, so
// Swift cannot see it, and `gtk_accessible_update_state_value` needs a GValue
// initialised to it. `scui_gtype_string()` already covers G_TYPE_STRING.
// G_TYPE_BOOLEAN,理由與上面兩個相同:它是一個巨集,Swift 看不到它,而
// `gtk_accessible_update_state_value` 需要一個以它初始化的 GValue。
// `scui_gtype_string()` 已經涵蓋了 G_TYPE_STRING。
GType scui_gtype_boolean(void);

// The GdkDragAction bitmask for a copy -- the only action we request.
GdkDragAction scui_drag_action_copy(void);

// What kind of payload a dropped GValue carries: 1 = file list, 2 = string,
// 0 = neither (a type we did not offer, so the caller should refuse it).
int scui_drop_value_kind(const GValue *value);

// For a file-list value, a newly-allocated text/uri-list: CRLF-separated
// file:// URIs, one per file. NULL if the value is not a file list. The caller
// owns the result and must g_free it.
char *scui_drop_value_uri_list(const GValue *value);

// For a string value, a newly-allocated copy of it. NULL if the value is not a
// string. The caller owns the result and must g_free it.
char *scui_drop_value_string(const GValue *value);

// Whether a primary-button press on a range's trough jumps the slider there
// (GtkSettings gtk-primary-button-warps-slider). g_object_get is variadic,
// so Swift cannot call it. GDK on macOS answers 0 by default.
gboolean scui_primary_button_warps_slider(void);

// Drains the main dispatch queue whenever libdispatch signals that it has work,
// instead of only when the run-loop tickler polls (see gtk_dispatch_main_queue.c).
// Linux and Windows; FALSE elsewhere, and FALSE if the handle could not be watched.
// 每當 libdispatch 發出「有工作」的訊號就排空主 dispatch 佇列，而不只在 run-loop tickler 輪詢時
// (見 gtk_dispatch_main_queue.c)。Linux 與 Windows;其他平台回傳 FALSE,無法監看時亦然。
gboolean scui_watch_dispatch_main_queue(void);

// One GPU DXCore lists under WSL (gtk_dxcore.c). / WSL 下 DXCore 所列的一張 GPU(gtk_dxcore.c)。
typedef struct {
    char name[128];
    int integrated;
} scui_dxcore_adapter;

// Fills up to capacity entries with the D3D12-capable adapters DXCore lists and
// returns how many; 0 outside WSL, where there is no libdxcore.so.
// 填入 DXCore 所列、支援 D3D12 的介面卡(最多 capacity 個)並回傳個數;WSL 以外沒有 libdxcore.so,回傳 0。
int scui_dxcore_adapters(scui_dxcore_adapter *out, int capacity);

// Hide Others and Show All where macOS's application object is not there to do
// them (gtk_hide_others.c).
//
// Windows: every visible top-level window of another process that is not owned,
// not a tool window, not cloaked, has a minimise box and is not the desktop or
// the taskbar is minimised without activation -- the effect of Win+Home -- and
// remembered. A window of an elevated process is out of reach: Windows refuses
// the request from a lower integrity level, as it does for Win+Home's caller.
// X11: every client the window manager lists (_NET_CLIENT_LIST, or the windows
// carrying WM_STATE under the root) that is not this process's, not a dock,
// desktop or other special type, not transient and not already iconic is sent
// WM_CHANGE_STATE IconicState (XIconifyWindow) and remembered.
// Returns how many were asked; -1 where this is not possible here.
//
// 在沒有 macOS application 物件代勞之處的 Hide Others 與 Show All(gtk_hide_others.c)。
// Windows:其他行程中可見、頂層、沒有擁有者、不是工具視窗、沒有被 cloak、有最小化鈕、且不是桌面或工作列的視窗，
// 一律不啟用地最小化——即 Win+Home 的效果——並記下來。提升權限行程的視窗碰不到:Windows 拒絕較低完整性層級的請求，
// 對 Win+Home 的呼叫者也一樣。
// X11:視窗管理員所列的每個 client(_NET_CLIENT_LIST,或 root 底下帶 WM_STATE 的視窗),只要不屬於本行程、不是 dock、
// 桌面或其他特殊類型、不是 transient、也還沒圖示化，就送出 WM_CHANGE_STATE IconicState(XIconifyWindow)並記下來。
// 回傳送出請求的數量；此處不可能做到時回傳 -1。
int scui_hide_other_applications(void);
// Restores the windows Hide Others minimised that are still minimised, and
// forgets them; how many, or -1 as above.
// 還原 Hide Others 所最小化、且仍是最小化的視窗，然後忘掉它們；回傳數量，或同上回傳 -1。
int scui_show_hidden_applications(void);
// TRUE on Windows and on an X11 display; FALSE under Wayland and on macOS, where
// the application object does it instead.
// Windows 與 X11 顯示上為 TRUE;Wayland 下與 macOS 上為 FALSE(macOS 由 application 物件代勞)。
gboolean scui_hide_others_supported(void);

// One graphics adapter by the identity its platform keeps stable while it is
// present: the DXGI LUID on Windows, the DXCore LUID under WSL
// (gtk_adapter_watch.c).
// 一張繪圖介面卡，以平台在它存在期間保持穩定的識別表示:Windows 上是 DXGI 的 LUID,WSL 下是 DXCore 的 LUID
// (gtk_adapter_watch.c)。
typedef struct {
    guint64 luid;
    char name[128];
} scui_adapter_identity;

// The hardware adapters DXGI lists (Windows) or DXCore lists (WSL), in the
// platform's order; how many. 0 on Linux without DXCore and on macOS.
// DXGI(Windows)或 DXCore(WSL)所列的硬體介面卡，依平台順序；回傳個數。沒有 DXCore 的 Linux 與 macOS 上為 0。
int scui_adapter_identities(scui_adapter_identity *out, int capacity);
// Windows: the LUID of the first hardware adapter DXGI orders for a
// GpuPreference (0 unspecified, 1 minimum power, 2 high performance), the scale
// UserGpuPreferences uses; 0 when there is none, and elsewhere.
// Windows:DXGI 依某個 GpuPreference(0 未指定、1 省電、2 高效能，與 UserGpuPreferences 同一刻度)排出的第一張硬體
// 介面卡的 LUID;沒有時，以及其他平台上，為 0。
guint64 scui_dxgi_preferred_adapter_luid(int preference);
// Starts listening for the adapter set changing and calls `changed` on the GTK
// main thread each time it may have. Returns what it listens to: 0 nothing, 1
// DXCore list polled every 2 s, 2 a DXGI or DXCore notification, 3 kernel
// uevents (Linux with DRM cards). Later calls replace `changed` only.
// 開始監聽介面卡集合的變化，每次可能變化時在 GTK 主執行緒上呼叫 `changed`。回傳監聽的對象:0 無、1 每 2 秒輪詢
// DXCore 清單、2 DXGI 或 DXCore 的通知、3 核心 uevent(有 DRM 顯示卡的 Linux)。之後的呼叫只替換 `changed`。
int scui_adapter_watch_start(void (*changed)(void));
// Whether one kernel uevent message (NUL-separated fields) is a drm or pci
// device being removed or unbound from its driver. Linux only; FALSE elsewhere.
// 一則核心 uevent 訊息(以 NUL 分隔的欄位)是否為 drm 或 pci 裝置被移除或與驅動解除綁定。僅 Linux;其他平台為 FALSE。
gboolean scui_uevent_is_adapter_removal(const char *message, int length);
// Appends a filled and a stroked path (a rectangle and a circle in `bounds`)
// for the renderer warm-up. Nothing on GTK before 4.14, which has no GskPath;
// see gtk_renderer_warmup.c.
// 為 renderer 預熱附加一條填色與一條描邊路徑(`bounds` 中的矩形與圓)。GTK 4.14 之前沒有 GskPath,
// 此時什麼也不做；見 gtk_renderer_warmup.c。
void scui_snapshot_append_warmup_paths(
    GtkSnapshot *snapshot, const graphene_rect_t *bounds, const GdkRGBA *color
);
// Clears the window's focus when it is `widget` or inside it, so the focus-out
// arrives while the widget is still in its window. GtkBackend calls it before
// removing a child. Without it, a focused text field that was removed took
// its focus-out only after it had left the window: on Windows,
// gtk_im_context_ime_focus_out returns early when the widget has no surface
// (gtkimcontextime.c:695 in 4.24.1) and never removes its message filter
// (:742), so the filter outlived the freed IME context and printed
// `GTK_IS_IM_CONTEXT_IME (data)` criticals on every message (P114, 2026-10-30).
// See todo-Gtk.md.
// 當視窗焦點是 `widget` 或在它裡面時清掉焦點，讓 focus-out 在元件還在視窗裡時送達。GtkBackend 在移除子元件前呼叫。
// 少了它，被移除的、持有焦點的文字欄位要等離開視窗後才收到 focus-out:在 Windows 上，元件沒有 surface 時
// gtk_im_context_ime_focus_out 提早 return(4.24.1 的 gtkimcontextime.c:695),不會移除訊息過濾器(:742),
// 過濾器因而活得比已釋放的 IME context 久，每則訊息都印出 `GTK_IS_IM_CONTEXT_IME (data)` 斷言(P114,2026-10-30)。
// 見 todo-Gtk.md。
void scui_release_focus_within(GtkWidget *widget);

// Opens `uri` in the default handler: gtk_uri_launcher_launch on GTK 4.10 and
// later, gtk_show_uri (deprecated there) before it. Chosen at compile time, so
// neither path warns and an older GTK keeps building.
// 以預設程式開啟 `uri`:GTK 4.10 起用 gtk_uri_launcher_launch,之前用 gtk_show_uri
// (在 4.10 起已棄用)。於編譯時選擇，兩條路徑都不會產生警告，舊版 GTK 也照樣能建置。
void scui_show_uri(const char *uri);

// Loads a stylesheet of `length` bytes: gtk_css_provider_load_from_bytes on GTK
// 4.12 and later, gtk_css_provider_load_from_data (deprecated there) before it.
// 載入長度為 `length` 位元組的樣式表:GTK 4.12 起用 gtk_css_provider_load_from_bytes,
// 之前用 gtk_css_provider_load_from_data(在 4.12 起已棄用)。
void scui_css_provider_load(GtkCssProvider *provider, const char *data, gssize length);

// Installs `provider` for `widget` alone, not for the whole display, and returns
// the widget's style context with a reference the caller gives back through
// scui_style_context_remove_own_css_provider. The only way to scope a provider to
// one widget in GTK 4, deprecated in 4.10 with no replacement; a display-wide
// provider per widget made every new widget's style lookup scan every other
// widget's provider (P116 page turns grew with the square of the row count,
// 2026-11-13).
// 只為 `widget` 安裝 `provider`,而不是整個 display,並傳回該 widget 的 style context 與一個參考，由呼叫者經
// scui_style_context_remove_own_css_provider 歸還。這是 GTK 4 中把 provider 限定在單一 widget 的唯一方式，自 4.10 起
// 棄用且沒有替代品；每個 widget 一個 display 範圍的 provider,會讓每個新 widget 查樣式時掃過其他所有 widget 的 provider
// (P116 翻頁的時間隨列數平方成長,2026-11-13)。
GtkStyleContext *scui_widget_add_own_css_provider(GtkWidget *widget, GtkCssProvider *provider, guint priority);

// Removes a provider scui_widget_add_own_css_provider installed, and drops the
// context reference it returned.
// 移除 scui_widget_add_own_css_provider 安裝的 provider,並釋放它傳回的 context 參考。
void scui_style_context_remove_own_css_provider(GtkStyleContext *context, GtkCssProvider *provider);

// Brings the fonts of `widget` and everything in it up to its style now. GTK does that in its next frame, so a label
// measured right after its font changed gave the size of the old one, and the new text was cut off with an ellipsis in it
// (P160 on Linux, 2026-12-29).
// 讓 `widget` 與其中所有內容的字型立即符合它的樣式。GTK 要到下一幀才這樣做，因此字型剛改變就量測的 label 會得到舊字型的尺寸，
// 新的文字便在其中被截成省略號(Linux 上的 P160,2026-12-29)。
void scui_widget_refresh_fonts(GtkWidget *widget);

// Shows and selects `date`: gtk_calendar_set_date on GTK 4.20 and later,
// gtk_calendar_select_day (deprecated there) before it.
// 顯示並選取 `date`:GTK 4.20 起用 gtk_calendar_set_date,之前用 gtk_calendar_select_day
// (在 4.20 起已棄用)。
void scui_calendar_set_date(GtkCalendar *calendar, GDateTime *date);

// gtk_dialog_add_button, which GTK 4.10 deprecated along with GtkDialog. Called
// with deprecation warnings off, as GTK itself does in gtkalertdialog.c: the
// replacement, GtkAlertDialog, builds this same GtkMessageDialog internally (4.24.1)
// and would close a multi-button alert on Escape and lose hide-and-restore stacking.
// gtk_dialog_add_button,GTK 4.10 起連同 GtkDialog 一起棄用。在關閉棄用警告下呼叫，與 GTK
// 自己在 gtkalertdialog.c 中的做法相同：替代品 GtkAlertDialog 內部建立的正是同一個
// GtkMessageDialog(4.24.1),而且會讓多按鈕的 alert 被 Escape 關掉、失去隱藏再還原的堆疊。
void scui_dialog_add_button(GtkDialog *dialog, const char *label, int response_id);

// contentShape(_:eoFill:). `points` holds x, y pairs for `contours` polygons
// whose point counts are in `counts`, in the widget's coordinates; a negative
// `contours` removes the shape. While a widget has a shape, its `can-target`
// follows the pointer so that presses outside the shape reach what is
// underneath. See gtk_helpers.c.
// contentShape(_:eoFill:)。`points` 以 x、y 成對存放 `contours` 個多邊形，各自的點數在 `counts`
// 中，座標為該 widget 的座標;`contours` 為負時移除形狀。widget 有形狀期間，其 `can-target` 跟隨
// 指標，讓形狀外的按壓抵達下方的東西。見 gtk_helpers.c。
void scui_content_shape_set(
    GtkWidget *widget, const double *points, const int *counts, int contours, gboolean even_odd);

// TRUE when (x, y), in the widget's coordinates, is inside its content shape,
// or when it has none. / (x, y)(widget 座標)位於其 content shape 之內、或它沒有形狀時為 TRUE。
gboolean scui_content_shape_contains(GtkWidget *widget, double x, double y);

// allowsHitTesting(_:), combined with the content shape's own use of
// `can-target`. / allowsHitTesting(_:),與 content shape 本身對 `can-target` 的使用合併。
void scui_content_shape_set_hit_testing(GtkWidget *widget, gboolean allows);

// A button press that GTK delivers to the pointer focus of the last motion
// while a fresh pick at the press position finds another widget -- a press
// with no move before it, onto or off a content shape. See gtk_helpers.c.
// GTK 把按鍵按下送往上一次移動時的 pointer focus,但在按下位置重新挑選卻找到另一個 widget——沒有先移動、
// 落在 content shape 上或其外的按下。見 gtk_helpers.c。
enum {
    SCUI_PRESS_PRESSED = 0,
    SCUI_PRESS_MOTION = 1,
    SCUI_PRESS_RELEASED = 2,
};

// Receives such a press, its motions and its release for `target`, the widget
// GTK should have picked, with (x, y) in `target`'s coordinates. `stale` is
// the widget GTK delivers to, or NULL; its chain already gets the events.
// 接收這樣的按下、其移動與放開，`target` 是 GTK 本應挑中的 widget,(x, y) 為 `target` 的座標。`stale`
// 是 GTK 實際送往的 widget(或 NULL);它那條鏈本來就會收到事件。
typedef void (*ScuiPressForwarder)(
    GtkWidget *target, GtkWidget *stale, int phase, guint button, double x, double y);

void scui_content_shape_set_press_forwarder(ScuiPressForwarder forwarder);

// FALSE while a misdirected press is down and `widget` is not on both the fresh
// and the stale target's chains: the forwarder delivers to the fresh chain below them.
// 被送錯的按下尚未放開、且 `widget` 不同時在新舊目標兩條鏈上時為 FALSE:其下的新鏈部分由轉交遞送。
gboolean scui_content_shape_press_reaches(GtkWidget *widget);

#ifdef __cplusplus
}
#endif /* __cplusplus */

#endif /* __GTK_HELPERS_H__ */
