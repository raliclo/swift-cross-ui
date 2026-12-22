// A virtual vibrator for P143 on Linux: an input device with FF_RUMBLE, made through /dev/uinput,
// that prints every effect uploaded to it and every play. The kernel holds an app's EVIOCSFF until
// this program answers, so a printed line means the effect went all the way through.
//   cc -o uinput_vibrator uinput_vibrator.c && sudo ./uinput_vibrator
//
// P143 在 Linux 上用的虛擬震動器：經由 /dev/uinput 建立一個帶 FF_RUMBLE 的輸入裝置，印出每個上傳的 effect 與每次播放。核心會讓
// app 的 EVIOCSFF 等到本程式回答，所以印出一行就表示該 effect 走完了全程。
#include <errno.h>
#include <fcntl.h>
#include <linux/uinput.h>
#include <stdio.h>
#include <string.h>
#include <sys/ioctl.h>
#include <unistd.h>

int main(void) {
    int device = open("/dev/uinput", O_RDWR);
    struct uinput_setup setup = {.ff_effects_max = 8};
    setup.id.bustype = BUS_VIRTUAL;
    strcpy(setup.name, "P143 vibrator");
    if (device < 0 || ioctl(device, UI_SET_EVBIT, EV_FF) < 0 ||
        // The bits the kernel gives every rumble motor (input_ff_create_memless); feedbackd wants
        // FF_PERIODIC as well. / 核心給每個 rumble 馬達的位元(input_ff_create_memless);feedbackd 也要求 FF_PERIODIC。
        ioctl(device, UI_SET_FFBIT, FF_RUMBLE) < 0 || ioctl(device, UI_SET_FFBIT, FF_PERIODIC) < 0 ||
        ioctl(device, UI_SET_FFBIT, FF_SINE) < 0 || ioctl(device, UI_SET_FFBIT, FF_GAIN) < 0 ||
        ioctl(device, UI_DEV_SETUP, &setup) < 0 ||
        ioctl(device, UI_DEV_CREATE) < 0) {
        perror("uinput");
        return 1;
    }
    char name[64] = "";
    ioctl(device, UI_GET_SYSNAME(sizeof name), name);
    setvbuf(stdout, NULL, _IOLBF, 0);
    printf("ready %s\n", name);
    struct input_event event;
    while (read(device, &event, sizeof event) == (ssize_t)sizeof event) {
        if (event.type == EV_UINPUT && event.code == UI_FF_UPLOAD) {
            struct uinput_ff_upload upload = {.request_id = event.value};
            ioctl(device, UI_BEGIN_FF_UPLOAD, &upload);
            printf("upload type 0x%x strong %u length %u\n", upload.effect.type,
                   upload.effect.u.rumble.strong_magnitude, upload.effect.replay.length);
            upload.retval = 0;
            ioctl(device, UI_END_FF_UPLOAD, &upload);
        } else if (event.type == EV_UINPUT && event.code == UI_FF_ERASE) {
            struct uinput_ff_erase erase = {.request_id = event.value};
            ioctl(device, UI_BEGIN_FF_ERASE, &erase);
            erase.retval = 0;
            ioctl(device, UI_END_FF_ERASE, &erase);
        } else if (event.type == EV_FF && event.code < 8) {
            printf("play %u value %d\n", event.code, event.value);
        }
    }
    return 0;
}
