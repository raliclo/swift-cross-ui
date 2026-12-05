import DefaultBackend
import SwiftCrossUI

// P2 Windows repro app:
// - #449 WinUIBackend Picker option updating code.
// - #471 WinUIBackend TextEditor has a thin border when not focused.
// - #401 Disable full screen button when window resizing is disabled.
// - #390 Disabled buttons do not appear disabled.
//
// Build this file as a standalone app target.

@main
@HotReloadable
struct P2ControlsAndStylingWinUIApp: App {
    @State var windowResizable = false

    var body: some Scene {
        WindowGroup("P2 WinUI controls and styling") {
            #hotReloadable {
                P2ControlsAndStylingView(windowResizable: $windowResizable)
                    .windowResizeBehavior(windowResizable ? .enabled : .disabled)
            }
        }
        // Test builds honor defaultSize in actualView; phones must use their viewport.
        // 測試建置的 actualView 會採用 defaultSize；手機應依自身視口排版。
        #if !os(iOS) && !os(Android)
        .defaultSize(width: 620, height: 520)
        #endif
    }
}

struct P2ControlsAndStylingView: View {
    @Binding var windowResizable: Bool

    @State var useExpandedPickerOptions = false
    @State var selectedFlavor: String? = "Vanilla"
    @State var pickerChangeCount = 0
    @State var text = """
        Click outside this TextEditor.
        On WinUI, the unfocused TextEditor should not show a thin border.
        """
    @State var enabled = false
    // Counted in the button's own label, so a press is visible on a capture. The
    // action used to be empty, and "this one must act whatever the row state" could
    // not be shown by anything. In the label rather than on a new line so nothing
    // below moves.
    // 計數寫在按鈕自己的標籤裡,按下與否在擷圖上看得見。它的動作以前是空的,「不論該列狀態如何都必須
    // 有作用」沒有任何東西能證明。放在標籤而非新的一行,下方的東西就不會移動。
    @State var alwaysEnabledPresses = 0

    var pickerOptions: [String] {
        if useExpandedPickerOptions {
            return ["Vanilla", "Chocolate", "Strawberry", "Mint", "Coffee"]
        } else {
            return ["Vanilla", "Chocolate"]
        }
    }

    private var buttonControls: some View {
        Group {
            Button("Disabled action") {}
                .disabled(!enabled)

            Button("Always enabled (\(alwaysEnabledPresses))") {
                alwaysEnabledPresses += 1
            }

            Toggle("Disabled toggle", isOn: $enabled)
                .disabled(true)
        }
    }

    var body: some View {
        #if os(iOS) || os(Android)
        GeometryReader { proxy in
            content(availableWidth: Double(proxy.size.width))
        }
        #else
        content(availableWidth: nil)
        #endif
    }

    private func content(availableWidth: Double?) -> some View {
        VStack(spacing: 16) {
            Text("P2: control updates and visual states")
                .font(.system(size: 18))

            VStack(alignment: .leading, spacing: 8) {
                #if os(iOS) || os(Android)
                HStack {
                    Text("Expanded Picker options")
                    Spacer()
                    Toggle("", isOn: $useExpandedPickerOptions)
                        .labelsHidden()
                        .accessibilityLabel("Picker options switch")
                }
                #else
                Toggle("Use expanded Picker options", isOn: $useExpandedPickerOptions)
                #endif

                HStack(spacing: 8) {
                    Text("Flavor")
                        .frame(width: 70, alignment: .leading)

                    Picker(of: pickerOptions, selection: $selectedFlavor)
                        .pickerStyle(.menu)
                        .frame(width: 220, height: 32)

                    Button("Reset") {
                        selectedFlavor = "Vanilla"
                        pickerChangeCount = 0
                    }
                }

                Text(
                    "Selected: \(selectedFlavor ?? "nil"), options: \(pickerOptions.count), changes: \(pickerChangeCount)"
                )
                Text("Expected: dropdown stays open, selected flavor changes, and options update after toggling.")
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .onChange(of: useExpandedPickerOptions) {
                print("P2 options: \(pickerOptions.count)")
            }
            .onChange(of: selectedFlavor) {
                pickerChangeCount += 1
            }

            VStack(alignment: .leading, spacing: 8) {
                Text("TextEditor border check")

                HStack {
                    Button("Set 12345") {
                        text = "12345"
                    }

                    Button("Clear") {
                        text = ""
                    }

                    Text("Length: \(text.count)")
                }

                TextEditor(text: $text)
                    #if os(iOS) || os(Android)
                    .frame(height: 150, alignment: .leading)
                    .frame(maxWidth: .infinity)
                    #else
                    .frame(width: 560, height: 150, alignment: .leading)
                    #endif
                Text("Expected: no thin border when unfocused, no missed keystrokes, caret remains usable.")
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            VStack(alignment: .leading, spacing: 8) {
                #if os(iOS) || os(Android)
                HStack {
                    Text("Enable button row")
                    Spacer()
                    Toggle("", isOn: $enabled)
                        .labelsHidden()
                        .accessibilityLabel("Enable actions switch")
                }
                #else
                Toggle("Enable button row", isOn: $enabled)
                #endif

                #if os(iOS) || os(Android)
                VStack(alignment: .leading) { buttonControls }
                #else
                HStack { buttonControls }
                #endif

                Text("Expected: disabled controls should be visibly distinct.")

                // Button roles. Two buttons with the same label, differing only
                // in role, so the platform's warning styling is the only thing
                // that can distinguish them. A destructive button keeps the
                // ordinary bezel and its label turns red, as on AppKit (P82);
                // every shipped backend draws it.
                //
                // The plain one is the control, and it is what makes this a
                // test: a red button alone proves nothing, since the theme could
                // be painting every button that way.
                //
                // 按鈕 role。兩個標籤相同、僅 role 不同的按鈕，如此平台的示警樣式就是唯一能區分它們的東西。
                // 危險按鈕保留一般外框、標籤變成紅色，與 AppKit 相同(P82);每個已發布的 backend 都會畫出來。
                //
                // 那個沒有 role 的是對照組，也正是讓這成為一項測試的關鍵：單獨一顆紅色按鈕什麼也
                // 證明不了，因為主題有可能把每一顆按鈕都畫成那樣。
                HStack {
                    Button("Delete") {}

                    Button("Delete", role: .destructive) {}

                    Button("Cancel", role: .cancel) {}
                }

                Text("Expected: the second Delete warns; the first and Cancel do not.")
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            VStack(alignment: .leading, spacing: 8) {
                Toggle("Allow window resizing", isOn: $windowResizable)
                Text("Expected: disabled resizing should also disable the full screen button.")
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .fixedSize(horizontal: false, vertical: availableWidth != nil)
        .frame(width: availableWidth.map { max(0, $0 - 40) }, alignment: .leading)
        .padding(20)
    }
}
