# P147 and P148 on Windows, beyond what the sweep can do. For CI only: it changes this machine's
# location consent and adds a user with a password.
#   -Prepare            before the sweep: turn location on and let desktop apps use it
#   -App147 -App148     after it: P147 refused; P148 with that user's password, right, wrong three
#                       times, wrong then right, cancelled, and closed by the app
#
# Windows 上的 P147 與 P148,補足 sweep 做不到的部分。僅供 CI 使用：它會改變這台機器的定位同意設定，並新增一個有密碼的使用者。
# -Prepare 在 sweep 之前：開啟定位並允許桌面 app 使用。-App147 -App148 在 sweep 之後:P147 被拒絕;P148 以該使用者的密碼測試正確、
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
# The runner's own user is SYSTEM, which has no password, so P148's password belongs to a user made
# here. CreateProcessWithLogonW refuses a SYSTEM caller; this logs the user on, gives the token this
# session, opens the desktop to it and starts the app there.
# runner 自己的使用者是 SYSTEM,它沒有密碼，所以 P148 的密碼屬於在這裡建立的使用者。CreateProcessWithLogonW 不接受 SYSTEM 呼叫者；
# 這裡登入該使用者、把目前的 session 給它的 token、對它開放桌面，並在那裡啟動 app。
Add-Type -TypeDefinition @'
using System;
using System.ComponentModel;
using System.Runtime.InteropServices;
using System.Text;
public static class ScuiNative {
    [DllImport("user32.dll")] public static extern IntPtr GetForegroundWindow();
    [DllImport("user32.dll", CharSet = CharSet.Unicode)] public static extern int GetClassNameW(IntPtr window, StringBuilder name, int size);
    [DllImport("user32.dll")] static extern bool SetCursorPos(int x, int y);
    [DllImport("user32.dll")] static extern void mouse_event(uint flags, int x, int y, uint data, IntPtr extra);
    [DllImport("ntdll.dll")] static extern int RtlAdjustPrivilege(int privilege, bool enable, bool thread, out bool was);
    public static void Click(int x, int y) {
        SetCursorPos(x, y); System.Threading.Thread.Sleep(200);
        mouse_event(2, 0, 0, 0, IntPtr.Zero); System.Threading.Thread.Sleep(80); mouse_event(4, 0, 0, 0, IntPtr.Zero);
    }
    [DllImport("user32.dll")] static extern IntPtr GetProcessWindowStation();
    [DllImport("user32.dll")] static extern IntPtr GetThreadDesktop(uint thread);
    [DllImport("kernel32.dll")] static extern uint GetCurrentThreadId();
    [DllImport("kernel32.dll")] static extern bool ProcessIdToSessionId(uint process, out uint session);
    [DllImport("kernel32.dll")] static extern bool SetHandleInformation(IntPtr handle, uint mask, uint flags);
    [DllImport("advapi32.dll")] static extern uint SetSecurityInfo(IntPtr handle, int type, uint what, IntPtr owner, IntPtr group, IntPtr dacl, IntPtr sacl);
    [DllImport("advapi32.dll", CharSet = CharSet.Unicode, SetLastError = true)] static extern bool LogonUserW(string user, string domain, string password, int type, int provider, out IntPtr token);
    [DllImport("advapi32.dll", SetLastError = true)] static extern bool SetTokenInformation(IntPtr token, int kind, ref uint value, int size);
    [StructLayout(LayoutKind.Sequential, CharSet = CharSet.Unicode)] struct StartupInfo {
        public int size; public string reserved, desktop, title;
        public int x, y, width, height, columns, rows, fill, flags; public short show, reserved2Size;
        public IntPtr reserved2, input, output, error;
    }
    [StructLayout(LayoutKind.Sequential)] struct ProcessInfo { public IntPtr process, thread; public int processId, threadId; }
    [DllImport("advapi32.dll", CharSet = CharSet.Unicode, SetLastError = true)] static extern bool CreateProcessAsUserW(IntPtr token, string application, StringBuilder command, IntPtr processAttributes, IntPtr threadAttributes, bool inherit, uint flags, IntPtr environment, string directory, ref StartupInfo startup, out ProcessInfo info);
    public static int Start(string user, string password, string command, string directory, IntPtr output) {
        // SYSTEM holds these, turned off: AssignPrimaryToken 3, IncreaseQuota 5, Tcb 7.
        bool was;
        foreach (var privilege in new[] { 3, 5, 7 }) RtlAdjustPrivilege(privilege, true, false, out was);
        // DACL_SECURITY_INFORMATION with no DACL: everybody. A throwaway machine.
        SetSecurityInfo(GetProcessWindowStation(), 7, 4, IntPtr.Zero, IntPtr.Zero, IntPtr.Zero, IntPtr.Zero);
        SetSecurityInfo(GetThreadDesktop(GetCurrentThreadId()), 7, 4, IntPtr.Zero, IntPtr.Zero, IntPtr.Zero, IntPtr.Zero);
        IntPtr token; uint session;
        if (!LogonUserW(user, ".", password, 2, 0, out token)) throw new Win32Exception();
        ProcessIdToSessionId((uint)System.Diagnostics.Process.GetCurrentProcess().Id, out session);
        if (!SetTokenInformation(token, 12, ref session, 4)) throw new Win32Exception();
        SetHandleInformation(output, 1, 1);
        var startup = new StartupInfo { desktop = "winsta0\\default", flags = 0x100, output = output, error = output };
        startup.size = Marshal.SizeOf(typeof(StartupInfo));
        ProcessInfo info;
        if (!CreateProcessAsUserW(token, null, new StringBuilder(command), IntPtr.Zero, IntPtr.Zero, true, 0, IntPtr.Zero, directory, ref startup, out info)) throw new Win32Exception();
        return info.processId;
    }
}
'@
$script:failures = 0
whoami
# GtkBackend's DLLs, as gtk_runtime.zsh finds them. / GtkBackend 的 DLL,與 gtk_runtime.zsh 尋找的位置相同。
$env:PATH = "C:\gtk4-accesskit\bin;C:\gtk4\bin;$env:PATH"

