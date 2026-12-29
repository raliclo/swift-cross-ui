# P160 while Windows' text size changes (Settings > Accessibility > Text size). CI only: it changes the machine's own setting.
#   1. live    the size goes to 150 % while the app runs, and comes back: PASS
#   2. deaf    the same with the samples held at `.large`: must FAIL
#   3. launch  started at 150 %: PASS
#   4. launch  started at the default size: must FAIL
#   ./testapp/test_support/p160_windows.ps1 -App testapp/output/P160-WinUI.exe
#
# Windows 文字大小(設定 > 協助工具 > 文字大小)改變時的 P160。僅供 CI 使用：會改變機器本身的設定。1. live:app 執行中改為 150 % 再改回:PASS。2. deaf:同上，但樣本固定在 `.large`:必須 FAIL。
# 3. launch:在 150 % 下啟動:PASS。4. launch:在預設大小下啟動：必須 FAIL。
param([Parameter(Mandatory)][string]$App, [string]$Out = 'testapp/output/p160-live')
$ErrorActionPreference = 'Continue'
if ($env:GITHUB_ACTIONS -ne 'true') { throw "p160_windows.ps1 changes the system's text size and runs on CI only" }
$App = (Resolve-Path $App).Path
$name = [IO.Path]::GetFileNameWithoutExtension($App)
New-Item -ItemType Directory -Force $Out | Out-Null
$Out = (Resolve-Path $Out).Path
$env:PATH = "C:\gtk4-accesskit\bin;C:\gtk4\bin;$env:PATH"  # GtkBackend's DLLs / GtkBackend 的 DLL
Add-Type -AssemblyName System.Windows.Forms, System.Drawing
$script:failures = 0; $script:passed = 0

$key = 'HKCU:\Software\Microsoft\Accessibility'
function Set-TextSize([int]$percent) {
    if (-not (Test-Path $key)) { New-Item -Force $key | Out-Null }
    Set-ItemProperty $key TextScaleFactor $percent -Type DWord
    # The registry value alone: Windows tells the apps itself. / 只寫 registry 值:Windows 會自己通知 app。
    "text size: $((Get-ItemProperty $key).TextScaleFactor) %"
}
function Save-Screen([string]$file) {
    $area = [Windows.Forms.Screen]::PrimaryScreen.Bounds
    $picture = New-Object Drawing.Bitmap $area.Width, $area.Height
    [Drawing.Graphics]::FromImage($picture).CopyFromScreen($area.Location, [Drawing.Point]::Empty, $area.Size)
    $picture.Save((Join-Path $Out "$name-$file.png"))
}
function Test-Log([string]$pattern) {
    (Test-Path $script:log) -and [bool](Get-Content $script:log -Encoding utf8 | Where-Object { $_ -match $pattern })
}
function Wait-Log([string]$what, [string]$pattern, [int]$seconds) {
    for ($i = 0; $i -lt $seconds * 2 -and -not (Test-Log $pattern); $i++) { Start-Sleep -Milliseconds 500 }
    if (Test-Log $pattern) { $script:passed++; Write-Host "ok: $what" }
    else { $script:failures++; Write-Host "::error::${name}: ${what}: no $pattern" }
}
function Start-Run([string]$run, [string]$mode) {
    Write-Host "== $run"
    $events = Join-Path $Out "$name-$run"
    Remove-Item -Recurse -Force $events -ErrorAction SilentlyContinue
    New-Item -ItemType Directory -Force $events | Out-Null
    $env:SCUI_DEBUG_EVENTS_DIR = $events
    $script:log = Join-Path $events 'p160-debug-events.log'
    $script:process = Start-Process -FilePath $App -ArgumentList "-p160 $mode" -PassThru
}
function Stop-Run {
    if (Test-Path $script:log) { Get-Content $script:log -Encoding utf8; Copy-Item $script:log "$(Split-Path $script:log).log" } else { "no log: $($script:log)" }
    $script:process | Stop-Process -Force
    Start-Sleep -Seconds 1
}

Set-TextSize 100
Start-Run 'live' 'live'
Wait-Log 'live: it is up' 'P160 LIVE READY' 60
Save-Screen 'live-1-before'
Set-TextSize 150
Wait-Log 'live: the text grew' 'P160 (LIVE GREW|FAIL)' 40
Save-Screen 'live-2-large'
Set-TextSize 100
Wait-Log 'live: PASS' 'P160 PASS \(live: the text grew' 40
Save-Screen 'live-3-after'
Stop-Run

Start-Run 'deaf' 'deaf'
Wait-Log 'deaf: it is up' 'P160 LIVE READY' 60
Set-TextSize 150
Wait-Log 'deaf: FAIL' 'P160 FAIL .*the text did not grow' 40
Stop-Run

Start-Run 'launch-large' 'launch'
Wait-Log 'launch, 150 %: PASS' 'P160 PASS \(launched at' 60
Save-Screen 'launch-large'
Stop-Run

Set-TextSize 100
Start-Run 'launch-default' 'launch'
Wait-Log 'launch, default: FAIL' 'P160 FAIL \(the text size is the default' 60
Stop-Run
Remove-ItemProperty $key TextScaleFactor
"$($script:passed) of 7 as expected"
exit [int]($script:failures -gt 0 -or $script:passed -ne 7)
