#pragma once
// Takes the place of SensorsTrace.h when p151_windows.ps1 builds Microsoft's SensorsComboDriver sample: no
// tracing, and P151's three poses instead of the sample's constants. P151.swift has the same numbers in its
// own units; the conversion here is written apart from the library's. Windows' convention: g, (0, 0, -1)
// with the screen up; degrees per second; microtesla; a quaternion that turns the device's axes into a level
// frame.
//
// p151_windows.ps1 建置 Microsoft 的 SensorsComboDriver 範例時，以本檔取代 SensorsTrace.h:沒有 tracing,並以 P151 的三個姿勢取代範例中的常數。P151.swift 以自己的單位
// 寫有相同的數字，此處的換算與函式庫的分開撰寫。Windows 的慣例:g,螢幕朝上為 (0, 0, -1);度每秒;µT;四元數把裝置的軸轉到水平座標系。
#include <math.h>

#define SENSOR_FunctionEnter(...) ((void)0)
#define SENSOR_FunctionExit(...) ((void)0)
#define TraceError(...) ((void)0)
#define TraceWarning(...) ((void)0)
#define TraceInformation(...) ((void)0)
#define WPP_INIT_TRACING(...) ((void)0)
#define WPP_CLEANUP(...) ((void)0)

struct P151Pose {
    ULONGLONG until; // ms into the round / 一輪中的毫秒數
    double acceleration[3], rotation[3], field[3]; // m/s2, rad/s, uT
};

inline const P151Pose &P151CurrentPose() {
    static const P151Pose poses[] = {
        {2000, {1, 2, 9.5}, {0.5, -1, 1.5}, {20, -30, -45}},
        {4000, {-3, 8, -4}, {-1.5, 0.5, -0.25}, {-12, 35, 22}},
        {16000, {2.942, -4.903, 7.967}, {0, 0, 0}, {5, 25, -40}},
    };
    const ULONGLONG at = GetTickCount64() % 16000;
    return at < poses[0].until ? poses[0] : at < poses[1].until ? poses[1] : poses[2];
}

template <typename Vector> void P151Set(Vector &vector, const double (&values)[3], double scale) {
    vector.X = static_cast<FLOAT>(values[0] * scale);
    vector.Y = static_cast<FLOAT>(values[1] * scale);
    vector.Z = static_cast<FLOAT>(values[2] * scale);
}
template <typename Vector> void P151Acceleration(Vector &vector) {
    P151Set(vector, P151CurrentPose().acceleration, -1 / 9.80665);
}
template <typename Vector> void P151Rotation(Vector &vector) {
    P151Set(vector, P151CurrentPose().rotation, 180 / 3.14159265358979);
}
template <typename Vector> void P151Field(Vector &vector) {
    P151Set(vector, P151CurrentPose().field, 1);
}
// The shortest turn that makes the pose's "up" point up. / 讓該姿勢的「上方」指向上方的最短轉動。
template <typename Quaternion> void P151Attitude(Quaternion &quaternion) {
    const double *up = P151CurrentPose().acceleration;
    const double length = sqrt(up[0] * up[0] + up[1] * up[1] + up[2] * up[2]);
    const double w = 1 + up[2] / length, x = up[1] / length, y = -up[0] / length;
    const double size = sqrt(w * w + x * x + y * y);
    quaternion.W = static_cast<FLOAT>(w / size);
    quaternion.X = static_cast<FLOAT>(x / size);
    quaternion.Y = static_cast<FLOAT>(y / size);
    quaternion.Z = 0;
}
