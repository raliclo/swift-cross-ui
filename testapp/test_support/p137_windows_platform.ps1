# p137_windows_platform.ps1 -- what the Windows notification platform does on this machine,
# independently of any SwiftCrossUI app. Log only; run in Windows PowerShell 5.1, which projects
# WinRT types (pwsh 7 cannot: "Unable to find type [Windows.UI.Notifications...]", CI run 50486640898).
#
# For P137's AUMIDs (registered by the app under HKCU\Software\Classes\AppUserModelId) and for
# Windows PowerShell's own AUMID (a Start menu shortcut) as the control, it prints the setting,
# then shows an immediate toast and schedules one 5 s out, and reads the action centre history
# after each. A toast that appears in the control's history and not in P137's says the platform
# treats the registry-only AUMID differently.
#
# 這台機器上 Windows 通知平台本身的行為，獨立於任何 SwiftCrossUI app。只記錄；以 Windows PowerShell 5.1 執行(它會投影
# WinRT 型別，pwsh 7 不會)。對 P137 的 AUMID 與 Windows PowerShell 自己的 AUMID(有開始功能表捷徑，作為對照組),印出設定、
# 立即顯示一則 toast、排程一則 5 秒後的 toast,並在各自之後讀取控制中心歷程。
$ErrorActionPreference = "Continue"
[void][Windows.UI.Notifications.ToastNotificationManager, Windows.UI.Notifications, ContentType = WindowsRuntime]
[void][Windows.UI.Notifications.ScheduledToastNotification, Windows.UI.Notifications, ContentType = WindowsRuntime]
[void][Windows.Data.Xml.Dom.XmlDocument, Windows.Data.Xml.Dom, ContentType = WindowsRuntime]
$manager = [Windows.UI.Notifications.ToastNotificationManager]

