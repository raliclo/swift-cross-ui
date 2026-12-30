#!/usr/bin/env zsh
# Package one test app, already compiled by `compile.zsh -android`, as an APK --
# without Swift Bundler.
#
#   zsh testapp/package_android.zsh <Pn> <output.apk>
#
# test_android.zsh calls this after compile.zsh. The environment it expects is
# the one test_android.zsh already sets: ANDROID_HOME, ANDROID_NDK_HOME,
# ANDROID_TRIPLE, SWIFT_BIN, BUILD_CONFIG.
#
# **What it replaces, and why.** Swift Bundler ran a second `swift build` of
# every app in its own scratch tree (.build-bundler, 24 GB of release objects
# beside compile.zsh's .build), then generated a Gradle project for the app,
# deleted it on the next bundle and generated it again. This script takes the
# product compile.zsh has just linked, relinks it as a shared library, and
# builds one Gradle project that stays (testapp/androidContainer/gradleProject,
# copied to .compile-work-android/gradleProject). The steps are the bundler's,
# in the bundler's order (Vendor/swift-bundler/.../APKBundler.swift), so the APK
# carries the same things:
#
#   1. relink the executable as lib<Pn>.so, with an soname, from SwiftPM's own
#      link command in .build/<config>.yaml
#   2. lib<Pn>.so into jniLibs, with .swift_ast removed (SCUI_KEEP_SWIFT_AST=1
#      keeps it, as the bundler patch did)
#   3. every shared library it needs, found with llvm-readelf, copied unless
#      the device ships it
#   4. libshim.so: MainActivity.setup() -> AndroidBackend_entrypoint
#   5. AndroidBackend's Kotlin into the project
#   6. AndroidManifest.xml with the permissions from Bundler.android.toml
#   7. gradlew assembleDebug, with the app passed in as -P properties
#
# 打包一支已由 `compile.zsh -android` 編好的測試 app 成 APK,不經 Swift Bundler。Swift Bundler 會在自己的
# scratch 樹(.build-bundler,在 compile.zsh 的 .build 旁邊另有 24 GB 的 release 物件)把每支 app 再
# `swift build` 一次，接著為該 app 產生 Gradle 專案，下一次打包時刪掉再重新產生。本腳本取用 compile.zsh 剛
# 連結好的 product,重新連結成共享函式庫，並建置一個會留著的 Gradle 專案。步驟與 bundler 相同、順序相同，
# 因此 APK 帶有相同的內容。

set -euo pipefail

app="${1:?usage: package_android.zsh <Pn> <output.apk>}"
output_apk="${2:?usage: package_android.zsh <Pn> <output.apk>}"

script_dir="${0:A:h}"
repo_root="${script_dir:h}"
container="$script_dir/androidContainer"
template="$container/gradleProject"
settings_toml="$container/Bundler.android.toml"
package_dir="$script_dir/.compile-work-android/TestApps"
project="$script_dir/.compile-work-android/gradleProject"

die() { print -u2 -r -- "[error] $1"; exit 1; }

: "${ANDROID_HOME:?ANDROID_HOME is not set}"
: "${ANDROID_NDK_HOME:?ANDROID_NDK_HOME is not set}"
triple="${ANDROID_TRIPLE:-aarch64-unknown-linux-android36}"
config="${BUILD_CONFIG:-release}"
api="${triple##*android}"
products="$package_dir/.build/$triple/$config"
executable="$products/$app"
library="$products/lib$app.so"
build_plan="$package_dir/.build/$config.yaml"

[ -f "$executable" ] || die "$executable is missing; run compile.zsh -android $app first"
[ -f "$build_plan" ] || die "$build_plan is missing; it is written by the same swift build"

