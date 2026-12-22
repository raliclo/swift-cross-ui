# R8 rules for the release build (build.gradle.kts; the harness default, SCUI_ANDROID_RELEASE=0 for debug).
#
# Swift reaches Java through JNI by class and member name, which R8 cannot see,
# so anything Swift names must keep its name and members. That is all of our own
# Kotlin, swift-java's Java side and anything else that is not AndroidX, Material
# or Kotlin's runtime; and of AndroidX and Material, the classes AndroidBackend's
# Swift names directly (checked 2026-10-24 against AndroidKit's @JavaClass names:
# Chip, MaterialButtonToggleGroup, ListAdapter, Variant, plus FragmentActivity, FragmentManager and Fragment
# from Androidx.swift). A class that appears only in a kept method's signature must keep its name too:
# with FragmentManager renamed, getSupportFragmentManager() was not found (NoSuchMethodError).
# DialogFragment joined them on 2026-12-17: the alert and the sheet call its getDialog, getTheme,
# setCancelable and dismiss on SwiftDialogFragment from Swift (AndroidAlert.swift, AndroidSheet.swift).
# The sheet (AndroidSheet.swift) also names Material's bottomsheet and shape classes and androidx
# ComponentDialog, OnBackPressedDispatcher and OnBackPressedDispatcherOwner (the last is in
# FrontWindows.add's signature), so they are kept too (2026-12-17).
# The slider's bounds, tint and value are Material BaseSlider methods that Swift calls on
# CustomSlider, so material.slider is kept as well (2026-12-17).
# The fragment container's FragmentTransaction, FragmentContainerView and androidx.lifecycle classes joined them on 2026-12-17 (below).
# The rest of AndroidX and Material is reached through our Kotlin, which R8 reads.
# 2026-12-17 (ajni-listeners): the activity, lifecycle, Consumer and ActivityResult calls moved from
# Kotlin to Swift, so ComponentActivity (getLifecycle, addOnNewIntentListener,
# addOnConfigurationChangedListener), Lifecycle, LifecycleObserver, Consumer and ActivityResult are
# named from Swift now. Without these rules every app died at launch with SIGILL
# (CI 49984132862).
#
# R8 的規則，用於 release 建置。Swift 透過 JNI 以類別與成員名稱取用 Java,R8 看不到，所以 Swift 指名的一切都必須保留名稱與成員：
# 我們自己的全部 Kotlin、swift-java 的 Java 端，以及 AndroidX、Material、Kotlin runtime 以外的一切；AndroidX 與 Material
# 之中，則是 AndroidBackend 的 Swift 直接指名的類別(2026-10-24 對照 AndroidKit 的 @JavaClass 名稱確認)。其餘的 AndroidX 與
# Material 經由我們的 Kotlin 取用，R8 讀得到。只出現在保留方法簽章裡的類別也必須保留名稱，否則以簽章查找的 JNI 會找不到方法。
# DialogFragment 於 2026-12-17 加入：alert 與 sheet 從 Swift 對 SwiftDialogFragment 呼叫它的 getDialog、getTheme、setCancelable 與 dismiss。
# sheet(AndroidSheet.swift)也指名 Material 的 bottomsheet 與 shape 類別，以及 androidx 的 ComponentDialog、OnBackPressedDispatcher 與 OnBackPressedDispatcherOwner(後者在 FrontWindows.add 的簽章裡),所以一併保留(2026-12-17)。
# slider 的範圍、tint 與目前值由 Swift 在 CustomSlider 上呼叫 Material BaseSlider 的方法，所以 material.slider 也保留(2026-12-17)。
# AndroidxFragmentRepresentable's container (AndroidxFragmentRepresentable.swift) names FragmentTransaction, FragmentContainerView,
# Lifecycle and LifecycleObserver from Swift, and reads Lifecycle.Event by its name, so they are kept too (2026-12-17).
# AndroidxFragmentRepresentable 的容器(AndroidxFragmentRepresentable.swift)從 Swift 指名 FragmentTransaction、FragmentContainerView、Lifecycle 與 LifecycleObserver,並以名稱讀 Lifecycle.Event,所以一併保留(2026-12-17)。
# 2026-12-17(ajni-listeners):activity、lifecycle、Consumer 與 ActivityResult 的呼叫由 Kotlin 移到 Swift,所以 ComponentActivity、
# Lifecycle、LifecycleObserver、Consumer 與 ActivityResult 現在由 Swift 指名；沒有這些規則時每支 app 一啟動就因 SIGILL 結束(CI 49984132862)。

-keep class !androidx.**,!com.google.android.material.**,!kotlin.**,!kotlinx.**,** { *; }
-keep class com.google.android.material.chip.Chip { *; }
-keep class com.google.android.material.button.MaterialButtonToggleGroup { *; }
-keep class com.google.android.material.color.utilities.Variant { *; }
-keep class androidx.recyclerview.widget.ListAdapter { *; }
-keep class androidx.fragment.app.FragmentActivity { *; }
-keep class androidx.fragment.app.FragmentManager { *; }
-keep class androidx.fragment.app.Fragment { *; }
-keep class androidx.fragment.app.DialogFragment { *; }
-keep class androidx.fragment.app.FragmentTransaction { *; }
-keep class androidx.fragment.app.FragmentContainerView { *; }
-keep class androidx.lifecycle.Lifecycle { *; }
-keep class androidx.lifecycle.Lifecycle$* { *; }
-keep interface androidx.lifecycle.LifecycleObserver { *; }
-keep class androidx.activity.ComponentDialog { *; }
-keep class androidx.activity.OnBackPressedDispatcher { *; }
-keep interface androidx.activity.OnBackPressedDispatcherOwner { *; }
-keep class com.google.android.material.bottomsheet.** { *; }
-keep class com.google.android.material.shape.** { *; }
-keep class com.google.android.material.slider.** { *; }
# TabView's bar and its badges, named by AndroidBackend+TabViews.swift since 2026-12-23. / TabView 的分頁列與徽章，自 2026-12-23 起由 AndroidBackend+TabViews.swift 指名。
-keep class com.google.android.material.bottomnavigation.** { *; }
-keep class com.google.android.material.navigation.** { *; }
-keep class com.google.android.material.badge.** { *; }
# androidx.core.graphics.PathParser: named by MaterialSymbolView.swift since 2026-12-17, when the Material
# symbols moved out of Kotlin (MaterialSymbols.kt was what R8 saw calling it). / MaterialSymbolView.swift 自 2026-12-17
# 起指名它(Material 符號移出 Kotlin;之前 R8 看到的呼叫者是 MaterialSymbols.kt)。
-keep class androidx.core.graphics.PathParser { *; }
# androidx.core.content.FileProvider: called by AndroidBackend+ShareSheet.swift only. / 只有 AndroidBackend+ShareSheet.swift 呼叫。
-keep class androidx.core.content.FileProvider { *; }
-keep class androidx.activity.ComponentActivity { *; }
-keep class androidx.core.app.ComponentActivity { *; }
-keep interface androidx.lifecycle.DefaultLifecycleObserver { *; }
-keep interface androidx.core.util.Consumer { *; }
-keep class androidx.activity.result.ActivityResult { *; }
-keepclasseswithmembernames class * { native <methods>; }
-dontwarn **
