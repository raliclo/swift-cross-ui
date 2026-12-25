import CGtk

extension Picture {
    public func setPath(_ path: String) {
        gtk_picture_set_filename(opaquePointer, path)
    }

    public func setPaintable(_ paintable: OpaquePointer) {
        gtk_picture_set_paintable(opaquePointer, paintable)
    }

    /// Shows a paintable and gives it the caller's reference, so it goes when the picture lets go of it.
    /// `gtk_picture_set_paintable` takes a reference of its own and leaves the caller's.
    /// 顯示一個 paintable 並交出呼叫者的參照，所以 picture 放開它時它就會消失。`gtk_picture_set_paintable` 會另取自己的參照，
    /// 呼叫者的那一個則留著。
    public func takePaintable(_ paintable: OpaquePointer) {
        setPaintable(paintable)
        g_object_unref(UnsafeMutableRawPointer(paintable))
    }
}
