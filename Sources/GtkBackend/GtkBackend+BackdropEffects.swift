import CGtk
import Gtk
import GtkCHelpers
@_spi(Backends) import SwiftCrossUI

// Materials and Liquid Glass, drawn by the container itself in its snapshot; see
// gtk_backdrop.c for the nodes and BackdropEffect.drawing for the recipe.
//
// 材質與 Liquid Glass,由容器在自己的 snapshot 中繪製；節點見 gtk_backdrop.c,配方見 BackdropEffect.drawing。
extension GtkBackend: BackendFeatures.BackdropEffects {
    public func createBackdropContainer(wrapping child: Widget?) -> Widget {
        let container = createContainer()
        if let child {
            insert(child, into: container, at: 0)
        }
        return container
    }

    public func setBackdropEffect(
        _ effect: BackdropEffect,
        shape: BackdropShape,
        ofContainer container: Widget,
        environment: EnvironmentValues
    ) {
        gtk_passthrough_fixed_set_backdrop_interactive(
            container.widgetPointer, effect.isInteractive && effect.isGlass ? 1 : 0
        )
        guard let drawing = effect.drawing(), let pressed = effect.drawing(isPressed: true) else {
            gtk_passthrough_fixed_set_backdrop(container.widgetPointer, nil)
            return
        }
        let flat = FlattenedShapePath(shape.path.actions)
        func components(_ color: SwiftCrossUI.Color.Resolved) -> [Float] {
            [color.red, color.green, color.blue, color.opacity]
        }
        gtk_passthrough_fixed_set_backdrop(
            container.widgetPointer,
            scui_backdrop_new(
                flat.verbs, Int32(flat.verbs.count),
                flat.coords, Int32(flat.coords.count),
                shape.path.fillRule == .evenOdd ? 1 : 0,
                Float(drawing.blurRadius),
                Float(drawing.saturation),
                components(drawing.fill),
                components(pressed.fill),
                components(drawing.edge)
            )
        )
    }

    public func createGlassGroup(wrapping child: Widget) -> Widget {
        let container = createContainer()
        insert(child, into: container, at: 0)
        gtk_passthrough_fixed_set_glass_group(container.widgetPointer, 1)
        return container
    }

    /// Glass here does not merge, so the spacing changes nothing.
    /// 此處的玻璃不會融合，因此間距不影響任何東西。
    public func setGlassGroupSpacing(_ spacing: Double, ofGroup group: Widget) {}
}
