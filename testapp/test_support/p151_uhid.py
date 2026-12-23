#!/usr/bin/env python3
"""A HID sensor hub made through /dev/uhid: accelerometer, gyroscope and magnetometer, for P151 on Linux.

    sudo python3 -I testapp/test_support/p151_uhid.py poses|still|upright|kernel-doc

The kernel's own drivers (hid-sensor-hub and hid-sensor-{accel,gyro,magn}-3d) bind to it and make the IIO
devices, as they do on a laptop with a sensor hub. The hub speaks the convention of real ones, Windows':
g, (0, 0, -1) with the screen up; degrees per second; milligauss. P151.swift has the same poses in this
library's units, and the conversion here is written apart from the library's.

  poses       P151's three poses, over and over: A 2 s, B 2 s, C 12 s
  still       pose A only: P151 must fail
  upright     a laptop on a desk with its screen upright, for iio-sensor-proxy to name
  kernel-doc  the poses with the accelerometer's sign the other way round: P151 must fail

Prints "ready", every pose, the power states the kernel sets, and once a second how many readings it asked
for. Ends when killed.

經由 /dev/uhid 建立的 HID sensor hub:加速度計、陀螺儀與磁力計，供 Linux 上的 P151 使用。核心自己的 driver 會綁定它並建立 IIO 裝置，如同有 sensor hub 的筆電。
hub 使用真實裝置(也就是 Windows)的慣例:g,螢幕朝上為 (0, 0, -1);度每秒;毫高斯。P151.swift 以本函式庫的單位寫有相同的姿勢，此處的換算與函式庫的分開撰寫。
poses 是三個姿勢反覆;still 只有 A,P151 必須失敗;upright 是螢幕直立的筆電，供 iio-sensor-proxy 判讀;kernel-doc 的加速度正負號相反,P151 必須失敗。
"""
import os
import select
import struct
import sys
import time

DESTROY, OPEN, CLOSE, GET_REPORT, GET_REPORT_REPLY = 1, 4, 5, 9, 10
CREATE2, SET_REPORT, SET_REPORT_REPLY = 11, 13, 14
FEATURE, INPUT = 0, 2
EVENT_SIZE = 4380

# name: seconds, m/s2, rad/s, microtesla. Keep the same as P151.swift. / 與 P151.swift 保持相同。
POSES = [
    ("A", 2, (1, 2, 9.5), (0.5, -1, 1.5), (20, -30, -45)),
    ("B", 2, (-3, 8, -4), (-1.5, 0.5, -0.25), (-12, 35, 22)),
    ("C", 12, (2.942, -4.903, 7.967), (0, 0, 0), (5, 25, -40)),
]
UPRIGHT = [("upright", 60, (0, 9.80665, 0), (0, 0, 0), (0, -40, -20))]

# report ID: sensor usage, usages of its fields, unit exponent as HID writes it (0x0D is -3).
# report ID:感測器 usage、各欄位 usage、HID 寫法的單位指數(0x0D 為 -3)。
SENSORS = {
    1: (0x73, (0x0453, 0x0454, 0x0455), 0x0D),  # acceleration, 0.001 g
    2: (0x76, (0x0457, 0x0458, 0x0459), 0x0E),  # angular velocity, 0.01 degrees a second
    3: (0x83, (0x0485, 0x0486, 0x0487), 0x0F),  # magnetic flux, 0.1 mG
}


