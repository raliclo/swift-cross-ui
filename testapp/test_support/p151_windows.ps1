# P151 on Windows with motion sensors, for CI only: it trusts a certificate it makes and installs a driver.
#   ./testapp/test_support/p151_windows.ps1 -App testapp/output/P151-WinUI.exe
#
# 1. without sensors: "inject" must FAIL -- the check needs numbers from outside.
# 2. Microsoft's SensorsComboDriver sample (a user-mode driver, so no kernel signature is needed) is built with
#    P151's three poses in it (p151_windows_poses.h) and its linear accelerometer turned into the plain one,
#    signed with a certificate made here, and installed.
# 3. with it: "inject" must PASS, through Windows' sensor service and Windows.Devices.Sensors.
# The WDK's headers and libraries come from its NuGet package, opened by swift_tar.
#
# 在 Windows 上以動作感測器執行 P151,僅供 CI 使用：它會信任自己建立的憑證並安裝 driver。1. 沒有感測器：「inject」必須 FAIL。2. 建置 Microsoft 的 SensorsComboDriver
# 範例(user-mode driver,所以不需要核心簽章),內含 P151 的三個姿勢(p151_windows_poses.h),並把其中的線性加速度計改為一般加速度計，以在此建立的憑證簽章後安裝。
# 3. 有了它：「inject」必須 PASS,經由 Windows 的感測器服務與 Windows.Devices.Sensors。WDK 的標頭與函式庫來自它的 NuGet 套件，由 swift_tar 打開。
param([Parameter(Mandatory)][string]$App, [string]$Out = 'testapp/output/p151-windows')
$ErrorActionPreference = 'Stop'
$here = $PSScriptRoot
New-Item -ItemType Directory -Force $Out | Out-Null
$Out = (Resolve-Path $Out).Path
$work = Join-Path $env:RUNNER_TEMP 'p151'
New-Item -ItemType Directory -Force $work | Out-Null
$script:failures = 0
# GtkBackend's DLLs, as gtk_runtime.zsh finds them. / GtkBackend 的 DLL,與 gtk_runtime.zsh 尋找的位置相同。
$env:PATH = "C:\gtk4-accesskit\bin;C:\gtk4\bin;$env:PATH"

