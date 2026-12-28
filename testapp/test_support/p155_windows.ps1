# P155 on Windows, started by Windows with an activity: its link, for a scheme this script registers for the executable, which is
# how Windows continues a UserActivity (its ActivationUri) and how Resume from a phone ends. The sweep's row proves the rest.
#   1. the link with the app not running: Windows starts it and page 7 arrives: PASS
#   2. the link while it waits: the second launch hands it to the running app: PASS
#   3. page 8: must FAIL
# Resume itself needs a phone, the app's server and Microsoft's approval; no CI machine has them.
#   ./testapp/test_support/p155_windows.ps1 -App testapp/output/P155-WinUI.exe
#
# Windows 上由系統以活動啟動的 P155:開啟活動的連結，scheme 由本腳本為執行檔登記；Windows 繼續 UserActivity(其 ActivationUri)以及手機端 Resume 的終點都是如此。其餘由 sweep 那一列證明。
# 1. app 沒有執行時開啟連結:Windows 啟動它，第 7 頁送達:PASS。2. 它在等待時開啟連結：第二次啟動把它交給執行中的 app:PASS。3. 第 8 頁：必須 FAIL。
# Resume 本身需要手機、app 的伺服器與 Microsoft 的核准，CI 機器沒有。
param([Parameter(Mandatory)][string]$App, [string]$Out = 'testapp/output/p155')
$ErrorActionPreference = 'Continue'
$App = (Resolve-Path $App).Path
$name = [IO.Path]::GetFileNameWithoutExtension($App)
New-Item -ItemType Directory -Force $Out | Out-Null
$Out = (Resolve-Path $Out).Path
$env:PATH = "C:\gtk4-accesskit\bin;C:\gtk4\bin;$env:PATH"  # GtkBackend's DLLs / GtkBackend 的 DLL
$key = 'HKCU:\Software\Classes\scui-testapp'
New-Item -Force "$key\shell\open\command" | Out-Null
Set-ItemProperty $key '(default)' 'URL:scui-testapp'
Set-ItemProperty $key 'URL Protocol' ''
Set-ItemProperty "$key\shell\open\command" '(default)' "`"$App`" -p155 listen `"%1`""

$link = (Select-String -Path testapp/actions/win/P155-launched-by-its-link.actions -Pattern '^# launch-args: -p155 listen (.*)$').Matches[0].Groups[1].Value
$head, $payload = $link -split '\?a=', 2
$bytes = [Convert]::FromBase64String($payload.Replace('-', '+').Replace('_', '/').PadRight([int][Math]::Ceiling($payload.Length / 4) * 4, '='))
$text = [Text.Encoding]::UTF8.GetString($bytes).Replace('"int":7', '"int":8')
$wrong = $head + '?a=' + [Convert]::ToBase64String([Text.Encoding]::UTF8.GetBytes($text)).TrimEnd('=').Replace('+', '-').Replace('/', '_')

$script:failures = 0; $script:passed = 0
# A log that is not there yet does not have it. Select-String on a missing file stops the statement around it, -ErrorAction or
# not: on 2026-12-25 every check here was skipped that way and the script ended with 0 (run 51760727778).
# 還不存在的 log 就是沒有。對不存在的檔案使用 Select-String 會中止外層的敘述，不論有沒有 -ErrorAction:2026-12-25 這裡的每個檢查都因此被略過，腳本卻以 0 結束(run 51760727778)。
function Test-Log([string]$log, [string]$pattern) {
    (Test-Path $log) -and [bool](Get-Content $log -Encoding utf8 | Where-Object { $_ -match $pattern })
}
function Test-Run([string]$run, [string]$url, [bool]$isRunning, [string]$expected) {
    "== ${name}: $run"
    $events = Join-Path $Out "$name-$run"
    Remove-Item -Recurse -Force $events -ErrorAction SilentlyContinue
    New-Item -ItemType Directory -Force $events | Out-Null
    $env:SCUI_DEBUG_EVENTS_DIR = $events
    $log = Join-Path $events 'p155-debug-events.log'
    if ($isRunning) {
        Start-Process -FilePath $App -ArgumentList '-p155 listen' | Out-Null
        for ($i = 0; $i -lt 100 -and -not (Test-Log $log 'P155 LISTENING'); $i++) { Start-Sleep -Milliseconds 300 }
        Start-Sleep -Seconds 1
    }
    Start-Process $url  # as a click on the link does / 與點按連結相同
    for ($i = 0; $i -lt 120 -and -not (Test-Log $log 'P155 (PASS|FAIL)'); $i++) { Start-Sleep -Milliseconds 500 }
    if (Test-Path $log) { Get-Content $log -Encoding utf8 } else { "no log: $log" }
    $found = Get-Process | Where-Object { $_.Path -eq $App }
    "processes: $($found.Count)"
    if (Test-Log $log $expected) { $script:passed++; "ok: $run" }
    else { "::error::${run}: no $expected"; $script:failures++ }
    $found | Stop-Process -Force
    Start-Sleep -Seconds 1
}
Test-Run 'launched' $link $false 'P155 PASS \(continued from outside'
Test-Run 'running' $link $true 'P155 PASS \(continued from outside'
Test-Run 'page8' $wrong $false 'P155 FAIL \(from outside: .*page is 8'
Remove-Item -Recurse -Force $key
"$($script:passed) of 3 as expected"
exit [int]($script:failures -gt 0 -or $script:passed -ne 3)
