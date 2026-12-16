#include <android/log.h>
#include "perf.h"

// We use this forward declaration to call the app's main function without ever
// being given a handle to it.
int main(int argc, char **argv);

void android_log(int priority, const char *tag, const char *message);

// See impl.c for why this is in C rather than Swift.
// 為何這件事寫在 C 而不是 Swift 裡,見 impl.c。
void android_configure_stdio(void);

/// Wakes the main thread's Looper whenever libdispatch enqueues work on the main
/// queue. Call once, on the main thread. Returns 0 on success.
int android_attach_main_queue_to_looper(void);
