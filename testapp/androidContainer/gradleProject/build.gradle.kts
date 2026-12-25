// The Gradle half of every test app's APK, shared by all of them.
//
// Swift Bundler generated this project per app and deleted it before every
// bundle, so Gradle never reused anything and each app left ~1 GB behind. Here
// the project is one directory that stays: the Kotlin in
// Sources/AndroidBackend/Kotlin compiles once, and switching apps changes only
// what is passed in below and the libraries under src/main/jniLibs.
//
// What differs per app arrives as -P properties from testapp/package_android.zsh:
//   scuiApplicationId  dev.swiftcrossui.testapp.p12
//   scuiAppName        P12
//   scuiVersionCode    the repository's commit count, as Swift Bundler used, so
//                      an install over a bundler-built APK is not a downgrade
// and the SDK levels come from testapp/androidContainer/Bundler.android.toml,
// which stays the one place they are decided.
//
// The namespace is fixed. MainActivity therefore has one class name for every
// app, and the shim's JNI symbol with it; nothing in AndroidBackend reads the
// activity's package (checked 2026-10-05), only the application id differs.
//
// 每支測試 app APK 的 Gradle 那一半，由所有 app 共用。Swift Bundler 為每支 app 產生本專案，並在每次打包前
// 刪掉它，因此 Gradle 從未重用任何東西，每支 app 還各留下約 1 GB。這裡的專案是一個會留著的目錄:
// Sources/AndroidBackend/Kotlin 的 Kotlin 只編一次，換 app 時只改變下方傳入的值與 src/main/jniLibs 底下的
// 函式庫。每支 app 不同的部分由 testapp/package_android.zsh 以 -P 屬性傳入；SDK level 取自
// Bundler.android.toml,那裡仍是決定它們的唯一地方。namespace 固定，因此 MainActivity 與 shim 的 JNI 符號
// 對每支 app 都相同；AndroidBackend 不讀 activity 的 package(2026-10-05 查過),只有 application id 不同。
import org.jetbrains.kotlin.gradle.dsl.JvmTarget

plugins {
    alias(libs.plugins.android.application)
    alias(libs.plugins.kotlin.android)
}

fun prop(name: String): String =
    (project.findProperty(name) as String?)
        ?: throw GradleException("missing -P$name; build through testapp/package_android.zsh")

// The one ABI the APK carries: arm64-v8a locally, x86_64 for the CI emulator
// (-PscuiAbi from package_android.zsh, which takes it from ANDROID_TRIPLE).
// APK 只帶一個 ABI:本機是 arm64-v8a,CI 的 emulator 是 x86_64(package_android.zsh 依 ANDROID_TRIPLE 傳入 -PscuiAbi)。
val scuiAbi = (findProperty("scuiAbi") as String?) ?: "arm64-v8a"

// The app's Firebase config for FCM (remote push, P138): -PscuiFirebaseConfig=google-services.json,
// set by package_android.zsh from SCUI_FIREBASE_CONFIG. Read here rather than through the
// google-services plugin, so apps without one apply no plugin and carry no Firebase.
// app 給 FCM 的 Firebase 設定(遠端推播,P138):由 package_android.zsh 依 SCUI_FIREBASE_CONFIG 設定。在此讀取而不經
// google-services plugin,讓沒有設定的 app 不套用任何 plugin、也不帶 Firebase。
val scuiFirebaseConfig: Map<*, *>? = (findProperty("scuiFirebaseConfig") as String?)?.let {
    groovy.json.JsonSlurper().parse(file(it)) as Map<*, *>
}

// An app that uses .userActivity (P155): -PscuiHandoff=true. Its MainActivity is src/handoff's, which Android can ask what the
// user is doing, and it compiles against API 37, where Continue On's types are (Sources/AndroidBackend/KotlinHandoff). Every
// other app is as before. / 使用 .userActivity 的 app(P155):-PscuiHandoff=true。它的 MainActivity 是 src/handoff 的，Android 可以向它詢問使用者正在做什麼；並以 API 37
// 編譯,Continue On 的型別在那裡(Sources/AndroidBackend/KotlinHandoff)。其他 app 維持原樣。
val scuiHandoff = (findProperty("scuiHandoff") as String?) == "true"

