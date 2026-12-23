#ifndef GTK_MOTION_H
#define GTK_MOTION_H

// Asks iio-sensor-proxy, the Linux desktop's sensor service, for a boolean property such as
// "HasAccelerometer": 1 true, 0 false or no service. `answer` gets what the bus said. Blocks for
// two seconds at most; call it off the main thread.
// 向 Linux 桌面的感測器服務 iio-sensor-proxy 詢問布林屬性，例如「HasAccelerometer」:1 為 true,0 為 false 或沒有服務。`answer` 收到 bus 的回答。
// 最多卡住兩秒；請在主執行緒之外呼叫。
int scui_sensor_proxy_has(const char *property, char *answer, int size);

#endif
