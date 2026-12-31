# Mobile: AndroidBackend on JNI + NDK, device features, iOS 27 gaps

Branch: `Android-JNI` (from develop 23d1301a, 2026-12-17). Owner: Swift-Cross-UI-M6.
The user's decisions (2026-12-17): route B (a few generic forwarding classes, logic
in Swift) together with route C (NDK where the NDK has the API); then the ten device
features on that architecture, with no new feature-specific Kotlin file; work split
across subagents on their own branches, integrated on `Android-JNI`.

分支:`Android-JNI`(由 develop 23d1301a 開出,2026-12-17)。負責:Swift-Cross-UI-M6。
使用者的決定(2026-12-17):路線 B(少數通用轉接類別、邏輯放在 Swift)並同時做路線 C(NDK 有 API 的
地方改走 NDK);之後在這個架構上寫十項裝置功能，不再新增功能專用的 Kotlin 檔;工作分給多個子 agent、
各用自己的分支，最後在 `Android-JNI` 上整合。

---

## 1. Why / 為什麼

`Sources/AndroidBackend/Kotlin` is about 13,900 lines in 81 files; 66 of them subclass
an Android class and override methods. JNI lets Swift call Java; it does not let
Swift subclass a Java class or implement a Java interface, which is the only reason
those files exist. Their logic (layout, gestures, scrolling, visual effects, date
wheels) does not have to live in Kotlin. The NDK has no UI widget API, so drawing
everything natively (route A, Flutter's approach) would lose native widgets,
TalkBack, IME and WebView; not taken. `Vendor/flutter` (shallow submodule, update =
none) is kept only to read how Flutter's Android embedding does JNI, surfaces and
input, not to build.

`Sources/AndroidBackend/Kotlin` 約 13,900 行、81 個檔案，其中 66 個繼承 Android 類別並覆寫方法。JNI 讓
Swift 能呼叫 Java,但不能繼承 Java 類別或實作 Java 介面——這是那些檔案存在的唯一原因;其邏輯不必放在
Kotlin。NDK 沒有 UI 元件 API,全部自繪(路線 A,Flutter 的做法)會失去原生元件、TalkBack、輸入法與
WebView,不採用。`Vendor/flutter`(淺層子模組,update = none)只用來參考 Flutter 的 Android embedding
如何處理 JNI、surface 與輸入，不建置。

## 2. Target architecture / 目標架構

The app is pure Swift. Inside AndroidBackend, Kotlin is a fixed set of logic-free
forwarders. Each holds a `SwiftObject` handle and forwards hooks to Swift through
`external fun`. A hook mask set from Swift decides which hooks cross JNI; an unused
hook calls `super` without leaving Kotlin, so a plain container does not pay for
`onDraw` or `dispatchTouchEvent` every frame.

App 是純 Swift。AndroidBackend 內的 Kotlin 是一組固定、不含邏輯的轉接類別，各持有一個 `SwiftObject`
handle,經 `external fun` 把 hook 轉給 Swift。由 Swift 設定的 hook 遮罩決定哪些 hook 跨 JNI;沒用到的
hook 直接呼叫 `super`,所以一般容器不必每幀為 `onDraw` 或 `dispatchTouchEvent` 付出成本。

| Forwarder | Replaces (today) | Hooks |
|---|---|---|
| `SwiftViewGroup : ViewGroup` | CustomContainer, RootScrollHost(+Stage), ScrollGestureContainer, ContinuousGestureContainer, KeyEventContainer, SplitContainer, TableContainer, VisualEffectContainer, GeometricEffectContainer, CornerRadiusContainer, HoverContainer, PointerHoverContainer, FocusableContainer, ScrollContainer, RepresentingView, FragmentRepresentingView, ShortcutHostLayout, CustomButton, ViewLabelToggleButton, date-picker frames | measure, layout, draw / dispatchDraw, touch (dispatch / intercept / on), generic motion, hover, keys, attach / detach, size change, child drawing order, layout params, accessibility node info, scroll change |
| `SwiftView : View` | PathView, GradientWidget, MaterialSymbolView, WheelColumn, InlineCalendarView, Date/TimeWheels | measure, draw, touch, accessibility |
| `SwiftEditText : AppCompatEditText` | CustomEditText, SecureEditText | text change, draw, touch, keys, input type |
| `SwiftCallback` (one class, many interfaces) | ViewOnClick / LongClick / ContextClick, ButtonPressListener, SecondaryClickListener, DropListener, CustomOnCheckedChange, CustomMenuItemClick, CustomPopupDismiss, ListItemSelected, SwiftRowRecycler, SwiftFocusChangeListener, SwiftUnhandledKeyListener, ActivityListener, BackNavigation, activityresults/*Callback, SwiftAction | `invoke(id, args): Any?` |
| `SwiftActivityResults` | FilesActivityContract, folder picker, every new picker and permission request | one launcher per contract, registered before the first activity starts |
| `SwiftDialogFragment`, `SwiftBottomSheet` | AlertFragment, CustomSheet, Date/TimeButton dialogs | lifecycle, back |
| Kept, thinned | ScuiWindowActivity, ScuiFixedSizeWindowActivity, OverlayService, CustomSlider, CustomSpinner, CustomNumberPicker, CustomWebView, CustomPopupWindow, CustomListAdapter | only the overrides Android requires |

Estimate: Kotlin from ~13,900 to ~1,500-2,500 lines (rough, not checked file by file).
估計:Kotlin 由約 13,900 行降到約 1,500-2,500 行(粗估，未逐檔核對)。

### NDK (route C), through the C target `AndroidBackendShim` / 經由 C target `AndroidBackendShim`

| Today | NDK |
|---|---|
| FrameClockCallback.kt (Choreographer) | `AChoreographer_postFrameCallback64` |
| Mesh3DSurfaceView.kt (GLSurfaceView, 629 lines) | `ANativeWindow_fromSurface` + EGL on a `SurfaceView` |
| new: sensors | `ASensorManager` / `ASensorEventQueue` on an `ALooper` |
| new: camera preview | `ACameraManager` / `ACameraCaptureSession` into an `ANativeWindow` |
| font enumeration | `ASystemFontIterator`, `AFont_*` |
| bitmap pixels | `AndroidBitmap_lockPixels` |

## 3. Preconditions and risks / 先決條件與風險

1. **JNI call cost.** Package.swift records that swift-java looks every method up by
   name (P96's first frame, 2026-10-24). Route B moves per-frame hooks across JNI, so
   method IDs are cached first (fork raliclo/swift-java, on a branch). Measured with
   section 4 before and after.
2. **No regression on any shipped backend.** Every phase keeps both Android CI sweep
   parts and `testapp/androidUnitTests` green.
3. **Drawing through JNI** costs one call per Canvas op. Heavy drawers are measured
   one by one; if needed they draw into an `AndroidBitmap` from Swift or batch ops.
4. **Local limits (measured 2026-12-17 on M6).** The local emulator is 37.2.12, older than
   the 37.3.9 the sweep requires; the external drive has about 64 GB free and one Android
   build is about 7.5 GB; a single P2 Android compile was stopped for low system memory
   (32 GB). Where subagents build is open: see 5.1.

1. **JNI 呼叫成本**:swift-java 每次呼叫都以名稱查找方法(P96 第一幀,2026-10-24)。路線 B 讓每幀的 hook
   跨 JNI,所以先快取 method ID(fork raliclo/swift-java 的分支),以第 4 節量測前後。
2. **任何已發布 backend 都不得退步**:每個階段都要讓 Android CI 兩段 sweep 與 androidUnitTests 全綠。
3. **經 JNI 繪圖**每個 Canvas 操作一次呼叫。重度繪圖者逐一量測，必要時改畫進 `AndroidBitmap` 或批次化。
4. **本地限制(2026-12-17 實測)**:M6 的本地模擬器 37.2.12,比 sweep 要求的 37.3.9 舊;外接碟約剩 64 GB,一份 Android
   建置約 7.5 GB;一次 P2 Android 編譯就因系統記憶體不足(32 GB)被停止。在哪裡建置見 5.1。

## 4. Comparing performance on CI / 在 CI 上比較效能

Runner-to-runner variance is larger than most of the differences we care about, so
the comparison never sets one run against another. One job builds both refs and
measures them on the same emulator, interleaved A B A B, N rounds.

不同 runner 之間的差異，比我們關心的多數差距還大，所以比較從不拿一次 run 對另一次 run。由同一個 job
建置兩個 ref,在同一台模擬器上交錯量測 A B A B,共 N 輪。

- Workflow `perf-compare.yml`, `workflow_dispatch` with `base` (default develop),
  `head`, `apps` (default `P2 P8 P96 P117 P132`), `rounds` (default 10).
- Metrics per app and round: cold start to first frame (logcat `Displayed` and the
  app's own first-frame log); frame time p50 / p90 / p99 and jank % from
  `dumpsys gfxinfo <pkg> framestats` over a scripted scroll; the P132 bench numbers;
  JNI calls per frame (counter compiled in under `SCUI_JNI_COUNT=1`); `dumpsys
  meminfo` PSS; APK size and Kotlin line count (exact, not sampled).
- Output: `perf-compare.csv2` (every sample) and a job-summary table with base
  median, head median, change, and a bootstrap 95% interval. A change is reported
  only when the interval excludes zero.
- The same numbers on iOS, as a separate job, when an iOS change is in scope.

- Workflow `perf-compare.yml`,以 `workflow_dispatch` 傳入 `base`(預設 develop)、`head`、`apps`
  (預設 `P2 P8 P96 P117 P132`)、`rounds`(預設 10)。
- 每支 app 每輪量測：冷啟動到第一幀;以腳本捲動時 `dumpsys gfxinfo framestats` 的幀時間 p50/p90/p99 與
  jank 比例;P132 bench;每幀 JNI 呼叫數(`SCUI_JNI_COUNT=1` 時才編入的計數器);`dumpsys meminfo` PSS;
  APK 大小與 Kotlin 行數(精確值，非取樣)。
- 輸出:`perf-compare.csv2`(每個樣本)與 job summary 表格(base 中位數、head 中位數、變化、bootstrap
  95% 區間)。只有區間不含 0 時才回報為差異。
- iOS 有變更時，另開一個 job 量同樣的數字。

## 5. Work split / 工作分配

Each subagent works on its own branch from `Android-JNI`, compiles Android locally,
pushes, and runs CI on its branch. I integrate each green branch into `Android-JNI`
(rebase, linear history) and rerun the full CI there. Nothing goes to develop
without the user's go.

每個子 agent 由 `Android-JNI` 開自己的分支，在本地編譯 Android、推送，並在自己的分支上跑 CI。我把每個
全綠的分支整合進 `Android-JNI`(rebase、線性歷史),並在那裡重跑完整 CI。沒有使用者同意，不進 develop。

| Wave | Branch | Task | Depends on |
|---|---|---|---|
| 1 | `ajni-forwarders` | `SwiftViewGroup`, `SwiftView`, `SwiftEditText`, `SwiftCallback`, `SwiftActivityResults`, `SwiftDialogFragment` and their Swift bindings; move FrameClock, ViewOnClick and one container as proof | — |
| 1 | `ajni-jni-cache` | swift-java method-ID cache (raliclo/swift-java branch) + pin on this branch | — |
| 1 | `ajni-ndk-choreographer` | `AChoreographer` frame clock; delete FrameClockCallback.kt | — |
| 1 | `ajni-ndk-mesh3d` | Mesh3D on `ANativeWindow` + EGL | — |
| 1 | `ajni-perf-ci` | `perf-compare.yml` (section 4), `SCUI_JNI_COUNT`, first baseline | — |
| 2 | `ajni-listeners` | all listener files → `SwiftCallback` | forwarders |
| 2 | `ajni-containers-simple` | Representing, Focusable, CornerRadius, Hover, PointerHover, Geometric, Scroll, Split, ShortcutHost, KeyEvent | forwarders |
| 2 | `ajni-containers-gesture` | ScrollGesture, ContinuousGesture, CustomContainer, CustomButton, ViewLabelToggleButton | forwarders |
| 2 | `ajni-drawers` | PathView, GradientWidget, MaterialSymbols, VisualEffectContainer, TableContainer | forwarders |
| 2 | `ajni-datepickers` | datepickers/* | forwarders |
| 2 | `ajni-text-dialogs` | Custom/SecureEditText, AlertFragment, CustomSheet, popups, thinned widgets | forwarders |
| 3 | `ajni-roothost` | RootScrollHost (1,031 lines), last | wave 2 |
| 3 | `ajni-ndk-fonts-bitmaps` | `ASystemFontIterator`, `AndroidBitmap_*` | forwarders |
| 4 | `dev-<feature>` (×10) | device features, section 6, all five backends | wave 3, and the user's answer on `.unavailable` |

### 5.1 Execution status and open decisions (2026-12-17) / 執行狀態與待決事項

Done on `Android-JNI`: this plan, `Vendor/flutter`, the Kotlin inventory, the iOS 27 review. No code has changed yet; no subagent has started.

Handed to **Swift-Cross-UI-M4** (the user, 2026-12-17) to follow up: start wave 1 from this plan on its own machine. M6 (this plan's author) is memory-bound for Android builds.

Open decisions for the user / 待使用者決定:

1. **Where subagents build.** (a) No local build: each subagent pushes its branch and CI builds and tests it (parallel; costs CI time). (b) Local builds one at a time under `testapp/test_support/platform_lock.zsh android`. (c) Local builds in parallel on a machine with enough memory. / 子 agent 在哪裡建置：(a) 不在本地建置，推分支由 CI 建置測試;(b) 本地以 platform_lock 一次一個;(c) 在記憶體足夠的機器上本地並行。
2. **An android-only CI dispatch.** A `workflow_dispatch` input in `ci.yml` that runs only `android` (both parts) and `lint` for `ajni-*` branches; the full CI still runs on `Android-JNI` at each integration. / 在 `ci.yml` 加一個只跑 `android` 與 `lint` 的手動觸發選項，供 `ajni-*` 分支使用;每次整合到 `Android-JNI` 時仍跑完整 CI。
3. **`.unavailable` for missing hardware** (section 6), before wave 4. / 缺少硬體時回報 `.unavailable`(第 6 節),第 4 波開始前決定。
4. **iOS 27 items** (section 7): who fixes A2 (custom URL schemes not received under scenes) and the rest. / iOS 27 項目(第 7 節)由誰處理，尤其 A2(scene 下收不到自訂 URL scheme)。

**Decided by the user (2026-12-17, to M4) / 使用者已決定(2026-12-17,對 M4):**

1. (a) No local build: subagents push `ajni-*` branches and CI builds and tests them (M4 has 16 GB and no local emulator). / (a) 不在本地建置：子 agent 推 `ajni-*` 分支，由 CI 建置測試(M4 只有 16 GB、本機沒有模擬器)。
2. Yes: `ci.yml` input `only: android` runs `android` (both parts) and `lint`; `gh workflow run ci.yml --ref ajni-<x> -f only=android`. / 是：`ci.yml` 的 `only: android` 只跑 `android`(兩段)與 `lint`。
3. Yes, for missing hardware only: the feature is implemented; `.unavailable` is reported at run time when the device lacks the hardware. "To verify" cells still need the demonstration first. / 可以，限缺硬體：功能照樣實作，裝置確實沒有硬體時於執行期回報 `.unavailable`;「待驗證」格仍須先證明。
4. M4 fixes A2 first, on a short-lived branch from develop; the other iOS 27 items come after Android wave 1. / M4 先修 A2(由 develop 開短命分支),其餘 iOS 27 項目排在 Android 第 1 波之後。

## 6. Device features: protocol design / 裝置功能：協定設計

- **Two layers.** A `BackendFeatures.X` protocol (main-actor, callback-based, like
  `FileOpenDialogs`) that each backend implements, and a public Swift API on top (an
  environment action like `chooseFile`, an `AsyncSequence`, or a view modifier).
  Where SwiftUI or an Apple framework already has a shape, it is mirrored.
- **Device services follow the OS, not the UI toolkit.** Location on macOS is
  CoreLocation whether the UI is AppKit or GTK; on Windows it is WinRT whether the UI
  is WinUI or GTK. They live in a per-OS provider shared by both backends on that OS;
  only presentation (pickers, prompts) needs the backend's window.
- **No hardware is not "not implemented".** Every backend implements every protocol
  (CLAUDE.md). A desktop without GPS or an accelerometer reports `.unavailable` at run
  time, as iOS reports `isAccelerometerAvailable == false`. **Needs the user's
  confirmation before wave 4.**
- **One permission model.** `DevicePermission` (`.location(.whenInUse / .always)`,
  `.camera`, `.microphone`, `.notifications`, `.motion`, `.contacts`) with `status`
  and `request() async`. Android: `RequestPermission` through `SwiftActivityResults`
  plus manifest entries; iOS: Info.plist usage strings; both generated from one list.
- **Streams stop on cancellation** (battery).

- **兩層**:每個 backend 實作的 `BackendFeatures.X` 協定，其上是公開 Swift API(environment action、
  `AsyncSequence` 或 view modifier)。SwiftUI 或 Apple 框架已有的形狀就照著做。
- **裝置服務跟著作業系統，不跟 UI toolkit**:同一 OS 上兩個 backend 共用一份 provider;只有呈現需要視窗。
- **沒有硬體不等於沒實作**:桌機沒有 GPS 或加速度計時於執行期回報 `.unavailable`,如同 iOS 的
  `isAccelerometerAvailable == false`。**第 4 波開始前需使用者確認。**
- **單一權限模型**,Android 與 iOS 的宣告由同一份清單產生。
- **取消即停止**(省電)。

| Feature | Public API (proposed) | iOS | Android | macOS (AppKit + GTK) | Windows (WinUI + GTK) | Linux (GTK) |
|---|---|---|---|---|---|---|
| Location (P147) | module `SwiftCrossUILocation`: `LocationUpdates(accuracy:distanceFilter:)`: `AsyncSequence` of `Location`; `.currentLocation(timeout:)`; `DevicePermission.location(.whenInUse / .always)` | `CLLocationManager` (`liveUpdates` takes neither an accuracy nor a distance) | platform `LocationManager` (FUSED_PROVIDER; no Play Services) | `CLLocationManager` | `Geolocator`, permission from `AppCapability` | GeoClue; in a sandbox the portal `Location` |
| Sensors (P151) | module `SwiftCrossUIMotion`: `MotionUpdates(.accelerometer / .gyroscope / .magnetometer / .deviceMotion, interval:)`; m/s², rad/s, µT; x right, y up, z out of the screen, at rest +9.81 upwards; `DevicePermission.motion` | `CMMotionManager` (g, sign turned); `.restricted` from iOS 27.2 is `.notAuthorized` | NDK `ASensorManager` on the main `ALooper`; off in the background | `AppleSPUHIDDevice` through IOKit on a MacBook (no public class; `CMMotionManager` is not on macOS); a desktop Mac and every magnetometer → `.unavailable` | `Windows.Devices.Sensors` (g and degrees, sign turned) | the kernel's IIO devices with iio-sensor-proxy's matrices and sign; the proxy itself has no numbers |
| Camera capture (P152) | module `SwiftCrossUICamera`: `@Environment(\.captureMedia)`: `try await captureMedia()` → `CapturedMedia?` (`url`, `mimeType`; nil when closed); photos only | `UIImagePickerController(.camera)` | `ACTION_IMAGE_CAPTURE`, written to a `FileProvider` URI with an explicit grant | a sheet of the module with a preview; `AVCapturePhotoOutput` | the same sheet, a PNG of the picture shown; not `CameraCaptureUI`, which is for packaged apps and starts the Camera app | the same sheet; there is no portal for a photo |
| Camera preview (P153) | the same module: `CameraPreview(session: CameraSession(position:isMirrored:), contentMode:) { phase in }`; `DevicePermission.camera` | `AVCaptureSession` and its preview layer | NDK `ACameraManager` on a `TextureView`; closed in the background | as iOS; GTK draws the pictures of `AVCaptureVideoDataOutput` | Media Foundation's source reader (one C file for WinUI and GTK), not `MediaCapture`, a WinRT layer over the same camera service | GStreamer over PipeWire or V4L2, loaded at run time; in a sandbox the portal `Camera` |
| Photo picker (P149) | module `SwiftCrossUIPhotos`: `PhotosPicker(selection:maxSelectionCount:matching:)` + `@Environment(\.choosePhotos)` → `[PhotosPickerItem]`, read with `loadFile()` / `loadData()`; empty when closed | `PHPickerViewController` | `MediaStore.ACTION_PICK_IMAGES`, copied through a file descriptor | `PHPickerViewController` in a sheet | `IFileOpenDialog` on Pictures with thumbnails (`FileOpenPicker` does not open as administrator and has no limit) | `GtkFileDialog` with an image filter, which is the portal's `FileChooser` where a desktop has it |
| Contact picker (P150) | module `SwiftCrossUIContacts`: `@Environment(\.chooseContacts)`: `chooseContacts(allowsMultipleSelection:requesting:)` → `[Contact]`; empty when closed | `CNContactPickerViewController` | API 37 `ACTION_PICK_CONTACTS`; before it `ACTION_PICK` of one number or address at a time, no `READ_CONTACTS` | `CNContactPicker` | `IFileOpenDialog` on the Contacts folder: `.contact` and vCard. `ContactPicker` cannot serve a desktop app (0x8000000E, no `IInitializeWithWindow`) and its provider, People, is gone since 24H2 | Evolution Data Server (`libebook`, loaded when used) in GtkBackend's own list; without it a vCard file. No contacts portal exists (2026-12-24) |
| Notifications | `Notifications.schedule(_:)`, `.ongoingProgress(...)` | `UNUserNotificationCenter`, ActivityKit | `NotificationManager`; API 37 `ProgressStyle` | `UNUserNotificationCenter` | Toast | portal `Notification` |
| Haptics (P143) | `.sensoryFeedback(_:trigger:)`, `@Environment(\.playSensoryFeedback)` | `UIFeedbackGenerator` | `performHapticFeedback`, `Vibrator.hasVibrator` | `NSHapticFeedbackManager` | `InputHapticsManager`, then `VibrationDevice`; `.unavailable` without either device | feedbackd, then evdev `FF_HAPTIC` / `FF_RUMBLE`; `.unavailable` without either device |
| Biometrics (P148) | module `SwiftCrossUIAuthentication`: `@Environment(\.authenticate)`: `authenticate(reason, policy:)`, `.availability(of:)`, `.biometryType` | `LAContext` | `BiometricPrompt` (class 3) via SwiftCallback and one subclass, `SwiftBiometricCallback` | `LAContext` | `UserConsentVerifier`, else the account password (`CredUI`, `LogonUser`) | fprintd for a finger, PAM for the password; polkit needs a root-installed action, so it is not used |
| Share (P144) | `ShareLink(item:)` + `@Environment(\.share)` | `UIActivityViewController` | `createChooser(ACTION_SEND)`, `FileProvider` with an explicit grant | `NSSharingServicePicker` | `DataTransferManager` | no share portal exists (xdg-desktop-portal #12 open, 2026-12-22); GtkBackend's own sheet: copy, mail, apps that open the item |
| Handoff (P155) | core: `.userActivity(_:isActive:_:)`, `.userActivity(_:element:_:)`, `.onContinueUserActivity(_:perform:)` with `UserActivity` (NSUserActivity's names); `UserActivity.link`, `UserActivities.status(of:)` | `NSUserActivity`: Handoff, Spotlight, Siri; back through the scene | API 37 Continue On, `setHandoffEnabled`; below it `onProvideAssistContent` (assistant, Recents) and the link | `NSUserActivity` on the window; back through the app delegate, whose method GtkBackend adds to GTK's | `UserActivityChannel` and a session for the window: this PC only (Recall). Another device: Resume, which needs the app's server and Microsoft's approval; both end in the link | no such service exists; KDE Connect carries the link to a paired device from the share sheet, and a running app hears it arrive |

**Location and authentication are modules of their own (2026-12-23).** An app that uses one adds the product
and the import; `DevicePermission` itself is in the core and each service adds its permission. Linked into the
core or behind a backend's conformance, `CLLocationManager` and `LAContext` were in every app (P2 measured with
`nm -u`), and QA1937 asks an app that holds them for a purpose string. `check_unused_services.zsh` guards it.
A later feature with a purpose string belongs in a module too.

位置與驗證各自是獨立的模組(2026-12-23)。使用的 app 加入對應的 product 與 import;`DevicePermission` 本身在核心，各服務再加上自己的權限。
放在核心或 backend 的 conformance 之後時,`CLLocationManager` 與 `LAContext` 出現在每個 app 裡(以 `nm -u` 量測 P2),而 QA1937 要求含有它們的
app 提供用途說明。由 `check_unused_services.zsh` 把關。之後凡是需要用途說明的功能，也應放在模組裡。

| App uses | Product and import | iOS Info.plist | macOS | Android manifest |
|---|---|---|---|---|
| location | `SwiftCrossUILocation` | `NSLocationWhenInUseUsageDescription`; `.always` also `NSLocationAlwaysAndWhenInUseUsageDescription` | `NSLocationUsageDescription`; sandbox or hardened runtime: `com.apple.security.personal-information.location` | `ACCESS_COARSE_LOCATION`, `ACCESS_FINE_LOCATION`; `.always` also `ACCESS_BACKGROUND_LOCATION` |
| authentication | `SwiftCrossUIAuthentication` | `NSFaceIDUsageDescription` | none | `USE_BIOMETRIC` |
| motion sensors | `SwiftCrossUIMotion` | none (`CMMotionManager` is not on Apple's list for `NSMotionUsageDescription`) | none | none down to 5 ms |
| photos | `SwiftCrossUIPhotos` | none: the picker runs in its own process | none | none |
| contacts | `SwiftCrossUIContacts` | none to run; App Store Connect may ask for `NSContactsUsageDescription`, as the binary names Contacts classes | none to run; the same for the Mac App Store | none |
| the camera | `SwiftCrossUICamera` | `NSCameraUsageDescription` | `NSCameraUsageDescription`; sandbox or hardened runtime: `com.apple.security.device.camera` | `CameraPreview`: `CAMERA`; `captureMedia`: the `FileProvider` `${applicationId}.scui.share`, and no permission unless `CAMERA` is declared |
| user activities | none, in the core | `NSUserActivityTypes`; for links `CFBundleURLTypes`; Handoff needs a team signature | the same | `MainActivity` extends `ScuiHandoffActivity` (compile against 37) or `ScuiActivity`; for links a `VIEW` filter |
| none of them | none | none for these | none | none |

"To verify" cells are claims to demonstrate (CLAUDE.md) before any `.unavailable`.
Each feature lands with a P-app, action files for five platforms and a SWEEP_APPS
entry. CI drives most: `adb emu geo fix`, `simctl location set`, virtual sensors,
`adb emu finger touch`, simulator biometric match; the iOS simulator has no camera.

「to verify」的格子是要先證明的主張(CLAUDE.md)。每項功能落地時帶 P-app、五個平台的動作檔與 SWEEP_APPS。
iOS 模擬器沒有相機。

### 6.1 Ahead of wave 4: four services for the healthcare case (user, 2026-12-19) / 第 4 波之前先做的四項服務(使用者,2026-12-19)

The user moved these ahead of wave 4, on this branch, all five backends: WebView camera and microphone, secure credential storage, local notifications, remote push. The iOS default button stays SwiftUI's (borderless, accent-coloured); apps choose `.buttonStyle(.bordered)` themselves. The macOS "invisible 500x500 window" is the system's `TUINSWindow` (TextInputUI), created when a text-input view takes focus: seen in P27 and P38, not in P1; screenshot helpers pick on-screen windows.

使用者把下列四項提到第 4 波之前，在本分支上、五個 backend 全做:WebView 相機與麥克風、憑證安全存放、本機通知、遠端推播。iOS 預設按鈕維持 SwiftUI 的樣子(無外框、強調色文字),要外框由 app 自己設 `.buttonStyle(.bordered)`。macOS 那個「看不見的 500×500 視窗」是系統 TextInputUI 的 `TUINSWindow`,在可輸入文字的 view 取得焦點時建立(P27、P38 有,P1 沒有);截圖工具只抓畫面上的視窗。

| Branch | P-app | Public API | Backend protocol | iOS / macOS | Android | Windows (WinUI + GTK) | Linux (GTK) |
|---|---|---|---|---|---|---|---|
| `ajni-webview-media` | P135 | `WebView(...).webViewMediaCapture { request in .grant / .deny / .prompt }`; `request.origin`, `request.kinds` (`.camera`, `.microphone`) | `BackendFeatures.WebViewMediaCapture` | `WKUIDelegate.webView(_:requestMediaCapturePermissionFor:...)`; Info.plist `NSCameraUsageDescription` / `NSMicrophoneUsageDescription` | `WebChromeClient.onPermissionRequest` + runtime `CAMERA` / `RECORD_AUDIO` via `SwiftActivityResults.requestPermissions` | WebView2 `PermissionRequested`; WebKitGTK on Windows: `permission-request` | WebKitGTK `permission-request` (`WebKitUserMediaPermissionRequest`) |
| `ajni-secure-storage` | P136 | `SecureStorage` (`set(_:for:)`, `data(for:)`, `remove(_:)`) and `@SecureStored` | per-OS provider, `BackendFeatures.SecureStorage` | Keychain `SecItem*` (`kSecClassGenericPassword`) | Android Keystore AES-GCM key wrapping values in app-private storage | Credential Manager `CredWriteW` / `CredReadW` | libsecret (`secret_password_store_sync`) via the Secret Service portal |
| `ajni-notifications` | P137 | `Notifications.requestAuthorization()`, `schedule(_:)`, `cancel(id:)`, `.onNotificationResponse` | per-OS provider, `BackendFeatures.LocalNotifications` | `UNUserNotificationCenter` | `NotificationManager` + `AlarmManager.setExactAndAllowWhileIdle`, `POST_NOTIFICATIONS` | `AppNotificationManager` / toast with a scheduled toast | `GNotification` / portal `Notification`, scheduled by the app's timer while running |
| `ajni-push` | P138 | `RemoteNotifications.register() async throws -> PushToken` (`.apns`, `.fcm`, `.wns`, `.unifiedPush`), `.onRemoteNotification` | per-OS provider, `BackendFeatures.RemoteNotifications` | APNs `registerForRemoteNotifications` | FCM (`firebase-messaging`, needs Play Services and the app's Firebase config); UnifiedPush where Play Services is absent | WNS `PushNotificationManager` | UnifiedPush distributor over D-Bus -- to verify |

Rules for all four: the feature is implemented on every backend (CLAUDE.md); `.unavailable` only when the device lacks the hardware or OS service and it is shown, not asserted; each lands with its P-app, action files for five platforms, expect lines and a SWEEP_APPS entry, and a check that has been seen to fail. Subagents do not build Android locally; full CI runs on each branch (these touch every backend). Branches are integrated here by rebase.

四項共同規則：每個 backend 都要實作(CLAUDE.md);`.unavailable` 只用於裝置確實缺硬體或系統服務，而且要實證；每項都帶 P-app、五個平台的動作檔、expect 行、SWEEP_APPS,且檢查要被看過會失敗。子 agent 不在本地建置 Android;這四條分支動到所有 backend,所以跑完整 CI。以 rebase 整合進本分支。

## 7. iOS 27 gaps (review, 2026-12-17) / iOS 27 缺口(審查,2026-12-17)

CI builds iOS with Xcode 27 on an iOS 27 simulator (ci.yml). Verified against
Apple's updates pages and the iOS 27 release notes unless marked otherwise.
Not implemented here: these go to the user for assignment.

CI 以 Xcode 27、iOS 27 模擬器建置 iOS。除另有標示外，均對照 Apple updates 頁與 iOS 27 release notes。
此處不實作，交由使用者分派。

**A. Build / launch with the iOS 27 SDK**
- A1 scene life cycle is required: done (UIKitBackend.swift:573-584, SceneDelegate :688; template Info.plist has `UIApplicationSceneManifest`).
- A2 **bug**: custom URL schemes are not received. URLs come from `launchOptions[.url]` (UIKitBackend.swift:607) and `application(_:open:options:)` (:621-631), which UIKit no longer calls under scenes; `scene(_:openURLContexts:)` / `connectionOptions.urlContexts` absent. `onOpenURL` misses `myapp://`.
- A3 Swift Bundler's iOS Info.plist has no `UIApplicationSceneManifest` (generator code read; launch not tested).
- A5 deprecated calls (warnings): `UIWindow()` (Window.swift:331, :336), `UIScreen.main` (4 places), `traitCollectionDidChange` (2).
- A6 SwiftUI `@State` is a macro with init-once semantics; swift-cross-ui's `State.init(wrappedValue:)` re-evaluates on every rebuild. `FileDocument` deprecated in favour of `ReadableDocument` / `WritableDocument` / `Document`.
  Done 2026-12-30: document APIs (P162, all five backends): `ReadableDocument`, `WritableDocument`, `Document` with their readers and writers, `DocumentGroup` (new, editing, viewing), `URLDocumentConfiguration`, `fileImporter`, `fileExporter`, `openDocument()` / `newDocument` / `saveDocument`, the File menu, unsaved changes. Not done: `DocumentGroupLaunchScene`, `NewDocumentButton`, versions, reopening the last session, a draft of an untitled document that iOS or Android ends, `previous:` (always `nil`), `FileWrapperDocumentReader` / `Writer` (Foundation has no `FileWrapper` off Apple). / 2026-12-30 完成文件 API(P162,五個 backend):上列各項。未做：`DocumentGroupLaunchScene`、`NewDocumentButton`、版本、重新開啟上次的文件、iOS 或 Android 結束 app 時未命名文件的草稿、`previous:`(一律為 `nil`)、`FileWrapperDocumentReader`／`Writer`(Apple 以外的 Foundation 沒有 `FileWrapper`)。
  Done 2026-12-22: the initial value is evaluated once, on first read (P140, all five backends). / 2026-12-22 完成：初始值只在第一次讀取時求值一次(P140,五個 backend)。

**B. iOS 26 / 27 UI APIs missing**
- Liquid Glass cannot be opted out of when building for iOS 27; no `glassEffect`, `GlassEffectContainer`, `.glass` button styles, materials.
  Done 2026-12-29: `Material` in `background(_:in:)`, `glassEffect`, `GlassEffectContainer`, `.glass` and `.glassProminent` (P156, all five backends). Left out: `glassEffectID`, `glassEffectUnion`, glass transitions, `Material` as a `ShapeStyle`, and opting out of glass. / 2026-12-29 完成：上列各項(P156,五個 backend)。未做：`glassEffectID`、`glassEffectUnion`、玻璃轉場、把 `Material` 當作 `ShapeStyle`,以及退出玻璃外觀。
- TabView is a row of buttons, not `UITabBarController` (no glass tab bar, no minimise); toolbar has no spacer, bottom bar, overflow, `visibilityPriority`.
  Toolbar part done 2026-12-29 (P158, all five backends): `ToolbarSpacer`, `.bottomBar`, overflow by `visibilityPriority`, `toolbarVisibility`. Not done: `ToolbarOverflowMenu`, `topBarPinnedTrailing`, `.tabBar` in `toolbarVisibility`. / 工具列部分於 2026-12-29 完成(P158,五個 backend);`ToolbarOverflowMenu`、`topBarPinnedTrailing` 與 `toolbarVisibility` 的 `.tabBar` 未做。
- iOS 27: `reorderable` / `reorderContainer`, `swipeActions`, item-driven `alert` / `confirmationDialog`, `ContentBuilder`, document APIs, `ConcentricRectangle`, status-bar `toolbarVisibility`, iPhone Duo APIs: all absent.
  Done 2026-12-29: item-driven `alert` / `confirmationDialog`, `ContentBuilder`, `ConcentricRectangle` (P157), status-bar `toolbarVisibility` (P158). Of these only the item overloads, `ContentBuilder`, `visibilityPriority` and `ToolbarPlacement.statusBar` are new in iOS 27; `ConcentricRectangle` and `ToolbarSpacer` are iOS 26, `toolbarVisibility` is iOS 18. / 2026-12-29 完成：以項目驅動的 `alert`／`confirmationDialog`、`ContentBuilder`、`ConcentricRectangle`(P157)、狀態列的 `toolbarVisibility`(P158)。其中只有項目版本、`ContentBuilder`、`visibilityPriority` 與 `ToolbarPlacement.statusBar` 是 iOS 27 新增；`ConcentricRectangle` 與 `ToolbarSpacer` 屬 iOS 26,`toolbarVisibility` 屬 iOS 18。
  Done 2026-12-29: `reorderable()`, `reorderable(collectionID:)`, the four `reorderContainer(for:…)` and `onMove(perform:)`, for `ForEach` in stacks and in `List` (P159, all five backends). Left out: `DropSession.reorderDestination(for:in:)`, dragging several items at once and drops from outside the container. / 2026-12-29 完成：上列各項，用於 stack 與 `List` 中的 `ForEach`(P159,五個 backend)。未做：`DropSession.reorderDestination(for:in:)`、一次拖動多個項目，以及從容器之外放入。
- `TextEditor` has no `AttributedString`; `WebView` has no `WebPage`.
  `WebPage` done 2026-12-31 (P163, all five backends): `WebPage` with `load` (URL, HTML with a base URL, back-forward item), `reload`, `stopLoading`, `backForwardList`, `url`, `title`, `isLoading`, `estimatedProgress`, `callJavaScript`, navigation events and errors, `NavigationDeciding`; `WebView(_ page:)`. Left out: `URLRequest`, data and simulated-request loads, `NavigationPreferences`, response policy, authentication challenges, `DialogPresenting`, `Configuration`, the frame and content world of `callJavaScript`, user agent, inspection, media and full-screen state, PDF and snapshot export, the `webView…` modifiers, `WebView(url: URL?)`. `TextEditor` with `AttributedString` is still open. / `WebPage` 於 2026-12-31 完成(P163,五個 backend):上列各項。未做：`URLRequest`、資料與模擬請求的載入、`NavigationPreferences`、回應政策、驗證要求、`DialogPresenting`、`Configuration`、`callJavaScript` 的 frame 與 content world、user agent、檢查、媒體與全螢幕狀態、PDF 與快照匯出、`webView…` modifier、`WebView(url: URL?)`。`TextEditor` 的 `AttributedString` 仍未做。

**C. Other platform gaps**
- Dynamic Type absent (fixed point sizes, Font+UIFont.swift:33-35).
  Done 2026-12-29: `DynamicTypeSize`, `dynamicTypeSize` in the environment, `.dynamicTypeSize(_:)` with a size or a range, `@ScaledMetric` (P160, all five backends, read at launch and followed live). Left out: custom fonts with `relativeTo:` (`Font` has only the system font); `accessibilityLargeContentViewer`. / 2026-12-29 完成：上列各項(P160,五個 backend,啟動時讀取並即時跟隨)。未做：帶 `relativeTo:` 的自訂字型(`Font` 只有系統字型)、`accessibilityLargeContentViewer`。
- Accessibility partial: no actions, rotors, traits, heading, `accessibilityElement(children:)`.
  Done 2026-12-30 (P161, all five backends): `accessibilityAddTraits` / `accessibilityRemoveTraits`, `accessibilityHeading`, `accessibilityElement(children:)`, `accessibilityAction` (kinds and names), `accessibilityActions`, `accessibilityAdjustableAction`, `accessibilityRotor`. Rotors are real ones on macOS and iOS. AT-SPI, UI Automation and TalkBack have none an app can make, so each becomes two actions there, "<rotor>: next" and "<rotor>: previous", which bring the entry on screen and move the reader to it: accessibility focus on Android, keyboard focus on GTK and WinUI. Not done: `accessibilitySortPriority`, `accessibilityActions(category:)`, `accessibilityRotorEntry(id:in:)`, `textRanges` rotors, `accessibilityRepresentation` / `accessibilityChildren`. / 2026-12-30 完成(P161,五個 backend):上列各項。rotor 在 macOS 與 iOS 上是真正的 rotor。AT-SPI、UI Automation 與 TalkBack 都沒有 app 可自訂的 rotor,因此在那裡每個 rotor 成為兩個動作「<rotor>: next」與「<rotor>: previous」,把項目帶到畫面上並把閱讀器移過去:Android 用無障礙焦點,GTK 與 WinUI 用鍵盤焦點。未做：`accessibilitySortPriority`、`accessibilityActions(category:)`、`accessibilityRotorEntry(id:in:)`、`textRanges` rotor、`accessibilityRepresentation`／`accessibilityChildren`。
- No keyboard avoidance or `keyboardType`; no `ignoresSafeArea` / `safeAreaPadding`; no `searchable`.
- No UIKit state restoration; no widgets, Live Activities, App Intents.
- Present: `refreshable`, `scenePhase`, `SceneStorage`, `safeAreaInset`.

## 8. Log / 紀錄

- 2026-12-17: branch created; Kotlin inventory (81 files, 66 subclass/override); `Vendor/flutter` added (shallow, update = none, reference only); iOS 27 review; plan written.
- 2026-12-17: the local P2 Android compile (`compile.zsh -android P2`) was stopped by Claude Code for low system memory (32 GB machine) before it finished; nothing was measured from it. Plan updated with section 5.1 and handed to Swift-Cross-UI-M4. / 本地 P2 Android 編譯在完成前因系統記憶體不足被 Claude Code 停止(32 GB 機器),沒有得到任何量測。計畫加上 5.1 節，並交由 Swift-Cross-UI-M4 接手。
- 2026-12-22: `ajni-launch-args` (P139), `ajni-state-init-once` (A6, P140), `ajni-webview-media` (P135), `ajni-secure-storage` (P136) and `ajni-ci-swift-tar` integrated by rebase at 126a2828; full CI green (run 50963334470, 12 of 12 jobs). `ajni-notifications` (P137) and `ajni-push` (P138) follow. swift-android-native is held below 2.1.1, which added an `AndroidMedia` target that clashes with AndroidKit's. P139 and P140 were missing from the iOS and Android `apps:` lists until this run: a new P-app goes in those matrix lists as well as in SWEEP_APPS. / 以 rebase 整合上述五條分支到 126a2828,完整 CI 全綠(12 個 job 全過)。`ajni-notifications`(P137)與 `ajni-push`(P138)之後接上。swift-android-native 限制在 2.1.1 以下(該版新增的 `AndroidMedia` target 與 AndroidKit 的衝突)。P139、P140 在這輪之前不在 iOS、Android 的 `apps:` 清單裡：新的 P-app 除了 SWEEP_APPS,也要加進這兩個 matrix 清單。
- 2026-12-22: wave 4 starts with haptics (P143) and share (P144) on `dev-haptics-share`. Haptics: Windows has two services (`InputHapticsManager`, `VibrationDevice`) and Linux two (feedbackd, evdev force feedback); `.unavailable` is the answer only of a machine with no device behind either, and names both answers. A virtual motor made through `/dev/uinput` proves the Linux "played" paths in CI (run 51085534209). Share: Linux has no share portal (xdg-desktop-portal #12 is open), so GtkBackend shows a sheet of its own. Windows can swallow a share request made while the last share UI is still open, and has no call to close it: Escape goes to it. A C callback that arrives on a worker thread must be `@Sendable` in Swift, or the runtime stops the process. / 2026-12-22:第 4 波由 `dev-haptics-share` 上的觸覺(P143)與分享(P144)開始。觸覺:Windows 有兩種服務(`InputHapticsManager`、`VibrationDevice`),Linux 也有兩種(feedbackd、evdev force feedback);只有兩者背後都沒有裝置的機器才回答 `.unavailable`,並指名兩者的回答。CI 以 `/dev/uinput` 建立虛擬馬達，證明 Linux 的「played」路徑(run 51085534209)。分享:Linux 沒有分享 portal(xdg-desktop-portal #12 仍未關閉),所以 GtkBackend 顯示自己的表單。Windows 在上一個分享 UI 還開著時會吞掉新的要求，也沒有關閉它的呼叫：把 Escape 送給它。會在 worker 執行緒上到達的 C callback,在 Swift 裡必須是 `@Sendable`,否則 runtime 會中止行程。
- 2026-12-23: location (P147) and biometrics (P148) on `dev-location-biometrics`. What CI found: GeoClue answers `CreateClient` only when the session has an agent; a Windows `Geolocator` with only a `MovementThreshold` goes silent once another one of the app is gone, so the filter is in the core; a new `CLLocationManager` can name the wrong status until it calls its delegate; wrong fingers on Android can end the prompt as "canceled" with the device locked. The plan's "fprintd / polkit" cell: fprintd for the finger, PAM for the password; polkit asks only for actions a root-owned .policy file declares. macOS has no tool that sets the location, so there only the permission and its answers are checked. / 2026-12-23:`dev-location-biometrics` 上的位置(P147)與生物辨識(P148)。CI 發現:GeoClue 只在 session 有 agent 時才回答 `CreateClient`;只設 `MovementThreshold` 的 Windows `Geolocator` 在 app 的另一個消失後就不再送出，所以篩選放在核心；新的 `CLLocationManager` 在呼叫 delegate 之前可能說出錯誤的狀態;Android 上錯誤的指紋可能讓提示以「canceled」結束而裝置已鎖定。計畫的「fprintd / polkit」格：指紋用 fprintd、密碼用 PAM;polkit 只對 root 擁有的 .policy 檔所宣告的 action 詢問。macOS 沒有設定位置的工具，所以在那裡只檢查權限與其回答。
- 2026-12-24: motion sensors (P151) on `feat-motion-sensors`, module `SwiftCrossUIMotion`. Signs: Android and the W3C read +9.81 upwards at rest; Apple, Windows and the Linux desktop read gravity, the other way round. The kernel's mount-matrix document says +9.81 too, but systemd's matrices and iio-sensor-proxy use the Windows/HID sign (Hans de Goede, systemd-devel, 2022), and in CI the proxy calls the same virtual hub "normal". What feeds the sensors in CI: `adb emu sensor set`; a HID sensor hub through `/dev/uhid`, which the kernel's own drivers turn into IIO devices; Microsoft's SensorsComboDriver sample, a user-mode driver, built with P151's poses and signed with a certificate made on the runner (runs 51529750195, 51529754497, 51529759736, 51529763902). A hub that lies still and one with the other sign fail. AndroidKit has a `MotionEvent`, so the backend type is `MotionSensorEvent`. From iOS 27.2 the user can shut one app out of the motion data (`CMMotionManager.authorizationStatus`; reported for mainland China accounts only), which is `.notAuthorized`. No CI machine can prove Core Motion on an iPhone or the MacBook sensor: the simulator and the virtual Macs have neither, and the Mac mini this was written on has a sensor processor without them. / 2026-12-24:`feat-motion-sensors` 上的動作感測器(P151),模組 `SwiftCrossUIMotion`。正負號：靜止時 Android 與 W3C 讀到向上 +9.81;Apple、Windows 與 Linux 桌面讀到重力，方向相反。核心的 mount-matrix 文件也寫 +9.81,但 systemd 的矩陣與 iio-sensor-proxy 採用 Windows/HID 的正負號，CI 中 proxy 也把同一個虛擬 hub 稱為「normal」。CI 的感測器來源：`adb emu sensor set`;經由 `/dev/uhid` 的 HID sensor hub,由核心自己的 driver 轉成 IIO 裝置;Microsoft 的 SensorsComboDriver 範例(user-mode driver),以 P151 的姿勢建置、用 runner 上建立的憑證簽章。靜止的 hub 與正負號相反的 hub 都會失敗。AndroidKit 有 `MotionEvent`,所以 backend 的型別叫 `MotionSensorEvent`。自 iOS 27.2 起使用者可以把單一 app 擋在動作資料之外(據報導僅限中國大陸帳號),回報為 `.notAuthorized`。沒有 CI 機器能證明 iPhone 上的 Core Motion 與 MacBook 的感測器：模擬器與虛擬 Mac 都沒有，撰寫時所用的 Mac mini 有感測處理器但沒有這兩個感測器。
- 2026-12-24: photo picker (P149) and contact picker (P150) on `feat-photo-contact-pickers`, as modules `SwiftCrossUIPhotos` and `SwiftCrossUIContacts`. The sweep opens and closes the pickers; drivers choose in them, from images and people they make themselves, a 28 MB photo and a wrong choice that must fail included. What CI found: before API 37 `ACTION_PICK` grants one row, so a number or an address is picked at a time; on API 37 an app that targets 36 must ask for the system picker (`EXTRA_USE_SYSTEM_CONTACTS_PICKER`), else a chooser says no app can do this -- and since that covers the window as a picker does, the apps now check which activity came up; `CNContactPicker` has no several-at-once mode; a Windows desktop app cannot use `ContactPicker`; the pickers of macOS serve an app without access. The API 37 image needs the gesture bar and the lock screen off on a runner without a GPU (surfaceflinger aborts in RegionSampling). / 2026-12-24:`feat-photo-contact-pickers` 上的照片選擇器(P149)與聯絡人選擇器(P150),分別是模組 `SwiftCrossUIPhotos` 與 `SwiftCrossUIContacts`。sweep 只開啟並關閉選擇器；driver 以自己產生的圖片與虛構的人真的做出選擇，包括 28 MB 的照片，以及必須失敗的錯誤選擇。CI 發現:API 37 之前 `ACTION_PICK` 只授權一列，所以一次選一個號碼或地址；在 API 37 上，以 36 為目標的 app 必須指明要系統選擇器(`EXTRA_USE_SYSTEM_CONTACTS_PICKER`),否則出現的是表示沒有 app 能做這件事的選單——它和選擇器一樣會蓋住視窗，所以現在 app 會檢查出現的是哪個 activity;`CNContactPicker` 沒有一次選多個的模式;Windows 桌面 app 無法使用 `ContactPicker`;macOS 的選擇器可服務沒有存取權的 app。在沒有 GPU 的 runner 上,API 37 映像需要關閉手勢列與鎖定畫面(surfaceflinger 在 RegionSampling 中止)。
- 2026-12-25: camera capture (P152) and preview (P153) on `feat-camera`, module `SwiftCrossUICamera`. Real pictures in CI: `v4l2loopback` on Linux, with GStreamer on V4L2, on PipeWire and through the real xdg-desktop-portal; `MFCreateVirtualCamera` with a media source of our own on Windows Server 2025, once the webcam consent is set to Allow; the emulator's `-camera-back videofile:`. The picture has four colours and a blinking block, and one turned by 180 degrees and a black one must fail. Found on the way: PipeWire answers a range of sizes with its smallest, so the size is asked for exactly; V4L2 has one user at a time, so a camera that replaces another waits until that one is closed; the emulator's camera app saves the photo and answers `RESULT_CANCELED`, so the file decides; the iOS simulator's `systemPreferredCamera` is a camera without a name that does not run; a `.task` under a `.frame` in a stack ran again on every update of its parent, because a reused layout (`LayoutReuse`) dropped the new view's `@State`; and GtkBackend's snapshots left out the empty sides of a widget. Departures from the plan: the source reader and not `MediaCapture`, GStreamer and not PipeWire's library, and a sheet of our own on Windows and Linux. No CI machine can prove a camera on iOS or macOS: there only `.unavailable` is proven. `Image` and `AsyncImage` follow a JPEG's EXIF orientation since the same day (P154), so a phone's photo is shown upright. / 2026-12-25:`feat-camera` 上的拍照(P152)與相機預覽(P153),模組 `SwiftCrossUICamera`。CI 中的真實畫面:Linux 用 `v4l2loopback`,經由 GStreamer 走 V4L2、PipeWire 與真正的 xdg-desktop-portal;Windows Server 2025 用 `MFCreateVirtualCamera` 加上自己的 media source(需先把 webcam consent 設為 Allow);Android 用模擬器的 `-camera-back videofile:`。畫面有四種顏色與一個閃爍的方塊，旋轉 180 度的與全黑的都必須失敗。過程中發現:PipeWire 對尺寸範圍的回答是最小的那個，所以要指定確切尺寸;V4L2 同時只能有一個使用者，所以取代另一個相機的相機要等它關閉;模擬器的相機 app 存了照片卻回答 `RESULT_CANCELED`,所以由檔案決定;iOS 模擬器的 `systemPreferredCamera` 是一個沒有名稱、無法執行的相機;stack 中 `.frame` 底下的 `.task` 會在上層每次更新時重新執行，因為重用的排版(`LayoutReuse`)丟掉了新 view 的 `@State`;GtkBackend 的 snapshot 會漏掉 widget 兩側的空白。與計畫不同之處:用 source reader 而不是 `MediaCapture`、用 GStreamer 而不是 PipeWire 的函式庫,Windows 與 Linux 使用自己的 sheet。沒有 CI 機器能證明 iOS 或 macOS 上的相機：那裡只證明了 `.unavailable`。已知限制:`Image` 不理會 JPEG 的 EXIF 方向，所以手機拍的照片可能會橫著顯示。
- 2026-12-29: Handoff (P155) on `feat-handoff`, the last feature of wave 4: `.userActivity` and `.onContinueUserActivity`, in the core, since no system asks for a purpose string. What each system offers was looked up and, where a CI machine has it, tried: Apple's header lets only an app that lists the type in `NSUserActivityTypes` continue an activity, so a missing entry is reported; Android 37 has Continue On (`setHandoffEnabled`, compile against 37), which starts the same activity on the other device with an extra; Windows has `UserActivityChannel`, open to an app without a package, for this PC only (by its documentation, nothing goes to another PC of a Microsoft account since 2021; work accounts not tested), and Resume, which is a WNS raw notification from the app's server or the Continuity SDK on Android, both after Microsoft's approval; Linux has no service for a current activity (no freedesktop or portal interface), and KDE Connect as what a user has. Common to all is a link with the whole activity in it (`UserActivity.link`), which opens the app everywhere, so it goes from any system to any other. In CI: two real KDE Connect services on one Linux machine, paired, one app's share sheet to the other app; Android 37 asking the app for its activity when Home is pressed, and what it got starting the app; an assistant reading it on Android 36; macOS, iOS and Windows starting the app by its link, and iOS and Windows giving it to the running app. Page 8 fails everywhere. No machine in CI can prove Handoff between two Apple devices, Continue On between two Android devices, Resume, or Recall. Found on the way: GLib on Windows ignores the argv it is given, so a GTK app launched with a URL and anything after it lost the URL (`.onOpenURL` too); on iOS an activity from outside was reduced to its web page; KDE Connect on a desktop opens only http, https and mailto, so another link reaches a running app through its `shareReceived` signal, and not an app that is closed; on iOS an app that opens its own link makes iOS ask the user first. In `ci.yml`, P132's two last steps fail after P149's portal step in the same Linux job, with or without P155. / 2026-12-29:`feat-handoff` 上的 Handoff(P155),第 4 波的最後一項:`.userActivity` 與 `.onContinueUserActivity`,放在核心，因為沒有系統要求用途說明。各系統提供什麼都經過查證，CI 機器有的則經過實測:Apple 的標頭說明，只有在 `NSUserActivityTypes` 列出該類型的 app 才能繼續活動，所以缺少時會回報;Android 37 有 Continue On(`setHandoffEnabled`,需以 37 編譯),它在另一台裝置上以 extra 啟動同一個 activity;Windows 有 `UserActivityChannel`,沒有 package 的 app 也可使用，但只限這台 PC(依其文件，2021 年起不再為 Microsoft 帳號送到另一台 PC;公司帳號未測試),另有 Resume,由 app 的伺服器送出 WNS raw notification 或在 Android 使用 Continuity SDK,兩者都需 Microsoft 核准;Linux 沒有「目前活動」的服務(freedesktop 與 portal 都沒有這種介面),使用者實際擁有的是 KDE Connect。共通的是一個含有完整活動的連結(`UserActivity.link`),在每個系統上都會開啟 app,所以能從任何系統到任何其他系統。CI 中：一台 Linux 機器上兩個已配對的真正 KDE Connect 服務，由一個 app 的分享表單送到另一個 app;Android 37 在按 Home 時向 app 索取活動，再以取得的內容啟動 app;Android 36 上由助理讀取;macOS、iOS 與 Windows 以連結啟動 app,iOS 與 Windows 也把它交給執行中的 app。第 8 頁在每處都失敗。CI 沒有機器能證明兩台 Apple 裝置之間的 Handoff、兩台 Android 裝置之間的 Continue On、Resume 或 Recall。過程中發現:Windows 上的 GLib 不理會傳入的 argv,所以以 URL 加上任何後續引數啟動的 GTK app 會遺失 URL(`.onOpenURL` 亦然);iOS 上來自外部的活動過去只剩下它的網頁;桌面的 KDE Connect 只開啟 http、https 與 mailto,其他連結經由 `shareReceived` signal 到達執行中的 app,到不了已關閉的 app;在 iOS 上,app 開啟自己的連結時 iOS 會先詢問使用者。`ci.yml` 中,P132 的最後兩個步驟若在同一個 Linux 工作裡排在 P149 的 portal 步驟之後就會失敗，與 P155 無關。
- 2026-12-29: materials and Liquid Glass (P156) on `feat-materials-glass`, in the core. AppKit and UIKit use the system's effect views; GTK, WinUI and Android have none for this, so they blur what is drawn behind the view: GSK copy and paste nodes, a `CompositionBackdropBrush`, a `RenderNode` that records it. The check is in the pixels, over a striped sheet that changes sides, and flat fills must fail it. What CI found: the macOS runner image turns on Reduce Transparency, which flattens every material; GSK lays a paste out in its copy's coordinates, and its Cairo renderer draws pink for a transform given as a plain matrix, which passed the check until it asked for red over red and blue over blue; a WinUI `Path` rendered with a zero-width stroke drew nothing. / 材質與 Liquid Glass(P156)在 `feat-materials-glass`,位於核心。AppKit 與 UIKit 使用系統自己的效果 view;GTK、WinUI 與 Android 沒有對應元件，因此模糊 view 後方已畫好的內容:GSK 的 copy 與 paste 節點、`CompositionBackdropBrush`、把內容錄下來的 `RenderNode`。檢查看的是像素：底圖為條紋且會左右對調，平面填色必須不通過。CI 找到的事:macOS runner 映像開啟了「減少透明度」，所有材質因此變成平面色；GSK 以 copy 的座標放置 paste,而其 Cairo renderer 會把以一般矩陣給出的變換畫成粉紅色，在檢查要求「紅上偏紅、藍上偏藍」之前曾因此通過；WinUI 的 `Path` 描邊寬度為 0 時什麼都沒畫。
- 2026-12-29: item-driven dialogs and `ConcentricRectangle` (P157) and the toolbar gaps (P158) on `feat-item-dialogs`. Names were checked in the Xcode 27.2 .swiftinterface: `ContentBuilder` is a typealias of `ViewBuilder`; a changed item is ignored while its alert is up; a concentric corner is `max(0, R - max(dx, dy))`. Only NSToolbar brings overflow by priority that a bar standing alone can use; the other backends share one algorithm (`ToolbarOverflow`) and put the rest behind a "More" button. WinUI: `ContentDialog` has three buttons and dropped a fourth action, so more than three are listed in the dialog; a button measured before it is loaded has no padding. GTK on Windows: a window that shrank does not take a larger default size by itself. iOS and Android rebuilt their bars on each update, which closes an open menu; they now keep them while only actions change. Proof: P157 and P158 pass, and their must-fail files fail as expected, on iOS (run 52485131837), Android (52485136305), WinUI (52485140782), Linux (52485149978), GTK on macOS (52485162050) and on Windows (52494895748), and AppKit (52485156381). / 2026-12-29:`feat-item-dialogs` 上的項目驅動對話框與 `ConcentricRectangle`(P157),以及工具列缺口(P158)。名稱均對照 Xcode 27.2 的 .swiftinterface:`ContentBuilder` 是 `ViewBuilder` 的 typealias;alert 顯示期間項目改變會被忽略；同心圓角為 `max(0, R - max(dx, dy))`。只有 NSToolbar 自帶獨立的列也能用的依優先度溢位；其他 backend 共用一個演算法(`ToolbarOverflow`),其餘項目收在「More」按鈕後。WinUI:`ContentDialog` 只有三顆按鈕，第四個動作會消失，因此超過三個時以清單列在對話框中；載入前量測的按鈕沒有 padding。Windows 上的 GTK:縮小過的視窗不會自行採用較大的 default size。iOS 與 Android 原本每次更新都重建工具列，會關閉打開中的選單；現在只有動作改變時會保留。各平台的 P157、P158 通過，must-fail 檔也如預期失敗；run 編號見英文。
- 2026-12-30: drag to reorder (P159) on `feat-reorderable`, in the core: `reorderable`, `reorderContainer` and `onMove`, with names and signatures from the iOS 27 SDK's interface. A backend supplies one gesture target; the core lifts the item as a picture, shows the gap and reports the move on the drop. The check reads the moves and the data, and during a held drag the pixels; the same drags on a disabled container must fail. What CI found: from macOS 27 `NSTableView` has a pan recognizer of its own that takes the drag from one already allowed to begin, so AppKit watches the window's events; GTK cancels a gesture when the pressed row goes away, so the window's events carry the drag, and it keeps rows out of sight at 0,0; WinUI's `RenderTargetBitmap` cuts a snapshot to what is drawn; a gap placed by row positions a native list had not updated stayed wrong on Android, so its place no longer depends on where it is. / 拖動重新排序(P159)在 `feat-reorderable`,位於核心:`reorderable`、`reorderContainer` 與 `onMove`,名稱與簽章取自 iOS 27 SDK 的 interface。backend 只提供一個手勢目標；核心以圖像拿起項目、顯示空位，並在放下時回報移動。檢查讀取回報的移動與資料，拖動停住時再讀像素；對停用的容器做同樣的拖動必須不通過。CI 找到的事：自 macOS 27 起 `NSTableView` 有自己的 pan 辨識器，會從已獲准開始的辨識器手上取走拖動，所以 AppKit 改為觀察視窗的事件;GTK 在被按下的列消失時會取消手勢，所以改由視窗的事件承載拖動，而且它把看不見的列放在 0,0;WinUI 的 `RenderTargetBitmap` 會把快照裁到實際畫出的範圍;Android 上依原生清單尚未更新的列位置放置的空位會一直放錯，所以空位的位置不再取決於它現在在哪裡。
- 2026-12-29: Dynamic Type (P160) on `feat-dynamic-type`, in the core. Text styles follow the user's text size and `Font.system(size:)` stays, as in SwiftUI; Apple's table is checked against `UIFont.preferredFont` and `UIFontMetrics` on iOS at every size. Where the size comes from: `preferredContentSizeCategory` on iOS; `fontScale` with Android's own non-linear curve; the text scale factor in the registry on Windows, with XAML's curve; `gtk-xft-dpi` on Linux, which GTK takes from XSETTINGS or, on Wayland, from the settings portal. macOS has a text size in System Settings, but no API and no SwiftUI that follows it, so its preference (`com.apple.universalaccess`, `FontSizeCategory`) is read and observed. An app follows the global size only if its Info.plist has `UISupportsDynamicType` (the user's decision, 2026-12-30), or the size the user gave that app. `SCUI_TEXT_SIZE` names a size instead of the user's, and replays set it to `large`. CI changes the real setting while P160 runs; samples held at `.large` must fail. What CI found: GTK measured a font that changed at run time in its old size, so the text was cut; a field was measured before it had its new font; `UISettings.textScaleFactorChanged` did not come after a registry write; WinUI at 125 % gave a paragraph less than its lines need, and the last one became an ellipsis, which P160 passed until it looked for the empty line; GTK on macOS drew no frame after a change that came through the main dispatch queue, which runs inside the poll of GLib and does not wake it. / `feat-dynamic-type` 上的 Dynamic Type(P160),位於核心。文字樣式跟隨使用者的文字大小,`Font.system(size:)` 不變，與 SwiftUI 相同;Apple 的表格在 iOS 上對每個尺寸與 `UIFont.preferredFont`、`UIFontMetrics` 比對。大小的來源:iOS 為 `preferredContentSizeCategory`;Android 為 `fontScale` 與其自己的非線性曲線;Windows 為登錄檔中的文字倍率與 XAML 的曲線;Linux 為 `gtk-xft-dpi`,GTK 從 XSETTINGS 取得，在 Wayland 上則從設定 portal。macOS 的系統設定有文字大小，但沒有 API,SwiftUI 也不跟隨，因此讀取並監看其偏好設定(`com.apple.universalaccess` 的 `FontSizeCategory`)。`SCUI_TEXT_SIZE` 可指定大小以取代使用者的設定，重放動作檔時設為 `large`。CI 在 P160 執行中改變真正的系統設定；固定在 `.large` 的樣本必須失敗。CI 找到的事:GTK 以舊大小量測執行中改變的字型，文字因此被截斷；欄位在得到新字型之前就被量測；寫入登錄檔後 `UISettings.textScaleFactorChanged` 沒有到達;WinUI 在 125 % 下給段落的高度少於各行所需，最後一行成了省略號，而 P160 在開始檢查空白行之前一直讓它通過。macOS 上的 GTK 在改變經由 main dispatch queue 到達後沒有畫出任何一幀，因為它在 GLib 的 poll 之內執行，不會喚醒它。
- 2026-12-30: accessibility elements (P161) on `feat-accessibility`, in the core. The element is a widget of its own round the view; what the app did not say is read from inside when asked. P161 reads the platform's own tree (AXUIElement, UIAccessibility, AccessibilityNodeInfo, AT-SPI, a UI Automation client) and acts through it; the same views without the modifiers must fail every check. GTK on macOS and Windows as usually built has no accessibility bridge, so GtkBackend brings its own two. What CI found: `gtk_widget_map` sets HIDDEN back to false, so `accessibilityHidden` set before the window opened did not hold on GTK; GTK makes an enum for CHECKED and reads an int; a swift-winui class aggregated over a type it does not project must take its interface from the inner object, and `Array.toVector()` answers every `IndexOf` with "not found", which left UI Automation with the first child only; `.contain` round one button turned into that button; and a macOS process that asks itself for its AX tree is answered on the asking thread. AppKit: asking its own accessibility getters for an attribute nobody set, while it is answering for another, makes it answer that the attribute is not supported, and VoiceOver lost everything in the window; what the app said is kept beside the view instead. UIKit: the label of a `.contain` group was also written on the only button in it.
- 2026-12-30: rotors as actions (P161) on `feat-accessibility-rotors`. The two actions are on the element, and on Android and GTK also on the entry reached, since a screen reader lists the actions of what it is on; WinUI has them on the element only. P161 runs them through the platform tree and asks the platform where the reader is; on Linux a real Orca must also say "Message 1", "Message 3", "Message 1". GTK answers `GrabFocus` and `ScrollTo` of AT-SPI with "not supported", so the keyboard focus moves, and a text can take it only while it has it. On Android accessibility focus exists only while a service explores by touch, so P161 brings a small one (`TestScreenReader`), in its manifest alone. GTK built with AccessKit offers a click on real buttons and no other action (4.22 source), so there each action is an unseen button inside the element; heading level, `selected` and modal still do not reach UI Automation there. What P161 found: UI Automation sets the focus to an element before it invokes it; on iOS a button given traits by the group round it did not say it was disabled, and an action the group dropped stayed; on macOS an accessibility press on a plain button did nothing, because the inner `NSButton` VoiceOver finds had no action; and with a plain or borderless style that inner button, hidden but still in the tree, was not disabled with the button. / `feat-accessibility-rotors` 上以動作代替 rotor(P161)。兩個動作位於元素上，在 Android 與 GTK 上也位於抵達的項目上，因為螢幕閱讀器列出的是它所在元素的動作;WinUI 只在元素上。P161 經由平台的樹執行它們，並詢問平台閱讀器在哪裡；在 Linux 上，真正的 Orca 還必須說出「Message 1」、「Message 3」、「Message 1」。GTK 對 AT-SPI 的 `GrabFocus` 與 `ScrollTo` 回答「不支援」,所以移動的是鍵盤焦點，而文字只在持有焦點期間可以取得它。Android 只有在某個服務以觸控探索時才有無障礙焦點，因此 P161 自帶一個小服務(`TestScreenReader`),只存在於它的 manifest。以 AccessKit 建置的 GTK 只為真正的按鈕提供 click,沒有其他動作(4.22 原始碼),所以在那裡每個動作是元素內一顆看不見的按鈕；標題層級、`selected` 與 modal 在那裡仍到不了 UI Automation。P161 找到的事:UI Automation 在叫用元素之前會先把焦點移過去;iOS 上由外層群組給予特徵的按鈕不會說自己已停用，群組移除的動作也留著;macOS 上對一般按鈕的無障礙按下沒有作用，因為 VoiceOver 找到的內層 `NSButton` 沒有動作；而在 plain 或 borderless 樣式下，隱藏但仍在樹中的內層按鈕也沒有隨按鈕一起停用。
- 2026-12-30: document apps (P162) on `feat-documents`, in the core: the iOS 27 `ReadableDocument`, `WritableDocument` and `Document`, `DocumentGroup` for editing and viewing, `fileExporter` and `fileImporter`. A save is staged in a folder of our own, copied beside the file and swapped in; P162 compares the bytes on the disk, and a writer that goes straight to the file must fail it (24 of 49 bytes left; seen on all seven targets). Found on the way: in the core, a re-layout between a model change and its report lost the change, so on macOS and WinUI a window kept its old text after another closed; on macOS GTK, `g_idle_add` from a main-actor task does not wake the loop, so a question asked after Cmd-Q waited for the next event. Runs, on c5c2966d: linux 52710121541, windows 52710125815, windows-gtk 52710129778, macos 52710112237, macos-gtk 52710138258, android 52710133891; ios 52686510763 on 510d3f26. Once on WinUI (52640666547) the second Alt-F4 brought no question within 2.5 s; not seen in the five runs after it, cause not found. / 文件型 app(P162)在 `feat-documents`,位於核心:iOS 27 的 `ReadableDocument`、`WritableDocument`、`Document`,可編輯與唯讀的 `DocumentGroup`,以及 `fileExporter`、`fileImporter`。存檔先寫到自己的資料夾，複製到檔案旁邊再對調;P162 比對磁碟上的位元組，直接寫入檔案的 writer 必須失敗(只剩 49 之中的 24 個位元組；七個目標都看到了)。過程中發現：在核心，模型改變與回報之間若重新排版，該次改變會遺失，因此在 macOS 與 WinUI 上，另一個視窗關閉後，視窗仍顯示舊文字；在 macOS 的 GTK 上，由 main actor 的 task 呼叫 `g_idle_add` 不會喚醒迴圈，所以 Cmd-Q 之後的詢問要等下一個事件。WinUI 有一次(52640666547)第二次 Alt-F4 在 2.5 秒內沒有出現詢問；之後五次執行都沒再發生，原因未查出。run 編號見英文。
- 2026-12-31: `WebPage` (P163) on `feat-webpage`, in the core with a driver per engine: WKWebView (AppKit, UIKit, GTK on macOS), WebKitGTK 6.0, WebView2 (WinUI, GTK on Windows; history, awaited scripts, HTML base URL and reload through the DevTools protocol), the Android WebView. P163 makes its own pages and needs no network; without its decider it must fail. What CI found: a WKWebView and a WebKitGTK view stopped before the load began say they are loading for good. Android has no notion of a navigation, only calls about URLs: an error page goes on with "visited" after its "finished" and into the next load; `onPageFinished` can stay away after an error page, so the document is asked too; a script whose page navigates right after it says its value on the console. Not explained: P38 on Linux hung once after its link (52774217555, first attempt), and web page text is missing from macOS captures, also in one from before this branch. Runs: linux 52774217555 (7b12e557), windows 52782649508 (a7344c15), macos 52782878007, macos-gtk 52782885239 and ios 52782890518 (0edbc929), windows-gtk 52800066264 (18440e09), android 52857794684 and 52857844624 (ff5a67d2). / `WebPage`(P163)在 `feat-webpage`,位於核心，每種引擎各有 driver:WKWebView(AppKit、UIKit、macOS 上的 GTK)、WebKitGTK 6.0、WebView2(WinUI、Windows 上的 GTK;歷史、等待腳本、HTML 的 base URL 與重新載入都經由 DevTools protocol)、Android WebView。P163 自己產生頁面，不需要網路；沒有 decider 時必須失敗。CI 發現：在載入開始之前被停止的 WKWebView 與 WebKitGTK 會一直說自己在載入。Android 沒有「導覽」的概念，只有關於 URL 的呼叫：錯誤頁在 "finished" 之後還會送出 "visited",延續到下一次載入；錯誤頁之後 `onPageFinished` 可能不會到達，因此也詢問文件；腳本之後頁面立刻導覽時，值經由 console 送出。未解：P38 在 Linux 上點擊連結後卡住過一次(52774217555 第一次嘗試);macOS 的截圖缺少網頁文字，本分支之前的一張截圖也是如此。各次執行如上。