android {
    namespace = "dev.swiftcrossui.testapp"
    if (scuiHandoff) compileSdkVersion("android-37.0") else compileSdk = prop("scuiCompileSdk").toInt()

    defaultConfig {
        applicationId = prop("scuiApplicationId")
        minSdk = prop("scuiMinSdk").toInt()
        targetSdk = prop("scuiTargetSdk").toInt()
        versionCode = prop("scuiVersionCode").toInt()
        versionName = "0.1.0"
        resValue("string", "app_name", prop("scuiAppName"))
        // The resources the google-services plugin would generate from the config;
        // FirebaseInitProvider reads them at start. / google-services plugin 會由設定產生的資源;FirebaseInitProvider 啟動時讀取。
        scuiFirebaseConfig?.let { config ->
            val info = config["project_info"] as Map<*, *>
            val clients = (config["client"] as List<*>).map { it as Map<*, *> }
            fun packageOf(client: Map<*, *>) =
                ((client["client_info"] as Map<*, *>)["android_client_info"] as Map<*, *>)["package_name"]
            val client = clients.firstOrNull { packageOf(it) == applicationId } ?: clients.first()
            val key = (client["api_key"] as List<*>).first() as Map<*, *>
            resValue("string", "google_app_id", (client["client_info"] as Map<*, *>)["mobilesdk_app_id"].toString())
            resValue("string", "gcm_defaultSenderId", info["project_number"].toString())
            resValue("string", "project_id", info["project_id"].toString())
            resValue("string", "google_api_key", key["current_key"].toString())
            (info["storage_bucket"] as String?)?.let { resValue("string", "google_storage_bucket", it) }
        }

        ndk {
            abiFilters.addAll(setOf(scuiAbi))
        }
    }

    sourceSets {
        getByName("main") {
            // AndroidBackend's Kotlin, synced in by package_android.zsh.
            // AndroidBackend 的 Kotlin,由 package_android.zsh 同步進來。
            java.setSrcDirs(listOfNotNull(if (scuiHandoff) "src/handoff/java" else "src/main/java", "src/main/kotlin",
                if (scuiHandoff) "src/handoff/kotlin" else null, scuiFirebaseConfig?.let { "src/firebase/kotlin" }))
            if (scuiHandoff) res.srcDir("src/handoff/res")
        }
    }

    packaging {
        jniLibs {
            // The libraries are packaged as built; .swift_ast is removed by
            // package_android.zsh, and Gradle's own strip would take the rest
            // of the symbols that crash reports need.
            // 函式庫照建置結果打包;.swift_ast 由 package_android.zsh 移除，而 Gradle 自己的 strip
            // 會把當機報告需要的其餘符號也拿掉。
            keepDebugSymbols += "$scuiAbi/*.so"
            // -PscuiCompressNativeLibs=true (with the release build): the .so files
            // go in compressed and are extracted at install, as before API 23, so the
            // APK is about a third of its size; uncompressed they load in place.
            // -PscuiCompressNativeLibs=true(搭配 release 建置):.so 壓縮放入、安裝時解出，如 API 23 之前，
            // APK 約為原本的三分之一；不壓縮時則原地載入。
            useLegacyPackaging = (project.findProperty("scuiCompressNativeLibs") as String?) == "true"
        }
    }

    buildTypes {
        // package_android.zsh builds this by default (SCUI_ANDROID_RELEASE=0 builds
        // debug): R8 shrinks the Java side (AndroidX and Material are most of the
        // dex) and the APK is not debuggable, so ART runs without CheckJNI and
        // the interpreter that debuggable apps get. Signed with the debug key so
        // it installs on the emulator; nothing here is meant for a store.
        // package_android.zsh 預設建置這個(SCUI_ANDROID_RELEASE=0 改建 debug):R8 縮減 Java 端(dex 大多是 AndroidX
        // 與 Material),且 APK 不可除錯，於是 ART 不必跑 CheckJNI 與可除錯 app 才有的直譯器。用 debug 金鑰簽章以便
        // 裝上模擬器；這裡沒有任何東西是給商店用的。
        release {
            isMinifyEnabled = true
            isShrinkResources = true
            proguardFiles(getDefaultProguardFile("proguard-android-optimize.txt"), "proguard-rules.pro")
            signingConfig = signingConfigs.getByName("debug")
        }
    }

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }
}

kotlin {
    compilerOptions {
        jvmTarget.set(JvmTarget.JVM_17)
    }
}

dependencies {
    implementation(libs.appcompat)
    implementation(libs.material)
    implementation(libs.activity)
    implementation(libs.constraintlayout)
    // FCM, only for an app built with its Firebase config (scuiFirebaseConfig above).
    // FCM,只給帶 Firebase 設定建置的 app。
    if (scuiFirebaseConfig != null) implementation(libs.firebase.messaging)
}
