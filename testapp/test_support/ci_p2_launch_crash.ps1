# Diagnosis only, on the ci-p2-launch-crash branch: P2 dies at launch with 0xC0000409, also when launched alone.
# Launches it with the console code run twice (as shipped), once and not at all, in turn, and counts the deaths; prints
# which handles that code closed; then repeats with kernel handle tracing. Run by ci.yml. PowerShell 7, ASCII only.
param([switch]$Help, [int]$Rounds = 250, [int]$TraceRounds = 100)
if ($Help) { Get-Content $PSCommandPath -TotalCount 4; exit 0 }

$cdb = "${env:ProgramFiles(x86)}\Windows Kits\10\Debuggers\x64\cdb.exe"
$exe = "testapp/output/P2-WinUI.exe"
if (-not (Test-Path $exe)) { throw "P2 is not built" }
$logs = Join-Path $env:RUNNER_TEMP "handles"
New-Item -ItemType Directory -Force $logs | Out-Null
$env:SCUI_DIAG_LOG = $logs

function Test-Launch([string]$Mode) {
    $env:SCUI_DIAG_MODE = $Mode
    $p = Start-Process -FilePath $exe -PassThru
    $null = $p.Handle
    $end = (Get-Date).AddSeconds(15)
    while ((Get-Date) -lt $end) {
        $p.Refresh()
        if ($p.HasExited -or $p.MainWindowTitle) { break }
        Start-Sleep -Milliseconds 50
    }
    $code = ""
    if ($p.HasExited) { $code = "0x{0:X8}" -f $p.ExitCode } elseif (-not $p.MainWindowTitle) { $code = "untitled" }
    if (-not $p.HasExited) { Stop-Process -Id $p.Id -Force; $p.WaitForExit() }
    # Process ids are reused within a job, so each log gets a name of its own.
    $script:number++
    $kept = Join-Path $logs ("{0}-{1:D4}-{2}.log" -f $Mode, $script:number, $(if ($code) { "died" } else { "lived" }))
    $written = Join-Path $logs "$($p.Id).txt"
    if (Test-Path $written) { Move-Item $written $kept }
    $code
}

$number = 0
$modes = "twice", "once", "skip"
$codes = @{}
foreach ($round in 1..$Rounds) {
    foreach ($mode in $modes) {
        $code = Test-Launch $mode
        if ($code) { $codes[$mode] = @($codes[$mode]) + $code }
    }
}
foreach ($mode in $modes) {
    $bad = @($codes[$mode] | Where-Object { $_ })
    "LAUNCH mode=$mode started=$Rounds died=$($bad.Count) codes=$(($bad | Group-Object | ForEach-Object { "$($_.Name) x$($_.Count)" }) -join ', ')"
}

foreach ($mode in "twice", "once") {
    foreach ($fate in "died", "lived") {
        $files = @(Get-ChildItem $logs -Filter "$mode-*-$fate.log")
        "-- $mode, $fate, $($files.Count) logs: what the steps closed or changed"
        $files | ForEach-Object {
            $step = ""
            foreach ($line in Get-Content $_) {
                if ($line -match '^== (.*?) t\d+') { $step = $Matches[1] }
                elseif ($line -match '^  [0-9a-f]+: (.*)$') { "$step | $($Matches[1])" }
            }
        } | Group-Object | Sort-Object Count -Descending | Select-Object -First 40 | ForEach-Object { "  $($_.Count) x $($_.Name)" }
        foreach ($file in $files | Select-Object -First 4) { "-- whole log $($file.Name)"; Get-Content $file }
    }
}

# With tracing the kernel also raises 0xC0000008 where a bad handle is used, which names the culprit's stack. The
# listing of handles probes bad ones on purpose, so it is off here.
Remove-Item Env:SCUI_DIAG_LOG
$dumps = Join-Path $env:RUNNER_TEMP "dumps"
New-Item -ItemType Directory -Force $dumps | Out-Null
$key = "HKLM:\SOFTWARE\Microsoft\Windows\Windows Error Reporting\LocalDumps"
New-Item -Force $key | Out-Null
Set-ItemProperty $key DumpFolder $dumps
Set-ItemProperty $key DumpType 2 -Type DWord
Set-ItemProperty $key DumpCount 6 -Type DWord
$bad = @(@(foreach ($round in 1..$TraceRounds) { Test-Launch "trace" }) | Where-Object { $_ })
"LAUNCH mode=trace started=$TraceRounds died=$($bad.Count) codes=$(($bad | Group-Object | ForEach-Object { "$($_.Name) x$($_.Count)" }) -join ', ')"
Start-Sleep -Seconds 10
$sym = "srv*$env:RUNNER_TEMP\sym*https://msdl.microsoft.com/download/symbols"
foreach ($dump in Get-ChildItem $dumps -Filter *.dmp) {
    "-- dump $($dump.Name)"
    & $cdb -y $sym -z $dump.FullName -c ".exr -1; .ecxr; kn 40; !htrace; q" | Select-Object -First 700
}
exit 0