ndk_bin="$(print -r -- "$ANDROID_NDK_HOME"/toolchains/llvm/prebuilt/*/bin(N[1]))"
[ -d "$ndk_bin" ] || die "no LLVM toolchain under $ANDROID_NDK_HOME/toolchains/llvm/prebuilt"
readelf="$ndk_bin/llvm-readelf"
objcopy="$ndk_bin/llvm-objcopy"
clang="$ndk_bin/clang"

# The Swift SDK the build used: the one artifact bundle, as compile.zsh insists
# (SwiftPM 6.4 refuses to build with two installed).
# 建置所用的 Swift SDK:唯一的那個 artifact bundle,與 compile.zsh 的要求相同(裝了兩個時 SwiftPM 6.4 拒絕建置)。
# macOS keeps Swift SDKs under ~/Library/org.swift.swiftpm; Linux under ~/.swiftpm or
# ~/.config/swiftpm; SWIFT_SDKS_DIR names another. / macOS 在 ~/Library/org.swift.swiftpm,Linux 在 ~/.swiftpm 或 ~/.config/swiftpm;SWIFT_SDKS_DIR 可另指。
sdk_bundles=("$HOME"/Library/org.swift.swiftpm/swift-sdks/*android.artifactbundle(N/) "$HOME"/.swiftpm/swift-sdks/*android.artifactbundle(N/)
    "${XDG_CONFIG_HOME:-$HOME/.config}"/swiftpm/swift-sdks/*android.artifactbundle(N/))
if [ -n "${SWIFT_SDKS_DIR:-}" ]; then sdk_bundles+=("$SWIFT_SDKS_DIR"/*android.artifactbundle(N/)); fi
sdk_bundles=(${(u)sdk_bundles:A})  # ~/.swiftpm/swift-sdks may be a link to the other / 可能是指向另一處的連結
(( ${#sdk_bundles} == 1 )) || die "expected one Swift Android SDK, found ${#sdk_bundles}"
swift_sdk="${sdk_bundles[1]}/swift-android"
# The ABI follows the triple: arm64 on the local emulators and devices, x86_64 on the
# CI emulator (an x86_64 Linux runner). / ABI 跟著 triple 走：本機的 emulator 與裝置是 arm64,CI 的 emulator(x86_64 Linux runner)是 x86_64。
arch="${triple%%-*}"
abi_dir="$arch-linux-android"
case "$arch" in
    aarch64) jni_abi=arm64-v8a ;;
    x86_64) jni_abi=x86_64 ;;
    *) die "no Android ABI for $triple" ;;
esac

# ---------------------------------------------------------------- 1. relink
# SwiftPM's link command for the executable, from the build plan it just ran,
# turned into a shared library: -emit-executable out, -emit-library and an
# soname in. Without the soname the shim records the host path of the library
# and the device's loader cannot find it (the bundler's own note on this).
# Taken from the plan rather than written out, so the flags -- the SDK, the
# resource dir, `main=Pn_main` -- are always the ones the build used.
# SwiftPM 剛執行過的 build plan 裡該執行檔的連結指令，改成共享函式庫:拿掉 -emit-executable,加上
# -emit-library 與 soname。少了 soname,shim 會記下該函式庫在主機上的路徑，裝置的載入器就找不到它。
# 從 plan 取用而非自己寫，因此旗標永遠是建置時所用的那些。
print "==> Linking lib$app.so"
#
# Read by scanning for the one command, not by loading the YAML: the plan is
# 111 MB, and yaml.safe_load took 17.5 s of every app's build (2026-10-05)
# against 0.04 s for this. SwiftPM writes each `args:` as a single JSON-style
# flow list, which json.loads reads as is.
# 以掃描找出那一條指令來讀，而不是載入整份 YAML:plan 有 111 MB,yaml.safe_load 佔掉每支 app 建置的
# 17.5 秒(2026-10-05),這裡只要 0.04 秒。SwiftPM 把每個 `args:` 寫成單行 JSON 風格的 flow list,
# json.loads 可以直接讀。
link_args=("${(@f)$(python3 - "$build_plan" "$app" "$triple" "$config" "$library" <<'EOF'
import sys, json
plan, app, triple, config, out = sys.argv[1:]
wanted = {f'  "C.{app}-{triple}-{config}.exe":\n', f'  "C.{app}-{config}.exe":\n'}
args = None
with open(plan) as f:
    for line in f:
        if line in wanted:
            break
    for line in f:
        if not line.startswith("    "):
            break
        if line.lstrip().startswith("args: "):
            args = json.loads(line.lstrip()[len("args: "):])
            break
if args is None:
    sys.exit(f"no link command for {app} in {plan}")
i = args.index("-o")
del args[i:i + 2]
args = [a for a in args if a != "-emit-executable"]
args += ["-emit-library", "-o", out, "-Xlinker", "-soname", "-Xlinker", f"lib{app}.so"]
print("\n".join(args))
EOF
)}")
(( ${#link_args} > 1 )) || die "could not read the link command for $app"
(cd "$package_dir" && "${link_args[@]}")
[ -f "$library" ] || die "linking did not produce $library"

# ---------------------------------------------------------------- project
# The template over the working copy, keeping Gradle's build/ and .gradle/ so
# the next app reuses them. local.properties is per machine.
# 範本覆蓋到工作副本上，保留 Gradle 的 build/ 與 .gradle/,讓下一支 app 重用它們。local.properties 依機器而定。
mkdir -p "$project"
# --delete: a file renamed or removed in the template goes from the working copy
# too. Without it the old name stayed, and icon.png beside its successor
# icon.webp was the same resource twice. The excluded paths are never deleted.
# --delete:範本中改名或移除的檔案，也從工作副本移除。少了它舊名稱會留下，icon.png 與取代它的 icon.webp
# 便成了重複的同一個資源。被排除的路徑永遠不會被刪除。
rsync -a --delete --exclude build --exclude .gradle --exclude .kotlin \
    --exclude src/main/kotlin --exclude src/main/jniLibs --exclude src/main/AndroidManifest.xml \
    "$template/" "$project/"
print -r -- "sdk.dir=$ANDROID_HOME" > "$project/local.properties"

# ---------------------------------------------------------------- 2-4. jniLibs
# Emptied first: the previous app's lib<Pn>.so must not ride along.
# 先清空：上一支 app 的 lib<Pn>.so 不能跟著打包進去。
jni="$project/src/main/jniLibs/$jni_abi"
[[ "$jni" == */.compile-work-android/gradleProject/src/main/jniLibs/$jni_abi ]] || die "unexpected jniLibs path $jni"
rm -rf -- "$jni"
mkdir -p "$jni"
cp "$library" "$jni/"

