package dev.swiftcrossui.androidbackend

import android.view.Surface
import android.view.SurfaceHolder

/**
 * Forwards a Mesh3DView's `SurfaceHolder` events to Swift, and does nothing else.
 *
 * The renderer is C (`Sources/AndroidBackendShim/mesh3d.c`): EGL and OpenGL ES 2.0 on the
 * `ANativeWindow` of a plain `SurfaceView`, on a thread of its own. This class exists only
 * because `SurfaceHolder.Callback` is an interface and Swift cannot implement one through
 * JNI. `renderer` holds the Swift `Mesh3DRenderer`; the view keeps this callback as its
 * tag, which is how Swift finds the renderer again from the view.
 *
 * To be folded into the generic `SwiftCallback` forwarder of the Android-JNI plan
 * (branch ajni-forwarders) once that lands; it was kept separate so the two branches did
 * not depend on each other (2026-12-17).
 *
 * 把 Mesh3DView 的 `SurfaceHolder` 事件轉給 Swift,除此之外什麼都不做。
 *
 * renderer 寫在 C 裡(`Sources/AndroidBackendShim/mesh3d.c`):在一個普通 `SurfaceView` 的 `ANativeWindow`
 * 上以 EGL 與 OpenGL ES 2.0 繪製、用自己的執行緒。這個類別存在只因為 `SurfaceHolder.Callback` 是介面，而 Swift
 * 無法經由 JNI 實作介面。`renderer` 持有 Swift 的 `Mesh3DRenderer`;view 以這個 callback 作為它的 tag,Swift
 * 由此從 view 找回 renderer。
 *
 * 待 Android-JNI 計畫的通用 `SwiftCallback` 轉接類別(分支 ajni-forwarders)合入後併入它;先分開，是為了讓兩個分支
 * 互不依賴(2026-12-17)。
 */
class Mesh3DSurfaceCallback(val renderer: SwiftObject) : SurfaceHolder.Callback {
    override fun surfaceCreated(holder: SurfaceHolder) {
        swiftSurfaceCreated(holder.surface)
    }

    override fun surfaceChanged(holder: SurfaceHolder, format: Int, width: Int, height: Int) {
        swiftSurfaceChanged(width, height)
    }

    override fun surfaceDestroyed(holder: SurfaceHolder) {
        swiftSurfaceDestroyed()
    }

    external fun swiftSurfaceCreated(surface: Surface)

    external fun swiftSurfaceChanged(width: Int, height: Int)

    external fun swiftSurfaceDestroyed()
}