function Toast-Xml([string]$text) {
    $xml = New-Object Windows.Data.Xml.Dom.XmlDocument
    $xml.LoadXml("<toast><visual><binding template=`"ToastGeneric`"><text>$text</text></binding></visual></toast>")
    return $xml
}

# Not "History": PowerShell resolves that name to the Get-History alias first (CI run 50908052774).
# 不叫「History」:PowerShell 會先把這個名字解析成 Get-History 別名(CI run 50908052774)。
function Read-ToastHistory([string]$id) {
    try {
        $items = $manager::History.GetHistory($id)
        return "$($items.Count) [$(($items | ForEach-Object { $_.Tag }) -join ' ')]"
    } catch { return "GetHistory failed: $($_.Exception.Message)" }
}

Write-Host "OS: $([Environment]::OSVersion.VersionString)"
Get-Service -Name "WpnService","WpnUserService*" -ErrorAction SilentlyContinue | Format-Table -AutoSize Name,Status | Out-String | Write-Host

$ids = @(Get-ChildItem "HKCU:\Software\Classes\AppUserModelId" -ErrorAction SilentlyContinue |
    Where-Object { $_.PSChildName -like "*P137*" } | ForEach-Object { $_.PSChildName })
$control = "{1AC14E77-02E7-4E5D-B744-2EB1AE5198B7}\WindowsPowerShell\v1.0\powershell.exe"
Write-Host "P137 AUMIDs: $($ids -join ', ')"
foreach ($id in $ids) {
    Get-ItemProperty "HKCU:\Software\Classes\AppUserModelId\$id" | Format-List DisplayName,CustomActivator,IconUri | Out-String | Write-Host
}

foreach ($id in ($ids + $control)) {
    Write-Host "=== $id"
    try { $notifier = $manager::CreateToastNotifier($id) } catch { Write-Host "CreateToastNotifier failed: $($_.Exception.Message)"; continue }
    try { Write-Host "Setting: $([int]$notifier.Setting) ($($notifier.Setting))" } catch { Write-Host "Setting failed: $($_.Exception.HResult.ToString('X8')) $($_.Exception.Message)" }
    Write-Host "history at start: $(Read-ToastHistory $id)"
    $toast = New-Object Windows.UI.Notifications.ToastNotification (Toast-Xml "P137 diagnostic now")
    $toast.Tag = "diag-now"
    try { $notifier.Show($toast); Write-Host "Show: ok" } catch { Write-Host "Show failed: $($_.Exception.HResult.ToString('X8')) $($_.Exception.Message)" }
    Start-Sleep -Seconds 3
    Write-Host "history after an immediate toast: $(Read-ToastHistory $id)"
    $when = [DateTimeOffset]::Now.AddSeconds(5)
    $scheduled = New-Object Windows.UI.Notifications.ScheduledToastNotification (Toast-Xml "P137 diagnostic scheduled"), $when
    $scheduled.Tag = "diag-later"
    $scheduled.Id = "diaglater"
    try { $notifier.AddToSchedule($scheduled); Write-Host "AddToSchedule: ok" } catch { Write-Host "AddToSchedule failed: $($_.Exception.HResult.ToString('X8')) $($_.Exception.Message)" }
    Write-Host "scheduled now: $(($notifier.GetScheduledToastNotifications() | ForEach-Object { $_.Id }) -join ' ')"
    Start-Sleep -Seconds 12
    Write-Host "scheduled after its time: $(($notifier.GetScheduledToastNotifications() | ForEach-Object { $_.Id }) -join ' ')"
    Write-Host "history after a scheduled toast: $(Read-ToastHistory $id)"
    # The toast as P137 schedules it: launch payload, two texts, Group "scui", a 12-digit Id.
    # 與 P137 排程時相同的 toast:launch 內容、兩行文字、Group「scui」、12 位 Id。
    $appXml = New-Object Windows.Data.Xml.Dom.XmlDocument
    $appXml.LoadXml("<toast launch=`"scui-notification:{&quot;id&quot;:&quot;p137-diag&quot;,&quot;userInfo&quot;:{&quot;appointment&quot;:&quot;42&quot;}}`"><visual><binding template=`"ToastGeneric`"><text>P137 appointment</text><text>P137 diagnostic shaped like the app</text></binding></visual></toast>")
    $shaped = New-Object Windows.UI.Notifications.ScheduledToastNotification $appXml, ([DateTimeOffset]::Now.AddSeconds(5))
    $shaped.Id = "0123456789ab"
    $shaped.Tag = "0123456789ab"
    $shaped.Group = "scui"
    try { $notifier.AddToSchedule($shaped); Write-Host "AddToSchedule (app-shaped): ok" } catch { Write-Host "AddToSchedule (app-shaped) failed: $($_.Exception.HResult.ToString("X8")) $($_.Exception.Message)" }
    Start-Sleep -Seconds 12
    Write-Host "history after the app-shaped toast: $(Read-ToastHistory $id)"
}

# P137 itself, launched from this PowerShell twice (not from the sweep's bash): which of the
# parent, a first versus a later launch, and the app process itself is what Windows refuses.
# P137 本身，由這個 PowerShell 啟動兩次(不是由 sweep 的 bash):分辨 Windows 拒絕的是父行程、首次與後續啟動，還是 app 行程本身。
$exe = Join-Path (Get-Location) "testapp\output\P137-WinUI.exe"
if (Test-Path $exe) {
    foreach ($round in 1, 2) {
        $dir = Join-Path $env:RUNNER_TEMP "p137-ps-$round"
        New-Item -ItemType Directory -Force $dir | Out-Null
        $env:SCUI_DEBUG_EVENTS_DIR = $dir
        $out = Join-Path $dir "stdout.txt"
        $process = Start-Process -FilePath $exe -WorkingDirectory (Split-Path $exe) -RedirectStandardOutput $out -RedirectStandardError "$out.err" -PassThru
        Start-Sleep -Seconds 35
        Stop-Process -Id $process.Id -Force -ErrorAction SilentlyContinue
        Write-Host "--- P137 launched from PowerShell, round $round"
        Get-Content $out, "$out.err" -ErrorAction SilentlyContinue | Select-String "P137 |AUMID probe" | ForEach-Object { Write-Host $_.Line }
        Write-Host "history now: $(Read-ToastHistory "SwiftCrossUI.P137-WinUI")"
    }
} else {
    Write-Host "no $exe"
}
exit 0
