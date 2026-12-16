// Measurement hooks for perf-compare.yml; declared in include/perf.h.
// perf-compare.yml 的量測掛鉤；宣告在 include/perf.h。
//
// 1. First frame. android_perf_entrypoint_returned posts an AChoreographer frame
//    callback; when it runs, one line is logged under the tag `scui-perf`:
//      first-frame ms=F entrypoint-begin ms=B entrypoint-return ms=R
//    each in milliseconds since android.os.Process.getStartElapsedRealtime() (the
//    zygote fork), read on CLOCK_BOOTTIME, the clock elapsedRealtime uses. F is the
//    start of the first vsync after the entrypoint returned, i.e. the frame that
//    draws the first layout; that frame's drawing ends a little after F.
//    AndroidBackend calls it only when DebugFeatures are compiled in (SCUI_DEBUG).
//
// 2. JNI call counter, compiled in only when Package.swift was evaluated with
//    SCUI_JNI_COUNT=1 (it then defines SCUI_JNI_COUNT for this target). The main
//    thread's JNIEnv function table is replaced by a copy whose call, lookup and
//    field entries count and forward to the originals -- the same table swap JVMTI's
//    SetJNIFunctionTable performs -- so every caller is counted, swift-java included,
//    without changing swift-java. A thread logs the running totals once a second
//    while they change, under the tag `scui-jni-count`:
//      calls=C lookups=L fields=F
//    calls: Call*Method{,V,A}, CallStatic*, CallNonvirtual*, NewObject*.
//    lookups: FindClass, GetObjectClass, Get{,Static}MethodID, Get{,Static}FieldID.
//    fields: Get/Set{,Static}<type>Field.
//    Not counted: strings, arrays, references, exceptions, other threads' JNIEnvs,
//    and Kotlin-to-Swift `external fun` calls (they do not go through this table).
//    perf_compare_android.zsh divides the change over a scripted scroll by the frames
//    `dumpsys gfxinfo` rendered in the same window: calls per frame.
//
// 1. 第一幀。android_perf_entrypoint_returned 投遞一個 AChoreographer 幀回呼；執行時以 `scui-perf` 標籤記一行
//    (格式見上),各值為自 android.os.Process.getStartElapsedRealtime()(zygote fork)起的毫秒數，以 elapsedRealtime
//    所用的 CLOCK_BOOTTIME 讀取。F 是 entrypoint 返回後第一個 vsync 的開始，也就是畫出第一次版面的那一幀；
//    該幀的繪製在 F 之後不久結束。AndroidBackend 只在編入 DebugFeatures(SCUI_DEBUG)時呼叫它。
// 2. JNI 呼叫計數器，只在以 SCUI_JNI_COUNT=1 求值 Package.swift 時編入(此時為本 target 定義 SCUI_JNI_COUNT)。
//    主執行緒 JNIEnv 的函式表換成一份副本，其中呼叫、查找與欄位項目先計數再轉給原函式——與 JVMTI 的
//    SetJNIFunctionTable 做的是同一種換表——所以每個呼叫端都被計入，包括 swift-java,而不必修改 swift-java。
//    數值變動時，一個執行緒每秒以 `scui-jni-count` 標籤記一次累計值。不計入：字串、陣列、參照、例外、
//    其他執行緒的 JNIEnv,以及 Kotlin 到 Swift 的 `external fun` 呼叫(不經過這張表)。
//    perf_compare_android.zsh 把一次腳本捲動期間的增量，除以同一段時間 `dumpsys gfxinfo` 畫出的幀數：每幀呼叫數。

#include "perf.h"

#include <android/choreographer.h>
#include <android/log.h>
#include <jni.h>
#include <stdint.h>
#include <time.h>

static int64_t perf_now_ms(void) {
    struct timespec ts;
    clock_gettime(CLOCK_BOOTTIME, &ts);
    return (int64_t)ts.tv_sec * 1000 + ts.tv_nsec / 1000000;
}

static int64_t perf_begin_ms = -1;
static int64_t perf_return_ms = -1;
static int64_t perf_process_start_ms = -1;
static int perf_frame_posted = 0;

static int64_t perf_process_start(JNIEnv *env) {
    jclass process = (*env)->FindClass(env, "android/os/Process");
    if (process == NULL) {
        (*env)->ExceptionClear(env);
        return -1;
    }
    jmethodID start = (*env)->GetStaticMethodID(env, process, "getStartElapsedRealtime", "()J");
    jlong value = -1;
    if (start == NULL) {
        (*env)->ExceptionClear(env);
    } else {
        value = (*env)->CallStaticLongMethod(env, process, start);
    }
    (*env)->DeleteLocalRef(env, process);
    return value;
}