if [[ "${SCUI_KEEP_SWIFT_AST:-0}" == (1|true) ]]; then
    print "==> SCUI_KEEP_SWIFT_AST is set; leaving .swift_ast in lib$app.so"
else
    "$objcopy" --remove-section=.swift_ast "$jni/lib$app.so"
fi

# Dependencies, breadth first, searched where the bundler searched: the build's
# products, the SDK's Swift runtime, the sysroot (copied) and the sysroot's
# per-API directory (shipped by the device, not copied).
# 相依函式庫，逐層找，搜尋位置與 bundler 相同：建置產物、SDK 的 Swift runtime、sysroot(複製),以及
# sysroot 依 API 分的目錄(裝置自帶，不複製)。
search_copy=("$products" "$swift_sdk/swift-resources/usr/lib/swift-$arch/android"
    "$swift_sdk/ndk-sysroot/usr/lib/$abi_dir")
search_system=("$swift_sdk/ndk-sysroot/usr/lib/$abi_dir/$api")
typeset -A seen
queue=("$library")
copied=0
while (( ${#queue} )); do
    current="${queue[1]}"; queue=("${(@)queue[2,-1]}")
    for needed in ${(f)"$("$readelf" -d "$current" | sed -n 's/.*(NEEDED).*\[\(.*\)\].*/\1/p')"}; do
        [[ -n "${seen[$needed]:-}" ]] && continue
        seen[$needed]=1
        found=""
        for d in $search_copy; do
            if [ -f "$d/$needed" ]; then found="$d/$needed"; break; fi
        done
        if [ -n "$found" ]; then
            cp "$found" "$jni/$needed"
            copied=$((copied + 1))
            queue+=("$found")
            continue
        fi
        for d in $search_system; do
            [ -f "$d/$needed" ] && { found=system; break; }
        done
        [ -n "$found" ] || die "lib$app.so needs $needed and it is in none of: $search_copy $search_system"
    done
done
print "==> $copied shared libraries copied beside lib$app.so"

"$clang" --target="$triple" -shared -fPIC -o "$jni/libshim.so" \
    "$project/shim/shim.c" -L"$jni" -l"$app"

# ---------------------------------------------------------------- 5. Kotlin
# Mirrored, so a file deleted from Sources is deleted here too.
# 以鏡像同步，Sources 裡刪掉的檔案這裡也會刪掉。
mkdir -p "$project/src/main/kotlin"
rsync -a --delete --include '*/' --include '*.kt' --exclude '*' \
    "$repo_root/Sources/AndroidBackend/Kotlin/" "$project/src/main/kotlin/"
# FCM's Kotlin, compiled only into an app built with a Firebase config (build.gradle.kts).
# FCM 的 Kotlin,只編進帶 Firebase 設定建置的 app(build.gradle.kts)。
mkdir -p "$project/src/firebase/kotlin"
rsync -a --delete --include '*/' --include '*.kt' --exclude '*' \
    "$repo_root/Sources/AndroidBackend/KotlinFirebase/" "$project/src/firebase/kotlin/"
# Continue On's Kotlin, whose types are in API 37: compiled only into an app that uses .userActivity (build.gradle.kts).
# Continue On 的 Kotlin,型別在 API 37:只編進使用 .userActivity 的 app(build.gradle.kts)。
mkdir -p "$project/src/handoff/kotlin"
rsync -a --delete --include '*/' --include '*.kt' --exclude '*' \
    "$repo_root/Sources/AndroidBackend/KotlinHandoff/" "$project/src/handoff/kotlin/"

# ---------------------------------------------------------------- 6-7. Gradle
# SDK levels and permissions from Bundler.android.toml, the file that already
# decides them; the manifest is written only when it changes, so Gradle sees an
# unchanged input across apps.
# SDK level 與權限取自 Bundler.android.toml,即本來就決定它們的那個檔案；manifest 只在內容改變時才寫，
# 因此換 app 時 Gradle 看到的輸入不變。
# SCUI_FIREBASE_CONFIG: the google-services.json of the app's Firebase project, for FCM (P138).
# Supplied by whoever builds the app; this tree has none. / app 的 Firebase 專案的 google-services.json,供 FCM 使用。
firebase_config="${SCUI_FIREBASE_CONFIG:-}"
[[ -z "$firebase_config" || -f "$firebase_config" ]] || die "SCUI_FIREBASE_CONFIG=$firebase_config is not a file"
handoff=""; [[ "$app" == P155 ]] && handoff=1  # uses .userActivity / 使用 .userActivity
gradle_props=("${(@f)$(python3 - "$settings_toml" "$project/src/main/AndroidManifest.xml" "${firebase_config:+1}" "$handoff" "$app" <<'EOF'
import sys, tomllib, pathlib
settings = tomllib.load(open(sys.argv[1], "rb"))
manifest = pathlib.Path(sys.argv[2])
# Remote push (P138). UnifiedPush: the receiver distributors broadcast to (exported: the
# distributor is another app), and <queries> so queryBroadcastReceivers can see the
# distributors on API 30+ (package visibility). FCM: its messaging service, only with a
# Firebase config (argv[3] == "1"; see SCUI_FIREBASE_CONFIG above).
# 遠端推播(P138)。UnifiedPush:distributor 廣播的 receiver(exported:distributor 是另一個 app),以及
# <queries>,讓 API 30+ 的 queryBroadcastReceivers 看得到 distributor(套件可見性)。FCM:它的 messaging service,
# 只在有 Firebase 設定時(argv[3] == "1")。
queries = (
    "    <queries>\n"
    "        <intent>\n"
    "            <action android:name=\"org.unifiedpush.android.distributor.REGISTER\" />\n"
    "        </intent>\n"
    "    </queries>\n")
firebase_service = (
    "        <service\n"
    "            android:name=\"dev.swiftcrossui.androidbackend.firebase.FirebasePushService\"\n"
    "            android:exported=\"false\">\n"
    "            <intent-filter>\n"
    "                <action android:name=\"com.google.firebase.MESSAGING_EVENT\" />\n"
    "            </intent-filter>\n"
    "        </service>\n") if len(sys.argv) > 3 and sys.argv[3] == "1" else ""
# P155's assistant (src/handoff), which its test makes the device's own, to see what Android hands to one.
# P155 的助理(src/handoff),測試會把它設為裝置的助理，以看到 Android 交給助理的內容。
assistant = """        <service android:name=".TestAssistant" android:exported="true"
            android:permission="android.permission.BIND_VOICE_INTERACTION">
            <meta-data android:name="android.voice_interaction" android:resource="@xml/test_assistant" />
            <intent-filter>
                <action android:name="android.service.voice.VoiceInteractionService" />
            </intent-filter>
        </service>
        <service android:name=".TestAssistant$Sessions" android:exported="true"
            android:permission="android.permission.BIND_VOICE_INTERACTION" />
        <service android:name=".TestAssistant$Recognizer" android:exported="true">
            <intent-filter>
                <action android:name="android.speech.RecognitionService" />
                <category android:name="android.intent.category.DEFAULT" />
            </intent-filter>
        </service>
""" if len(sys.argv) > 4 and sys.argv[4] == "1" else ""
# P161's screen reader (TestScreenReader.java), in a process of its own so that turning it on does not start the app.
# P161 的螢幕閱讀器(TestScreenReader.java),位於自己的行程，讓開啟它時不會啟動 app。
screen_reader = """        <service android:name=".TestScreenReader" android:exported="true" android:process=":reader"
            android:permission="android.permission.BIND_ACCESSIBILITY_SERVICE">
            <intent-filter>
                <action android:name="android.accessibilityservice.AccessibilityService" />
            </intent-filter>
            <meta-data android:name="android.accessibilityservice" android:resource="@xml/test_screen_reader" />
        </service>
""" if len(sys.argv) > 5 and sys.argv[5] == "P161" else ""
permissions = "".join(
    f'    <uses-permission android:name="{p if "." in p else "android.permission." + p}" />\n'
    for p in settings.get("permissions", []))
# One VIEW filter per URL scheme, so a link reaches the app (BackendFeatures.IncomingURLs).
# singleTop on the activity, so a link while the app is in front arrives as onNewIntent
# rather than as a second activity on top of the first. configChanges, so rotation,
# light/dark, density and font scale reach onConfigurationChanged instead of destroying
# the activity -- which restarted the Swift app and lost its state
# (AndroidBackend+ConfigurationChanges.swift).
# configChanges:讓旋轉、深淺色、密度與字體縮放送到 onConfigurationChanged,而不是銷毀 activity——那會讓
# Swift app 重新啟動並失去狀態。
# 每個 URL scheme 一個 VIEW filter,讓連結能到達 app;activity 設 singleTop,app 在前景時的連結會以
# onNewIntent 送達，而不是在第一個 activity 上再疊一個。
url_filters = "".join(
    "            <intent-filter>\n"
    "                <action android:name=\"android.intent.action.VIEW\" />\n"
    "                <category android:name=\"android.intent.category.DEFAULT\" />\n"
    "                <category android:name=\"android.intent.category.BROWSABLE\" />\n"
    f"                <data android:scheme=\"{scheme}\" />\n"
    "            </intent-filter>\n"
    for scheme in settings.get("url_schemes", []))
# SwiftNotificationReceiver: local notifications (BackendFeatures.LocalNotifications), the alarm target and the
# re-arm after a reboot or an update; why it is a receiver is in Sources/AndroidBackend/Kotlin/SwiftNotifications.kt.
# SwiftNotificationReceiver:本機通知的 alarm 目標，以及重開機或更新後的重設；為何是 receiver 見 SwiftNotifications.kt。
# ScuiFixedSizeWindowActivity: a later window that must not be resized (windowResizeBehavior(.disabled)).
# resizeableActivity exists only here, in the manifest, so the non-resizable window is a second
# activity declaration (Sources/AndroidBackend/Kotlin/WindowBehaviors.kt).
# ScuiFixedSizeWindowActivity:不可縮放的後續視窗(windowResizeBehavior(.disabled))。resizeableActivity 只存在於這裡的
# manifest,所以不可縮放的視窗是第二個 activity 宣告(Sources/AndroidBackend/Kotlin/WindowBehaviors.kt)。
# FileProvider: how another app reads a file shared by ShareLink (AndroidBackend+ShareSheet.swift).
# FileProvider:另一個 app 如何讀取 ShareLink 分享的檔案(AndroidBackend+ShareSheet.swift)。
text = f'''<?xml version="1.0" encoding="utf-8"?>
<manifest xmlns:android="http://schemas.android.com/apk/res/android"
    xmlns:tools="http://schemas.android.com/tools">
{permissions}{queries}    <application
        android:allowBackup="true"
        android:icon="@mipmap/icon"
        android:label="@string/app_name"
        android:theme="@style/Theme.AppTheme"
        tools:targetApi="{settings["target_sdk"]}">
        <activity android:name=".MainActivity" android:exported="true"
            android:launchMode="singleTop"
            android:configChanges="orientation|screenSize|screenLayout|smallestScreenSize|keyboard|keyboardHidden|navigation|uiMode|density|fontScale|fontWeightAdjustment|locale|layoutDirection">
            <intent-filter>
                <action android:name="android.intent.action.MAIN" />
                <category android:name="android.intent.category.LAUNCHER" />
            </intent-filter>
{url_filters}        </activity>
        <activity
            android:name="dev.swiftcrossui.androidbackend.ScuiWindowActivity"
            android:exported="false"
            android:configChanges="orientation|screenSize|screenLayout|smallestScreenSize|keyboard|keyboardHidden|navigation|uiMode|density|fontScale|fontWeightAdjustment|locale|layoutDirection" />
        <activity
            android:name="dev.swiftcrossui.androidbackend.ScuiFixedSizeWindowActivity"
            android:exported="false"
            android:resizeableActivity="false"
            android:configChanges="orientation|screenSize|screenLayout|smallestScreenSize|keyboard|keyboardHidden|navigation|uiMode|density|fontScale|fontWeightAdjustment|locale|layoutDirection" />
        <service
            android:name="dev.swiftcrossui.androidbackend.OverlayService"
            android:exported="false"
            android:foregroundServiceType="specialUse" />
        <receiver
            android:name="dev.swiftcrossui.androidbackend.SwiftNotificationReceiver"
            android:exported="false">
            <intent-filter>
                <action android:name="android.intent.action.BOOT_COMPLETED" />
                <action android:name="android.intent.action.MY_PACKAGE_REPLACED" />
            </intent-filter>
        </receiver>
        <receiver
            android:name="dev.swiftcrossui.androidbackend.push.UnifiedPushReceiver"
            android:exported="true">
            <intent-filter>
                <action android:name="org.unifiedpush.android.connector.MESSAGE" />
                <action android:name="org.unifiedpush.android.connector.UNREGISTERED" />
                <action android:name="org.unifiedpush.android.connector.NEW_ENDPOINT" />
                <action android:name="org.unifiedpush.android.connector.REGISTRATION_FAILED" />
            </intent-filter>
        </receiver>
        <provider
            android:name="androidx.core.content.FileProvider"
            android:authorities="${{applicationId}}.scui.share"
            android:exported="false"
            android:grantUriPermissions="true">
            <meta-data
                android:name="android.support.FILE_PROVIDER_PATHS"
                android:resource="@xml/scui_share_paths" />
        </provider>
{firebase_service}{assistant}{screen_reader}    </application>
</manifest>
'''
if not manifest.exists() or manifest.read_text() != text:
    manifest.write_text(text)
print(f"-PscuiMinSdk={settings['min_sdk']}")
print(f"-PscuiTargetSdk={settings['target_sdk']}")
print(f"-PscuiCompileSdk={settings['compile_sdk']}")
EOF
)}")

application_id="dev.swiftcrossui.testapp.${${app//-/}:l}"
version_code="$(git -C "$repo_root" rev-list --count HEAD)"

# The release build by default -- R8-shrunk, not debuggable, native libraries
# compressed; SCUI_ANDROID_RELEASE=0 builds debug instead (a debuggable APK, for
# run-as or a Java debugger). Made the default after action-file replays of ten
# apps matched between the builds, in app log lines and in final captures
# (knowledge/Android/android-setting.md).
# 預設建置 release(R8 縮減、不可除錯、原生函式庫壓縮);SCUI_ANDROID_RELEASE=0 改建 debug(可除錯的 APK,供 run-as 或 Java
# 除錯器使用)。十支 app 的動作檔重播在兩種建置之間的 app log 與最終擷圖都一致之後，才改成預設
# (knowledge/Android/android-setting.md)。
# The app's Firebase config, when it supplies one (remote push over FCM): build.gradle.kts turns it
# into the string resources FirebaseInitProvider reads -- what the google-services plugin would generate
# -- and compiles Sources/AndroidBackend/KotlinFirebase in. Without it no APK carries firebase-messaging.
# app 提供 Firebase 設定時(經 FCM 的遠端推播):build.gradle.kts 把它轉成 FirebaseInitProvider 讀取的字串資源(即 google-services
# plugin 會產生的那些),並編入 Sources/AndroidBackend/KotlinFirebase。沒有它時任何 APK 都不帶 firebase-messaging。
if [[ -n "$firebase_config" ]]; then gradle_props+=(-PscuiFirebaseConfig="${firebase_config:A}"); fi
if [[ -n "$handoff" ]]; then gradle_props+=(-PscuiHandoff=true); fi

if [[ ${SCUI_ANDROID_RELEASE:-1} != 0 ]]; then
    build_type=release
    gradle_props+=(-PscuiCompressNativeLibs=true)
else
    build_type=debug
fi
gradle_task=assemble${(C)build_type}

print "==> Gradle: $application_id ($build_type)"
(
    cd "$project"
    # stdin closed: with it open gradlew can hang after the build has finished,
    # which the bundler worked around the same way.
    # 關閉 stdin:開著時 gradlew 可能在建置完成後仍掛住,bundler 也是這樣繞過的。
    ./gradlew $gradle_task --console=plain \
        "${gradle_props[@]}" \
        -PscuiApplicationId="$application_id" \
        -PscuiAppName="$app" -PscuiAbi="$jni_abi" \
        -PscuiVersionCode="$version_code" </dev/null
)

built="$project/build/outputs/apk/$build_type/TestApps-$build_type.apk"
[ -f "$built" ] || die "Gradle finished but $built is missing"
mkdir -p "${output_apk:h}"
cp "$built" "$output_apk"
print "    -> $output_apk"
