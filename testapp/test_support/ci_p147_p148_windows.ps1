# P147 and P148 on Windows, beyond what the sweep can do. For CI only: it changes this machine's
# location consent and the password of the user it runs as.
#   -Prepare            before the sweep: turn location on and let desktop apps use it
#   -App147 -App148     after it: P147 without consent and with location off; P148 with the
#                       account's password, right, wrong three times, cancelled, and closed by the app
#
# Windows 上的 P147 與 P148,補足 sweep 做不到的部分。僅供 CI 使用：它會改變這台機器的定位同意設定，以及執行者的密碼。
# -Prepare 在 sweep 之前：開啟定位並允許桌面 app 使用。-App147 -App148 在 sweep 之後:P147 在沒有同意與定位關閉時的回答;P148 以帳號密碼
# 測試正確、錯三次、取消，以及由 app 關閉。
param([switch]$Prepare, [string]$App147, [string]$App148, [string]$Out = 'testapp/output/p147-p148')
$ErrorActionPreference = 'Continue'
New-Item -ItemType Directory -Force $Out | Out-Null
$consent = 'Software\Microsoft\Windows\CurrentVersion\CapabilityAccessManager\ConsentStore\location'

function Set-Consent([string]$machine, [string]$user) {
    foreach ($key in "HKLM:\$consent") { New-Item -Force $key | Out-Null; Set-ItemProperty $key Value $machine }
    foreach ($key in "HKCU:\$consent", "HKCU:\$consent\NonPackaged") {
        New-Item -Force $key | Out-Null; Set-ItemProperty $key Value $user
    }
    Restart-Service lfsvc -Force -ErrorAction SilentlyContinue
    Start-Sleep -Seconds 2
    "consent: machine $machine, user $user; lfsvc $((Get-Service lfsvc -ErrorAction SilentlyContinue).Status)"
}

if ($Prepare) {
    Get-Service lfsvc, SensorService, WbioSrvc -ErrorAction SilentlyContinue | Format-Table Name, Status, StartType -AutoSize
    Get-ItemProperty 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\LocationAndSensors' -ErrorAction SilentlyContinue
    Set-Service lfsvc -StartupType Manual -ErrorAction Continue
    $status = 'HKLM:\SYSTEM\CurrentControlSet\Services\lfsvc\Service\Configuration'
    New-Item -Force $status | Out-Null; Set-ItemProperty $status Status 1 -Type DWord
    Set-Consent Allow Allow
    exit 0
}

Add-Type -AssemblyName System.Windows.Forms, System.Drawing
Add-Type -Namespace Scui -Name Native -MemberDefinition @'
[DllImport("user32.dll")] public static extern System.IntPtr GetForegroundWindow();
[DllImport("user32.dll", CharSet = CharSet.Unicode)] public static extern int GetClassNameW(System.IntPtr window, System.Text.StringBuilder name, int size);
'@
$script:failures = 0

function Show-Front {
    $name = New-Object Text.StringBuilder 256
    [void][Scui.Native]::GetClassNameW([Scui.Native]::GetForegroundWindow(), $name, 256)
    "in front: $name"
}
function Save-Screen([string]$name) {
    $bounds = [Windows.Forms.Screen]::PrimaryScreen.Bounds
    $image = New-Object Drawing.Bitmap $bounds.Width, $bounds.Height
    $graphics = [Drawing.Graphics]::FromImage($image)
    try { $graphics.CopyFromScreen(0, 0, 0, 0, $image.Size); $image.Save((Join-Path (Resolve-Path $Out) "$name.png")) } catch { "no screenshot: $_" }
}
function Wait-Log([string]$log, [string]$pattern, [int]$seconds) {
    for ($i = 0; $i -lt $seconds * 5; $i++) {
        if ((Test-Path $log) -and (Select-String -Path $log -Pattern $pattern -Quiet)) { return $true }
        Start-Sleep -Milliseconds 200
    }
    return $false
}
# An app with its arguments, what to type into its first dialog, and the verdict to expect.
# 一個 app 與其引數、要在它的第一個對話框輸入的內容，以及預期的結果。
function Test-App([string]$name, [string]$exe, [string[]]$arguments, [string[]]$typed, [string]$expected) {
    "== ${name}: $($arguments -join ' ')"
    $log = Join-Path $Out "$name.log"
    $actions = Resolve-Path 'testapp/actions/win/P148-query.actions'
    $env:SCUI_DEBUG_EVENTS_DIR = (Resolve-Path $Out).Path
    # An action-file run opens at (32, 32). / 動作檔執行會開在 (32, 32)。
    $process = Start-Process -FilePath $exe -ArgumentList ($arguments + @('-actionfile', "`"$actions`"")) -RedirectStandardOutput $log -RedirectStandardError "$log.err" -PassThru
    if ($typed.Count -gt 0) {
        if (-not (Wait-Log $log 'P148 ASKING 1 ' 40)) { 'the app never asked' }
        Start-Sleep -Seconds 4
        Show-Front; Save-Screen $name
        foreach ($text in $typed) { [Windows.Forms.SendKeys]::SendWait($text); Start-Sleep -Seconds 5 }
        Show-Front
    }
    [void](Wait-Log $log 'P14[78] (PASS|FAIL)' 60)
    if (-not $process.HasExited) { Stop-Process -Id $process.Id -Force }
    Select-String -Path $log -Pattern '^P14[78] ' | ForEach-Object Line | Where-Object { $_ -notmatch 'P147 (every|far) \d+:' }
    if (Select-String -Path $log -Pattern $expected -Quiet) { "ok: $name has: $expected" }
    else { "::error::$name lacks: $expected"; $script:failures++; Get-Content $log -Tail 20 }
}

if ($App147) {
    Set-Consent Allow Deny
    Test-App 'p147-denied' $App147 @('-p147', 'refused') @() 'P147 PASS \(refused\)'
    Set-Consent Deny Allow
    Test-App 'p147-off' $App147 @('-p147', 'off') @() 'P147 PASS \(off\)'
    Set-Consent Allow Allow
}
if ($App148) {
    $password = 'Scui!' + [guid]::NewGuid().ToString('N').Substring(0, 12)
    net user $env:USERNAME $password | Out-Null
    "password of $env:USERNAME set: exit $LASTEXITCODE"
    # SendKeys gives + ^ % ~ ( ) { } [ ] a meaning; the password has none of them.
    Test-App 'p148-password' $App148 @('-p148', 'both=passcodeMatched') @("$password{ENTER}") 'P148 PASS'
    Test-App 'p148-wrong' $App148 @('-p148', 'both=rejected') @('wrong1{ENTER}', 'wrong2{ENTER}', 'wrong3{ENTER}') 'P148 PASS'
    Test-App 'p148-cancelled' $App148 @('-p148', 'both=cancelled') @('{ESC}') 'P148 PASS'
    Test-App 'p148-app-cancels' $App148 @('-p148', 'both=appCancels') @() 'P148 PASS'
    Test-App 'p148-wrong-expected-right' $App148 @('-p148', 'both=passcodeMatched') @('wrong1{ENTER}', 'wrong2{ENTER}', 'wrong3{ENTER}') 'P148 FAIL .*was rejected'
}
exit [int]($script:failures -gt 0)
