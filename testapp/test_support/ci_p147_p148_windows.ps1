# P147 and P148 on Windows, beyond what the sweep can do. For CI only: it changes this machine's
# location consent and the password of the user it runs as.
#   -Prepare            before the sweep: turn location on and let desktop apps use it
#   -App147 -App148     after it: P147 refused; P148 with that password, right, wrong three
#                       times, wrong then right, cancelled, and closed by the app
#
# Windows 上的 P147 與 P148,補足 sweep 做不到的部分。僅供 CI 使用：它會改變這台機器的定位同意設定，以及執行者的密碼。
# -Prepare 在 sweep 之前：開啟定位並允許桌面 app 使用。-App147 -App148 在 sweep 之後:P147 被拒絕;P148 以該密碼測試正確、
# 錯三次、先錯後對、取消，以及由 app 關閉。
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
# GtkBackend's DLLs, as gtk_runtime.zsh finds them. / GtkBackend 的 DLL,與 gtk_runtime.zsh 尋找的位置相同。
$env:PATH = "C:\gtk4-accesskit\bin;C:\gtk4\bin;$env:PATH"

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
function Read-Log([string]$log) {
    # Shared: the app has it open. / 以共用方式開啟:app 正開著它。
    $stream = [IO.File]::Open((Resolve-Path $log), 'Open', 'Read', 'ReadWrite')
    try { (New-Object IO.StreamReader $stream).ReadToEnd() -split "`r?`n" } finally { $stream.Dispose() }
}
function Wait-Log([string]$log, [string]$pattern, [int]$seconds) {
    for ($i = 0; $i -lt $seconds * 5; $i++) {
        if ((Read-Log $log) -match $pattern) { return $true }
        Start-Sleep -Milliseconds 200
    }
    return $false
}
# An app with its arguments, what to type into its first dialog, and the verdict to expect; "" expects none.
# 一個 app 與其引數、要在它的第一個對話框輸入的內容，以及預期的結果;"" 表示不預期任何結果。
function Test-App([string]$name, [string]$exe, [string]$arguments, [string[]]$typed, [string]$expected) {
    "== ${name}: $arguments"
    $log = Join-Path (Resolve-Path $Out) "$name.log"
    $env:SCUI_DEBUG_EVENTS_DIR = (Resolve-Path $Out).Path
    # An action-file run opens at (32, 32). / 動作檔執行會開在 (32, 32)。
    New-Item -ItemType File -Force $log | Out-Null
    $process = Start-Process -FilePath (Resolve-Path $exe) -ArgumentList "$arguments -actionfile `"$(Resolve-Path 'testapp/actions/win/P148-query.actions')`"" -RedirectStandardOutput $log -RedirectStandardError "$log.err" -PassThru
    $id = $process.Id
    if ($typed.Count -gt 0) {
        if (-not (Wait-Log $log 'P148 ASKING 1 |P147 status before' 40)) { 'the app never asked' }
        Start-Sleep -Seconds 4
        Show-Front; Save-Screen $name
        foreach ($text in $typed) { [Windows.Forms.SendKeys]::SendWait($text); Start-Sleep -Seconds 5 }
        Show-Front; Save-Screen "$name-after"
    }
    if ($expected -and -not (Wait-Log $log 'P14[78] (PASS|FAIL)' 40)) { Save-Screen "$name-no-verdict" }
    Stop-Process -Id $id -Force -ErrorAction SilentlyContinue
    $lines = Read-Log $log
    $lines | Where-Object { $_ -match '^P14[78] ' -and $_ -notmatch 'P147 (every|far) \d+:' }
    if (-not $expected) { return }
    if ($lines -match $expected) { "ok: $name has: $expected" }
    else { "::error::$name lacks: $expected"; $script:failures++; $lines | Select-Object -Last 20 }
}

if ($App147) {
    # With location off for apps, asking raises Windows' own question. It takes neither keys nor clicks from
    # a program (CI runs 51199891603, 51208297809), so it is photographed and left; closing the app is a No,
    # which Windows remembers and the second run is told.
    # 對 app 關閉定位時，詢問會引發 Windows 自己的問題。它不接受程式送出的按鍵或點擊(CI run 51199891603、51208297809),所以拍照後就放著；
    # 關閉 app 等於回答 No,Windows 會記住，第二次執行時就會告知。
    Set-Consent Deny Allow
    Test-App 'p147-question' $App147 '-p147 refused' @(' ') ''
    Test-App 'p147-refused' $App147 '-p147 refused' @() 'P147 PASS \(refused\)'
    Set-Consent Allow Allow
}
if ($App148) {
    # Not $env:USERNAME, which says SYSTEM on this runner. / 不用 $env:USERNAME,它在這個 runner 上是 SYSTEM。
    $user = (whoami).Split('\')[1]
    $password = 'Scui!' + [guid]::NewGuid().ToString('N').Substring(0, 9)
    net user $user $password | Out-Null
    "password of $user set: exit $LASTEXITCODE"
    # At most 14 characters: net user asks a question about a longer one.
    # 最多 14 個字元：更長的密碼會讓 net user 提出問題。
    # SendKeys gives + ^ % ~ ( ) { } [ ] a meaning; the password has none of them.
    Test-App 'p148-password' $App148 '-p148 both=passcodeMatched' @("$password{ENTER}") 'P148 PASS'
    Test-App 'p148-second-try' $App148 '-p148 both=passcodeMatched' @('wrong1{ENTER}', "$password{ENTER}") 'P148 PASS'
    Test-App 'p148-wrong' $App148 '-p148 both=rejected' @('wrong1{ENTER}', 'wrong2{ENTER}', 'wrong3{ENTER}') 'P148 PASS'
    Test-App 'p148-cancelled' $App148 '-p148 both=cancelled' @('{ESC}') 'P148 PASS'
    Test-App 'p148-app-cancels' $App148 '-p148 both=appCancels' @() 'P148 PASS'
    Test-App 'p148-wrong-expected-right' $App148 '-p148 both=passcodeMatched' @('wrong1{ENTER}', 'wrong2{ENTER}', 'wrong3{ENTER}') 'P148 FAIL .*was rejected'
    if (Get-ChildItem $Out -Filter *.log | Select-String -SimpleMatch $password) { '::error::the password is in a log'; $script:failures++ }
}
exit [int]($script:failures -gt 0)