function Show-Front {
    $name = New-Object Text.StringBuilder 256
    [void][ScuiNative]::GetClassNameW([ScuiNative]::GetForegroundWindow(), $name, 256)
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
# An app with its arguments, what to type into its first dialog, and the verdict to expect. With a
# password it runs as $script:user. / 一個 app 與其引數、要在它的第一個對話框輸入的內容，以及預期的結果。有密碼時以 $script:user 執行。
function Test-App([string]$name, [string]$exe, [string]$arguments, [string[]]$typed, [string]$expected, [string]$password = '') {
    "== ${name}: $arguments"
    $log = Join-Path (Resolve-Path $Out) "$name.log"
    $env:SCUI_DEBUG_EVENTS_DIR = (Resolve-Path $Out).Path
    # An action-file run opens at (32, 32). / 動作檔執行會開在 (32, 32)。
    $command = "`"$(Resolve-Path $exe)`" $arguments -actionfile `"$(Resolve-Path 'testapp/actions/win/P148-query.actions')`""
    $file = [IO.File]::Open($log, 'Create', 'Write', 'ReadWrite')
    if ($password) {
        try { $id = [ScuiNative]::Start($script:user, $password, $command, (Get-Location).Path, $file.SafeFileHandle.DangerousGetHandle()) } catch { "start as $($script:user): $_" }
        $file.Dispose()
    } else {
        $file.Dispose()
        $process = Start-Process -FilePath (Resolve-Path $exe) -ArgumentList "$arguments -actionfile `"$(Resolve-Path 'testapp/actions/win/P148-query.actions')`"" -RedirectStandardOutput $log -RedirectStandardError "$log.err" -PassThru
        $id = $process.Id
    }
    if ($typed.Count -gt 0) {
        if (-not (Wait-Log $log 'P148 ASKING 1 |P147 status before' 40)) { 'the app never asked' }
        Start-Sleep -Seconds 4
        Show-Front; Save-Screen $name
        foreach ($text in $typed) {
            # "@x,y" is a click there. / 「@x,y」是在該處點擊。
            if ($text -match '^@(\d+),(\d+)$') { [ScuiNative]::Click([int]$Matches[1], [int]$Matches[2]) }
            else { [Windows.Forms.SendKeys]::SendWait($text) }
            Start-Sleep -Seconds 5
        }
        Show-Front; Save-Screen "$name-after"
    }
    if (-not (Wait-Log $log 'P14[78] (PASS|FAIL)' 40)) { Save-Screen "$name-no-verdict" }
    Stop-Process -Id $id -Force -ErrorAction SilentlyContinue
    $lines = Read-Log $log
    $lines | Where-Object { $_ -match '^P14[78] ' -and $_ -notmatch 'P147 (every|far) \d+:' }
    if ($lines -match $expected) { "ok: $name has: $expected" }
    else { "::error::$name lacks: $expected"; $script:failures++; $lines | Select-Object -Last 20 }
}

if ($App147) {
    # With location off for apps, asking raises Windows' own question in the middle of the screen. It takes
    # no keys from here, so its buttons are clicked: No, then Yes (1920x1080 at 125%).
    # 對 app 關閉定位時，詢問會在畫面中央引發 Windows 自己的問題。它不接受從這裡送出的按鍵，所以點擊它的按鈕：先 No,再 Yes(1920x1080、125%)。
    Set-Consent Deny Allow
    Test-App 'p147-refused' $App147 '-p147 refused' @('@1142,627') 'P147 PASS \(refused\)'
    Set-Consent Deny Allow
    Test-App 'p147-allowed' $App147 '-p147 allowed' @('@775,627') 'P147 PASS \(allowed\)'
    Set-Consent Allow Allow
}
if ($App148) {
    $script:user = 'p148'
    $password = 'Scui!' + [guid]::NewGuid().ToString('N').Substring(0, 9)
    net user $script:user $password /add | Out-Null
    "user $($script:user) made: exit $LASTEXITCODE"
    # At most 14 characters: net user asks a question about a longer one.
    # 最多 14 個字元：更長的密碼會讓 net user 提出問題。
    # SendKeys gives + ^ % ~ ( ) { } [ ] a meaning; the password has none of them.
    Test-App 'p148-password' $App148 '-p148 both=passcodeMatched' @("$password{ENTER}") 'P148 PASS' $password
    Test-App 'p148-second-try' $App148 '-p148 both=passcodeMatched' @('wrong1{ENTER}', "$password{ENTER}") 'P148 PASS' $password
    Test-App 'p148-wrong' $App148 '-p148 both=rejected' @('wrong1{ENTER}', 'wrong2{ENTER}', 'wrong3{ENTER}') 'P148 PASS' $password
    Test-App 'p148-cancelled' $App148 '-p148 both=cancelled' @('{ESC}') 'P148 PASS' $password
    Test-App 'p148-app-cancels' $App148 '-p148 both=appCancels' @() 'P148 PASS' $password
    Test-App 'p148-wrong-expected-right' $App148 '-p148 both=passcodeMatched' @('wrong1{ENTER}', 'wrong2{ENTER}', 'wrong3{ENTER}') 'P148 FAIL .*was rejected' $password
    if (Get-ChildItem $Out -Filter *.log | Select-String -SimpleMatch $password) { '::error::the password is in a log'; $script:failures++ }
}
exit [int]($script:failures -gt 0)
