#!/usr/bin/env zsh
# Moves the device round P147's route, one step every two seconds, until it is killed. Four public
# places in London, two pairs five metres apart; P147.swift has the same list. For CI: it changes the
# location of a simulator, an emulator, GeoClue's static source, or Windows' default location.
#   zsh testapp/test_support/p147_route.zsh ios|android|linux|windows
#
# 讓裝置沿 P147 的路線移動，每兩秒一步，直到被終止。路線是倫敦四個公開地點，兩對各相距五公尺;P147.swift 有相同的清單。供 CI 使用：
# 它會改變模擬器、GeoClue 的 static source 或 Windows 預設位置的位置。
set -u
places=("51.50800 -0.12800" "51.50805 -0.12800" "51.51380 -0.09840" "51.51385 -0.09840")

if [[ "${1:-}" == windows ]]; then
    # Geolocator.DefaultGeoposition is the place Windows reports when nothing better answers.
    # Windows PowerShell 5.1, not 7: only it projects WinRT types.
    # Geolocator.DefaultGeoposition 是沒有更好的來源時 Windows 所回報的位置。用 Windows PowerShell 5.1 而非 7:只有它能投影 WinRT 型別。
    exec powershell.exe -NoProfile -ExecutionPolicy Bypass \
        -File "$(cygpath -w "${0:A:h}/p147_route_windows.ps1")" "${places[@]}"
fi

adb="${ANDROID_HOME:-${ANDROID_SDK_ROOT:-}}/platform-tools/adb"
step=0
while true; do
    place="${places[$(( step % 4 + 1 ))]}"
    latitude="${place% *}" longitude="${place#* }"
    case "${1:-}" in
        ios) xcrun simctl location "${IOS_SIM_DEVICE:-swift-cross-ui}" set "$latitude,$longitude" ;;
        android) "$adb" -s "${ANDROID_SERIAL:-emulator-5554}" emu geo fix "$longitude" "$latitude" ;;
        # /etc/geolocation: latitude, longitude, altitude, accuracy. / 緯度、經度、高度、精確度。
        linux) printf '%s\n' "$latitude" "$longitude" 15 5 | sudo tee /etc/geolocation >/dev/null ;;
        *) print -u2 "usage: p147_route.zsh ios|android|linux|windows"; exit 2 ;;
    esac
    print "step $step: $place, exit $?"
    step=$((step + 1))
    sleep 2
done
