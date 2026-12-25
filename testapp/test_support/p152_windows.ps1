# P152 and P153 on Windows with a camera, for CI only: it registers a media source and turns the privacy switch on.
#   ./testapp/test_support/p152_windows.ps1 -App152 testapp/output/P152-WinUI.exe -App153 testapp/output/P153-WinUI.exe
#
# 1. no camera: "pattern" must FAIL.
# 2. a virtual camera (p152_virtual_camera.cpp, MFCreateVirtualCamera) with the pattern: the preview, a photo and a
#    cancelled one must PASS; and Windows' own record says that the app has stopped using the camera.
# 3. the picture turned by 180 degrees, and a black one: must FAIL, so a pass means that the picture came through.
# 4. the switch in Settings (Privacy & security, Camera) off: refused, not "unavailable".
#
# 在 Windows 上以相機執行 P152 與 P153,僅供 CI 使用：它會註冊一個 media source,並打開隱私權開關。1. 沒有相機：「pattern」必須 FAIL。2. 顯示圖案的虛擬相機(p152_virtual_camera.cpp,
# MFCreateVirtualCamera):預覽、拍照、取消都必須 PASS;而且 Windows 自己的紀錄說 app 已停止使用相機。3. 旋轉 180 度的畫面與全黑的畫面：必須 FAIL,所以通過就表示畫面確實傳過來了。
# 4. 關閉設定中的開關(隱私權與安全性、相機):回報拒絕，而不是 unavailable。
param([Parameter(Mandatory)][string]$App152, [Parameter(Mandatory)][string]$App153, [string]$Out = 'testapp/output/p152-windows')
$ErrorActionPreference = 'Stop'
$here = $PSScriptRoot
New-Item -ItemType Directory -Force $Out | Out-Null
$Out = (Resolve-Path $Out).Path
$script:failures = 0
# GtkBackend's DLLs, as gtk_runtime.zsh finds them. / GtkBackend 的 DLL,與 gtk_runtime.zsh 尋找的位置相同。
$env:PATH = "C:\gtk4-accesskit\bin;C:\gtk4\bin;$env:PATH"
Add-Type -AssemblyName System.Drawing, System.Windows.Forms

function Save-Screen([string]$name) {
    $area = [Windows.Forms.Screen]::PrimaryScreen.Bounds
    $picture = New-Object Drawing.Bitmap $area.Width, $area.Height
    [Drawing.Graphics]::FromImage($picture).CopyFromScreen($area.Location, [Drawing.Point]::Empty, $area.Size)
    $picture.Save((Join-Path $Out "$name.png"))
}
$long = Join-Path $Out 'long.actions' # opens at (32, 32) / 開在 (32, 32)
(Get-Content 'testapp/actions/win/P153-unavailable.actions') -replace '^sleep,,,,,,9000000', 'sleep,,,,,,90000000' | Set-Content -Encoding utf8NoBOM $long
if (-not (Select-String -Quiet '90000000' $long)) { throw 'P153-unavailable.actions has another sleep' }

