// Declared in include/motion.h. / 宣告在 include/motion.h。

#include "motion.h"

#include <android/looper.h>
#include <android/sensor.h>
#include <errno.h>
#include <stdlib.h>
#include <string.h>

#define MAX_SENSORS 3

struct android_motion {
    ASensorManager *manager;
    ASensorEventQueue *queue;
    const ASensor *sensors[MAX_SENSORS];
    int count;
    int32_t period;
    int paused;
    int stopped;
    int delivering;
    android_motion_handler handler;
    void *context;
};

const char *android_motion_sensor_name(const char *package, int32_t type) {
    ASensorManager *manager = ASensorManager_getInstanceForPackage(package);
    const ASensor *sensor =
        manager != NULL ? ASensorManager_getDefaultSensor(manager, type) : NULL;
    return sensor != NULL ? ASensor_getName(sensor) : NULL;
}

static void destroy(android_motion *motion) {
    ASensorManager_destroyEventQueue(motion->manager, motion->queue);
    free(motion);
}

static int motion_arrived(int fd, int events, void *data) {
    (void)fd, (void)events;
    android_motion *motion = data;
    ASensorEvent received[16];
    ssize_t count;
    motion->delivering = 1;
    while (!motion->stopped &&
           (count = ASensorEventQueue_getEvents(motion->queue, received, 16)) > 0) {
        for (ssize_t i = 0; i < count && !motion->stopped; i++) {
            if (!motion->paused) {
                motion->handler(motion->context, received[i].type, received[i].data,
                                received[i].timestamp);
            }
        }
    }
    motion->delivering = 0;
    if (motion->stopped) { // by the handler / 由 handler 停止
        destroy(motion);
        return 0;
    }
    return 1;
}

static int enable(android_motion *motion) {
    for (int i = 0; i < motion->count; i++) {
        int answer = ASensorEventQueue_registerSensor(motion->queue, motion->sensors[i],
                                                      motion->period, 0);
        if (answer < 0) {
            return answer;
        }
    }
    return 0;
}

static void disable(android_motion *motion) {
    for (int i = 0; i < motion->count; i++) {
        ASensorEventQueue_disableSensor(motion->queue, motion->sensors[i]);
    }
}

android_motion *android_motion_start(const char *package, const int32_t *types, int count,
                                     int32_t period, android_motion_handler handler, void *context,
                                     int *error) {
    ASensorManager *manager = ASensorManager_getInstanceForPackage(package);
    ALooper *looper = ALooper_forThread();
    *error = -ENODEV;
    if (manager == NULL || looper == NULL || count > MAX_SENSORS) {
        return NULL;
    }
    android_motion *motion = calloc(1, sizeof *motion);
    motion->manager = manager;
    motion->count = count;
    motion->period = period;
    motion->handler = handler;
    motion->context = context;
    motion->queue = ASensorManager_createEventQueue(manager, looper, ALOOPER_POLL_CALLBACK,
                                                    motion_arrived, motion);
    for (int i = 0; i < count; i++) {
        motion->sensors[i] = ASensorManager_getDefaultSensor(manager, types[i]);
        if (motion->sensors[i] == NULL) {
            motion->count = i;
        }
    }
    int answer = motion->queue == NULL || motion->count < count ? -ENODEV : enable(motion);
    if (answer < 0) {
        *error = answer;
        if (motion->queue != NULL) {
            disable(motion);
            destroy(motion);
        } else {
            free(motion);
        }
        return NULL;
    }
    *error = 0;
    return motion;
}

void android_motion_pause(android_motion *motion, int pause) {
    if (motion->paused == pause) {
        return;
    }
    motion->paused = pause;
    if (pause) {
        disable(motion);
    } else {
        enable(motion);
    }
}

void android_motion_stop(android_motion *motion) {
    disable(motion);
    motion->stopped = 1;
    if (!motion->delivering) {
        destroy(motion);
    }
}
