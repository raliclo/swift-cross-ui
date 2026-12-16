// Measurement hooks for perf-compare.yml (testapp/plan/plan-android-jni.md, section 4).
// perf-compare.yml 的量測掛鉤(testapp/plan/plan-android-jni.md 第 4 節)。
//
// Pointers are `void *` rather than `JNIEnv *` so Swift sees no second JNIEnv type
// beside swift-java's. / 指標用 `void *` 而非 `JNIEnv *`,讓 Swift 不會在 swift-java 之外看到第二個 JNIEnv 型別。

/// Counts JNI calls made through this thread's JNIEnv, in builds where the package
/// was evaluated with SCUI_JNI_COUNT=1; a no-op otherwise. Call on the main thread
/// with its JNIEnv. See perf.c.
/// 在以 SCUI_JNI_COUNT=1 求值套件的建置中，計算經由本執行緒 JNIEnv 的 JNI 呼叫；否則什麼都不做。
/// 在主執行緒以其 JNIEnv 呼叫。見 perf.c。
void android_jni_count_install(void *env);

/// Records when the entrypoint began. / 記下 entrypoint 開始的時間。
void android_perf_entrypoint_begin(void);

/// Records when the entrypoint returned and logs, on the next Choreographer frame,
/// one `scui-perf` line with the three times since process start. Main thread.
/// 記下 entrypoint 返回的時間，並在下一個 Choreographer 幀記一行 `scui-perf`,列出自行程啟動起的三個時間。主執行緒。
void android_perf_entrypoint_returned(void *env);