static void perf_first_frame(int64_t frame_time_nanos, void *data) {
    (void)frame_time_nanos;
    (void)data;
    int64_t now = perf_now_ms();
    int64_t start = perf_process_start_ms;
    if (start < 0) {
        __android_log_print(ANDROID_LOG_INFO, "scui-perf", "first-frame n/a (process start not read)");
        return;
    }
    __android_log_print(ANDROID_LOG_INFO, "scui-perf",
                        "first-frame ms=%lld entrypoint-begin ms=%lld entrypoint-return ms=%lld",
                        (long long)(now - start), (long long)(perf_begin_ms - start),
                        (long long)(perf_return_ms - start));
}

void android_perf_entrypoint_begin(void) {
    perf_begin_ms = perf_now_ms();
}

void android_perf_entrypoint_returned(void *env_pointer) {
    perf_return_ms = perf_now_ms();
    // Once per process: a recreated MainActivity runs the entrypoint again, and its
    // frame is not the cold start's. / 每個行程一次：重建的 MainActivity 會再跑一次 entrypoint,那一幀不是冷啟動的。
    if (perf_frame_posted) {
        return;
    }
    perf_frame_posted = 1;
    perf_process_start_ms = perf_process_start((JNIEnv *)env_pointer);
    AChoreographer *choreographer = AChoreographer_getInstance();
    if (choreographer == NULL) {
        __android_log_print(ANDROID_LOG_INFO, "scui-perf", "first-frame n/a (no Choreographer)");
        return;
    }
    AChoreographer_postFrameCallback64(choreographer, perf_first_frame, NULL);
}

#ifdef SCUI_JNI_COUNT

#include <pthread.h>
#include <stdarg.h>
#include <stdatomic.h>
#include <unistd.h>

static atomic_ullong jc_calls;
static atomic_ullong jc_lookups;
static atomic_ullong jc_fields;
static struct JNINativeInterface jc_orig;
static struct JNINativeInterface jc_table;

#define JC_INC(counter) atomic_fetch_add_explicit(&(counter), 1, memory_order_relaxed)

// Instance, static and nonvirtual calls returning R, in all three argument forms.
// The `...` form forwards through the original's `V` form.
// 回傳 R 的實例、靜態與 nonvirtual 呼叫，三種引數形式都包。`...` 形式經原函式的 `V` 形式轉發。
#define JC_CALLS(T, R) \
    static R jc_Call##T##MethodA(JNIEnv *e, jobject o, jmethodID m, const jvalue *a) { \
        JC_INC(jc_calls); return jc_orig.Call##T##MethodA(e, o, m, a); } \
    static R jc_Call##T##MethodV(JNIEnv *e, jobject o, jmethodID m, va_list a) { \
        JC_INC(jc_calls); return jc_orig.Call##T##MethodV(e, o, m, a); } \
    static R jc_Call##T##Method(JNIEnv *e, jobject o, jmethodID m, ...) { \
        va_list a; va_start(a, m); JC_INC(jc_calls); \
        R r = jc_orig.Call##T##MethodV(e, o, m, a); va_end(a); return r; } \
    static R jc_CallStatic##T##MethodA(JNIEnv *e, jclass c, jmethodID m, const jvalue *a) { \
        JC_INC(jc_calls); return jc_orig.CallStatic##T##MethodA(e, c, m, a); } \
    static R jc_CallStatic##T##MethodV(JNIEnv *e, jclass c, jmethodID m, va_list a) { \
        JC_INC(jc_calls); return jc_orig.CallStatic##T##MethodV(e, c, m, a); } \
    static R jc_CallStatic##T##Method(JNIEnv *e, jclass c, jmethodID m, ...) { \
        va_list a; va_start(a, m); JC_INC(jc_calls); \
        R r = jc_orig.CallStatic##T##MethodV(e, c, m, a); va_end(a); return r; } \
    static R jc_CallNonvirtual##T##MethodA(JNIEnv *e, jobject o, jclass c, jmethodID m, const jvalue *a) { \
        JC_INC(jc_calls); return jc_orig.CallNonvirtual##T##MethodA(e, o, c, m, a); } \
    static R jc_CallNonvirtual##T##MethodV(JNIEnv *e, jobject o, jclass c, jmethodID m, va_list a) { \
        JC_INC(jc_calls); return jc_orig.CallNonvirtual##T##MethodV(e, o, c, m, a); } \
    static R jc_CallNonvirtual##T##Method(JNIEnv *e, jobject o, jclass c, jmethodID m, ...) { \
        va_list a; va_start(a, m); JC_INC(jc_calls); \
        R r = jc_orig.CallNonvirtual##T##MethodV(e, o, c, m, a); va_end(a); return r; }