def descriptor():
    """Laid out as Microsoft's "Integrating Motion and Orientation Sensors" shows its sensors."""
    def usage(value):
        return bytes([0x0A]) + struct.pack("<H", value)

    def choice(name, first):  # a property that is one of six selectors / 六個選項之一的屬性
        return (usage(name) + bytes([0x15, 0, 0x25, 5, 0x75, 8, 0x95, 1, 0xA1, 2])
                + b"".join(usage(first + i) for i in range(6)) + bytes([0xB1, 0x00, 0xC0]))

    result = bytes([0x05, 0x20, 0x09, 0x01, 0xA1, 0x01])
    for number, (kind, fields, exponent) in SENSORS.items():
        result += bytes([0x85, number, 0x05, 0x20, 0x09, kind, 0xA1, 0x00])
        result += choice(0x0316, 0x0840) + choice(0x0319, 0x0850)  # reporting and power state
        result += usage(0x030E) + bytes([0x15, 0, 0x27, 0xFF, 0xFF, 0xFF, 0x7F, 0x75, 32, 0x95, 1, 0x55, 0,
                                         0xB1, 0x02])  # report interval, ms
        for field in fields:
            result += usage(field) + bytes([0x16, 0x01, 0x80, 0x26, 0xFF, 0x7F, 0x75, 16, 0x95, 1,
                                            0x55, exponent, 0x81, 0x02])
        result += bytes([0x55, 0, 0xC0])
    return result + bytes([0xC0])


def readings(pose, sign):
    """What the hub counts in this pose, by report ID. / hub 在此姿勢下的計數，依 report ID。"""
    _, _, acceleration, rotation, field = pose
    return {
        1: [round(sign * value / 9.80665 * 1000) for value in acceleration],
        2: [round(value * 180 / 3.141592653589793 * 100) for value in rotation],
        3: [round(value * 100) for value in field],  # 1 uT is 10 mG
    }


def main():
    mode = sys.argv[1] if len(sys.argv) > 1 else ""
    if mode not in ("poses", "still", "upright", "kernel-doc"):
        sys.exit(__doc__)
    poses = {"still": POSES[:1], "upright": UPRIGHT}.get(mode, POSES)
    sign = 1 if mode == "kernel-doc" else -1

    device = os.open("/dev/uhid", os.O_RDWR | os.O_CLOEXEC)
    text = descriptor()
    create = struct.pack("<I128s64s64sHHIIII", CREATE2, b"P151 sensor hub", b"p151", b"", len(text),
                         0x03, 0x1209, 0x0151, 1, 0) + text
    os.write(device, create.ljust(EVENT_SIZE, b"\0"))
    print(f"ready, descriptor {len(text)} bytes", flush=True)

    # Reporting state, power state, interval in ms. / 回報狀態、電源狀態、間隔(毫秒)。
    features = {number: bytearray(struct.pack("<BBI", 0, 1, 10)) for number in SENSORS}
    begun, shown, asked, second = time.monotonic(), None, 0, 0
    while True:
        now = time.monotonic() - begun
        at = now % sum(pose[1] for pose in poses)
        pose = next(p for i, p in enumerate(poses) if at < sum(q[1] for q in poses[:i + 1]))
        if pose[0] != shown:
            shown = pose[0]
            print(f"{time.strftime('%T')} pose {shown}", flush=True)
        if int(now) != second:
            second = int(now)
            print(f"{time.strftime('%T')} asked for {asked} readings", flush=True)
            asked = 0
        if not select.select([device], [], [], 0.05)[0]:
            continue
        event = os.read(device, EVENT_SIZE).ljust(EVENT_SIZE, b"\0")
        kind = struct.unpack_from("<I", event)[0]
        if kind == GET_REPORT:
            request, number, report = struct.unpack_from("<IBB", event, 4)
            if number not in SENSORS:
                data = b""
            elif report == INPUT:
                asked += 1
                data = bytes([number]) + struct.pack("<3h", *readings(pose, sign)[number])
            else:
                data = bytes([number]) + bytes(features[number])
            reply = struct.pack("<IIHH", GET_REPORT_REPLY, request, 0 if data else 5, len(data)) + data
            os.write(device, reply.ljust(EVENT_SIZE, b"\0"))
        elif kind == SET_REPORT:
            request, number, report, size = struct.unpack_from("<IBBH", event, 4)
            data = event[12:12 + size]
            if report == FEATURE and number in features and size >= 7:
                before = features[number][1]
                features[number][:] = data[1:7]
                if data[2] != before:
                    print(f"{time.strftime('%T')} sensor {number} power state {data[2]}", flush=True)
            os.write(device, struct.pack("<IIH", SET_REPORT_REPLY, request, 0).ljust(EVENT_SIZE, b"\0"))


main()