function Test-App([string]$name, [string]$app, [string]$mode, [string]$actions, [string]$expected) {
    $flag = '-' + ([IO.Path]::GetFileName($app) -replace '-.*').ToLower()
    "== ${name}: $flag $mode"
    $log = Join-Path $Out "$name.log"
    $env:SCUI_DEBUG_EVENTS_DIR = $Out
    $process = Start-Process -FilePath (Resolve-Path $app) -ArgumentList "$flag $mode -actionfile `"$((Resolve-Path $actions).Path)`"" -RedirectStandardOutput $log -RedirectStandardError "$log.err" -PassThru
    $lines = @()
    for ($i = 0; $i -lt 90; $i++) {
        Start-Sleep -Seconds 1
        # Shared: the app has it open. / 以共用方式開啟:app 正開著它。
        $stream = [IO.File]::Open($log, 'Open', 'Read', 'ReadWrite')
        try { $lines = (New-Object IO.StreamReader $stream).ReadToEnd() -split "`r?`n" } finally { $stream.Dispose() }
        if ($i -eq 7) { Save-Screen $name }
        if ($lines -match '^P15[23] (PASS|FAIL)' -or $process.HasExited) { break }
        if ($lines -match '^P153 the camera is off' -and -not $script:used) { $script:used = Get-Use $app }
    }
    Save-Screen "$name-end"
    Stop-Process -Id $process.Id -Force -ErrorAction SilentlyContinue
    $lines | Where-Object { $_ -match '^P15[23] ' }
    if ($lines -match $expected) { "ok: $name has: $expected" }
    else { "::error::$name lacks: $expected"; $script:failures++; Get-Content "$log.err" -Tail 20 -ErrorAction SilentlyContinue }
}
$store = 'HKCU:\SOFTWARE\Microsoft\Windows\CurrentVersion\CapabilityAccessManager\ConsentStore\webcam'
function Get-Use([string]$app) { # Windows' record: when the app began and stopped; stopped 0 is "in use" / Windows 的紀錄：開始與停止的時間；停止為 0 表示使用中
    $key = "$store\NonPackaged\" + (Resolve-Path $app).Path.Replace('\', '#')
    Get-ItemProperty -LiteralPath $key -ErrorAction SilentlyContinue | Select-Object LastUsedTimeStart, LastUsedTimeStop
}
function Set-Consent([string]$value) {
    foreach ($key in $store, "$store\NonPackaged") {
        if (-not (Test-Path $key)) { New-Item -Force $key | Out-Null }
        Set-ItemProperty $key Value $value
    }
}

Test-App 'none' $App153 'pattern' $long '^P153 FAIL .*no camera'

"== the camera"
$folder = 'C:\ProgramData\scui-camera' # Frame Server's account can read it / Frame Server 的帳號讀得到
New-Item -ItemType Directory -Force $folder | Out-Null
$studio = & "${env:ProgramFiles(x86)}\Microsoft Visual Studio\Installer\vswhere.exe" -latest -property installationPath
if (-not (Test-Path "$folder\camera.dll")) {
    @"
@echo off
call "$studio\VC\Auxiliary\Build\vcvars64.bat" >nul || exit /b 1
cd /d "$folder" || exit /b 1
cl /nologo /LD /MT /O2 /EHsc /std:c++17 "$here\p152_virtual_camera.cpp" /Fe:camera.dll /link /EXPORT:DllGetClassObject,PRIVATE /EXPORT:DllCanUnloadNow,PRIVATE mfplat.lib mfuuid.lib mfsensorgroup.lib ole32.lib advapi32.lib runtimeobject.lib || exit /b 1
cl /nologo /MT /O2 /EHsc /std:c++17 /DHOST "$here\p152_virtual_camera.cpp" /Fe:host.exe /link mfplat.lib mfuuid.lib ole32.lib runtimeobject.lib || exit /b 1
exit /b 0
"@ | Set-Content -Encoding ascii "$folder\build.cmd"
    cmd /c "$folder\build.cmd" | Tee-Object (Join-Path $Out 'camera-build.log')
    if ($LASTEXITCODE) { throw 'the camera did not build' }
}
$class = 'HKLM:\SOFTWARE\Classes\CLSID\{5C1B0152-7A0E-4C1B-9B1E-0152C0A3E5A1}\InprocServer32'
New-Item -Force $class | Out-Null
Set-ItemProperty $class '(default)' "$folder\camera.dll"
Set-ItemProperty $class ThreadingModel Both
New-Item -Force HKLM:\SOFTWARE\SCUI-P152 | Out-Null
function Set-Picture([string]$pattern) { Set-ItemProperty HKLM:\SOFTWARE\SCUI-P152 Pattern $pattern }
Set-Picture right
Set-Consent Allow # without it MFCreateVirtualCamera is refused as well / 沒有它,MFCreateVirtualCamera 也會被拒絕
$info = New-Object Diagnostics.ProcessStartInfo "$folder\host.exe"
$info.RedirectStandardInput = $true; $info.RedirectStandardOutput = $true; $info.UseShellExecute = $false
$camera = [Diagnostics.Process]::Start($info)
$answer = $camera.StandardOutput.ReadLine()
"the camera: $answer"
if ($answer -ne 'ready') { throw 'no virtual camera' }
Start-Sleep -Seconds 2

$script:used = $null
Test-App 'preview' $App153 'pattern' $long '^P153 PASS \(pattern\)'
$record = "Windows' record while the view was away: began $($script:used.LastUsedTimeStart), stopped $($script:used.LastUsedTimeStop)"
if ($script:used.LastUsedTimeStart -gt 0 -and $script:used.LastUsedTimeStop -gt $script:used.LastUsedTimeStart) { "ok: $record" }
else { "::error::$record"; $script:failures++; Get-ChildItem "$store\NonPackaged" | Format-Table -AutoSize -Wrap }
$take = Join-Path $here 'p152_take.actions'
Test-App 'take' $App152 'take' $take '^P152 PASS \(take\)'
Test-App 'cancel' $App152 'cancel' (Join-Path $here 'p152_cancel.actions') '^P152 PASS \(cancel\)'

Set-Picture wrong
Test-App 'wrong' $App153 'pattern' $long '^P153 FAIL \(fit: corners yellow blue green red'
Test-App 'take-wrong' $App152 'take' $take '^P152 FAIL .*corners are yellow, blue, green, red'
Set-Picture black
Test-App 'black' $App153 'pattern' $long '^P153 FAIL \(fit: corners black black black black; fit: the middle was only black'
Set-Picture right

Set-Consent Deny
Test-App 'refused' $App153 'refused' $long '^P153 PASS \(refused\)'
Test-App 'take-refused' $App152 'refused' $long '^P152 PASS \(refused\)'
Set-Consent Allow

$camera.StandardInput.Close()
$camera.WaitForExit(10000) | Out-Null
"p152_windows: $script:failures failed"
if ($script:failures) {
    Get-WinEvent -LogName 'Microsoft-Windows-MF-FrameServer/Camera_FrameServer' -MaxEvents 30 -ErrorAction SilentlyContinue | Format-Table TimeCreated, Id, Message -Wrap | Out-String -Width 200
    exit 1
}