JC_CALLS(Object, jobject)
JC_CALLS(Boolean, jboolean)
JC_CALLS(Byte, jbyte)
JC_CALLS(Char, jchar)
JC_CALLS(Short, jshort)
JC_CALLS(Int, jint)
JC_CALLS(Long, jlong)
JC_CALLS(Float, jfloat)
JC_CALLS(Double, jdouble)

static void jc_CallVoidMethodA(JNIEnv *e, jobject o, jmethodID m, const jvalue *a) {
    JC_INC(jc_calls); jc_orig.CallVoidMethodA(e, o, m, a); }
static void jc_CallVoidMethodV(JNIEnv *e, jobject o, jmethodID m, va_list a) {
    JC_INC(jc_calls); jc_orig.CallVoidMethodV(e, o, m, a); }
static void jc_CallVoidMethod(JNIEnv *e, jobject o, jmethodID m, ...) {
    va_list a; va_start(a, m); JC_INC(jc_calls); jc_orig.CallVoidMethodV(e, o, m, a); va_end(a); }
static void jc_CallStaticVoidMethodA(JNIEnv *e, jclass c, jmethodID m, const jvalue *a) {
    JC_INC(jc_calls); jc_orig.CallStaticVoidMethodA(e, c, m, a); }
static void jc_CallStaticVoidMethodV(JNIEnv *e, jclass c, jmethodID m, va_list a) {
    JC_INC(jc_calls); jc_orig.CallStaticVoidMethodV(e, c, m, a); }
static void jc_CallStaticVoidMethod(JNIEnv *e, jclass c, jmethodID m, ...) {
    va_list a; va_start(a, m); JC_INC(jc_calls); jc_orig.CallStaticVoidMethodV(e, c, m, a); va_end(a); }
static void jc_CallNonvirtualVoidMethodA(JNIEnv *e, jobject o, jclass c, jmethodID m, const jvalue *a) {
    JC_INC(jc_calls); jc_orig.CallNonvirtualVoidMethodA(e, o, c, m, a); }
static void jc_CallNonvirtualVoidMethodV(JNIEnv *e, jobject o, jclass c, jmethodID m, va_list a) {
    JC_INC(jc_calls); jc_orig.CallNonvirtualVoidMethodV(e, o, c, m, a); }
static void jc_CallNonvirtualVoidMethod(JNIEnv *e, jobject o, jclass c, jmethodID m, ...) {
    va_list a; va_start(a, m); JC_INC(jc_calls); jc_orig.CallNonvirtualVoidMethodV(e, o, c, m, a); va_end(a); }

static jobject jc_NewObjectA(JNIEnv *e, jclass c, jmethodID m, const jvalue *a) {
    JC_INC(jc_calls); return jc_orig.NewObjectA(e, c, m, a); }
static jobject jc_NewObjectV(JNIEnv *e, jclass c, jmethodID m, va_list a) {
    JC_INC(jc_calls); return jc_orig.NewObjectV(e, c, m, a); }
static jobject jc_NewObject(JNIEnv *e, jclass c, jmethodID m, ...) {
    va_list a; va_start(a, m); JC_INC(jc_calls);
    jobject r = jc_orig.NewObjectV(e, c, m, a); va_end(a); return r; }

static jclass jc_FindClass(JNIEnv *e, const char *n) {
    JC_INC(jc_lookups); return jc_orig.FindClass(e, n); }
static jclass jc_GetObjectClass(JNIEnv *e, jobject o) {
    JC_INC(jc_lookups); return jc_orig.GetObjectClass(e, o); }
static jmethodID jc_GetMethodID(JNIEnv *e, jclass c, const char *n, const char *s) {
    JC_INC(jc_lookups); return jc_orig.GetMethodID(e, c, n, s); }
static jmethodID jc_GetStaticMethodID(JNIEnv *e, jclass c, const char *n, const char *s) {
    JC_INC(jc_lookups); return jc_orig.GetStaticMethodID(e, c, n, s); }
static jfieldID jc_GetFieldID(JNIEnv *e, jclass c, const char *n, const char *s) {
    JC_INC(jc_lookups); return jc_orig.GetFieldID(e, c, n, s); }
static jfieldID jc_GetStaticFieldID(JNIEnv *e, jclass c, const char *n, const char *s) {
    JC_INC(jc_lookups); return jc_orig.GetStaticFieldID(e, c, n, s); }

