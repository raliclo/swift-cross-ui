# The Windows half of p147_route.zsh: sets Windows' default location, one place every two seconds.
# p147_route.zsh 的 Windows 部分：每兩秒設定一次 Windows 的預設位置。
param([Parameter(ValueFromRemainingArguments = $true)][string[]]$Places)
$ErrorActionPreference = 'Continue'
[void][Windows.Devices.Geolocation.Geolocator, Windows.Devices.Geolocation, ContentType = WindowsRuntime]
[void][Windows.Devices.Geolocation.BasicGeoposition, Windows.Devices.Geolocation, ContentType = WindowsRuntime]
"recommended: $([Windows.Devices.Geolocation.Geolocator]::IsDefaultGeopositionRecommended)"
$step = 0
while ($true) {
    $parts = $Places[$step % $Places.Count] -split ' '
    $place = New-Object Windows.Devices.Geolocation.BasicGeoposition
    $place.Latitude = [double]::Parse($parts[0], [Globalization.CultureInfo]::InvariantCulture)
    $place.Longitude = [double]::Parse($parts[1], [Globalization.CultureInfo]::InvariantCulture)
    try {
        [Windows.Devices.Geolocation.Geolocator]::DefaultGeoposition = $place
        "step ${step}: $($parts -join ' ')"
    } catch { "step ${step}: $_" }
    $step++
    Start-Sleep -Seconds 2
}