function Test-P151([string]$name, [string]$mode, [string]$expected) {
    "== ${name}: $mode"
    $log = Join-Path $Out "$name.log"
    $env:SCUI_DEBUG_EVENTS_DIR = $Out
    # An action-file run opens at (32, 32). / 動作檔執行會開在 (32, 32)。
    $actions = (Resolve-Path 'testapp/actions/win/P151-unavailable.actions').Path
    $process = Start-Process -FilePath (Resolve-Path $App) -ArgumentList "-p151 $mode -actionfile `"$actions`"" -RedirectStandardOutput $log -RedirectStandardError "$log.err" -PassThru
    $lines = @()
    for ($i = 0; $i -lt 80; $i++) {
        Start-Sleep -Seconds 1
        # Shared: the app has it open. / 以共用方式開啟:app 正開著它。
        $stream = [IO.File]::Open($log, 'Open', 'Read', 'ReadWrite')
        try { $lines = (New-Object IO.StreamReader $stream).ReadToEnd() -split "`r?`n" } finally { $stream.Dispose() }
        if ($lines -match '^P151 (PASS|FAIL)' -or $process.HasExited) { break }
    }
    Stop-Process -Id $process.Id -Force -ErrorAction SilentlyContinue
    $lines | Where-Object { $_ -match '^P151 ' }
    if ($lines -match $expected) { "ok: $name has: $expected" }
    else { "::error::$name lacks: $expected"; $script:failures++; Get-Content "$log.err" -Tail 20 -ErrorAction SilentlyContinue }
}

Test-P151 'no-sensors' 'inject' '^P151 FAIL .*never reported pose A'

"== the driver"
$version = '10.0.26100.6584'
$package = Join-Path $work 'wdk.nupkg'
curl.exe -fsSL --retry 5 --retry-all-errors -o $package "https://api.nuget.org/v3-flatcontainer/microsoft.windows.wdk.x64/$version/microsoft.windows.wdk.x64.$version.nupkg"
$hash = (Get-FileHash $package -Algorithm SHA256).Hash
if ($hash -ne 'C393D03DFB640B5C92F546B32F6770EF68CD3AAF691956E7D66D8E2C28A1B55E') { throw "the WDK package is $hash" }
$wdk = Join-Path $work 'wdk'; New-Item -ItemType Directory -Force $wdk | Out-Null
swift_tar -x -f $package -C $wdk
if ($LASTEXITCODE) { throw "swift_tar exited $LASTEXITCODE" }

$source = Join-Path $work 'driver'; New-Item -ItemType Directory -Force $source | Out-Null
$sample = 'https://raw.githubusercontent.com/microsoft/Windows-driver-samples/920da97b3db747167926e1ec8977515001f6a567/sensors/SensorsComboDriver'
$files = 'AlsClient.cpp', 'BarClient.cpp', 'Clients.cpp', 'Clients.h', 'Device.cpp', 'Driver.cpp', 'Driver.h',
    'GeomagneticOrientationClient.cpp', 'GravityVectorClient.cpp', 'GyrClient.cpp', 'linearaccelerometerclient.cpp',
    'MagClient.cpp', 'PrxClient.cpp', 'relativefusionclient.cpp', 'SensorsComboDriver.inx'
foreach ($file in $files) {
    curl.exe -fsSL --retry 5 --retry-all-errors -o (Join-Path $source $file) "$sample/$file"
    if ($LASTEXITCODE) { throw "$file could not be fetched" }
}
Copy-Item (Join-Path $here 'p151_windows_poses.h') (Join-Path $source 'SensorsTrace.h')

# Every sample is new, and is the pose of the moment. / 每一筆都視為新的，內容是當下的姿勢。
function Edit-Source([string]$file, [string]$old, [string]$new, [int]$times) {
    $path = Join-Path $source $file
    $text = [IO.File]::ReadAllText($path)
    $found = ([regex]::Matches($text, [regex]::Escape($old))).Count
    if ($found -ne $times) { throw "$file has '$old' $found times, not $times" }
    [IO.File]::WriteAllText($path, $text.Replace($old, $new))
}
$old = 'BOOLEAN DataReady = FALSE;'
Edit-Source 'GyrClient.cpp' $old 'BOOLEAN DataReady = TRUE; P151Rotation(m_CachedData);' 1
Edit-Source 'MagClient.cpp' $old 'BOOLEAN DataReady = TRUE; P151Field(m_CachedData.Axis);' 1
Edit-Source 'linearaccelerometerclient.cpp' $old 'BOOLEAN DataReady = TRUE; P151Acceleration(m_CachedData.Axis);' 1
Edit-Source 'relativefusionclient.cpp' $old 'BOOLEAN DataReady = TRUE; P151Attitude(m_CachedData);' 1
Edit-Source 'linearaccelerometerclient.cpp' 'GUID_SensorType_LinearAccelerometer' 'GUID_SensorType_Accelerometer3D' 2
foreach ($file in $files -like '*.cpp') { # the files tracewpp would have made / tracewpp 原本會產生的檔案
    foreach ($match in [regex]::Matches([IO.File]::ReadAllText((Join-Path $source $file)), '"(\w+\.tmh)"')) {
        New-Item -ItemType File -Force (Join-Path $source $match.Groups[1].Value) | Out-Null
    }
}

$studio = & "${env:ProgramFiles(x86)}\Microsoft Visual Studio\Installer\vswhere.exe" -latest -property installationPath
$c = "$wdk\c"
$include = "/I`"$source`" /I`"$c\Include\wdf\umdf\2.33`" /I`"$c\Include\10.0.26100.0\um\sensors\1.1`" /I`"$c\Include\10.0.26100.0\um`" /I`"$c\Include\10.0.26100.0\shared`""
$define = '/DUMDF_VERSION_MAJOR=2 /DUMDF_VERSION_MINOR=33 /DUMDF_USING_NTSTATUS /DUMDF_DRIVER /DUNICODE /D_UNICODE /D_WIN32_WINNT=0x0A00 /DWINVER=0x0A00 /DNTDDI_VERSION=0x0A000010'
$libraries = "`"$c\Lib\wdf\umdf\x64\2.33\WdfDriverStubUm.lib`" `"$c\Lib\10.0.26100.0\um\x64\sensors\1.1\sensorscxstub.lib`" sensorsutils.lib mincore.lib propsys.lib ntdll.lib winmm.lib ole32.lib"
@"
@echo off
call "$studio\VC\Auxiliary\Build\vcvars64.bat" 10.0.26100.0 >nul || exit /b 1
cd /d "$source" || exit /b 1
cl /nologo /LD /MT /O2 /W3 /EHsc $define $include *.cpp /Fe:SensorsComboDriver.dll /link $libraries || exit /b 1
cl /nologo /MT /O2 "$here\p151_add_device.c" /Fe:add_device.exe /link setupapi.lib newdev.lib || exit /b 1
exit /b 0
"@ | Set-Content -Encoding ascii (Join-Path $work 'build.cmd')
cmd /c (Join-Path $work 'build.cmd') | Tee-Object (Join-Path $Out 'driver-build.log')
if ($LASTEXITCODE) { throw 'the driver did not build' }
$signtool = "${env:ProgramFiles(x86)}\Windows Kits\10\bin\10.0.26100.0\x64\signtool.exe"

# A package of its own: Inf2Cat takes every file of the folder. / 自己的目錄:Inf2Cat 會納入目錄中的每個檔案。
$install = Join-Path $work 'package'; New-Item -ItemType Directory -Force $install | Out-Null
Copy-Item (Join-Path $source 'SensorsComboDriver.dll') $install
# What stampinf does in a WDK build; Inf2Cat refuses a month of one digit (22.9.6). / WDK 建置中由 stampinf 所做的事;Inf2Cat 不接受一位數的月份。
$inf = [IO.File]::ReadAllText((Join-Path $source 'SensorsComboDriver.inx')).Replace('$ARCH$', 'amd64').Replace('$UMDFVERSION$', '2.33.0')
if (-not $inf.Contains('8/29/2014,2.00.00.03')) { throw 'the sample has another DriverVer' }
$inf = $inf.Replace('8/29/2014,2.00.00.03', '08/29/2014,2.0.0.3')
[IO.File]::WriteAllText((Join-Path $install 'SensorsComboDriver.inf'), $inf)
$certificate = New-SelfSignedCertificate -Type CodeSigningCert -Subject 'CN=P151 test driver' -CertStoreLocation Cert:\LocalMachine\My
foreach ($store in 'Root', 'TrustedPublisher') {
    $to = New-Object Security.Cryptography.X509Certificates.X509Store $store, 'LocalMachine'
    $to.Open('ReadWrite'); $to.Add($certificate); $to.Close()
}
& "$c\bin\10.0.26100.0\x86\Inf2Cat.exe" /driver:$install /os:10_CO_X64 /uselocaltime
if ($LASTEXITCODE) { throw "Inf2Cat exited $LASTEXITCODE" }
foreach ($file in 'SensorsComboDriver.dll', 'SensorsComboDriver.cat') {
    & $signtool sign /fd SHA256 /sm /sha1 $certificate.Thumbprint (Join-Path $install $file)
    if ($LASTEXITCODE) { throw "signtool exited $LASTEXITCODE" }
}
& (Join-Path $source 'add_device.exe') (Join-Path $install 'SensorsComboDriver.inf') 'umdf2\SensorsComboDriver'
$installed = $LASTEXITCODE
Start-Sleep -Seconds 5
Get-PnpDevice -Class Sensor -ErrorAction SilentlyContinue | Format-List FriendlyName, Status, Problem, InstanceId
Get-Service SensorService, SensrSvc, SensorDataService | Format-Table Name, Status -AutoSize
if ($installed) {
    Get-Content C:\Windows\INF\setupapi.dev.log -Tail 80 | Tee-Object (Join-Path $Out 'setupapi.log')
    throw "the driver was not installed ($installed)"
}

# What Windows itself reads, beside the app's own words; 5.1, because only it projects WinRT types.
# Windows 自己讀到的內容，與 app 的說法並列；用 5.1,因為只有它能投影 WinRT 型別。
$read = @'
foreach ($name in 'Accelerometer', 'Gyrometer', 'Magnetometer', 'OrientationSensor') {
    $type = [type]"Windows.Devices.Sensors.$name,Windows.Devices.Sensors,ContentType=WindowsRuntime"
    $sensor = if ($name -eq "OrientationSensor") { $type::GetDefaultForRelativeReadings() } else { $type::GetDefault() }
    if ($sensor -eq $null) { "Windows: no $name"; continue }
    $sensor.ReportInterval = $sensor.MinimumReportInterval; Start-Sleep -Seconds 1
    "Windows: $name at least every $($sensor.MinimumReportInterval) ms: $($sensor.GetCurrentReading() | Select-Object * | Out-String -Width 200)".Trim()
}
'@
$script = Join-Path $work 'read.ps1'; $read | Set-Content -Encoding ascii $script
powershell.exe -NoProfile -ExecutionPolicy Bypass -File $script

Test-P151 'sensors' 'inject' '^P151 PASS \(inject\)'
if ($script:failures) {
    Get-WinEvent -LogName 'Microsoft-Windows-DriverFrameworks-UserMode/Operational' -MaxEvents 40 -ErrorAction SilentlyContinue | Format-Table TimeCreated, Id, Message -Wrap | Out-String -Width 200
    exit 1
}