#define JC_FIELDS(T, R) \
    static R jc_Get##T##Field(JNIEnv *e, jobject o, jfieldID f) { \
        JC_INC(jc_fields); return jc_orig.Get##T##Field(e, o, f); } \
    static void jc_Set##T##Field(JNIEnv *e, jobject o, jfieldID f, R v) { \
        JC_INC(jc_fields); jc_orig.Set##T##Field(e, o, f, v); } \
    static R jc_GetStatic##T##Field(JNIEnv *e, jclass c, jfieldID f) { \
        JC_INC(jc_fields); return jc_orig.GetStatic##T##Field(e, c, f); } \
    static void jc_SetStatic##T##Field(JNIEnv *e, jclass c, jfieldID f, R v) { \
        JC_INC(jc_fields); jc_orig.SetStatic##T##Field(e, c, f, v); }

JC_FIELDS(Object, jobject)
JC_FIELDS(Boolean, jboolean)
JC_FIELDS(Byte, jbyte)
JC_FIELDS(Char, jchar)
JC_FIELDS(Short, jshort)
JC_FIELDS(Int, jint)
JC_FIELDS(Long, jlong)
JC_FIELDS(Float, jfloat)
JC_FIELDS(Double, jdouble)

static void *jc_logger(void *unused) {
    (void)unused;
    unsigned long long last = ~0ULL;
    for (;;) {
        sleep(1);
        unsigned long long calls = atomic_load_explicit(&jc_calls, memory_order_relaxed);
        unsigned long long lookups = atomic_load_explicit(&jc_lookups, memory_order_relaxed);
        unsigned long long fields = atomic_load_explicit(&jc_fields, memory_order_relaxed);
        unsigned long long sum = calls + lookups + fields;
        if (sum != last) {
            last = sum;
            __android_log_print(ANDROID_LOG_INFO, "scui-jni-count", "calls=%llu lookups=%llu fields=%llu",
                                calls, lookups, fields);
        }
    }
    return NULL;
}

#define JC_SET(name) jc_table.name = jc_##name
#define JC_SET_CALLS(T) \
    JC_SET(Call##T##Method); JC_SET(Call##T##MethodV); JC_SET(Call##T##MethodA); \
    JC_SET(CallStatic##T##Method); JC_SET(CallStatic##T##MethodV); JC_SET(CallStatic##T##MethodA); \
    JC_SET(CallNonvirtual##T##Method); JC_SET(CallNonvirtual##T##MethodV); JC_SET(CallNonvirtual##T##MethodA)
#define JC_SET_FIELDS(T) \
    JC_SET(Get##T##Field); JC_SET(Set##T##Field); JC_SET(GetStatic##T##Field); JC_SET(SetStatic##T##Field)

void android_jni_count_install(void *env_pointer) {
    JNIEnv *env = (JNIEnv *)env_pointer;
    // A recreated MainActivity runs the entrypoint again on the same thread: already ours.
    // 重建的 MainActivity 會在同一個執行緒再跑一次 entrypoint:表已經是我們的。
    if (*env == &jc_table) {
        return;
    }
    jc_orig = **env;
    jc_table = jc_orig;
    JC_SET_CALLS(Object); JC_SET_CALLS(Boolean); JC_SET_CALLS(Byte); JC_SET_CALLS(Char);
    JC_SET_CALLS(Short); JC_SET_CALLS(Int); JC_SET_CALLS(Long); JC_SET_CALLS(Float);
    JC_SET_CALLS(Double); JC_SET_CALLS(Void);
    JC_SET(NewObject); JC_SET(NewObjectV); JC_SET(NewObjectA);
    JC_SET(FindClass); JC_SET(GetObjectClass); JC_SET(GetMethodID); JC_SET(GetStaticMethodID);
    JC_SET(GetFieldID); JC_SET(GetStaticFieldID);
    JC_SET_FIELDS(Object); JC_SET_FIELDS(Boolean); JC_SET_FIELDS(Byte); JC_SET_FIELDS(Char);
    JC_SET_FIELDS(Short); JC_SET_FIELDS(Int); JC_SET_FIELDS(Long); JC_SET_FIELDS(Float);
    JC_SET_FIELDS(Double);
    *env = &jc_table;

    static int logger_started = 0;
    if (!logger_started) {
        logger_started = 1;
        pthread_t thread;
        if (pthread_create(&thread, NULL, jc_logger, NULL) == 0) {
            pthread_detach(thread);
        }
    }
    __android_log_print(ANDROID_LOG_INFO, "scui-jni-count", "installed calls=0 lookups=0 fields=0");
}

#else

void android_jni_count_install(void *env_pointer) {
    (void)env_pointer;
}

#endif
